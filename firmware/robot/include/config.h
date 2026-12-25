// Pins and tuning constants. Everything that gets tuned lives here, so it can be frozen at the final-eval tag
// (R-INT-1). Units: degrees, metres, seconds unless the name says otherwise.
#pragma once
#include <stdint.h>

// ---- pins (ESP32-S3 N8R2; avoids strapping 0/3/45/46, USB 19/20, flash 26-32, UART0 43/44) ----
constexpr int PIN_SDA = 8, PIN_SCL = 9;                       // MPU6050
constexpr int PIN_PWMA = 4, PIN_AIN1 = 5, PIN_AIN2 = 6;       // TB6612 A = left motor
constexpr int PIN_PWMB = 7, PIN_BIN1 = 15, PIN_BIN2 = 16;     // TB6612 B = right motor (back-EMF build: PWMB -> 18)
constexpr int PIN_STBY = 17;
constexpr bool ENCODERS_FITTED = false;                       // breadboard build has none; speed is estimated instead
// Back-EMF sense: each motor terminal -> 47k -> pin -> 10k -> GND. ADC1 only (ADC2 is unusable with Wi-Fi).
constexpr bool BOOT_IN_BENCH = false;  // true: boot with motors off, balance only on `exit`
constexpr bool EMF_FITTED = false;  // on hold: needs PWMB on GPIO18 and the 4 dividers wired
constexpr int PIN_EMF_AO1 = 2, PIN_EMF_AO2 = 3, PIN_EMF_BO1 = 7, PIN_EMF_BO2 = 10;
constexpr float EMF_DIVIDER = (47.0f + 10.0f) / 10.0f;
constexpr int EMF_EVERY_LOOPS = 2;                            // measure at 100 Hz
constexpr uint32_t EMF_SETTLE_US = 300;                       // coast this long first: winding current dies out
constexpr int EMF_SAMPLES = 3;                                // ADC reads averaged per pin
constexpr float EMF_TAU_S = 0.03f;                            // speed estimate lowpass
constexpr float MOTOR_KE = 8.0f;                              // back-EMF per wheel speed, V/(m/s); calibrate
constexpr float MOTOR_R_OHM = 10.0f;                          // winding resistance; measure with a meter
constexpr float EMF_DIODE_V = 0.4f;                           // TB6612 body diode drop holding the low terminal
constexpr int PIN_ENC_L = 10, PIN_ENC_R = 11;                 // LM393 slot sensors, digital out (when fitted)
constexpr int PIN_IR_L = 12, PIN_IR_C = 13, PIN_IR_R = 14;    // 38 kHz receivers, low while carrier is seen
constexpr int PIN_DOCK = 21;                                  // detect pad, pulled up, low when touching the station
constexpr int PIN_VBAT = 1;                                   // ADC1_CH0 through 100k / 22k divider

// XL4015 charger has no STAT pin (GPIO18 stays free): docked and below this counts as charging
constexpr float CHG_FULL_V = 12.55f;
constexpr float VBAT_DIVIDER = (100.0f + 22.0f) / 22.0f;
constexpr float VBAT_SCALE = 1.0f;                            // trim: meter reading / `pins` reading
// Bench test with no VBAT divider wired: GPIO1 floats, so use this motor supply voltage instead (duty cap, arming,
// battery %). Set it to the supply on TB6612 VM. 0 = read the divider (normal build).
constexpr float VBAT_FIXED_V = 0.0f;
constexpr float VBAT_PRESENT_MIN_V = 5.0f;                    // below this the divider is taken as not connected

// Flip if a motor or encoder runs backwards on the bench.
constexpr bool MOTOR_L_REVERSED = true, MOTOR_R_REVERSED = false;   // 12 V motor swap: both wheels drove backwards for +cmd

