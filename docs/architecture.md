# Architecture

Status: **draft**. Hardware and framework choices are still open (see [Open decisions](#open-decisions)).

## System overview

```
                 wireless commands                       IR beacon (docking)
  ┌──────────┐   (5 commands)          ┌──────────────┐  ◄──────────────────  ┌──────────────────┐
  │  Glove   │ ──────────────────────► │    Robot     │                       │ Charging station │
  │ Module B │                         │ Module A + E │ ═══ contacts/coil ══► │    Module C      │
  └──────────┘                         └──────┬───────┘   (energy, CHG/STAT)  └──────────────────┘
       ▲                                      │ telemetry 1 Hz
       │ hand/arm motion                      │ (charging, tilt, battery)
  ┌────┴─────┐                         ┌──────▼───────┐   camera (motion,
  │ Operator │                         │    Phone     │ ◄──────────────────  robot + station in view
  └──────────┘                         │  Module D    │   direction, position)
                                       └──────┬───────┘
                                              ▼
                                     tamper-evident report
                                       (video + values +
                                         pass/fail)
```

Three embedded targets (robot, glove, station) and one phone app. The only couplings are the three links in
[interfaces.md](interfaces.md). Keep it that way: no module reads another module's internals.

## Components

### Robot (`firmware/robot/`, `hardware/`)

- **Balance loop.** IMU → tilt estimate (complementary or Kalman filter) → controller (PID/LQR/...) → two motor
  drivers. Runs at a fixed rate, typically 100-500 Hz. Nothing else may block it.
- **Motion layer.** Turns a command (forward 0.5 m, turn 90°, stop) into setpoints for the balance loop using wheel
  encoders for distance and heading. Encoders are effectively required: "about 1 m" and "about 90°" can't be hit
  open-loop.
- **Docking behaviour.** Autonomous mode entered in the approach region. Uses the IR receiver(s) to find the beacon,
  steers toward it, slows, aligns, docks and then cuts the motors (R-C-5).
- **Radio.** Receives glove commands, sends 1 Hz telemetry to the phone.
- **Mode state machine.** `IDLE → BALANCING → (MANUAL | DOCKING) → DOCKED`, plus `FAULT` (tilt past recovery,
  link lost, low battery). Command handling, docking and telemetry all branch on this one state.

### Glove (`firmware/glove/`)

IMU (or EMG) on the hand/forearm → filtering → classifier (thresholds or a small model) → command → radio. Has a
calibration mode per user; calibration values are frozen for the final (R-B-5).

### Charging station (`firmware/station/`, `hardware/electrical/`)

- IR transmitter that the robot can detect and home on. A modulated beacon (e.g. 38 kHz carrier) avoids interference
  from room light. Two beacons, or one beacon with a narrow and a wide zone, give left/right alignment.
- Mechanical funnel/guide plus contact pads or a coil. A funnel lets the docking controller be sloppy.
- Charger IC sits on the robot or station. Its CHG/STAT pin drives the indicator LED **directly in hardware**
  (R-C-6). Firmware may read it but must not drive the LED.

### Phone app (`mobile/`)

- Telemetry client: connect, show charging/tilt/battery, flag a link gap over 2 s.
- Camera tracker: finds the robot in each frame and converts pixels to metres (see below), derives motion state and
  direction.
- Test runner: task select → Start (timestamp + recording) → live view → End/auto-stop → evaluation.
- Report store: writes video + values + decision and makes it tamper-evident.

**Pixel → metre calibration.** The app has to measure 0.8-1.2 m from a single fixed camera. The simplest reliable
approach is a fiducial marker (ArUco/AprilTag) of known size on the robot, and optionally a second one on the floor or
station as a reference. That gives position, heading and scale without a depth sensor.

## Open decisions

Record each decision here with date and reason when it is made. Any choice that touches an interface also updates
[interfaces.md](interfaces.md).

| # | Decision | Options | Notes |
|---|----------|---------|-------|
| D1 | Robot MCU | ESP32, STM32, RP2040/Pico W, Arduino + radio | ESP32 has BLE, Wi-Fi and ESP-NOW built in, so it covers both links. The donated Raspberry Pi B / Pi 2 B has no built-in radio and runs Linux with no real-time guarantees, so it is a poor fit for the balance loop. |
| D2 | Glove ↔ robot link | ESP-NOW, BLE, nRF24, Wi-Fi UDP | Needs low latency (R-B-4: 2 s is generous) and should not depend on the phone. |
| D3 | Robot ↔ phone link | BLE GATT, Wi-Fi (robot as AP, WebSocket/UDP) | BLE is simplest for 1 Hz. Wi-Fi AP makes the phone lose internet; usually fine. |
| D4 | Glove sensing | IMU (tilt gestures), EMG, both | IMU is easier to make reliable. EMG adds isolation requirements (R-SAF-4). |
| D5 | Balance controller | PID cascade, LQR, ... | Start with cascaded PID (tilt + velocity). Move to LQR only if needed. |
| D6 | Battery | 2S/3S/4S Li-ion with BMS, LiFePO4 | ≤ 24 V (R-PLT-4). The charger IC choice follows from this. |
| D7 | Energy transfer | Pogo/spring contacts, flat pads, inductive (Qi-style) | Contacts are cheap and efficient. Inductive tolerates misalignment but is lossy and slow. |
| D8 | Charger IC location | On robot, on station | On the robot, the robot's own LED can show charging and the robot can report charging state in telemetry. |
| D9 | Mobile framework | **Decided 2026-10-02: Flutter, Android target.** | Toolchain already set up; camera, BLE and OpenCV (`opencv_dart`) all have Flutter packages. iOS can be added later with `flutter create --platforms ios .` on a Mac. |
| D10 | Tamper-evidence method | **Decided 2026-10-02: SHA-256 hash chain + record hash written on the jury form.** | See [mobile/README.md](../mobile/README.md#tamper-evidence). |
