#include "robot.h"

#include <Arduino.h>
#include <esp_timer.h>

#include "config.h"
#include "drive.h"
#include "imu.h"
#include "logic.h"

namespace {
constexpr float DT = 1.0f / LOOP_HZ;
constexpr int SPEED_SAMPLES = (int)(SPEED_WINDOW_S * LOOP_HZ + 0.5f);
constexpr int IR_WINDOW_LOOPS = (int)(IR_WINDOW_S * LOOP_HZ + 0.5f);
constexpr int VBAT_EVERY_LOOPS = 10;                       // 20 Hz ADC reads
constexpr float VBAT_DT = VBAT_EVERY_LOOPS * DT;

// Free-running edge counters, written only by the ISRs; readers take differences (no reset race).
volatile uint32_t ir_edges[3] = {0, 0, 0};
void IRAM_ATTR on_ir_l() { ir_edges[0]++; }
void IRAM_ATTR on_ir_c() { ir_edges[1]++; }
void IRAM_ATTR on_ir_r() { ir_edges[2]++; }

// Shared with the console task (core 0). Everything below `mux` is guarded by it.
portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;
Telemetry tele = {};
RobotDebug dbg = {};
bool bench_on = BOOT_IN_BENCH;    // start with motors off; `exit` (site: Dengeyi başlat) arms balance
int bench_side = 0;
float bench_cmd = 0;
uint32_t bench_until = 0;
bool cal_req = false;
volatile uint32_t loop_beat_ms = 0;   // watched by the console task: a stalled loop leaves the PWM on
Tuning tune = {ANGLE_KP,         ANGLE_KI,     ANGLE_KD,       SPEED_KP,    SPEED_KI,
               BALANCE_TRIM_DEG, MAX_LEAN_DEG, MOTOR_DEADBAND, MOTOR_V_MAX, YAW_RATE_KP, FILTER_ALPHA,
               MOTOR_KE,         MOTOR_R_OHM,  EMF_DIODE_V,    0,           SPEED_FROM_CMD_DEG, AUTO_TRIM_RATE};

struct Sensors {
    ImuSample imu;      // last good sample
    bool imu_ok;
    float tilt;         // pitch - trim: 0 at the balance point
    float x, v, heading, vbat_fast, vbat_slow;
    bool ir[3];
    uint16_t ir_window[3];
    bool contact, charging;
    DriveEmf emf;
    float i_l, i_r, torque;
};

struct Targets {
    float x, heading;   // position hold targets
    float v_sp, yaw_sp, lean_extra;
};

Mode mode = MODE_IDLE;
uint8_t last_cmd = CMD_STOP;
Targets tgt = {};
Pid angle_pid(ANGLE_KP, ANGLE_KI, ANGLE_KD, 50);
Pid speed_pid(SPEED_KP, SPEED_KI, 0, MAX_LEAN_DEG / (SPEED_KI > 0 ? SPEED_KI : 1));
Tuning tn = tune;   // control task's copy, refreshed every loop
float t_arm = 0, t_beacon = 0, t_dock = 0, t_lost = 0, t_push = -1, t_move = 0, t_dock_contact = 0;
bool dock_armed = true;   // cleared by a docking timeout or leaving the dock; the next glove command sets it
int search_side = 1;
uint32_t late_loops = 0;
float u_avg = 0, auto_trim = 0;   // no encoders: mean motor command, found balance point
SatGuard sat_guard;               // full command too long while balancing = lifted
bool lifted = false;

// Speed is measured (encoders, or back-EMF with the loop switched on): close the speed loop and track x.
bool v_measured() { return ENCODERS_FITTED || (EMF_FITTED && tn.vloop > 0.5f); }

bool is_active(Mode m) { return m == MODE_BALANCING || m == MODE_MANUAL || m == MODE_DOCKING; }

// ---------------------------------------------------------------- sensing
void sense(Sensors &s, float dt) {
    static ImuSample last = {};
    static int imu_fails = IMU_FAIL_LIMIT;                 // lost until the first good read
    static float heading = 0, vbat_fast = -1, vbat_slow = -1, v_est = 0, x_est = 0;
    static SlidingRate<SPEED_SAMPLES> speed;
    static Debounce contact(DOCK_DEBOUNCE_LOOPS);
    static uint32_t ir_prev[3] = {0, 0, 0}, loops = 0;
    loops++;
    static uint16_t ir_win[3] = {0, 0, 0};

    ImuSample r = imu_read(dt);
    if (r.ok) last = r, imu_fails = 0;
    else if (imu_fails < IMU_FAIL_LIMIT) imu_fails++;      // ride through a glitch on the last good sample
    s.imu = last;
    s.imu_ok = imu_fails < IMU_FAIL_LIMIT;
    s.tilt = last.pitch_deg - tn.trim;
    heading = wrap180(heading + last.yaw_dps * dt);
    s.heading = heading;
    if (ENCODERS_FITTED) {
        s.x = (drive_left_m() + drive_right_m()) / 2;
        s.v = speed.update(s.x, dt);
    } else if (EMF_FITTED) {
        static DriveEmf emf = {};
        if (loops % EMF_EVERY_LOOPS == 0) {
            drive_emf(emf, tn.vd);
            float v = (emf.emf_l + emf.emf_r) / (2 * tn.ke);
            v_est = lowpass(v_est, v, dt * EMF_EVERY_LOOPS, EMF_TAU_S);
        }
        x_est += v_est * dt;
        s.x = x_est;
        s.v = v_est;
        s.emf = emf;
        float kt = tn.ke * WHEEL_D_M / 2;                 // N m/A at the wheel equals V/(rad/s)
        s.i_l = (emf.v_l - emf.emf_l) / tn.rm;
        s.i_r = (emf.v_r - emf.emf_r) / tn.rm;
        s.torque = kt * (s.i_l + s.i_r);
    } else {
        // ponytail: open-loop odometry from the motor command; load and slip make x drift (step moves land short or
        // long, position hold creeps). Fit encoders or the back-EMF sense if that matters.
        v_est = lowpass(v_est, drive_cmd() * WHEEL_MPS_AT_FULL_CMD, dt, MOTOR_TAU_S);
        x_est += v_est * dt;
        s.x = x_est;
        s.v = v_est;
    }

    if (loops % IR_WINDOW_LOOPS == 0) {
        for (int i = 0; i < 3; i++) {
            uint32_t now = ir_edges[i];
            uint32_t n = now - ir_prev[i];                 // unsigned: wrap-safe
            ir_prev[i] = now;
            ir_win[i] = n > 0xFFFF ? 0xFFFF : (uint16_t)n;
        }
    }
    for (int i = 0; i < 3; i++) {
        s.ir_window[i] = ir_win[i];
        s.ir[i] = ir_win[i] >= IR_SEEN_EDGES;
    }

    if (loops % VBAT_EVERY_LOOPS == 1 || vbat_fast < 0) {
        float v = VBAT_FIXED_V > 0 ? VBAT_FIXED_V
                                   : analogReadMilliVolts(PIN_VBAT) * VBAT_DIVIDER * VBAT_SCALE / 1000.0f;
        if (vbat_fast < 0) vbat_fast = vbat_slow = v;     // prime with the first reading
        vbat_fast = lowpass(vbat_fast, v, VBAT_DT, VBAT_TAU_FAST_S);
        vbat_slow = lowpass(vbat_slow, v, VBAT_DT, VBAT_TAU_SLOW_S);
    }
    s.vbat_fast = vbat_fast;
    s.vbat_slow = vbat_slow;
    s.contact = contact.update(digitalRead(PIN_DOCK) == LOW);
    s.charging = s.contact && vbat_slow < CHG_FULL_V;
}

// ---------------------------------------------------------------- modes
void enter(Mode m, const Sensors &s) {
    if (is_active(m)) {
        if (!is_active(mode)) {
            angle_pid.reset();
            speed_pid.reset();
            u_avg = auto_trim = 0;
            sat_guard.t = 0;
            lifted = false;
        }
        if (m == MODE_BALANCING) tgt = {s.x, s.heading, 0, 0, 0};
    }
    if (m == MODE_DOCKING) t_dock = t_lost = 0, t_push = -1;
    t_beacon = 0;
    mode = m;
}

void apply_glove(uint8_t cmd, const Sensors &s) {
    bool cont = mode == MODE_MANUAL && cmd == last_cmd;     // same motion still running: extend it
    switch (cmd) {
        case CMD_FORWARD: tgt.x = chain_target(cont, tgt.x, s.x, STEP_M); break;
        case CMD_BACKWARD: tgt.x = chain_target(cont, tgt.x, s.x, -STEP_M); break;
        case CMD_LEFT: tgt.heading = wrap180(chain_target(cont, tgt.heading, s.heading, TURN_DEG)); break;
        case CMD_RIGHT: tgt.heading = wrap180(chain_target(cont, tgt.heading, s.heading, -TURN_DEG)); break;
        default: tgt.x = s.x; tgt.heading = s.heading; break;   // STOP: hold here
    }
    last_cmd = cmd;
    t_move = 0;
    t_beacon = 0;
    mode = cmd == CMD_STOP ? MODE_BALANCING : MODE_MANUAL;
}

void handle_glove(const Sensors &s) {
    uint8_t cmd;
    while (xQueueReceive(glove_cmds, &cmd, 0) == pdTRUE) {
        if (mode == MODE_DOCKING) continue;                     // R-C-2: no glove guidance while docking
        if (mode == MODE_DOCKED) {
            if (cmd != CMD_BACKWARD || !s.imu_ok) continue;     // C3.4: pulled away with the glove
            enter(MODE_BALANCING, s);
            apply_glove(cmd, s);
            dock_armed = false;                                 // don't drive straight back in
            continue;
        }
        if (mode != MODE_BALANCING && mode != MODE_MANUAL) continue;
        apply_glove(cmd, s);
        dock_armed = true;
    }
}

void hold_targets(const Sensors &s, float dt) {
    float ex = tgt.x - s.x, eh = wrap180(tgt.heading - s.heading);
    // No encoders: x is only an estimate, so standing still means v_sp 0 (tilt 0), not chasing the drifting x.
    bool track_x = v_measured() || mode == MODE_MANUAL;
    tgt.v_sp = track_x ? clampf(POS_KP * ex, -MAX_SPEED_MPS, MAX_SPEED_MPS) : 0;
    tgt.yaw_sp = clampf(HEADING_KP * eh, -MAX_YAW_DPS, MAX_YAW_DPS);
    tgt.lean_extra = 0;
    if (mode == MODE_MANUAL) {
        t_move += dt;
        bool reached = fabsf(ex) < SETTLE_M && fabsf(eh) < SETTLE_DEG && fabsf(s.v) < SETTLE_MPS;
        if (reached) mode = MODE_BALANCING;
        else if (t_move > MOVE_TIMEOUT_S) enter(MODE_BALANCING, s);   // blocked: hold where it is
    }
    bool beacon = s.ir[0] || s.ir[1] || s.ir[2];
    t_beacon = (mode == MODE_BALANCING && beacon && dock_armed) ? t_beacon + dt : 0;
    if (t_beacon >= DOCK_ARM_S) enter(MODE_DOCKING, s);
}

void dock_targets(const Sensors &s, float dt) {
    t_dock += dt;
    tgt.lean_extra = 0;
    if (s.contact || t_push >= 0) {                              // lean onto the pins, then let go (R-C-5)
        t_push = t_push < 0 ? 0 : t_push + dt;
        tgt.v_sp = 0, tgt.yaw_sp = 0, tgt.lean_extra = DOCK_PUSH_DEG;
        if (t_push >= DOCK_PUSH_S) {
            if (s.contact) mode = MODE_DOCKED;
            else t_push = -1;                                    // bounced off: keep approaching
        }
        return;
    }
    Steer st = ir_steer(s.ir[0], s.ir[1], s.ir[2]);
    search_side = steer_side(st, search_side);
    t_lost = st == Steer::None ? t_lost + dt : 0;
    DriveSp sp = dock_drive(st, search_side, t_lost > DOCK_LOST_S, DOCK_SPEED_MPS, DOCK_TURN_DPS, DOCK_SEARCH_DPS);
    tgt.v_sp = sp.v;
    tgt.yaw_sp = sp.yaw;
    if (t_dock > DOCK_TIMEOUT_S) {
        enter(MODE_BALANCING, s);
        dock_armed = false;                                      // no endless retry loop; next glove command re-arms
    }
}

// ---------------------------------------------------------------- control
void balance(const Sensors &s, float dt) {
    // No measured speed: s.v is estimated from our own motor command, so feeding it back locks the motors on. Hold tilt 0
    // and move by leaning a little instead. ponytail: open-loop moves drift; fit encoders for a real speed loop.
    float lean_sp;
    if (v_measured()) {
        lean_sp = speed_pid.update(tgt.v_sp - s.v, 0, dt);
    } else {
        // The 1 s mean of our own command stands in for wheel speed: lean back against it, and while standing still let
        // its slow integral walk the balance point (auto-trim). ponytail: load changes the mean; encoders replace both.
        if (mode == MODE_BALANCING && tgt.v_sp == 0)
            auto_trim = auto_trim_step(auto_trim, tn.atrim, u_avg, AUTO_TRIM_U_MAX, AUTO_TRIM_MAX_DEG, dt);
        float u_move = tgt.v_sp / WHEEL_MPS_AT_FULL_CMD;     // mean command a commanded move needs
        lean_sp = tgt.v_sp * LEAN_PER_MPS - tn.spdk * (u_avg - u_move) - auto_trim;
    }
    lean_sp = clampf(lean_sp, -tn.max_lean, tn.max_lean) + tgt.lean_extra;
    float u = clampf(angle_pid.update(s.tilt - lean_sp, s.imu.pitch_dps, dt), -1, 1);
    u_avg = lowpass(u_avg, u, dt, CMD_AVG_TAU_S);
    lifted = sat_guard.update(u, SAT_U, SAT_FAULT_S, dt);
    float turn = TURN_ENABLED ? tn.yaw_kp * (tgt.yaw_sp - s.imu.yaw_dps) : 0.0f;
    drive_set(clampf(u - turn, -1, 1), clampf(u + turn, -1, 1), s.vbat_fast);
}

void bench_step(const Sensors &s) {
    portENTER_CRITICAL(&mux);
    bool run = (int32_t)(bench_until - millis()) > 0;
    int side = bench_side;
    float cmd = bench_cmd;
    portEXIT_CRITICAL(&mux);
    if (run) drive_set(side == 0 ? cmd : 0, side == 1 ? cmd : 0, s.vbat_fast);
    else drive_off();
}

void apply_tuning() {
    portENTER_CRITICAL(&mux);
    tn = tune;
    portEXIT_CRITICAL(&mux);
    angle_pid.kp = tn.kp, angle_pid.ki = tn.ki, angle_pid.kd = tn.kd;
    angle_pid.i_limit = ANGLE_I_MAX_CMD / (tn.ki > 0 ? tn.ki : 1);
    speed_pid.kp = tn.skp, speed_pid.ki = tn.ski;
    speed_pid.i_limit = tn.max_lean / (tn.ski > 0 ? tn.ski : 1);
    drive_set_limits(tn.deadband, tn.v_max);
    imu_set_alpha(is_active(mode) ? tn.alpha : FILTER_ALPHA_IDLE);
}

void step(float dt) {
    apply_tuning();
    Sensors s = {};
    sense(s, dt);

    portENTER_CRITICAL(&mux);
    bool bench = bench_on, cal = cal_req;
    cal_req = false;
    portEXIT_CRITICAL(&mux);
    if (bench && cal) {
        drive_off();
        loop_beat_ms = 0;                                        // pause the stall watchdog: motors are off
        imu_calibrate();                                         // blocks ~5 s; motors are off in bench mode
    }

    if (bench) {
        mode = MODE_IDLE;
        uint8_t drop;
        while (xQueueReceive(glove_cmds, &drop, 0) == pdTRUE) {}
        bench_step(s);
    } else {
        if (is_active(mode) && (!s.imu_ok || fabsf(s.tilt) > FAULT_TILT_DEG || lifted))
            mode = MODE_FAULT;                                   // fallen, IMU lost or lifted: cut motors
        if (mode == MODE_IDLE || mode == MODE_FAULT) {
            bool ready = arm_ready(s.imu_ok, s.tilt, ARM_TILT_DEG, s.contact, s.vbat_slow, BATT_MIN_ARM_V);
            t_arm = ready ? t_arm + dt : 0;
            t_dock_contact = (mode == MODE_IDLE && s.contact) ? t_dock_contact + dt : 0;
            if (t_arm >= ARM_HOLD_S) {
                t_arm = 0;
                enter(MODE_BALANCING, s);
            } else if (t_dock_contact >= DOCK_IDLE_CONTACT_S) {
                t_dock_contact = 0;
                mode = MODE_DOCKED;                              // powered up resting on the dock
            }
        }
        if (mode == MODE_DOCKED && !s.contact) {
            mode = MODE_IDLE;                                    // lifted off the dock by hand
            dock_armed = false;
        }
        handle_glove(s);
        if (mode == MODE_DOCKING) dock_targets(s, dt);
        else if (mode == MODE_BALANCING || mode == MODE_MANUAL) hold_targets(s, dt);
        if (is_active(mode)) balance(s, dt);
        else drive_off();                                        // IDLE, FAULT, DOCKED: motors off, STBY low
    }

    RobotDebug d = {(uint8_t)mode, bench, s.imu_ok, s.contact, s.charging, dock_armed, s.tilt, s.imu.accel_pitch,
                    s.imu.pitch_dps, s.imu.yaw_dps, s.heading, s.x, s.v, s.vbat_fast, s.vbat_slow, drive_cmd(),
                    s.emf.emf_l, s.emf.emf_r, s.i_l, s.i_r, s.torque,
                    {s.imu.accel_raw[0], s.imu.accel_raw[1], s.imu.accel_raw[2]},
                    {s.imu.gyro_dps[0], s.imu.gyro_dps[1], s.imu.gyro_dps[2]},
                    {s.ir_window[0], s.ir_window[1], s.ir_window[2]}, late_loops, auto_trim};
    Telemetry t = {millis(), s.tilt, s.charging, battery_pct(s.vbat_slow, BATT_EMPTY_V, BATT_FULL_V), (uint8_t)mode,
                   last_cmd};
    portENTER_CRITICAL(&mux);
    tele = t;
    dbg = d;
    portEXIT_CRITICAL(&mux);
}

void control_task(void *) {
    TickType_t wake = xTaskGetTickCount();
    const TickType_t period = pdMS_TO_TICKS(1000 / (int)LOOP_HZ);
    int64_t prev = esp_timer_get_time();
    for (;;) {
        int64_t now = esp_timer_get_time();
        float dt = (now - prev) * 1e-6f;
        prev = now;
        if (dt > 1.5f * DT) late_loops++;
        step(clampf(dt, 0.5f * DT, 4 * DT));
        loop_beat_ms = millis();
        vTaskDelayUntil(&wake, period);
    }
}
}  // namespace

