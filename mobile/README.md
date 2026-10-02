# Mobile app (Module D)

Flutter app, Android target. Shows live robot telemetry, runs a selected test, decides pass/fail automatically and
stores a tamper-evident report.

- Requirements: R-D-1..9 in [requirements.md](../docs/requirements.md)
- Links: receives L2, writes L4 in [interfaces.md](../docs/interfaces.md)

## Run

```bash
cd mobile
flutter pub get
flutter test              # core logic: parsing, evaluation, hash chain
flutter run               # phone connected over USB with USB debugging on
```

## Layout

| File | What |
|------|------|
| `lib/telemetry.dart`    | L2 model + validating JSON parser |
| `lib/evaluation.dart`   | `measure()` turns a run's telemetry log into a `Measurement`; `evaluate()` gives pass/fail per check. Thresholds are the spec constants at the top. |
| `lib/report_store.dart` | Append-only SHA-256 hash chain of JSON reports in app storage |
| `lib/sim_robot.dart`    | Fake robot emitting L2 at 2 Hz, with dock / drop-link toggles |
| `lib/main.dart`         | UI: connect, live tiles, task select, Start/End Test, verdict, reports list |
| `test/core_test.dart`   | Tests for the three logic files |

## Status

| Req | Item | State |
|-----|------|-------|
| R-D-1/2 | Connect + live charging/tilt at 1 Hz, link-loss > 2 s flagged | done against **simulator** |
| R-D-3/4 | Task select, Start Test timestamp, timer | done (no recording yet) |
| R-D-5 | Camera tracking: position, motion state, direction | **todo** |
| R-D-6 | Charging judged from camera + tilt + battery | telemetry part done; camera part todo |
| R-D-7 | End Test button | done; auto-stop todo |
| R-D-8 | Automatic pass/fail | done; distance/direction/box checks fail until the camera feeds them |
| R-D-9 | Tamper-evident report | done (hash chain); video file + hash todo |

## Next steps

1. **Real link (D3).** Replace `SimRobot` with a BLE (`flutter_blue_plus`) or Wi-Fi client that feeds the same
   `Telemetry.fromJson`. Keep the simulator as a dev toggle.
2. **Camera + recording.** `camera` package: preview + video recording from Start to End Test. Store the video's SHA-256
   in the report.
3. **Tracking.** ArUco marker of known size on the robot (and one on the station). `opencv_dart` detects it and gives
   pose per frame → distance travelled, heading change, moving/turning/static state, direction. Calibrate scale from
   the marker size so no floor markings are needed.
4. **Auto-stop** conditions per task (e.g. 30 s elapsed for Static Balance, charging seen for Charging).
5. **Export** reports (share sheet) so the jury can take a copy.

## Tamper evidence

Every report stores `prev_hash` and `hash = SHA-256(canonical JSON)`. Editing any report breaks verification of it and
everything after it; the Reports screen shows those as **TAMPERED**. A forger could recompute the entire chain, so the
result screen shows a 12-character record hash that the jury writes on the paper form. That fixes the record outside
the phone.