// ---- IMU mounting: which MPU6050 axis points forward / up / along the axle, and the sign ----
// Axis indices: 0 = X, 1 = Y, 2 = Z of the chip. Sign +1 when that chip axis points to the robot's front / top.
// IMU_PITCH_GYRO_SIGN: +1 if the axle axis points to the robot's left. Check with the `imu` bench command:
// leaning forward must make accel pitch, pitch and pitch rate all positive.
// As mounted on the robot: X up, Y to the front, Z along the axle (to the left). Measured at rest on the
// back stand: acc (7330, 3640, -460) -> about -26 deg pitch.
constexpr int IMU_FWD_AXIS = 1, IMU_UP_AXIS = 0, IMU_AXLE_AXIS = 2;
// Front = the way the motors drive on a positive command (bench `motor l 30`); chip Y points to the back.
constexpr float IMU_FWD_SIGN = -1, IMU_UP_SIGN = 1, IMU_PITCH_GYRO_SIGN = -1, IMU_YAW_GYRO_SIGN = 1;

// ---- mechanics ----
constexpr float WHEEL_D_M = 0.065f;
constexpr float WHEEL_TRACK_M = 0.122f;
constexpr int ENC_SLOTS = 20;                                 // printed disc; both edges counted
constexpr float M_PER_TICK = 3.14159265f * WHEEL_D_M / (2 * ENC_SLOTS);
constexpr uint32_t ENC_DEBOUNCE_US = 300;                     // LM393 edge chatter; real edges are >= ~5 ms apart
constexpr float ENC_DIR_MIN_CMD = 0.05f;                      // tick sign only follows commands at least this big
// No encoders: wheel speed = lowpassed motor command x this. Calibrate: drive 1 m, scale by actual / reported distance.
constexpr float WHEEL_MPS_AT_FULL_CMD = 0.65f;                 // TT 1:48 at MOTOR_V_MAX, ~190 rpm loaded
constexpr float MOTOR_TAU_S = 0.1f;                            // motor + wheel spin-up time constant
constexpr float LEAN_PER_MPS = 8.0f;                           // no encoders: speed setpoint -> lean, deg per m/s

// ---- motors: 12 V gear motors on a 3S pack; duty is capped by measured battery voltage ----
constexpr float MOTOR_V_MAX = 12.0f;                          // motor rating (was 6 for the TT motors)
constexpr uint32_t PWM_HZ = 20000;
constexpr int PWM_BITS = 10;
constexpr float MOTOR_DEADBAND = 0.04f;                       // duty below which the gearbox does not move (12 V TT needs ~1 V)

// ---- control loop ----
constexpr float LOOP_HZ = 200.0f;
constexpr float FILTER_ALPHA = 0.999f;                        // complementary filter gyro weight while balancing:
                                                              // wheel acceleration must not pull the angle
constexpr float FILTER_ALPHA_IDLE = 0.98f;                    // motors off: settle on the accelerometer fast
constexpr float BALANCE_TRIM_DEG = 0.06f;                      // upright angle offset (CoM lean); set on the robot 2026-12-24, balanced well
constexpr float FAULT_TILT_DEG = 40.0f;                       // cut motors past this
constexpr float ARM_TILT_DEG = 3.0f;                          // start balancing once held this upright...
constexpr float ARM_HOLD_S = 0.5f;                            // ...for this long
constexpr int IMU_FAIL_LIMIT = 5;                             // failed reads in a row before IMU lost -> FAULT
constexpr float IMU_CAL_MAX_SPREAD_DPS = 4.0f;                // boot gyro calibration retries if it moved more
constexpr float SPEED_WINDOW_S = 0.1f;                        // sliding window for encoder speed

// Inner loop: tilt error -> duty
constexpr float ANGLE_KP = 0.100f, ANGLE_KI = 0.3f, ANGLE_KD = 0.0015f;
constexpr float ANGLE_I_MAX_CMD = 0.4f;                         // most the I term may add to the motor command   // live-tuned 2026-12-24: low kd stops the ~11 Hz jiggle
// Outer loop: wheel speed error -> tilt setpoint
constexpr float SPEED_KP = 6.0f, SPEED_KI = 2.0f, MAX_LEAN_DEG = 8.0f;
// No encoders: the mean motor command stands in for wheel speed
constexpr float CMD_AVG_TAU_S = 1.0f;                         // averaging time of the motor command
constexpr float SPEED_FROM_CMD_DEG = 7.0f;                    // lean back per unit mean command, deg
constexpr float AUTO_TRIM_RATE = 0.3f;                        // balance point drift per unit mean command, deg/s (1.0 ran away, 2026-12-25)
constexpr float AUTO_TRIM_MAX_DEG = 1.5f;                     // most the auto-trim may move off the set trim, deg
constexpr float AUTO_TRIM_U_MAX = 0.3f;                       // trim learns only while |mean command| is below this (standing ~0.1)
constexpr float SAT_U = 0.95f;                                // |motor command| counted as full
constexpr float SAT_FAULT_S = 2.0f;                           // full command this long = lifted, wheels in the air -> FAULT
// Position: distance error -> speed setpoint
constexpr float POS_KP = 1.2f, MAX_SPEED_MPS = 0.25f;
// Heading: heading error -> yaw rate setpoint -> differential duty
constexpr float HEADING_KP = 3.0f, MAX_YAW_DPS = 90.0f, YAW_RATE_KP = 0.004f;
constexpr bool TURN_ENABLED = false;   // off: both wheels get the same command, balance only fore/aft

