# Robot firmware (Modules A, C-docking, E)

Balance loop, motion commands, autonomous docking and telemetry. ESP32-S3 N8R2, Arduino on PlatformIO.

- Requirements: R-A-*, R-B-3/4, R-C-2/3/5, R-D-2 in [requirements.md](../../docs/requirements.md)
- Links: receives L1 (glove), sends L2 (phone), uses L3 (IR beacon, dock pads) in [interfaces.md](../../docs/interfaces.md)
- Decided: D1 ESP32-S3, D5 cascaded PID on its own core, D12 sensors ([architecture.md](../../docs/architecture.md#open-decisions))

Rules: nothing may block the balance loop. Motor output cuts on fault (tilt past recovery, lost IMU).
Tuning constants live in [include/config.h](include/config.h) so they can be frozen at the `final-eval` tag.

## Build

```sh
cp include/secrets.h.example include/secrets.h   # set the SoftAP password (and the glove MAC later)
pio run -t upload -t monitor
g++ -std=c++17 -Isrc test/test_logic.cpp -o /tmp/t && /tmp/t   # host tests for the control maths
```

## Layout

| File | Job |
|---|---|
| `include/config.h` | pins, IMU orientation, every gain and limit |
| `src/logic.h` | hardware-free pieces: PID, complementary filter, seq dedupe, IR steering, motor duty cap (tested) |
| `src/imu.*` | MPU6050 driver, gyro calibration at boot, pitch/yaw |
| `src/drive.*` | TB6612FNG PWM and the slot encoders |
| `src/link.*` | SoftAP, ESP-NOW receive, UDP telemetry |
| `src/robot.*` | control task on core 1 at 200 Hz: modes, balance, motion, docking |
| `src/main.cpp` | setup, telemetry sender on core 0 |

## Pins

| Function | GPIO | Function | GPIO |
|---|---|---|---|
| MPU6050 SDA / SCL | 8 / 9 | Encoder L / R | 10 / 11 |
| TB6612 PWMA, AIN1, AIN2 (left) | 4, 5, 6 | IR receiver L / C / R | 12 / 13 / 14 |
| TB6612 PWMB, BIN1, BIN2 (right) | 7, 15, 16 | Dock detect pad (pull-up, low = docked) | 21 |
| TB6612 STBY | 17 | Charger STAT (input only) | 18 |
| Battery divider 100k/22k | 1 | | |

## Behaviour

| Mode (L2 `mode`) | What happens | Leaves when |
|---|---|---|
| IDLE / FAULT | motors off | held upright (±3°) for 0.5 s → BALANCING |
| BALANCING | holds position and heading | glove command → MANUAL; beacon seen 1 s → DOCKING; tilt > 40° → FAULT |
| MANUAL | drives 0.5 m or turns 90° (gyro heading), then holds | target reached → BALANCING; STOP holds here |
| DOCKING | steers by the three IR receivers, creeps forward at 8 cm/s, spins to search if the beacon is lost; glove ignored (R-C-2) | detect pad touches → leans 3° onto the pins for 0.3 s → DOCKED; 25 s timeout → BALANCING |
| DOCKED | motors off, resting on the dock (R-C-5) | glove BACKWARD → stands up and backs off 0.5 m |

Control is cascaded: position error → speed setpoint → speed PI → lean setpoint → tilt PD → motor duty, plus a yaw-rate
loop for turning. Motor duty is capped at 7.5 V worth of the measured pack voltage (6 V motors on 12.6 V).

## First bring-up (on a stand, wheels off the floor)

1. Serial monitor: check the AP MAC is printed and the gyro calibrates (keep it still at boot).
2. Tilt the robot by hand and watch `tilt_deg` in the telemetry (UDP broadcast on port 4210, see L2). Forward lean
   must read positive. Otherwise fix `IMU_*_AXIS` / `IMU_*_SIGN` in config.h.
3. Lean it forward past 3° while upright-armed: both wheels must spin forward. Otherwise flip `MOTOR_*_REVERSED`.
4. Spin each wheel forward by hand while driving forward: encoder metres must rise.
5. Tune on the floor: start with `ANGLE_KD` = 0, raise `ANGLE_KP` until it oscillates, halve it, add `ANGLE_KD` until
   the oscillation dies. Then raise `SPEED_KP` until it stops drifting. Set `BALANCE_TRIM_DEG` to the angle it settles at.
