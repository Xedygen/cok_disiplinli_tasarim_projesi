# Robot firmware (Modules A, C-docking, E)

Balance loop, motion commands, autonomous docking, telemetry and a Serial bench console. ESP32-S3-DevKitC-1 N8R2,
Arduino core 2.0.x (espressif32 6.x) on PlatformIO.

- Requirements: R-A-*, R-B-3/4, R-C-2/3/5, R-D-2 in [requirements.md](../../docs/requirements.md)
- Links: receives L1 (glove), sends L2 (phone), uses L3 (IR beacon, dock pads) in [interfaces.md](../../docs/interfaces.md)
- Decided: D1 ESP32-S3, D5 cascaded PID on its own core, D12 sensors ([architecture.md](../../docs/architecture.md#open-decisions))
- Review of the previous version and what changed: [AUDIT.md](AUDIT.md)

Rules: nothing may block the balance loop. Motor output cuts on fault (tilt past 40°, IMU lost). Firmware never drives
the charge LED (R-C-6): the XL4015 shows charging itself; firmware infers it from dock contact + VBAT. Tuning constants live in [include/config.h](include/config.h)
so they can be frozen at the `final-eval` tag.

## Build

```sh
cp include/secrets.h.example include/secrets.h   # set the SoftAP password (and the glove MAC later)
pio run                                          # build
pio run -t upload -t monitor                     # flash + console, USB cable in the port labelled UART
g++ -std=c++17 -Isrc test/test_logic.cpp -o /tmp/t && /tmp/t   # host tests for the control maths
bash flash.sh [/dev/ttyACM0]                     # build + flash, then rejoin this PC to CDTP-Robot
```

On this team's PC: build with `PLATFORMIO_BUILD_DIR=$HOME/.cache/cdtp-robot-build` (flash.sh does this), never inside
`/mnt/localdisk` (its ntfs3 driver crashes on heavy writes). The board has a CH343 USB-UART, so it shows up as
`/dev/ttyACM0` and Serial is UART0. **Never plug in USB while the robot runs on its 5 V battery supply** (it can burn
the ESP32): flash on USB power alone, unplug, then switch the battery on.

## Layout

| File | Job |
|---|---|
| `include/config.h` | pins, IMU orientation, every gain, limit and timeout |
| `src/logic.h` | hardware-free pieces (tested): PID, filters, debounce, seq dedupe, step chaining, IR steering, arming, motor duty cap |
| `src/imu.*` | MPU6050 driver, gyro bias saved in NVS (calibrates at boot only if none saved) with a stillness check, pitch/yaw |
| `src/drive.*` | TB6612FNG PWM and the slot encoders (debounced, direction from the command) |
| `src/link.*` | SoftAP, ESP-NOW receive with dedupe, UDP telemetry |
| `src/robot.*` | control task on core 1 at 200 Hz: modes, balance, motion, docking, bench motor tests |
| `src/console.*` | task on core 0: telemetry every 200 ms, Serial bench console, mode/battery messages |
| `src/main.cpp` | setup only |

## Pins

| Function | GPIO | Function | GPIO |
|---|---|---|---|
| MPU6050 SDA / SCL (0x68) | 8 / 9 | Encoder L / R (LM393, 20 slots) | 10 / 11 |
| TB6612 PWMA, AIN1, AIN2 (left) | 4, 5, 6 | IR receiver L / C / R (low = carrier) | 12 / 13 / 14 |
| TB6612 PWMB, BIN1, BIN2 (right) | 7, 15, 16 | Dock detect (4.7k, pull-up, low = touching) | 21 |
| TB6612 STBY | 17 | Free (XL4015 has no STAT pin) | 18 |
| Battery 100k/22k divider, 11 dB | 1 | Kept free | 0, 3, 19/20, 26-32, 43/44, 45, 46 |

## Behaviour

| Mode (L2 `mode`) | What happens | Leaves when |
|---|---|---|
| 0 IDLE | motors off, STBY low | held upright (±3°) for 0.5 s with the IMU working, off the dock and battery ≥ 10.5 V → BALANCING; resting on the dock 1 s → DOCKED |
| 1 BALANCING | holds position and heading | glove command → MANUAL; beacon seen 6 s → DOCKING; tilt > 40° or IMU lost → FAULT |
| 2 MANUAL | FORWARD/BACKWARD 0.5 m, LEFT/RIGHT 90° (gyro heading). The same command again while moving adds another step | target reached → BALANCING; STOP holds here; 8 s without reaching it → holds where it is |
| 3 DOCKING | steers by the three IR receivers, creeps at 8 cm/s, spins toward the side the beacon was last seen after 0.5 s without it. Glove ignored (R-C-2) | contact → leans 3° onto the pins for 0.3 s → DOCKED if contact holds; 25 s timeout → BALANCING |
| 4 DOCKED | motors off, resting on the dock (R-C-5) | glove BACKWARD only → stands up and backs off 0.5 m |
| 5 FAULT | motors off | same re-arm as IDLE |

Heartbeats (255) never move the robot. After a docking timeout, or after backing off the dock, docking stays disarmed
until the next glove command, so the robot does not loop back onto the station by itself.

Control is cascaded: position error → speed setpoint → speed PI → lean setpoint → tilt PD → motor duty, plus a yaw-rate
loop for turning. Motor duty is capped at 6 V worth of the measured pack voltage (6 V TT motors on a 12.6 V pack).
Telemetry is UDP broadcast JSON to 192.168.4.255:4210 at 5 Hz on SoftAP `CDTP-Robot`, channel 1 (L2).

## Bench console

Serial monitor at 115200 baud on the **UART** USB port. Type `help`. Motors stay off unless a motor test is running,
and every test stops by itself.

Without the battery divider wired (ESP32 + IMU + motors only), set `VBAT_FIXED_V` in `config.h` to the TB6612 VM
supply; with it at 0 the firmware reads GPIO1, which floats when nothing is connected.

| Command | Does |
|---|---|
| `status` | mode, tilt, IMU state, battery V and %, contact, charging, glove packet age, late control loops |
| `bench` / `exit` | enter / leave bench mode. Refused while balancing. In bench mode control and glove commands stop |
| `motor l\|r <pct> [ms]` | one motor at pct of the capped duty (max 40 %), default 1000 ms, max 3000 ms. Negative pct = backward |
| `stop` | stops the motor test |
| `imu [s]` | raw accel, gyro °/s, accelerometer pitch, filtered pitch and tilt at 10 Hz (default 10 s, max 60 s) |
| `enc [s]` | encoder ticks and metres per wheel |
| `ir [s]` | IR edges per receiver in the 100 ms control window (seen at ≥ 20) |
| `pins [s]` | dock contact, charging (contact + VBAT < 12.55 V), VBAT (fast and slow filter) |
| `tune` / `tunejson` | live tuning values (table below), as text / as JSON with ranges |
| `set <name> <value>` | change one of those at once, even while balancing. Lost on reboot: copy good values into `config.h` |
| `kill` | motors off now and enter bench mode (the dashboard's DURDUR); `exit` resumes balancing |
| `cal` | gyro calibration, keep still about 5 s; a still result is saved and reused at every boot. Only with motors off (`kill` or `bench` first) |

Any new line ends a running stream. The console also prints every mode change, a low-battery warning below 10.8 V
every 10 s, and why the robot is not arming when it is held upright.

## Tuning and the UDP console

The same console runs over Wi-Fi: UDP text commands to `192.168.4.1:4211` (L2b in
[interfaces.md](../../docs/interfaces.md)). The PC dashboard ([tools/imu-dashboard](../../tools/imu-dashboard/)) and the
phone app's IMU tab use it. Live parameters (`PARAMS` in `src/console.cpp`, defaults in `include/config.h`):

| Name | Range | What |
|---|---|---|
| `kp` `ki` `kd` | 0..0.5, 0..1, 0..0.05 | tilt PID. `ki` integral is capped at `ANGLE_I_MAX_CMD` of motor command |
| `skp` `ski` | 0..50 | speed PI (only with a real speed measurement) |
| `trim` | −20..20° | balance point (centre of mass), `BALANCE_TRIM_DEG`. The dashboard's "Ağırlık merkezi" sets it |
| `maxlean` `deadband` `vmax` `yawkp` | | lean limit, motor stiction kick, motor voltage cap (12 V motors), turn rate P |
| `alpha` | 0.5..0.9995 | complementary filter gyro weight while balancing (`FILTER_ALPHA_IDLE` when idle) |
| `ke` `rm` `vd` `vloop` | | back-EMF speed estimate; `vloop` 1 = speed loop on that estimate |
| `spdk` | 0..20 | **no encoders:** leans back by this many degrees per unit of mean motor command, so the robot stops running away |
| `atrim` | 0..5 | **no encoders:** auto-trim rate. While balancing with no move command, the mean motor command slowly shifts the trim (clamped ±4°, shown as `at`). Learns only while \|mean command\| < 0.3 (`AUTO_TRIM_U_MAX`), so a hand lift cannot wind it up. Full command for 2 s (`SAT_FAULT_S`) = lifted → FAULT, motors off |

`spdk` and `atrim` follow the approach of a working encoder-less robot from another group: speed is inferred from the
mean motor command (`u_avg`, 1 s low-pass), not measured. Tuning hints: fast shaking → lower `kd`; slow swinging →
raise `kd` toward 0.004-0.006; runs away → raise `spdk`; creeps one way → raise `ki` or `atrim`; `at` stuck at ±4° →
move `trim` by that much.

## Known issues

- **Brownout and silent hang on battery under motor load** (2026-12). Several brownout resets are recorded (`bo` in the
  dashboard stream). A crash record decoded to a LoadStoreError in `motor_duty` (drive.cpp): a constant read from flash
  came back as an unrelated address. Supply droop under motor current corrupts flash/cache reads. On battery the radio
  can still answer ping while the firmware is stuck, so "panel says no connection" with a working ping means this.
  Software mitigation: the console task is on the task watchdog (5 s, panic → reset), so a hang reboots instead of
  going silent. Real fix is hardware: separate/filter the ESP32 supply from the motor supply, star ground, bulk
  capacitor at the TB6612. On hold until hardware changes are allowed again.
- No wheel encoders are fitted yet; the balance loop runs tilt-only plus `spdk`/`atrim`. The IMU is an MPU6050 clone
  (WHO_AM_I 0x70), accepted by the driver.
- IR receivers and the battery divider may be missing on the bench build; boot prints which.

## Bring-up checklist (on a stand, wheels off the floor)

1. Check that STBY (GPIO17) has a pull-down on the TB6612 board. Without one the motors can twitch during boot. Fit 10 k if not.
2. Boot it still. The console prints `WHO_AM_I`, the gyro bias and the AP MAC. On the first boot (no saved bias) it calibrates; a "moved during calibration" warning means run `bench` then `cal` with it still.
3. `pins`: measure the pack with a meter and set `VBAT_SCALE` = meter / reading. Touch the dock pads: `TOUCH`. Charge: `CHARGING`.
4. `imu`: lean forward. `accel_pitch` and `pitch` must rise together; otherwise fix `IMU_FWD_*`/`IMU_UP_*`. Pitch rising while the
   gyro stream on the axle axis is negative means flip `IMU_PITCH_GYRO_SIGN`. Turning left must give a positive yaw; else flip
   `IMU_YAW_GYRO_SIGN`.
5. `bench`, then `motor l 20` and `motor r 20`: each wheel must spin forward. Otherwise flip `MOTOR_*_REVERSED`. Raise pct until
   the wheel just turns and set `MOTOR_DEADBAND` to that duty.
6. `enc` while running `motor l 20`: left ticks rise. `motor l -20`: they fall. Turn one wheel one revolution by hand: about
   40 ticks (20 slots, both edges).
7. Station powered: `ir`. Each receiver should count about 80 per window facing the beacon and 0 facing away.
8. `exit`. Tune on the floor: `ANGLE_KD` = 0, raise `ANGLE_KP` until it oscillates, halve it, add `ANGLE_KD` until the
   oscillation dies. Then raise `SPEED_KP` until it stops drifting. Set `BALANCE_TRIM_DEG` to the angle it settles at.
9. `status` during balancing: `late loops` should stay near 0.

## Decisions

- **MOTOR_V_MAX 6.0 V** (was 7.5). The TT motors are rated 6 V. Raise to 7.0 only if push recovery (C1.4) lacks torque.
- **Docking starts after 6 s of beacon** (was 1 s), and only from BALANCING. A 1 s trigger would pull the robot onto the
  station during C1/C2 glove tests. Keep the station off during C1/C2 anyway.
- **Docking disarms after a timeout or after leaving the dock** until the next glove command, to stop endless retry or re-dock loops.
- **Arming refused below 10.5 V** (3.5 V/cell); warning below 10.8 V. A robot already balancing keeps balancing: falling over is
  worse than draining the last few percent. Telemetry gets no new field; `battery_pct` already shows it.
- **Repeated commands chain**: FORWARD while FORWARD is still running adds 0.5 m, so C1's 1 m is two FORWARD gestures.
  A command after the robot has settled starts from where it is.
- **R-A-4 push recovery is tested with the robot already balancing.** Arming stays at ±3° for 0.5 s; it never arms at ±10°.
- **DOCKED stays until glove BACKWARD.** Powering up on the dock also goes to DOCKED after 1 s of contact.
- **MANUAL gives up after 8 s** and holds position, so a blocked wheel cannot drive the robot into the obstacle forever.
- **No IMU at boot is not fatal**: the radio and bench console still start so the wiring can be debugged; balancing never arms.
- **Serial on the UART port** (`ARDUINO_USB_CDC_ON_BOOT=0`), not native USB.
- **Telemetry and console on core 0**, `loop()` deletes itself. Telemetry keeps a fixed 200 ms grid.
- **Encoder direction from the command, with hysteresis**: commands under 5 % keep the previous direction (coasting wheel).
