# Interfaces

The contract between modules. **Edit this file before changing code on either side of a link**, bump the link's
version, and notify the owners of both ends.

Everything below is a **proposal** until each link is marked agreed. Transports follow D2/D3 in
[architecture.md](architecture.md#open-decisions).

Units everywhere: degrees, metres, seconds, percent. Little-endian for binary fields.

---

## L1: Glove → Robot (commands)

Version: 0.2 · Transport: ESP-NOW on channel 1, sent to the robot's SoftAP MAC (printed at robot boot). Payload: 2 bytes `{seq, cmd}` (D2)

| Field  | Type   | Values |
|--------|--------|--------|
| `seq`  | uint8  | increments per command, wraps at 255; robot ignores duplicates |
| `cmd`  | uint8  | `0` STOP, `1` FORWARD, `2` BACKWARD, `3` LEFT, `4` RIGHT |

Rules:

- One packet per recognised command. The glove may resend the same `seq` up to 3 times to survive packet loss, and keeps resending it for up to 800 ms until ESP-NOW reports a MAC-level ack.
- If the glove's IMU stops answering (3 bad reads), it sends `STOP` and retries the sensor every 1 s. If Wi-Fi is down for 5 s it rejoins the SoftAP. A 3 s task watchdog reboots a hung glove.
- FORWARD/BACKWARD = drive about 0.5 m then hold. LEFT/RIGHT = turn in place about 90° then hold (R-B-3).
  STOP = stop immediately and hold balance.
- A new command overrides the one in progress.
- Robot ignores glove commands while in `DOCKING` (R-C-2: no glove guidance after entering the approach region).
  Leaving the dock (C3.4 "pulled away through the wearable interface") is allowed from `DOCKED`.
- Optional heartbeat (`cmd = 255`) every 500 ms so the robot can show glove link status. It must not cause motion.

## L2: Robot → Phone (telemetry)

Version: 0.2 · Transport: Wi-Fi, robot SoftAP `CDTP-Robot` on channel 1, JSON over **UDP broadcast to 192.168.4.255:4210** (D3) · Rate: 5 Hz (minimum 1 Hz, R-D-2)

| Field        | Type    | Meaning |
|--------------|---------|---------|
| `t_ms`       | uint32  | robot uptime in ms (lets the app detect gaps and reorder) |
| `tilt_deg`   | float   | current body pitch; 0 = upright, positive = leaning forward |
| `charging`   | bool    | dock contact closed and battery below 12.55 V (the XL4015 has no STAT pin; its own LEDs and ammeter show charging in hardware, R-C-6) |
| `battery_pct`| uint8   | 0-100 estimate from pack voltage |
| `mode`       | uint8   | `0` IDLE, `1` BALANCING, `2` MANUAL, `3` DOCKING, `4` DOCKED, `5` FAULT |
| `last_cmd`   | uint8   | last glove command executed (L1 `cmd`), for the report |
| `glove_cmd`  | uint8   | last glove command received, executed or not (e.g. while IDLE); `255` = no glove packet for 2 s |

Rules:

- The app treats more than 2 s without a packet as a link drop and logs it in the report.
- Sending faster than 1 Hz (e.g. 5 Hz) is fine and gives margin against drops.
- One JSON object per UDP datagram, using the field names above. The phone joins the SoftAP and listens on port 4210.
- SoftAP channel must equal the ESP-NOW channel used by the glove.

### L2b: command port (dashboard / phone IMU tab → robot)

UDP to `192.168.4.1:4211`, one text command per datagram (bench console syntax, at most 90 bytes, e.g. `set kp 0.1`).

- The robot remembers the sender's IP and port. For `DASH_TIMEOUT_MS` (3 s) after the last datagram it sends to that
  sender: the console reply as plain text, a 50 Hz JSON frame with `"imu":1` (fields below), and a `{"crash":...}`
  record at 1 Hz if one is saved. Clients send `hi` every second to keep the stream.
- Only the **last** sender gets the stream. The PC dashboard and the phone IMU tab take it from each other.
- `tunejson` replies `{"tune":[{"n","v","lo","hi","d"},...]}`: every live parameter with its range.
- `imu` frame fields: `t, mode, bench, ok, tilt, pitch` (tilt + trim), `accel_pitch, pitch_dps, yaw_dps, heading, u`
  (motor command −1..1), `v, x` (speed/position estimates), `vbat, emf[2], i[2], torque, acc[3], gyro[3], late`
  (late control loops), `at` (auto-trim °), `rst` (reset reason), `bo` (brownouts since flash), `irw` (IR edges per
  window, left/centre/right), `irp` (IR pin levels now, 1 = idle), `irs` (edges that count as "beacon seen"), `dock` (dock contact closed).

## L3: Station ↔ Robot (docking + energy)

Version: 0.1 (draft)

**IR beacon (station → robot)**

| Item         | Value |
|--------------|-------|
| Carrier      | 38 kHz (robot uses VS1838B/TSOP38238 receivers) |
| Coding       | Bursts: 600 µs carrier on, 600 µs off, repeated (the receivers' AGC rejects a continuous carrier). The robot steers by which of its three receivers (left, centre, right) sees the bursts |
| Coverage     | must cover the whole approach region: 30 cm radius, 90° sector (R-C-1) |

**Docking geometry**

- Robot contact pads (front bumper face): three 14 × 20 mm pads, centres at X = -22 (+V), 0 (detect), +22 (GND) mm, Z = 90-110 mm above the floor. Station pins must match: three pogo pins at Z ≈ 100 mm, 22 mm apart, the detect pin shorter.
- IR receiver domes sit at about Z = 146.5 mm. Put the station beacon at that height.
- Station (hardware/mechanical/build_station.py): pogo pins at Z = 100 mm, X = −22 (+V), 0 (detect), +22 (GND); power
  pins protrude 3.0 mm and detect 2.4 mm from the tower face at Y = 59 (robot axle at Y = 0). The robot's bumper rests on
  that face at about 2.4° lean with the pins compressed 1.2-1.8 mm. IR beacon LEDs at Z = 146.5 mm.
- No funnel: the robot aligns on the IR beacon; the pads allow ±7 mm sideways. The station base is screwed or taped down.
- "Correctly docked" = contacts closed (detect pad on GPIO21). `charging` adds battery below 12.55 V.

**Energy connection**

| Item           | Value |
|----------------|-------|
| Method         | Pogo pins on the station, flat copper pads on the robot (D7). +V, GND and a shorter detect pin |
| Voltage/current at contacts | DC from the station, about 15 V (exact value and current TBD). The 3S charger IC is on the robot (D8) |
| Polarity protection | required: robot must not be damaged if it touches the contacts the wrong way round |
| Exposed contacts | must not be live when the robot is away, or must be current-limited (see [safety.md](safety.md)) |

## L4: Report file (app output)

Version: 0.3. Written by `mobile/` (`lib/main.dart`, `lib/evaluation.dart`), one JSON file per run, read by the jury.

| Field          | Meaning |
|----------------|---------|
| `report_id`    | `<task>_<start timestamp>` |
| `task`         | `staticBalance` / `robotGuidance` / `charging` / `integrated` |
| `source`       | `robot` (UDP) |
| `expected_direction` | Robot Guidance only: what the jury asked for |
| `start_ts`, `end_ts` | wall-clock ISO 8601; start is the "Start Test" press (R-D-4) |
| `end_reason`   | `manual` or the auto-stop reason (R-D-7) |
| `measurement.duration_s` | run length |
| `measurement.fall_s` | seconds until FAULT or \|tilt\| ≥ 45°, `null` if never |
| `measurement.max_abs_tilt_deg`, `fault_seen` | balance |
| `measurement.distance_m`, `heading_change_deg`, `direction` | camera: net displacement, turn (left +), detected direction |
| `measurement.final_position` | `{forward_m, right_m}` relative to the start pose, `at_station` (R-D-6) |
| `measurement.charging_detected_s` | seconds from first DOCKED packet to `charging = true` |
| `measurement.docked_tilt_deg`, `battery_drop_pct` | tilt at charging start; battery at docking minus battery at the end |
| `measurement.box_on_board` | Integrated Task load condition |
| `measurement.integrated_steps` | Integrated Task only: `start_hold_s` (still before first motion), `target_distance_m`, `target_turn_deg`, `target_hold_s`, `target_box_ok` at the first stop that is ≥ 3 s, 0.8-1.2 m away and turned ≥ 45° (C5 steps 1-3) |
| `measurement.reaction_s`, `reaction_cmd` | Robot Guidance: seconds from the first new glove command in `glove_cmd` to the camera seeing motion (R-B-4, limit 2 s) |
| `measurement.link_gaps` | `[{at_s, gap_s}]`, every telemetry gap over 2 s |
| `checks`       | `[{name, passed, detail}]`, one per criterion |
| `result`       | `PASS` / `FAIL` |
| `telemetry`    | full L2 log with phone receive time |
| `video`        | `{file, sha256}` |
| `seq`, `prev_hash`, `hash` | tamper-evidence chain (D10) |

## L5: Camera markers (robot/box/station → phone)

Version: 0.3 · Printable files in [markers/](markers/)

| Marker | Dictionary | Id | Black square side | Placement |
|--------|------------|----|-------------------|-----------|
| Robot  | ArUco 4x4_50 | 0 | **4.5 cm** | on the robot's **front face**, vertical, flat (not bent), "TOP" edge up |
| Box    | ArUco 4x4_50 | 1 | **4.5 cm** | on the medication box lid (box on top of the robot), facing up |
| Station | ArUco 4x4_50 | 2 | **4.5 cm** | anywhere on the charging station the camera sees; when docked its centre must be within 30 cm of the robot marker's centre (R-D-6) |

How the app measures (`lib/tracking.dart`): the phone's gravity sensor gives "up" and the camera's lens data the focal
length. At Start Test the robot stands still and the first frames fix the marker's start pose; after that every frame
fits only heading and position to the marker's four corners. A vertical marker cannot be measured from its corners
alone (floor and wall look the same), hence the sensor.

Rules:

- All three markers are 4.5 cm. Print at exactly 4.5 cm (the app's `markerSideM`) and measure after printing: the app
  takes its metric scale from the marker size. Matte paper, no glare. Keep the white border.
- **Phone:** on a fixed stand, **higher than the robot and looking down at it** (at least ~20°), not level with it, and
  **still when Start Test is pressed** ("up" is read then).
- **The phone must see the marker's face for the whole run.** A marker seen more than ~70° from straight on is lost.
  Place the phone per test: forward/backward 1 m: ahead of the robot, 1-1.5 m beyond the far end; left turn: front-left
  of the robot (about 45° to its start heading); right turn: front-right; Integrated Task: front-left/right on the side
  the robot turns to, so the front stays in view before and after the turn.
- Phone within about 2 m of the robot. In synthetic-image tests (1080p, phone at 0.8 m height) the 1 m drive measured
  0.98-1.02 m and 90° turns 89-92° up to 2.3 m. If the phone's focal length were 3 % off, distances would be ~3 % off;
  angles are not affected. The app warns when the marker looks small (side < 1.5 % of the image width).
- The robot must stand still, front to the camera, for the first second after Start Test: the app calibrates from
  those frames. It keeps showing "calibrating" if the marker does not look vertical (e.g. on a tilted surface).
- Positions are of the marker, not the wheel axle: an in-place turn shows as a small move (the marker swings on a
  circle). Set `markerAheadOfAxleM` in `tracking.dart` to the measured axle-to-marker distance to remove it.
- Start Test stays disabled until telemetry is arriving and the robot marker is in view.
- Box on the robot = box marker centre within 30 cm of the robot marker centre.
- Integrated Task: the target point must be more than 30 cm from the station marker, otherwise the wait at the target
  is taken for docking and not counted.
- The station marker must be visible while the robot is docked.
