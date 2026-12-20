# Architecture

Status: **draft**. Hardware and framework choices are still open (see [Open decisions](#open-decisions)).

## System overview

```
                 wireless commands                       IR beacon (docking)
  ┌──────────┐   (5 commands)          ┌──────────────┐  ◄──────────────────  ┌──────────────────┐
  │  Glove   │ ──────────────────────► │    Robot     │                       │ Charging station │
  │ Module B │                         │ Module A + E │ ═══ contacts/coil ══► │    Module C      │
  └──────────┘                         └──────┬───────┘   (energy, detect)     └──────────────────┘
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
- Contact face with pogo pins, no floor funnel (removed 2026-12-20 to save filament): the robot aligns on the IR
  beacon, and the 14 mm pads give ±7 mm of sideways tolerance.
- Charger is an XL4015 CC/CV buck module on the robot. It has no STAT pin: its own LEDs and ammeter show charging
  **directly in hardware** (R-C-6). Firmware treats docked + battery below 12.55 V as charging and drives no LED.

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
| D1 | Robot MCU | **Decided 2026-10-16: ESP32-S3** (exact dev board TBD). | BLE, Wi-Fi and ESP-NOW built in, two cores for D5. The donated Raspberry Pi B / Pi 2 B has no built-in radio and no real-time guarantees, so it is not used for the balance loop. |
| D2 | Glove ↔ robot link | **Decided 2026-10-16: ESP-NOW.** Glove MCU: ESP32-WROOM. | Low latency, no pairing, independent of the phone. |
| D3 | Robot ↔ phone link | **Decided 2026-10-16: Wi-Fi. Robot runs a SoftAP, phone joins it, JSON telemetry over the socket.** Wi-Fi mesh (ESP-WIFI-MESH or painlessMesh) is still being explored. | No router at the evaluation venue, so the robot is the access point. ESP-NOW and SoftAP must use the same Wi-Fi channel. The app already parses JSON. A phone cannot join an ESP-WIFI-MESH directly. It would need a root node bridging to a router. |
| D4 | Glove sensing | **Decided 2026-10-16: IMU only, MPU6050.** Glove battery: 1S or 2S LiPo (TBD). | Tilt gestures. No EMG, so no isolation work for R-SAF-4. |
| D5 | Balance controller | **Decided 2026-10-16: cascaded PID (tilt + velocity) in its own FreeRTOS task pinned to core 1 at a fixed rate. Radio, telemetry and docking logic run on core 0.** | Keeps the control loop free of Wi-Fi/ESP-NOW jitter. Move to LQR only if PID cannot meet C1. |
| D6 | Battery | **Decided 2026-10-16: JSumo 3S 11.1 V 850 mAh 25C LiPo** (66 × 24.5 × 19.8 mm, 71 g, XT60). Replaces the earlier "3S Li-ion + BMS". | Under 24 V (R-PLT-4). The pack has no protection, so a separate 3S BMS with balancing is required (R-SAF-2, gate). Charger IC must be a 3S Li-ion/LiPo type. |
| D7 | Energy transfer | **Decided 2026-10-16: pogo (spring-loaded) pins on the station, flat copper pads on the robot.** | The IR beacon aligns the robot (the floor funnel was dropped 2026-12-20). Springs keep contact through small misalignment. +V and GND, plus a shorter detect pin so the station switches power on only when the robot is seated. |
| D8 | Charger IC location | **Decided 2026-10-16: on the robot.** | Station supplies plain DC. The robot drives its own CHG LED and reports `charging` in telemetry. |
| D9 | Mobile framework | **Decided 2026-10-02: Flutter, Android target.** | Toolchain already set up; camera, BLE and OpenCV (`opencv_dart`) all have Flutter packages. iOS can be added later with `flutter create --platforms ios .` on a Mac. |
| D10 | Tamper-evidence method | **Decided 2026-10-02: SHA-256 hash chain + record hash written on the jury form.** | See [mobile/README.md](../mobile/README.md#tamper-evidence). |
| D11 | Drive train | **Decided 2026-10-16: 2 × TT gear motor 6 V 250 RPM 1:48 with 65 mm wheels (Robotistan 12701), TB6612FNG driver. Robot IMU: MPU6050.** | Dimensions in [hardware/mechanical/parts.md](../hardware/mechanical/parts.md). Pack is 12.6 V full and the motors are rated 6 V, so cap PWM duty at about 50 % in firmware. Plastic gears have backlash and the motors have no encoders, both of which make balancing harder (see sensors). |
| D12 | Robot sensors | **Decided 2026-10-16: 3 × 38 kHz IR receivers (VS1838B/TSOP38238) on the front bumper for station finding; 2 × LM393 slot sensors reading printed 20-slot discs on the motors' inner shafts for distance and speed; MPU6050 for tilt.** No ultrasonic. | Ultrasonic needs a flat wall in range in the direction of travel and a second sensor for reversing. The encoders cost less and work anywhere. Single-channel encoders give no direction, so firmware takes the sign from the motor command. Docking is confirmed by the contact detect pad (the XL4015 charger has no STAT pin), so no distance sensor is needed for the final approach. |
