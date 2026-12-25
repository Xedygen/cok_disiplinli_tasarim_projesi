# Mobile app (Module D)

Flutter app, Android target. Shows live robot telemetry, runs a selected test, decides pass/fail automatically and
stores a tamper-evident report.

- Requirements: R-D-1..9 in [requirements.md](../docs/requirements.md)
- Links: receives L2, writes L4 in [interfaces.md](../docs/interfaces.md)

## Run

```bash
cd mobile
flutter pub get
flutter test              # parsing, link gaps, evaluation, docking, tracking, hash chain
flutter run               # phone connected over USB with USB debugging on
GRADLE_OPTS=-Xmx2g flutter build apk --debug   # build/app/outputs/flutter-apk/app-debug.apk
```

Release APK to install by hand (arm64 only keeps it about 34 MB; the universal APK is about 97 MB):

```bash
flutter build apk --release --split-per-abi --target-platform android-arm64
# build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Build from a clone under `~/`, not on `/mnt/localdisk` (that disk's ntfs3 driver crashes on heavy writes).

With the robot: join the phone to Wi-Fi `CDTP-Robot` (Android warns it has no internet; stay connected), open the app,
press Connect.

## Layout

| File | What |
|------|------|
| `lib/telemetry.dart`    | L2 model, validating JSON/datagram parser, `LinkMonitor` (drops stale packets, logs gaps > 2 s) |
| `lib/robot_link.dart`   | `UdpRobot`: listens on UDP 4210 for the robot's broadcasts; `RobotSource` interface |
| `lib/evaluation.dart`   | `measure()` turns a run's telemetry log into a `Measurement`; `evaluate()` gives pass/fail per check. Thresholds are the spec constants at the top. |
| `lib/report_store.dart` | Append-only SHA-256 hash chain of JSON reports in app storage |
| `lib/tracking.dart`     | Homography, pose, live motion state, run summary and final position, box-on-board, robot-at-station |
| `lib/marker_camera.dart`| Camera preview, recording, ArUco detection on frames |
| `lib/main.dart`         | UI: link banner, live tiles, task select, Start/End Test, verdict, reports (verify, share) |
| `lib/imu_control.dart`  | **IMU** tab: phone port of `tools/imu-dashboard` (DURDUR, start balancing, gyro cal, centre-of-mass trim, live parameters, charts, console) over the L2b command port |
| `android/.../MainActivity.kt` | `cdtp/wifi` channel: Wi-Fi multicast lock and binding the app to the no-internet robot network |
| `test/*_test.dart`      | Tests for parsing, link gaps, evaluation, docking, hash chain, video hash, tracking |

## Status

| Req | Item | State |
|-----|------|-------|
| R-D-1/2 | Connect, live charging/tilt/battery/mode at 5 Hz, link loss > 2 s flagged live and logged in the report | done; UDP path tested on host only, **check on a real phone** |
| R-D-3/4 | Task select, Start Test timestamp, timer, recording | done |
| R-D-5 | Camera tracking: position, motion state, direction | done (ArUco on the robot's front face + phone gravity, see L5); not yet tested with a printed marker |
| R-D-6 | Docked judged from camera (robot next to station marker id 2) + docked tilt + charging + battery | done; tilt limit needs a real measurement |
| R-D-7 | End Test button + auto-stop per task (30 s, robot stopped 3 s, charging started, 2 min limit) | done |
| R-D-8 | Automatic pass/fail: duration ±2 s, distance 0.8-1.2 m, direction, final position, box on board in every task (R-E-1) | done |
| C5 | Integrated Task steps from the camera: 5 s start wait, about 1 m with a turn, 5 s wait at the target with the box | done; not yet tried with a real run |
| R-B-4 | Robot Guidance: reaction time from the glove command (`glove_cmd`) to camera-seen motion, limit 2 s | done |
| R-D-1 | Start Test disabled without telemetry or robot marker; warning when the phone is too far | done |
| R-D-9 | Tamper-evident report, export, verify | done (hash chain + video SHA-256, Verify button, share sheet) |

## Next steps

1. **Real link on a phone**: robot powered, phone on `CDTP-Robot`, Robot Wi-Fi source. Banner must show packets rising
   at ~5/s and no gaps. Turn the screen off for 10 s and back on: gaps are expected only while the app is paused.
2. **Test tracking with printed markers**: `docs/markers/aruco4x4_id0_robot.png` (robot), `id1_box`, `id2_station`, each
   all printed at exactly 4.5 cm. Print-ready A4 pages: `docs/markers/aruco_markers_A4.pdf`.
3. **Measure the docked tilt**: dock the robot, read `Tilt` on the app, set `dockedTiltMaxDeg` to that + 5°.

Note: `opencv_dart` is built from source with the ArUco module (see `hooks:` in `pubspec.yaml`). The first build after a
clean takes several minutes.

## Operator notes

- **Robot Guidance:** send STOP from the glove before pressing Start Test, then the command. The robot only reports
  the last glove command (`glove_cmd`), so the same command twice in a row cannot be told apart and the reaction-time
  check fails with "no new glove command seen".
- **Integrated Task:** keep the target point more than 30 cm from the station marker. Stops next to the station count
  as docking, not as the target wait.
- **Box marker in every task:** the box (marker id 1) must be seen on the robot in all four tasks, not only the
  Integrated Task. A box never seen fails the run with "no load measurement", a box seen off the robot with "box lost".
- **Phone placement:** on a stand, higher than the robot and looking down, within about 2 m, still when Start Test is
  pressed. The robot marker is on the robot's front face, so the phone must see the front for the whole run: ahead
  for forward/backward, front-left for a left turn, front-right for a right turn (docs/interfaces.md, L5).

## IMU tab

Same controls as the PC dashboard, in Turkish. It talks to `192.168.4.1:4211` (L2b in interfaces.md) from its own
socket and sends `hi` every second **only while the tab is shown**, so leaving the tab lets the PC dashboard take the
stream back. The robot streams to one client only, so do not run both at once. Not in the app yet: Ke calibration
and "copy as config.h" (PC dashboard only).

## Tamper evidence

Every report stores `prev_hash` and `hash = SHA-256(canonical JSON)`. Editing any report breaks verification of it and
everything after it; the Reports screen shows those as **TAMPERED**. A forger could recompute the entire chain, so the
result screen shows a 12-character record hash that the jury writes on the paper form. That fixes the record outside
the phone.

## Decisions

- **UDP, not a socket to the robot.** The firmware broadcasts to 192.168.4.255:4210, so the app just binds port 4210
  (`reuseAddress`). No pairing, and several phones can watch at once.
- **Multicast lock and network binding in Kotlin** (`cdtp/wifi` platform channel) rather than a plugin: about 40 lines,
  no new dependency. The binding uses `requestNetwork` on Wi-Fi without the INTERNET capability, then
  `bindProcessToNetwork`, so Android does not send traffic over mobile data instead of the robot's AP. If the lock or the
  binding fails, the app still listens and shows the warning in the link banner.
- **Packets deduplicated by `t_ms`.** A packet whose robot time is not newer than the last one is dropped as stale. A jump
  back of more than 10 s is a robot reboot and is accepted, so the link recovers after a reset.
- **Link gaps are measured on phone receive time**, the same clock as Start/End Test. Each gap over 2 s goes into the
  report as `{at_s, gap_s}`.
- **Vertical robot marker, 4-unknown fit**: the marker is on the robot's front face. Gravity ("up", accelerometer via
  the `cdtp/camera` platform channel) and the lens focal length come from the phone; per frame the app fits only
  heading and position. A full 6-unknown pose from one 4.5 cm marker flipped between two solutions in synthetic tests
  (up to 50° wrong), this does not.
- **Station rule in 3D**: at the station = robot and station marker centres within 30 cm, seen within the last second.
  Works whichever way the station marker faces.
- **Docked = at station AND |tilt at charging start| ≤ 20° AND battery not more than 3 % lower at the end than at
  docking.** 20° is a guess until measured. If the station marker is never seen, the check fails with "station marker
  not seen", never a silent pass.
- **Static balance counts time upright**: from start until the first FAULT or |tilt| ≥ 45°. It must be ≥ 28 s (30 s
  −2 s). Running longer is not a failure, and the auto-stop ends the run at 30 s anyway.
- **Final position (R-D-8)**: for guidance it is the camera displacement in the start pose's frame (`forward_m`,
  `right_m`), judged through distance and direction. For charging and integrated it is `at_station`.
- **Share sheet via `share_plus`**: tap a report to send its JSON and the video. Verify recomputes the whole chain and
  every video's SHA-256. File names from report JSON are checked so a tampered report cannot point outside the folder.
- **Integrated Task steps** (`CameraRun.integratedSteps`): the start wait ends when the robot first moves more than
  5 cm or 8° from its start pose (a balancing robot sways a few cm). The target is the first later stop of at least
  3 s (5 s −2 s) whose average pose is 0.8-1.2 m from the start and turned at least 45°; a stop's first and last frames
  can be the approach or the departure, so the average is used. If no stop qualifies, the report shows the longest
  stop so the failure is visible. The box must be seen on the robot during that stop and never seen off it.
- **Reaction time** starts when telemetry first shows a new motion command in `glove_cmd` and ends at the first
  camera pose 5 cm or 8° away from where the robot was. Telemetry is 5 Hz, so motion up to 0.3 s before the packet
  still counts; a negative result is reported as 0. The 5 cm threshold makes the figure slightly longer than the real
  reaction.
- **Gradle heap capped at 2 GB** in `android/gradle.properties` (was 8 GB with heap dumps), so a failing build cannot
  fill the disk with dumps.
