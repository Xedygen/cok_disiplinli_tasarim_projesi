# Robot firmware audit (2026-11-20)

Line-by-line review of `firmware/robot/` against the final wiring, R-A-*, R-B-3/4, R-C-2/3/5/6, R-D-2, R-SAF-*,
R-INT-1 and spec v14. Each item was written down before it was fixed. Status column: **fixed** = changed in this
pass, **doc** = documented only (hardware or test procedure), **ok** = checked and correct.

Severity: **H** = can hurt someone, damage hardware or fail a scored test outright. **M** = wrong behaviour in
some situations. **L** = cleanup or robustness.

## Sensing

| # | Sev | Where | Finding | Status |
|---|-----|-------|---------|--------|
| 1 | H | `imu.cpp:68` | Accelerometer pitch sign is inverted. With the chip flat, +Y forward, +Z up (the config defaults), a forward lean tilts +Y downward, so Y reads −g·sinθ and `atan2(fwd, up)` gives −θ. The gyro path (`IMU_PITCH_GYRO_SIGN = -1` on +X) gives +θ̇. The complementary filter fuses the two with opposite signs, so the angle estimate is wrong and the robot cannot balance. Fixed: `atan2(-fwd, up)`, so the config means "chip axis × sign points to the robot's front/up". | fixed |
| 1b | H | `imu.cpp:32` | `(Wire.read() << 8) \| Wire.read()`: C++ does not fix the order in which the two operands of `\|` are evaluated, so the compiler may read the low byte first and swap every accelerometer and gyro byte pair. Fixed: high byte read in its own statement. | fixed |
| 2 | H | `robot.cpp:50-52` | The IMU fail counter does nothing. `imu_read` already returns `ok = false` on the first failed read, and `step()` faults on `!ok`, so one I2C glitch cuts the motors mid-run and drops the robot. Fixed: a failed read reuses the last good sample, and the IMU is only declared lost after `IMU_FAIL_LIMIT` reads in a row. | fixed |
| 3 | H | `imu.cpp` | No I2C timeout. The Arduino-ESP32 2.x Wire default timeout is 50 ms, so an unplugged IMU stalls the 200 Hz control loop for 10 periods per read, which delays the IMU-lost FAULT by about 250 ms with the motors still driven. Fixed: `Wire.setTimeOut(3)`. | fixed |
| 4 | M | `imu.cpp:53-59` | Boot gyro calibration does not check that the robot was still. A bump during boot leaves a pitch-rate bias of several °/s and a constant yaw drift. Fixed: gyro spread is measured, and calibration retries up to 3 times if it moved. It warns if it never settles. | fixed |
| 5 | L | `imu.cpp:46` | WHO_AM_I is read but never printed. MPU6050 clones answer 0x68, 0x70 or 0x72, so seeing the value saves time when debugging. Fixed: printed at boot. | fixed |
| 6 | M | `robot.cpp:65-70` | IR edge window race. The control task reads `ir_edges[i]` and then writes 0. An ISR edge between the two is lost. Both run on core 1, so this happens. Fixed: the counters run freely (only the ISR writes them) and the task takes differences, which also lets the bench console read them from core 0. | fixed |
| 7 | L | `robot.cpp:64` | IR window timed by adding a float `DT` 20 times. Rounding makes the window 20 or 21 loops. Fixed: an integer loop count. | fixed |
| 8 | M | `robot.cpp:71` | VBAT starts at 12.6 V (`BATT_FULL_V`) and takes about 2 s to converge, so the motor duty cap and `battery_pct` are wrong right after boot. The same 0.9/0.1 filter served both the duty cap (needs to be fast to follow sag) and the battery % (needs to be slow). Sampling was tied to the IR window. Fixed: primed with the first reading. A fast filter (0.3 s) feeds the duty cap and a slow one (5 s) feeds `battery_pct` and the low-battery logic. Added a `VBAT_SCALE` trim for the divider and ADC tolerance. | fixed |
| 9 | M | `robot.cpp:75` | Dock detect pin not debounced. Pogo pins bounce as the bumper arrives. Fixed: 3 equal samples (15 ms). | fixed |
| 10 | M | `robot.cpp:58-62` | Speed from a 50 ms window: one 5.1 mm tick = 0.10 m/s steps, and the value only updates every 10 loops, which is coarse next to `MAX_SPEED_MPS = 0.25`. Fixed: a 100 ms sliding window updated every loop (0.05 m/s steps, about 50 ms lag). | fixed |
| 11 | ok | `robot.cpp:76`, `robot.cpp:200` | No charger pin is read or driven (XL4015, no STAT; GPIO18 free) and the firmware has no LED pin (R-C-6). | ok |

