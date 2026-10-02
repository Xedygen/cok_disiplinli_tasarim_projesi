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
| `lib/tracking.dart`     | Homography, pose, live motion state, run summary, box-on-board |
| `lib/marker_camera.dart`| Camera preview, recording, ArUco detection on frames |
| `lib/main.dart`         | UI: connect, live tiles, task select, Start/End Test, verdict, reports list |
| `test/*_test.dart`      | Tests for parsing, evaluation, hash chain, video hash, tracking |

## Status

| Req | Item | State |
|-----|------|-------|
| R-D-1/2 | Connect + live charging/tilt at 1 Hz, link-loss > 2 s flagged | done against **simulator** |
| R-D-3/4 | Task select, Start Test timestamp, timer, recording | done |
| R-D-5 | Camera tracking: position, motion state, direction | done (ArUco, see L5); not yet tested with a printed marker |
| R-D-6 | Charging judged from camera + tilt + battery | telemetry part done; camera-vs-station position todo |
| R-D-7 | End Test button | done; auto-stop todo |
| R-D-8 | Automatic pass/fail | done |
| R-D-9 | Tamper-evident report | done (hash chain + video SHA-256) |

## Next steps

1. **Test tracking with a real marker.** Print `docs/markers/aruco4x4_id0_robot.png` at 10 cm, or on the emulator set it as
   the wall poster: Extended controls → Camera → Virtual scene images.
2. **Real link (D3).** Replace `SimRobot` with a BLE (`flutter_blue_plus`) or Wi-Fi client feeding `Telemetry.fromJson`.
3. **Auto-stop** per task (30 s for Static Balance, charging seen for Charging).
4. **Station marker** so the camera can judge docked position (R-D-6).
5. **Export** reports (share sheet) and a "verify video" button on the Reports screen.

Note: `opencv_dart` is built from source with the ArUco module (see `hooks:` in `pubspec.yaml`). The first build after a
clean takes several minutes.

## Tamper evidence

Every report stores `prev_hash` and `hash = SHA-256(canonical JSON)`. Editing any report breaks verification of it and
everything after it; the Reports screen shows those as **TAMPERED**. A forger could recompute the entire chain, so the
result screen shows a 12-character record hash that the jury writes on the paper form. That fixes the record outside
the phone.
