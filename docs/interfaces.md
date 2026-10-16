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

- One packet per recognised command. The glove may resend the same `seq` up to 3 times to survive packet loss.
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
| `charging`   | bool    | charger CHG/STAT pin as read by the MCU (the LED itself is driven in hardware, R-C-6) |
| `battery_pct`| uint8   | 0-100 estimate from pack voltage |
| `mode`       | uint8   | `0` IDLE, `1` BALANCING, `2` MANUAL, `3` DOCKING, `4` DOCKED, `5` FAULT |
| `last_cmd`   | uint8   | last glove command executed (L1 `cmd`), for the report |

Rules:

- The app treats more than 2 s without a packet as a link drop and logs it in the report.
- Sending faster than 1 Hz (e.g. 5 Hz) is fine and gives margin against drops.
- One JSON object per UDP datagram, using the field names above. The phone joins the SoftAP and listens on port 4210.
- SoftAP channel must equal the ESP-NOW channel used by the glove.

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
- Funnel shape: TBD, owned by `hardware/mechanical/`.
- "Correctly docked" = contacts closed and charger CHG/STAT active.

**Energy connection**

| Item           | Value |
|----------------|-------|
| Method         | Pogo pins on the station, flat copper pads on the robot (D7). +V, GND and a shorter detect pin |
| Voltage/current at contacts | DC from the station, about 15 V (exact value and current TBD). The 3S charger IC is on the robot (D8) |
| Polarity protection | required: robot must not be damaged if it touches the contacts the wrong way round |
| Exposed contacts | must not be live when the robot is away, or must be current-limited (see [safety.md](safety.md)) |

## L4: Report file (app output)

Version: 0.1 (draft). Written by `mobile/`, read by the jury.

| Field          | Meaning |
|----------------|---------|
| `report_id`    | unique id |
| `task`         | Static Balance / Robot Guidance / Charging / Integrated Task |
| `start_ts`, `end_ts` | wall-clock timestamps; start is the "Start Test" press (R-D-4) |
| `duration_s`   | measured |
| `distance_m`   | camera-measured path length |
| `direction`    | detected direction sequence |
| `final_position` | relative to start and to the station |
| `charging_detected_s` | for Charging/Integrated: seconds from dock to `charging = true` |
| `link_gaps`    | list of telemetry gaps over 2 s |
| `telemetry`    | full timestamped telemetry log |
| `video`        | file name and SHA-256 |
| `result`       | PASS / FAIL with the reason per criterion |
| `prev_hash`, `hash` | tamper-evidence chain (D10) |

## L5: Camera markers (robot/box → phone)

Version: 0.1 · Printable files in [markers/](markers/)

| Marker | Dictionary | Id | Black square side | Placement |
|--------|------------|----|-------------------|-----------|
| Robot  | ArUco 4x4_50 | 0 | **10 cm** | flat on top of the robot, facing up; marker "up" edge points to the robot's front |
| Box    | ArUco 4x4_50 | 1 | 10 cm | on the medication box lid, facing up |

Rules:

- Print at exactly 10 cm (the app's `markerSideM`); measure after printing. Matte paper, no glare.
- Keep the white border around each marker; detection needs it.
- The robot must stand still for the first second after Start Test: the app calibrates from those frames.
- The phone must see the whole motion area from a fixed position (R-D-1).