## Drive and encoders

| # | Sev | Where | Finding | Status |
|---|-----|-------|---------|--------|
| 12 | H | `config.h:39` | `MOTOR_V_MAX = 7.5` drives the 6 V TT motors at 125 % of their rating. Fixed: 6.0 V. Raise it to 7.0 only if the ±10° recovery (R-A-4) runs out of torque (documented under Decisions). | fixed |
| 13 | M | `drive.cpp:42-43` | Encoder sign flips on any non-zero command. While balancing, the command crosses zero many times a second, but the wheel keeps turning the old way for a moment (inertia, gear backlash), so those ticks count the wrong way and position drifts. Fixed: the direction only changes when the new command is at least `ENC_DIR_MIN_CMD`. Small commands keep the last direction. | fixed |
| 14 | M | `drive.cpp:15-16` | No debounce on the LM393 outputs. These modules have little hysteresis and can give several edges per slot edge, so travel reads too long. Fixed: edges closer together than `ENC_DEBOUNCE_US` (300 µs) are ignored. The fastest real edge spacing is about 5 ms (250 rpm × 40 edges/rev). ISR stays IRAM, integer only, `micros()` is IRAM-safe. | fixed |
| 15 | L | `drive.cpp:28-31` | `ledcSetup` result ignored. It returns 0 if the 20 kHz / 10-bit pair is impossible. Fixed: checked, and boot prints an error if it fails. (20 kHz × 1024 = 20.5 MHz, under the 80 MHz APB clock, so this is fine as configured.) | fixed |
| 16 | L | `drive.cpp:49-53` | `drive_off` left the direction pins as they were. STBY low already makes the outputs high-impedance. Fixed: IN pins are driven low too. | fixed |
| 17 | ok | `drive.cpp` | 20 kHz, 10-bit, channels 0/1 (shared timer, same frequency). STBY goes high only inside `drive_set` and goes low in `drive_off`, which runs in IDLE, FAULT and DOCKED. | ok |
| 18 | doc | hardware | GPIO17 (STBY) floats until `drive_begin()`. If the TB6612 board has no pull-down, the motors can twitch while the chip boots. Check on the board. A 10 k pull-down on STBY fixes it. | doc |

## Modes and control

| # | Sev | Where | Finding | Status |
|---|-----|-------|---------|--------|
| 19 | H | `robot.cpp:159` | The IMU-lost FAULT also fires in DOCKED and IDLE. From FAULT, a robot leaning about 2.4° on the dock counts as "upright", so after 0.5 s it switches to BALANCING and spins the motors against the station. Fixed: FAULT only applies while the motors are active. Arming needs the IMU healthy, no dock contact and enough battery. | fixed |
| 20 | H | `robot.cpp:123-125` | Docking starts after 1 s of beacon in any BALANCING moment. In C5 the robot waits 5 s at the target, and if the station is visible from there it would leave for the dock during the wait and fail the run. Fixed: `DOCK_ARM_S = 6` s. Decision recorded. | fixed |
| 21 | H | `robot.cpp:142` | Docking timeout re-arms immediately. If the beacon is still visible, the robot docks again 1 s later and loops forever. It ignores the glove the whole time (R-C-2), so the operator can never take it back. Fixed: after a timeout, docking is disarmed until the next glove command. | fixed |
| 22 | H | `robot.cpp:108-111` | After leaving DOCKED with BACKWARD, the robot stops 0.5 m from the station facing the beacon and re-docks 1 s later. Fixed: leaving the dock also disarms docking until the next glove command. | fixed |
| 23 | M | `robot.cpp:131-135` | The push phase goes to DOCKED after 0.3 s even if the contact bounced open. Fixed: at the end of the push it only goes to DOCKED with contact, otherwise it goes back to the approach. | fixed |
| 24 | M | `logic.h:53-58` | Steering table: L+C or R+C (beacon slightly off-centre, the usual case near the dock) stopped the robot and spun it in place, which is slow and jerky. L+R without C was "lost" and triggered a search spin away from a station that is straight ahead. Fixed: six cases. L+C / R+C creep at half speed while turning at half rate. L+R counts as ahead. | fixed |
| 25 | M | `robot.cpp:141` | The search spin always turned left, so if the beacon was lost on the right it took up to a full turn to find it. Fixed: it spins toward the side the beacon was last seen on. | fixed |
| 26 | M | `robot.cpp:95-98` | Each FORWARD set the target to *current position* + 0.5 m. C1.2/C1.3 need about 1 m, which the operator gives as two FORWARDs. Sent mid-motion, the second one fell short (≈0.75 m total). Fixed: repeating the command still in progress adds to its target (2 × FORWARD = 1.0 m, 2 × LEFT = 180°). | fixed |
| 27 | M | `robot.cpp:121` | MANUAL had no timeout. A blocked wheel or an unreachable target kept the robot in MANUAL with the speed integrator saturated. Fixed: `MOVE_TIMEOUT_S` (8 s), then it holds where it is. | fixed |
| 28 | M | `robot.cpp` | A robot powered up resting on the dock stayed IDLE, and BACKWARD (only handled in DOCKED) could not stand it up. Fixed: IDLE with dock contact for 1 s → DOCKED. | fixed |
| 29 | M | `robot.cpp:153-189` | Every timer used the nominal `DT`, so a late loop (flash write, long ISR burst) made the filter and timers run slow. Fixed: dt is measured with `esp_timer_get_time()`, clamped to 0.5-4 × DT, and late loops are counted and shown by `status`. | fixed |
| 30 | M | requirement | No low-battery handling. Decision: below `BATT_MIN_ARM_V` (10.5 V = 3.5 V/cell, the LiPo alarm level) the robot refuses to *start* balancing. If it is already balancing it keeps going: falling over is worse than draining a little further, and the BMS cuts at about 2.5-2.8 V/cell. The console warns every 10 s below `BATT_WARN_V` (10.8 V). The phone sees `battery_pct` (0 % = 10.5 V). | fixed |
| 31 | L | `robot.cpp:12-15` | Tunables (`SPEED_WINDOW_S`, `IMU_FAIL_LIMIT`, `SETTLE_*`, `DOCK_LOST_S`) lived in robot.cpp, not config.h (R-INT-1 freeze point). Fixed: moved. | fixed |
| 32 | ok | `robot.cpp:146-151` | Cascade signs: lean_sp = K·(v_sp − v), so a lean setpoint commands acceleration (stable). u = Kp·e + Kd·θ̇ with e = θ − trim − lean_sp. Left = u − turn and right = u + turn, so positive yaw = left, which matches the gyro convention. FAULT at \|tilt\| > 40° cuts motors and drops STBY. | ok |

