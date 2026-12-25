#include "console.h"

#include <Arduino.h>
#include <esp_task_wdt.h>

#include "config.h"
#include "drive.h"
#include "link.h"
#include "robot.h"

extern int g_reset_reason;   // main.cpp
extern uint32_t g_brownouts;
extern char g_crash[];

namespace {
const char *const MODE_NAMES[] = {"IDLE", "BALANCING", "MANUAL", "DOCKING", "DOCKED", "FAULT"};
const char *mode_name(uint8_t m) { return m < 6 ? MODE_NAMES[m] : "?"; }

// Where command replies go: Serial, or a buffer sent back to the dashboard as one datagram.
struct BufPrint : Print {
    char buf[1400];
    size_t n = 0;
    size_t write(uint8_t c) override {
        if (n < sizeof buf) buf[n++] = (char)c;
        return 1;
    }
};
Print *out = &Serial;

enum Stream { NONE, S_IMU, S_ENC, S_IR, S_PINS };
Stream stream = NONE;
uint32_t stream_until = 0, stream_next = 0;
uint32_t ir_prev[3];

void help() {
    out->println(
        "commands:\n"
        "  status            mode, tilt, battery, contact, glove age\n"
        "  bench | exit      enter/leave bench mode (only when not balancing; control logic stops)\n"
        "  motor l|r <pct> [ms]  bench: one motor, pct of the capped duty, max 40 %, stops after ms (max 3000)\n"
        "  stop              stop the motor test or the stream\n"
        "  imu [s]           stream accel raw, gyro dps, pitch (10 Hz, default 10 s, max 60 s)\n"
        "  enc [s]           stream encoder ticks and metres\n"
        "  ir [s]            stream IR edges per 100 ms window and per second\n"
        "  pins [s]          stream dock contact, charging, VBAT\n"
        "  tune              show the live tuning values\n"
        "  set <name> <v>    change one now (lost on reboot; copy good values into config.h)\n"
        "  kill              motors off now, even while balancing (bench mode; `exit` resumes)\n"
        "  cal               bench: re-average the gyro bias and save it, keep the robot still ~5 s\n"
        "  any new line stops a running stream");
}

void status() {
    RobotDebug d = robot_debug();
    Telemetry t = robot_telemetry();
    uint32_t age = link_glove_age_ms();
    out->printf("mode %s%s  tilt %.1f  imu %s  vbat %.2f V (%u %%)  contact %d  charging %d  dock_armed %d\n",
                  mode_name(d.mode), d.bench ? " [bench]" : "", d.tilt, d.imu_ok ? "ok" : "LOST", d.vbat_slow,
                  t.battery_pct, d.contact, d.charging, d.dock_armed);
    if (age == UINT32_MAX) out->printf("glove never seen  last_cmd %u  late loops %u\n", t.last_cmd, d.late_loops);
    else out->printf("glove %u ms ago  last_cmd %u  late loops %u\n", age, t.last_cmd, d.late_loops);
}

void stream_line() {
    RobotDebug d = robot_debug();
    switch (stream) {
        case S_IMU:
            Serial.printf("acc %6d %6d %6d  gyro %7.2f %7.2f %7.2f  accel_pitch %6.2f  pitch %6.2f  tilt %6.2f\n",
                          d.accel_raw[0], d.accel_raw[1], d.accel_raw[2], d.gyro_dps[0], d.gyro_dps[1], d.gyro_dps[2],
                          d.accel_pitch, d.tilt + robot_tuning().trim, d.tilt);
            break;
        case S_ENC: {
            int32_t l, r;
            drive_ticks(l, r);
            Serial.printf("ticks L %ld R %ld  m L %.3f R %.3f\n", (long)l, (long)r, drive_left_m(), drive_right_m());
            break;
        }
        case S_IR: {
            uint32_t now[3];
            for (int i = 0; i < 3; i++) now[i] = robot_ir_edges(i);
            Serial.printf("IR window L %u C %u R %u (seen >= %u)  per 100 ms L %u C %u R %u\n", d.ir_window[0],
                          d.ir_window[1], d.ir_window[2], (unsigned)IR_SEEN_EDGES, now[0] - ir_prev[0],
                          now[1] - ir_prev[1], now[2] - ir_prev[2]);
            for (int i = 0; i < 3; i++) ir_prev[i] = now[i];
            break;
        }
        case S_PINS:
            Serial.printf("dock %s  charge %s  VBAT fast %.2f slow %.2f V\n", d.contact ? "TOUCH" : "open",
                          d.charging ? "CHARGING" : "off", d.vbat_fast, d.vbat_slow);
            break;
        default: break;
    }
}

void start_stream(Stream s, const char *arg) {
    uint32_t secs = BENCH_STREAM_S;
    if (arg && *arg) secs = strtoul(arg, nullptr, 10);
    if (secs == 0 || secs > BENCH_STREAM_MAX_S) secs = secs == 0 ? BENCH_STREAM_S : BENCH_STREAM_MAX_S;
    for (int i = 0; i < 3; i++) ir_prev[i] = robot_ir_edges(i);
    stream = s;
    stream_until = millis() + secs * 1000;
    stream_next = millis();
}

struct Param {
    const char *name;
    float Tuning::*field;
    float lo, hi;
    const char *what;
};
const Param PARAMS[] = {
    {"kp", &Tuning::kp, 0, 0.5f, "tilt P (ANGLE_KP)"},
    {"ki", &Tuning::ki, 0, 1, "tilt I (ANGLE_KI)"},
    {"kd", &Tuning::kd, 0, 0.05f, "tilt D on gyro rate (ANGLE_KD)"},
    {"skp", &Tuning::skp, 0, 50, "speed P (SPEED_KP)"},
    {"ski", &Tuning::ski, 0, 50, "speed I (SPEED_KI)"},
    {"trim", &Tuning::trim, -20, 20, "balance point, deg (BALANCE_TRIM_DEG)"},
    {"maxlean", &Tuning::max_lean, 0, 20, "speed loop lean limit, deg (MAX_LEAN_DEG)"},
    {"deadband", &Tuning::deadband, 0, 0.3f, "duty kick past gearbox stiction (MOTOR_DEADBAND)"},
    {"vmax", &Tuning::v_max, 1, 13, "motor voltage cap, V (MOTOR_V_MAX); 12 V motors"},
    {"yawkp", &Tuning::yaw_kp, 0, 0.1f, "turn rate P (YAW_RATE_KP)"},
    {"alpha", &Tuning::alpha, 0.5f, 0.9995f, "complementary filter gyro weight (FILTER_ALPHA)"},
    {"ke", &Tuning::ke, 0.5f, 40, "back-EMF per wheel speed, V/(m/s) (MOTOR_KE)"},
    {"rm", &Tuning::rm, 0.5f, 100, "motor winding resistance, ohm (MOTOR_R_OHM)"},
    {"vd", &Tuning::vd, 0, 1, "driver body diode drop, V (EMF_DIODE_V)"},
    {"vloop", &Tuning::vloop, 0, 1, "1 = speed loop on back-EMF speed, 0 = tilt only"},
    {"spdk", &Tuning::spdk, 0, 20, "no encoders: lean back per mean motor command, deg (SPEED_FROM_CMD_DEG)"},
    {"atrim", &Tuning::atrim, 0, 5, "no encoders: auto-trim rate, deg/s per mean command, 0 = off (AUTO_TRIM_RATE)"},
};

void show_tuning() {
    Tuning t = robot_tuning();
    for (const Param &p : PARAMS) out->printf("  %-9s %9.4f   %s\n", p.name, t.*p.field, p.what);
}

void tune_json() {
    Tuning t = robot_tuning();
    out->print("{\"tune\":[");
    bool first = true;
    for (const Param &p : PARAMS) {
        out->printf("%s{\"n\":\"%s\",\"v\":%.5g,\"lo\":%g,\"hi\":%g,\"d\":\"%s\"}", first ? "" : ",", p.name,
                    t.*p.field, p.lo, p.hi, p.what);
        first = false;
    }
    out->print("]}");
}

void set_param(const char *name, const char *val) {
    if (!name || !val) return (void)out->println("usage: set <name> <value>  (names: type tune)");
    for (const Param &p : PARAMS) {
        if (strcmp(name, p.name)) continue;
        char *end;
        float v = strtof(val, &end);
        if (end == val || v < p.lo || v > p.hi)
            return (void)out->printf("set: %s must be %g..%g\n", p.name, p.lo, p.hi);
        Tuning t = robot_tuning();
        t.*p.field = v;
        robot_set_tuning(t);
        return (void)out->printf("%s = %.4f\n", p.name, v);
    }
    out->printf("set: unknown %s (type tune)\n", name);
}

void command(char *line) {
    char *cmd = strtok(line, " \t");
    if (!cmd) return;
    char *a1 = strtok(nullptr, " \t"), *a2 = strtok(nullptr, " \t"), *a3 = strtok(nullptr, " \t");
    if (!strcmp(cmd, "help") || !strcmp(cmd, "?")) help();
    else if (!strcmp(cmd, "status")) status();
    else if (!strcmp(cmd, "bench")) out->println(robot_bench(true) ? "bench: on, motors off" : "bench: refused, robot is balancing");
    else if (!strcmp(cmd, "exit")) robot_bench(false), out->println("bench: off");
    else if (!strcmp(cmd, "stop")) robot_bench_stop(), out->println("stopped");
    else if (!strcmp(cmd, "motor")) {
        int side = a1 && (*a1 == 'l' || *a1 == 'L') ? 0 : a1 && (*a1 == 'r' || *a1 == 'R') ? 1 : -1;
        if (side < 0 || !a2) return (void)out->println("usage: motor l|r <pct> [ms]");
        float cmdv = atof(a2) / 100.0f;
        uint32_t ms = a3 ? strtoul(a3, nullptr, 10) : 1000;
        if (!robot_bench_motor(side, cmdv, ms)) return (void)out->println("motor: type `bench` first");
        out->printf("motor %s %.0f %% for %u ms (limit %.0f %%, %u ms)\n", side ? "R" : "L", cmdv * 100, ms,
                      BENCH_MAX_CMD * 100, BENCH_MAX_MS);
    } else if (!strcmp(cmd, "imu")) start_stream(S_IMU, a1);
    else if (!strcmp(cmd, "enc")) start_stream(S_ENC, a1);
    else if (!strcmp(cmd, "ir")) start_stream(S_IR, a1);
    else if (!strcmp(cmd, "pins")) start_stream(S_PINS, a1);
    else if (!strcmp(cmd, "tune")) show_tuning();
    else if (!strcmp(cmd, "tunejson")) tune_json();
    else if (!strcmp(cmd, "kill")) robot_bench(true, true), out->println("kill: motors off (bench mode), `exit` resumes");
    else if (!strcmp(cmd, "cal"))
        out->println(robot_request_cal() ? "cal: keep still ~5 s" : "cal: `kill` or `bench` first (motors must be off)");
    else if (!strcmp(cmd, "set")) set_param(a1, a2);
    else out->printf("unknown: %s (type help)\n", cmd);
}

void poll_serial() {
    static char buf[64];
    static size_t n = 0;
    while (Serial.available()) {
        char c = Serial.read();
        if (c == '\r' || c == '\n') {
            if (stream != NONE) stream = NONE;           // any line ends a stream
            buf[n] = 0;
            if (n) command(buf);
            n = 0;
        } else if (n < sizeof(buf) - 1) {
            buf[n++] = c;
        }
    }
}

// One command per datagram from the dashboard; "hi" only keeps the stream alive.
void poll_dashboard() {
    char line[96];
    while (link_poll_cmd(line, sizeof line)) {
        line[strcspn(line, "\r\n")] = 0;
        if (!*line || !strcmp(line, "hi")) continue;
        BufPrint reply;
        out = &reply;
        command(line);
        out = &Serial;
        link_reply(reply.buf, reply.n);
    }
}

void stream_dashboard() {
    static uint32_t frames = 0;
    if (g_crash[0] && frames++ % 50 == 0) link_reply(g_crash, strlen(g_crash));   // 1 Hz, lands in the dashboard log
    RobotDebug d = robot_debug();
    char buf[640];
    int n = snprintf(buf, sizeof buf,
                     "{\"imu\":1,\"t\":%lu,\"mode\":%u,\"bench\":%d,\"ok\":%d,\"tilt\":%.3f,\"pitch\":%.3f,"
                     "\"accel_pitch\":%.3f,\"pitch_dps\":%.3f,\"yaw_dps\":%.3f,\"heading\":%.2f,\"u\":%.4f,"
                     "\"v\":%.3f,\"x\":%.3f,\"vbat\":%.2f,\"emf\":[%.3f,%.3f],\"i\":[%.3f,%.3f],\"torque\":%.4f,\"acc\":[%d,%d,%d],\"gyro\":[%.2f,%.2f,%.2f],\"late\":%u,\"at\":%.2f,\"rst\":%d,\"bo\":%lu,"
                     "\"irw\":[%u,%u,%u],\"irp\":[%d,%d,%d],\"irs\":%u,\"dock\":%d}",
                     (unsigned long)millis(), d.mode, d.bench, d.imu_ok, d.tilt, d.tilt + robot_tuning().trim,
                     d.accel_pitch, d.pitch_dps, d.yaw_dps, d.heading, d.u, d.v, d.x, d.vbat_fast, d.emf_l, d.emf_r, d.i_l, d.i_r, d.torque, d.accel_raw[0],
                     d.accel_raw[1], d.accel_raw[2], d.gyro_dps[0], d.gyro_dps[1], d.gyro_dps[2], d.late_loops, d.auto_trim, g_reset_reason, (unsigned long)g_brownouts,
                     d.ir_window[0], d.ir_window[1], d.ir_window[2], digitalRead(PIN_IR_L), digitalRead(PIN_IR_C),
                     digitalRead(PIN_IR_R), (unsigned)IR_SEEN_EDGES, d.contact);
    if (n > 0 && n < (int)sizeof buf) link_reply(buf, n);
}

void watch(uint32_t now) {
    static uint8_t last_mode = 255;
    static uint32_t warn_next = 0, hint_next = 0;
    RobotDebug d = robot_debug();
    if (d.mode != last_mode) {
        Serial.printf("mode -> %s\n", mode_name(d.mode));
        last_mode = d.mode;
    }
    static int imu_was = -1;
    if (d.imu_ok != imu_was) {
        if (imu_was != -1 || !d.imu_ok) Serial.println(d.imu_ok ? "imu: ok again" : "imu: LOST (no data from MPU6050)");
        imu_was = d.imu_ok;
    }
    if (d.vbat_slow < BATT_WARN_V && (int32_t)(now - warn_next) >= 0) {
        if (d.vbat_slow < VBAT_PRESENT_MIN_V)
            Serial.printf("battery: not measured (%.2f V on the divider), check VBAT wiring to GPIO1\n", d.vbat_slow);
        else Serial.printf("battery low: %.2f V, charge it\n", d.vbat_slow);
        warn_next = now + 10000;
    }
    bool idle = d.mode == MODE_IDLE || d.mode == MODE_FAULT;
    if (!d.bench && idle && fabsf(d.tilt) < ARM_TILT_DEG && (int32_t)(now - hint_next) >= 0) {
        if (!d.imu_ok) Serial.println("not arming: IMU lost");
        else if (d.contact) Serial.println("not arming: dock contact closed");
        else if (d.vbat_slow < BATT_MIN_ARM_V) Serial.printf("not arming: battery %.2f V\n", d.vbat_slow);
        hint_next = now + 5000;
    }
}

constexpr int32_t CONTROL_STALL_MS = 100;   // 20 missed loops at 200 Hz

void console_task(void *) {
    uint32_t tele_next = millis(), dash_next = millis();
    esp_task_wdt_add(nullptr);   // hung here (seen on battery: Wi-Fi up, no replies) -> panic reset, motors off
    for (;;) {
        esp_task_wdt_reset();
        uint32_t now = millis();
        if ((int32_t)(now - tele_next) >= 0) {
            link_send(robot_telemetry());
            tele_next += TELEMETRY_MS;
            if ((int32_t)(now - tele_next) >= 0) tele_next = now + TELEMETRY_MS;   // fell behind: resync
        }
        poll_serial();
        poll_dashboard();
        if (link_client_active() && (int32_t)(now - dash_next) >= 0) stream_dashboard(), dash_next = now + DASH_STREAM_MS;
        if (stream != NONE) {
            if ((int32_t)(now - stream_until) >= 0) stream = NONE, Serial.println("stream done");
            else if ((int32_t)(now - stream_next) >= 0) stream_line(), stream_next = now + 100;
        }
        // The motor PWM keeps its last duty if the control loop hangs (seen: frozen IMU, wheels at full power).
        uint32_t beat = robot_loop_beat_ms();
        if (beat && (int32_t)(now - beat) > CONTROL_STALL_MS) {
            digitalWrite(PIN_STBY, LOW);   // TB6612 outputs off at once, whatever the loop left in the PWM
            Serial.printf("FATAL: control loop stalled %ld ms, motors cut, restarting\n", (long)(now - beat));
            delay(20);
            esp_restart();
        }
        watch(now);
        vTaskDelay(pdMS_TO_TICKS(10));
    }
}
}  // namespace

void console_begin() {
    help();
    xTaskCreatePinnedToCore(console_task, "console", 6144, nullptr, 1, nullptr, 0);
}
