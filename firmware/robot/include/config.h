// Pins and tuning constants. Everything that gets tuned lives here, so it can be frozen at the final-eval tag
// (R-INT-1). Units: degrees, metres, seconds unless the name says otherwise.
#pragma once
#include <stdint.h>

// ---- pins (ESP32-S3 N8R2; avoids strapping 0/3/45/46, USB 19/20, flash 26-32, UART0 43/44) ----
constexpr int PIN_SDA = 8, PIN_SCL = 9;                       // MPU6050
constexpr int PIN_PWMA = 4, PIN_AIN1 = 5, PIN_AIN2 = 6;       // TB6612 A = left motor
constexpr int PIN_PWMB = 7, PIN_BIN1 = 15, PIN_BIN2 = 16;     // TB6612 B = right motor
constexpr int PIN_STBY = 17;
constexpr int PIN_ENC_L = 10, PIN_ENC_R = 11;                 // LM393 slot sensors, digital out
constexpr int PIN_IR_L = 12, PIN_IR_C = 13, PIN_IR_R = 14;    // 38 kHz receivers, low while carrier is seen
constexpr int PIN_DOCK = 21;                                  // detect pad, pulled up, low when touching the station
constexpr int PIN_CHG_STAT = 18;                              // charger STAT (the LED is wired in hardware, R-C-6)
constexpr int PIN_VBAT = 1;                                   // ADC1_CH0 through 100k / 22k divider

constexpr bool CHG_STAT_ACTIVE_LOW = true;
constexpr float VBAT_DIVIDER = (100.0f + 22.0f) / 22.0f;

// Flip if a motor or encoder runs backwards on the bench.
constexpr bool MOTOR_L_REVERSED = false, MOTOR_R_REVERSED = true;

// ---- IMU mounting: which MPU6050 axis points forward / up / along the axle, and the sign ----
// Axis indices: 0 = X, 1 = Y, 2 = Z of the chip.
constexpr int IMU_FWD_AXIS = 1, IMU_UP_AXIS = 2, IMU_AXLE_AXIS = 0;
constexpr float IMU_FWD_SIGN = 1, IMU_UP_SIGN = 1, IMU_PITCH_GYRO_SIGN = -1, IMU_YAW_GYRO_SIGN = 1;

// ---- mechanics ----
constexpr float WHEEL_D_M = 0.065f;
constexpr float WHEEL_TRACK_M = 0.122f;
constexpr int ENC_SLOTS = 20;                                 // printed disc; both edges counted
constexpr float M_PER_TICK = 3.14159265f * WHEEL_D_M / (2 * ENC_SLOTS);

// ---- motors: 6 V TT motors on a 3S pack, so the duty is capped by measured battery voltage ----
constexpr float MOTOR_V_MAX = 7.5f;
constexpr uint32_t PWM_HZ = 20000;
constexpr int PWM_BITS = 10;
constexpr float MOTOR_DEADBAND = 0.06f;                       // duty below which the gearbox does not move

// ---- control loop ----
constexpr float LOOP_HZ = 200.0f;
constexpr float FILTER_ALPHA = 0.98f;                         // complementary filter, gyro weight
constexpr float BALANCE_TRIM_DEG = -0.4f;                     // upright angle offset (model CoM lean), tune on robot
constexpr float FAULT_TILT_DEG = 40.0f;                       // cut motors past this
constexpr float ARM_TILT_DEG = 3.0f;                          // start balancing once held this upright...
constexpr float ARM_HOLD_S = 0.5f;                            // ...for this long

// Inner loop: tilt error -> duty
constexpr float ANGLE_KP = 0.050f, ANGLE_KI = 0.0f, ANGLE_KD = 0.0015f;
// Outer loop: wheel speed error -> tilt setpoint
constexpr float SPEED_KP = 6.0f, SPEED_KI = 2.0f, MAX_LEAN_DEG = 8.0f;
// Position: distance error -> speed setpoint
constexpr float POS_KP = 1.2f, MAX_SPEED_MPS = 0.25f;
// Heading: heading error -> yaw rate setpoint -> differential duty
constexpr float HEADING_KP = 3.0f, MAX_YAW_DPS = 90.0f, YAW_RATE_KP = 0.004f;

// ---- motion commands (L1, R-B-3) ----
constexpr float STEP_M = 0.5f;
constexpr float TURN_DEG = 90.0f;

// ---- docking (L3) ----
constexpr float IR_WINDOW_S = 0.1f;
constexpr uint32_t IR_SEEN_EDGES = 20;                        // per window; full reception is ~80
constexpr float DOCK_ARM_S = 1.0f;                            // beacon seen this long while holding -> start docking
constexpr float DOCK_SPEED_MPS = 0.08f;
constexpr float DOCK_TURN_DPS = 30.0f;
constexpr float DOCK_SEARCH_DPS = 25.0f;
constexpr float DOCK_TIMEOUT_S = 25.0f;
constexpr float DOCK_PUSH_DEG = 3.0f;                         // lean onto the pins before cutting motors
constexpr float DOCK_PUSH_S = 0.3f;

// ---- links ----
constexpr uint8_t WIFI_CHANNEL = 1;                           // ESP-NOW and SoftAP share it (D3)
constexpr uint16_t TELEMETRY_PORT = 4210;                     // UDP broadcast to 192.168.4.255 (L2)
constexpr uint32_t TELEMETRY_MS = 200;
constexpr float BATT_EMPTY_V = 10.5f, BATT_FULL_V = 12.6f;