## Links and tasks

| # | Sev | Where | Finding | Status |
|---|-----|-------|---------|--------|
| 33 | M | `main.cpp:23-29` | The comment says the telemetry sender runs on core 0, but Arduino `loop()` runs on core 1 (`ARDUINO_RUNNING_CORE = 1`), next to the control task, which goes against D5. Fixed: telemetry and the serial console run in a task pinned to core 0. `loop()` deletes itself. | fixed |
| 34 | M | `main.cpp:14-17` | If the IMU is missing, setup hangs forever with no radio and no console, which is exactly when the wiring check is needed. Fixed: boot continues with the motors locked off (no IMU = never arms). Telemetry and the bench console work. | fixed |
| 35 | M | `logic.h:41-48` | The seq filter never forgets. If the glove reboots and reuses the last seq, the first real command is dropped. Fixed: a repeated seq is only a resend within `SEQ_FORGET_MS` (1 s). | fixed |
| 36 | L | `link.cpp:42` | The SoftAP address was left to the default. The L2 broadcast address 192.168.4.255 depends on it. Fixed: `softAPConfig(192.168.4.1/24)` set explicitly. | fixed |
| 37 | L | `link.cpp` | No glove link status, although L1 sends a heartbeat for exactly this. Fixed: the time since the last glove packet (heartbeat or command) is shown by `status`. | fixed |
| 38 | ok | `link.cpp:31-36` | ESP-NOW callback runs in the Wi-Fi task, not an ISR. It checks the length and sender, drops heartbeats (255) and resends, and uses a non-blocking `xQueueSend`. The control task drains with timeout 0. Glove ignored in DOCKING, only BACKWARD leaves DOCKED. | ok |
| 39 | ok | `link.cpp:52-62` | L2 JSON field names and order match interfaces.md. 5 Hz. Telemetry is copied under a spinlock and keeps going in every mode. | ok |
| 40 | doc | `platformio.ini` | `ARDUINO_USB_CDC_ON_BOOT=0` sends `Serial` to UART0 (GPIO43/44) through the board's USB-UART bridge. The serial monitor and bench console use the port labelled **UART**, not the native USB port. | doc |

## Missing features

| # | Finding | Status |
|---|---------|--------|
| 41 | No way to check each wire after soldering. Added a serial bench console: per-motor spin with a time limit, raw IMU, encoder ticks, IR edges per receiver, dock/STAT/VBAT. See the README. | fixed |
| 42 | Host tests did not cover the encoder direction rule, sliding speed, debounce, low-pass, steering-to-setpoint table, step chaining, seq forgetting or arming conditions. Added. | fixed |