void robot_begin() {
    pinMode(PIN_IR_L, INPUT_PULLUP);
    pinMode(PIN_IR_C, INPUT_PULLUP);
    pinMode(PIN_IR_R, INPUT_PULLUP);
    attachInterrupt(PIN_IR_L, on_ir_l, FALLING);   // receivers pull low while the carrier is present
    attachInterrupt(PIN_IR_C, on_ir_c, FALLING);
    attachInterrupt(PIN_IR_R, on_ir_r, FALLING);
    pinMode(PIN_DOCK, INPUT_PULLUP);
    analogSetPinAttenuation(PIN_VBAT, ADC_11db);
    xTaskCreatePinnedToCore(control_task, "control", 4096, nullptr, configMAX_PRIORITIES - 2, nullptr, 1);
}

uint32_t robot_loop_beat_ms() { return loop_beat_ms; }

Telemetry robot_telemetry() {
    portENTER_CRITICAL(&mux);
    Telemetry t = tele;
    portEXIT_CRITICAL(&mux);
    return t;
}

RobotDebug robot_debug() {
    portENTER_CRITICAL(&mux);
    RobotDebug d = dbg;
    portEXIT_CRITICAL(&mux);
    return d;
}

bool robot_bench(bool on, bool force) {
    bool ok = true;
    portENTER_CRITICAL(&mux);
    if (on && !force && is_active((Mode)dbg.mode) && !bench_on) ok = false;   // never drop a balancing robot
    else bench_on = on, bench_until = millis();                     // any running motor test stops
    portEXIT_CRITICAL(&mux);
    return ok;
}

