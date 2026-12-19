// Control task (core 1, LOOP_HZ): balance, glove motion commands, docking, faults, bench motor tests.
#pragma once
#include "link.h"

// Snapshot of what the control task saw on its last loop, for the serial console.
struct RobotDebug {
    uint8_t mode;
    bool bench, imu_ok, contact, charging, dock_armed;
    float tilt, accel_pitch, pitch_dps, yaw_dps, heading, x, v, vbat_fast, vbat_slow;
    int16_t accel_raw[3];
    float gyro_dps[3];
    uint16_t ir_window[3];   // edges per receiver in the last IR window
    uint32_t late_loops;     // loops that started more than 1.5 periods after the previous one
};

// Live tuning from the console (`tune`, `set`). Starts at the config.h values; a reboot restores them.
struct Tuning {
    float kp, ki, kd;       // tilt PID
    float skp, ski;         // speed PI
    float trim, max_lean;   // degrees
    float deadband, v_max, yaw_kp;
};

void robot_begin();              // starts the control task; call after imu_begin, drive_begin, link_begin
Telemetry robot_telemetry();     // thread-safe snapshot for the telemetry sender
RobotDebug robot_debug();

// Bench mode: control logic stops, motors stay off except for a timed single-motor test. Refused while balancing.
bool robot_bench(bool on);
// side 0 = left, 1 = right; cmd is clamped to +-BENCH_MAX_CMD and ms to BENCH_MAX_MS. False if not in bench mode.
bool robot_bench_motor(int side, float cmd, uint32_t ms);
void robot_bench_stop();
uint32_t robot_ir_edges(int i);
Tuning robot_tuning();
void robot_set_tuning(const Tuning &t);   // takes effect on the next control loop  // free-running edge counter of receiver i (0 L, 1 C, 2 R)
