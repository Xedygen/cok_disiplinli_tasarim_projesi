# Interfaces

The contract between modules. **Edit this file before changing code on either side of a link**, bump the link's
version, and notify the owners of both ends.

Everything below is a **proposal**. Field names and meanings can stay as they are; transport details change once
D2/D3 in [architecture.md](architecture.md#open-decisions) are decided.

Units everywhere: degrees, metres, seconds, percent. Little-endian for binary fields.

---

## L1: Glove → Robot (commands)

Version: 0.1 (draft) · Transport: TBD (D2)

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

Version: 0.1 (draft) · Transport: TBD (D3) · Rate: **1 Hz minimum** (R-D-2)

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
- If using JSON over Wi-Fi: same field names, one object per message. If using BLE GATT: one notify characteristic
  carrying the packed struct above. Write down the exact byte layout here once chosen.

## L3: Station ↔ Robot (docking + energy)

Version: 0.1 (draft)

**IR beacon (station → robot)**

| Item         | Value |
|--------------|-------|
| Carrier      | TBD, e.g. 38 kHz to suit common IR receiver modules |
| Coding       | TBD, e.g. distinct codes for left/right emitters so the robot can tell which side it is on |
| Coverage     | must cover the whole approach region: 30 cm radius, 90° sector (R-C-1) |

**Docking geometry**

- Dock entry width, funnel shape, contact height: TBD, owned by `hardware/mechanical/`. Draw it there and link here.
- "Correctly docked" = contacts closed and charger CHG/STAT active.

**Energy connection**

| Item           | Value |
|----------------|-------|
| Method         | TBD (D7) |
| Voltage/current at contacts | TBD (follows D6) |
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
