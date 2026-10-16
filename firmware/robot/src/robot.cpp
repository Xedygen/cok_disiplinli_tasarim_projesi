#include "robot.h"

#include <Arduino.h>

#include "config.h"
#include "drive.h"
#include "imu.h"
#include "logic.h"

namespace {
constexpr float DT = 1.0f / LOOP_HZ;
constexpr float SPEED_WINDOW_S = 0.05f;
constexpr int IMU_FAIL_LIMIT = 5;
constexpr float SETTLE_M = 0.03f, SETTLE_DEG = 5.0f, SETTLE_MPS = 0.05f;
constexpr float DOCK_LOST_S = 0.5f;

volatile uint32_t ir_edges[3] = {0, 0, 0};
void IRAM_ATTR on_ir_l() { ir_edges[0]++; }
void IRAM_ATTR on_ir_c() { ir_edges[1]++; }
void IRAM_ATTR on_ir_r() { ir_edges[2]++; }

portMUX_TYPE tele_mux = portMUX_INITIALIZER_UNLOCKED;
Telemetry tele = {};

struct Sensors {
    ImuSample imu;
    float x, v, heading, vbat;
    bool ir[3];
    bool contact, charging;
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
float t_arm = 0, t_beacon = 0, t_dock = 0, t_lost = 0, t_push = -1;

// ---------------------------------------------------------------- sensing
void sense(Sensors &s) {
    static float heading = 0, x_win = 0, t_win = 0, t_ir = 0, vbat = BATT_FULL_V, v = 0;
    static int imu_fails = 0;
    static bool ir_seen[3] = {false, false, false};

    s.imu = imu_read(DT);
    imu_fails = s.imu.ok ? 0 : imu_fails + 1;
    if (imu_fails >= IMU_FAIL_LIMIT) s.imu.ok = false;
    heading = wrap180(heading + s.imu.yaw_dps * DT);
    s.heading = heading;
    s.x = (drive_left_m() + drive_right_m()) / 2;

    t_win += DT;
    if (t_win >= SPEED_WINDOW_S) {                 // encoder speed over a window; per-loop ticks are too coarse
        v = (s.x - x_win) / t_win;
        x_win = s.x;
        t_win = 0;
    }
    s.v = v;
    t_ir += DT;
    if (t_ir >= IR_WINDOW_S) {
        for (int i = 0; i < 3; i++) {
            ir_seen[i] = ir_edges[i] >= IR_SEEN_EDGES;
            ir_edges[i] = 0;
        }
        t_ir = 0;
        vbat = 0.9f * vbat + 0.1f * analogReadMilliVolts(PIN_VBAT) * VBAT_DIVIDER / 1000.0f;
    }
    for (int i = 0; i < 3; i++) s.ir[i] = ir_seen[i];
    s.vbat = vbat;
    s.contact = digitalRead(PIN_DOCK) == LOW;
    s.charging = digitalRead(PIN_CHG_STAT) == (CHG_STAT_ACTIVE_LOW ? LOW : HIGH);
}

// ---------------------------------------------------------------- modes
void enter(Mode m, const Sensors &s) {
    if (m == MODE_BALANCING || m == MODE_MANUAL || m == MODE_DOCKING) {
        if (mode != MODE_BALANCING && mode != MODE_MANUAL && mode != MODE_DOCKING) {
            angle_pid.reset();
            speed_pid.reset();
        }
        if (m == MODE_BALANCING) tgt = {s.x, s.heading, 0, 0, 0};
    }
    if (m == MODE_DOCKING) t_dock = t_lost = 0, t_push = -1;
    mode = m;
}

void apply_glove(uint8_t cmd, const Sensors &s) {
    last_cmd = cmd;
    switch (cmd) {
        case CMD_FORWARD: tgt.x = s.x + STEP_M; break;
        case CMD_BACKWARD: tgt.x = s.x - STEP_M; break;
        case CMD_LEFT: tgt.heading = wrap180(s.heading + TURN_DEG); break;
        case CMD_RIGHT: tgt.heading = wrap180(s.heading - TURN_DEG); break;
        default: tgt.x = s.x; tgt.heading = s.heading; break;   // STOP: hold here
    }
    mode = cmd == CMD_STOP ? MODE_BALANCING : MODE_MANUAL;
}

void handle_glove(const Sensors &s) {
    uint8_t cmd;
    while (xQueueReceive(glove_cmds, &cmd, 0) == pdTRUE) {
        if (mode == MODE_DOCKING) continue;                     // R-C-2: no glove guidance while docking
        if (mode == MODE_DOCKED) {
            if (cmd != CMD_BACKWARD) continue;                  // C3.4: pulled away with the glove
            enter(MODE_BALANCING, s);
        }
        if (mode == MODE_BALANCING || mode == MODE_MANUAL) apply_glove(cmd, s);
    }
}

void hold_targets(const Sensors &s) {
    float ex = tgt.x - s.x, eh = wrap180(tgt.heading - s.heading);
    tgt.v_sp = clampf(POS_KP * ex, -MAX_SPEED_MPS, MAX_SPEED_MPS);
    tgt.yaw_sp = clampf(HEADING_KP * eh, -MAX_YAW_DPS, MAX_YAW_DPS);
    tgt.lean_extra = 0;
    if (mode == MODE_MANUAL && fabsf(ex) < SETTLE_M && fabsf(eh) < SETTLE_DEG && fabsf(s.v) < SETTLE_MPS)
        mode = MODE_BALANCING;
    bool beacon = s.ir[0] || s.ir[1] || s.ir[2];
    t_beacon = (mode == MODE_BALANCING && beacon) ? t_beacon + DT : 0;
    if (t_beacon >= DOCK_ARM_S) enter(MODE_DOCKING, s);
}

void dock_targets(const Sensors &s) {
    t_dock += DT;
    tgt.lean_extra = 0;
    if (s.contact || t_push >= 0) {                              // lean onto the pins, then let go (R-C-5)
        t_push = t_push < 0 ? 0 : t_push + DT;
        tgt.v_sp = 0, tgt.yaw_sp = 0, tgt.lean_extra = DOCK_PUSH_DEG;
        if (t_push >= DOCK_PUSH_S) mode = MODE_DOCKED;
        return;
    }
    Steer st = ir_steer(s.ir[0], s.ir[1], s.ir[2]);
    t_lost = st == Steer::None ? t_lost + DT : 0;
    tgt.v_sp = st == Steer::Ahead ? DOCK_SPEED_MPS : 0;
    tgt.yaw_sp = st == Steer::Left ? DOCK_TURN_DPS : st == Steer::Right ? -DOCK_TURN_DPS
               : (st == Steer::None && t_lost > DOCK_LOST_S) ? DOCK_SEARCH_DPS : 0;
    if (t_dock > DOCK_TIMEOUT_S) enter(MODE_BALANCING, s);
}

// ---------------------------------------------------------------- control
void balance(const Sensors &s) {
    float lean_sp = clampf(speed_pid.update(tgt.v_sp - s.v, 0, DT), -MAX_LEAN_DEG, MAX_LEAN_DEG) + tgt.lean_extra;
    float u = angle_pid.update(s.imu.pitch_deg - BALANCE_TRIM_DEG - lean_sp, s.imu.pitch_dps, DT);
    float turn = YAW_RATE_KP * (tgt.yaw_sp - s.imu.yaw_dps);
    drive_set(clampf(u - turn, -1, 1), clampf(u + turn, -1, 1), s.vbat);
}

void step() {
    Sensors s;
    sense(s);
    bool active = mode == MODE_BALANCING || mode == MODE_MANUAL || mode == MODE_DOCKING;
    float tilt = fabsf(s.imu.pitch_deg - BALANCE_TRIM_DEG);

    if (!s.imu.ok || (active && tilt > FAULT_TILT_DEG)) mode = MODE_FAULT;   // cut motors (fallen or IMU lost)
    if (mode == MODE_IDLE || mode == MODE_FAULT) {              // wait until someone holds it upright
        t_arm = (s.imu.ok && tilt < ARM_TILT_DEG) ? t_arm + DT : 0;
        if (t_arm >= ARM_HOLD_S) {
            t_arm = 0;
            enter(MODE_BALANCING, s);
        }
    }
    handle_glove(s);
    active = mode == MODE_BALANCING || mode == MODE_MANUAL || mode == MODE_DOCKING;
    if (active) {
        if (mode == MODE_DOCKING) dock_targets(s);
        else hold_targets(s);
    }
    if (mode == MODE_BALANCING || mode == MODE_MANUAL || mode == MODE_DOCKING) balance(s);
    else drive_off();                                            // IDLE, FAULT, DOCKED: motors off

    portENTER_CRITICAL(&tele_mux);
    tele = {millis(), s.imu.pitch_deg - BALANCE_TRIM_DEG, s.charging, battery_pct(s.vbat, BATT_EMPTY_V, BATT_FULL_V),
            (uint8_t)mode, last_cmd};
    portEXIT_CRITICAL(&tele_mux);
}

void control_task(void *) {
    TickType_t wake = xTaskGetTickCount();
    const TickType_t period = pdMS_TO_TICKS(1000.0f / LOOP_HZ);
    for (;;) {
        step();
        vTaskDelayUntil(&wake, period);
    }
}
}  // namespace

void robot_begin() {
    pinMode(PIN_IR_L, INPUT_PULLUP);
    pinMode(PIN_IR_C, INPUT_PULLUP);
    pinMode(PIN_IR_R, INPUT_PULLUP);
    attachInterrupt(PIN_IR_L, on_ir_l, FALLING);
    attachInterrupt(PIN_IR_C, on_ir_c, FALLING);
    attachInterrupt(PIN_IR_R, on_ir_r, FALLING);
    pinMode(PIN_DOCK, INPUT_PULLUP);
    pinMode(PIN_CHG_STAT, INPUT_PULLUP);
    analogSetPinAttenuation(PIN_VBAT, ADC_11db);
    xTaskCreatePinnedToCore(control_task, "control", 4096, nullptr, configMAX_PRIORITIES - 2, nullptr, 1);
}

Telemetry robot_telemetry() {
    portENTER_CRITICAL(&tele_mux);
    Telemetry t = tele;
    portEXIT_CRITICAL(&tele_mux);
    return t;
}