// ---- motion commands (L1, R-B-3) ----
constexpr float STEP_M = 0.5f;
constexpr float TURN_DEG = 90.0f;
constexpr float MOVE_TIMEOUT_S = 8.0f;                        // MANUAL gives up and holds where it is
constexpr float SETTLE_M = 0.03f, SETTLE_DEG = 5.0f, SETTLE_MPS = 0.05f;   // target reached
constexpr uint32_t GLOVE_LOST_MS = 2000;                      // no glove packet this long = glove offline
constexpr uint32_t SEQ_FORGET_MS = 1000;                      // same seq after this long = new command

// ---- docking (L3) ----
constexpr float IR_WINDOW_S = 0.1f;
constexpr uint32_t IR_SEEN_EDGES = 20;                        // per window; full reception is ~80
constexpr float DOCK_ARM_S = 6.0f;                            // beacon seen this long while holding -> start docking
                                                              // (> the 5 s wait at the C5 target)
constexpr float DOCK_LOST_S = 0.5f;                           // beacon gone this long -> search spin
constexpr float DOCK_SPEED_MPS = 0.08f;
constexpr float DOCK_TURN_DPS = 30.0f;
constexpr float DOCK_SEARCH_DPS = 25.0f;
constexpr float DOCK_TIMEOUT_S = 25.0f;
constexpr float DOCK_PUSH_DEG = 3.0f;                         // lean onto the pins before cutting motors
constexpr float DOCK_PUSH_S = 0.3f;
constexpr int DOCK_DEBOUNCE_LOOPS = 3;                        // detect pad must read the same this many loops
constexpr float DOCK_IDLE_CONTACT_S = 1.0f;                   // powered up resting on the dock -> DOCKED

// ---- links ----
constexpr int8_t WIFI_TX_QDBM = 60;   // 15 dBm (8.5 was too weak to join) (0.25 dBm units); default 19.5 dBm spikes can brown out a weak 5 V BEC
constexpr uint8_t WIFI_CHANNEL = 1;                           // ESP-NOW and SoftAP share it (D3)
constexpr uint16_t TELEMETRY_PORT = 4210;                     // UDP broadcast to 192.168.4.255 (L2)
constexpr uint32_t TELEMETRY_MS = 200;
constexpr uint16_t CMD_PORT = 4211;                           // dashboard text commands (console syntax)
constexpr uint32_t DASH_STREAM_MS = 20;                       // 50 Hz IMU stream to the dashboard
constexpr uint32_t DASH_TIMEOUT_MS = 3000;                    // stop streaming when it goes quiet
constexpr float BATT_EMPTY_V = 10.5f, BATT_FULL_V = 12.6f;    // battery_pct 0..100
constexpr float BATT_MIN_ARM_V = 10.5f;                       // won't start balancing below (3.5 V/cell); 0 disables
constexpr float BATT_WARN_V = 10.8f;                          // console warning below
constexpr float VBAT_TAU_FAST_S = 0.3f;                       // filter for the motor duty cap
constexpr float VBAT_TAU_SLOW_S = 5.0f;                       // filter for battery_pct and arming

// ---- serial bench console ----
constexpr float BENCH_MAX_CMD = 0.4f;                         // motor test command limit (of the capped duty)
constexpr uint32_t BENCH_MAX_MS = 10000;                      // motor test stops by itself after this
constexpr uint32_t BENCH_STREAM_S = 10, BENCH_STREAM_MAX_S = 60;
