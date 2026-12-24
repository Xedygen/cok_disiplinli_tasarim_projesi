// Control task (core 1, LOOP_HZ): balance, glove motion commands, docking, faults, bench motor tests.
#pragma once
#include "link.h"

// Snapshot of what the control task saw on its last loop, for the serial console.
struct RobotDebug {
    uint8_t mode;
    bool bench, imu_ok, contact, charging, dock_armed;
    float tilt, accel_pitch, pitch_dps, yaw_dps, heading, x, v, vbat_fast, vbat_slow;
    float u;                 // mean motor command applied, -1..1
    float emf_l, emf_r;      // back-EMF, V (0 when EMF_FITTED is false)
    float i_l, i_r;          // motor current from (V - emf) / R, A
    float torque;            // both wheels, Kt * I, N m
    int16_t accel_raw[3];
    float gyro_dps[3];
    uint16_t ir_window[3];   // edges per receiver in the last IR window
    uint32_t late_loops;     // loops that started more than 1.5 periods after the previous one
    float auto_trim;         // balance point the robot found itself, deg (added to trim)
};

// Live tuning from the console (`tune`, `set`). Starts at the config.h values; a reboot restores them.
struct Tuning {
    float kp, ki, kd;       // tilt PID
    float skp, ski;         // speed PI
    float trim, max_lean;   // degrees
    float deadband, v_max, yaw_kp;
    float alpha;            // complementary filter gyro weight (FILTER_ALPHA)
    float ke, rm, vd;       // back-EMF V/(m/s), winding ohm, body diode V
    float vloop;            // 1 = speed loop on the back-EMF speed, 0 = hold tilt only
    float spdk, atrim;      // no encoders: lean per mean command (deg), auto-trim rate (deg/s per command)
};

void robot_begin();              // starts the control task; call after imu_begin, drive_begin, link_begin
Telemetry robot_telemetry();     // thread-safe snapshot for the telemetry sender
RobotDebug robot_debug();
uint32_t robot_loop_beat_ms();   // millis() of the last finished control loop, 0 before the first

// Bench mode: control logic stops, motors stay off except for a timed single-motor test. Refused while balancing
// unless force (the remote kill switch: the robot falls over).
bool robot_bench(bool on, bool force = false);
bool robot_request_cal();        // re-average the gyro bias (~5 s) in bench mode; false if not in bench
// side 0 = left, 1 = right; cmd is clamped to +-BENCH_MAX_CMD and ms to BENCH_MAX_MS. False if not in bench mode.
bool robot_bench_motor(int side, float cmd, uint32_t ms);
void robot_bench_stop();
uint32_t robot_ir_edges(int i);   // free-running edge counter of receiver i (0 L, 1 C, 2 R)
Tuning robot_tuning();
void robot_set_tuning(const Tuning &t);   // takes effect on the next control loop