bool robot_bench_motor(int side, float cmd, uint32_t ms) {
    portENTER_CRITICAL(&mux);
    bool ok = bench_on && (side == 0 || side == 1);
    if (ok) {
        bench_side = side;
        bench_cmd = clampf(cmd, -BENCH_MAX_CMD, BENCH_MAX_CMD);
        bench_until = millis() + (ms < BENCH_MAX_MS ? ms : BENCH_MAX_MS);
    }
    portEXIT_CRITICAL(&mux);
    return ok;
}

bool robot_request_cal() {
    portENTER_CRITICAL(&mux);
    bool ok = bench_on;
    if (ok) cal_req = true, bench_until = millis();
    portEXIT_CRITICAL(&mux);
    return ok;
}

void robot_bench_stop() {
    portENTER_CRITICAL(&mux);
    bench_until = millis();
    portEXIT_CRITICAL(&mux);
}

uint32_t robot_ir_edges(int i) { return ir_edges[i]; }

Tuning robot_tuning() {
    portENTER_CRITICAL(&mux);
    Tuning t = tune;
    portEXIT_CRITICAL(&mux);
    return t;
}

void robot_set_tuning(const Tuning &t) {
    portENTER_CRITICAL(&mux);
    tune = t;
    portEXIT_CRITICAL(&mux);
}
