import 'dart:math';

import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/tracking.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake phone: a pinhole camera fixed in the room, looking down at the
/// robot. Room frame: x = robot's start right, y = its start front, z = up.
class FakeCamera {
  final V3 pos, xc, yc, zc; // camera position and axes in the room
  static const k = Intrinsics(1400, 960, 540);

  factory FakeCamera(V3 pos, V3 aim) {
    final z = (aim - pos).unit;
    final x = z.cross(const V3(0, 0, 1)).unit;
    return FakeCamera._(pos, x, z.cross(x), z);
  }
  FakeCamera._(this.pos, this.xc, this.yc, this.zc);

  Pt project(V3 p) {
    final d = p - pos;
    return k.project(V3(d.dot(xc), d.dot(yc), d.dot(zc)));
  }

  /// "Up" as the gravity sensor would report it, in camera coordinates.
  V3 get up => V3(xc.z, yc.z, zc.z);
  CameraModel get model => CameraModel(k, [up]);
}

/// Front-left of the test area, 1.3 m up: sees the front for headings 0 to
/// 90° left. [rightCamera] is its mirror image for right turns.
final camera = FakeCamera(const V3(-2.2, 2.4, 1.3), const V3(-0.3, 0.6, 0.1));
final rightCamera = FakeCamera(const V3(2.2, 2.4, 1.3), const V3(0.3, 0.6, 0.1));

const markerHeightM = 0.15;

/// Robot marker on the front face of a robot whose axle is at [c], facing
/// [heading] (0 = start front, left positive).
Corners markerAt(Pt c, double heading, {FakeCamera? cam, double side = markerSideM}) {
  final f = V3(-sin(heading), cos(heading), 0);
  final left = V3(-cos(heading), -sin(heading), 0);
  const up = V3(0, 0, 1);
  final m = V3(c.x, c.y, markerHeightM) + f * markerAheadOfAxleM;
  final s = side / 2;
  return [
    m - left * s + up * s,
    m + left * s + up * s,
    m + left * s - up * s,
    m - left * s - up * s,
  ].map((cam ?? camera).project).toList();
}

/// Marker lying flat, face up, centre at [c] and height [z] (box, station).
Corners flatAt(Pt c, {double z = 0.3, FakeCamera? cam, double side = markerSideM}) {
  final m = V3(c.x, c.y, z);
  final s = side / 2;
  const x = V3(1, 0, 0), y = V3(0, 1, 0);
  return [
    m - x * s + y * s,
    m + x * s + y * s,
    m + x * s - y * s,
    m - x * s - y * s,
  ].map((cam ?? camera).project).toList();
}

Duration ms(int v) => Duration(milliseconds: v);

/// Calibrated run with the robot still at the origin for 5 frames.
CameraRun startedRun({FakeCamera? cam}) {
  final c = cam ?? camera;
  final run = CameraRun(camera: c.model);
  for (var i = 0; i < 5; i++) {
    run.add(ms(i * 100), robot: markerAt(const Pt(0, 0), 0, cam: c));
  }
  return run;
}

/// One still frame at [t0], then drives the run from [from] to [to] (axle)
/// and [h0] to [h1] heading in [n] frames 100 ms apart, then holds still 1 s.
int drive(CameraRun run, int t0, Pt from, Pt to, double h0, double h1,
    {int n = 20, FakeCamera? cam}) {
  var t = t0 - 100;
  for (var i = 0; i <= n + 10; i++) {
    final f = min(i / n, 1.0);
    t += 100;
    run.add(ms(t), robot: markerAt(from + (to - from) * f, h0 + (h1 - h0) * f, cam: cam));
  }
  return t;
}

void main() {
  cameraRunTests();
  test('homography maps its own four points', () {
    final src = [Pt(0, 0), Pt(1, 0), Pt(1, 1), Pt(0, 1)];
    final dst = [Pt(10, 5), Pt(30, 6), Pt(28, 40), Pt(9, 35)];
    final h = Homography.fromPoints(src, dst);
    for (var i = 0; i < 4; i++) {
      expect(h.apply(src[i]).x, closeTo(dst[i].x, 1e-6));
      expect(h.apply(src[i]).y, closeTo(dst[i].y, 1e-6));
    }
  });

  test('degenerate points are rejected', () {
    final line = [Pt(0, 0), Pt(1, 1), Pt(2, 2), Pt(3, 3)];
    expect(() => Homography.fromPoints(line, line), throwsArgumentError);
  });

  test('gravity up: phone upright in portrait, sensor turned 90°', () {
    final u = upInCamera([0, 9.81, 0], 90);
    expect(u.x, closeTo(-1, 1e-9)); // up is the raw image's left edge
    expect(u.y.abs() + u.z.abs(), closeTo(0, 1e-9));
    final flat = upInCamera([0, 0, 9.81], 90); // lying screen up: camera looks down
    expect(flat.z, closeTo(-1, 1e-9));
  });

  test('marker centre from its corners alone', () {
    final c = markerCentre(flatAt(const Pt(0.2, 0.4), z: 0.1), markerSideM, FakeCamera.k)!;
    final d = const V3(0.2, 0.4, 0.1) - camera.pos;
    expect(c.x, closeTo(d.dot(camera.xc), 1e-6));
    expect(c.y, closeTo(d.dot(camera.yc), 1e-6));
    expect(c.z, closeTo(d.dot(camera.zc), 1e-6));
  });

  test('1 m forward: vertical front marker measures 1 m forward', () {
    final run = startedRun();
    expect(run.calibrated, isTrue);
    drive(run, 500, const Pt(0, 0), const Pt(0, 1), 0, 0);
    final s = run.track.summary()!;
    expect(s.distanceM, closeTo(1.0, 1e-3));
    expect(s.forwardM, closeTo(1.0, 1e-3));
    expect(s.headingChangeDeg, closeTo(0, 0.1));
    expect(s.direction, Direction.forward);
  });

  test('backward is detected relative to robot heading', () {
    final run = startedRun();
    drive(run, 500, const Pt(0, 0), const Pt(0, -0.9), 0, 0);
    final s = run.track.summary()!;
    expect(s.forwardM, closeTo(-0.9, 1e-3));
    expect(s.direction, Direction.backward);
  });

  test('90° left turn in place', () {
    final run = startedRun();
    drive(run, 500, const Pt(0, 0), const Pt(0, 0), 0, pi / 2);
    final s = run.track.summary()!;
    expect(s.headingChangeDeg, closeTo(90, 0.1));
    expect(s.distanceM, closeTo(0, 1e-3));
    expect(s.direction, Direction.left);
  });

  test('90° right turn in place, camera on the right', () {
    final run = startedRun(cam: rightCamera);
    drive(run, 500, const Pt(0, 0), const Pt(0, 0), 0, -pi / 2, cam: rightCamera);
    final s = run.track.summary()!;
    expect(s.headingChangeDeg, closeTo(-90, 0.1));
    expect(s.direction, Direction.right);
  });

  test('wrong sensor orientation falls back to one that fits', () {
    final wrong = V3(camera.up.y, -camera.up.x, camera.up.z); // turned 90°
    final run = CameraRun(camera: CameraModel(FakeCamera.k, [wrong, camera.up]));
    for (var i = 0; i < 5; i++) {
      run.add(ms(i * 100), robot: markerAt(const Pt(0, 0), 0));
    }
    expect(run.calibrated, isTrue);
    drive(run, 500, const Pt(0, 0), const Pt(0, 1), 0, 0);
    expect(run.track.summary()!.distanceM, closeTo(1.0, 1e-3));
  });

  test('a flat marker is not taken for the vertical robot marker', () {
    final run = CameraRun(camera: camera.model);
    for (var i = 0; i < 5; i++) {
      run.add(ms(i * 100), robot: flatAt(const Pt(0, 0)));
    }
    expect(run.calibrated, isFalse);
  });

  test('heading unwraps across ±180°', () {
    final track = Track();
    for (var i = 0; i <= 24; i++) {
      track.add(Pose(ms(i * 200), const Pt(0, 0), _wrapPi(-i * pi / 12)));
    }
    expect(track.summary()!.headingChangeDeg, closeTo(-360, 1e-6));
  });

  test('live state: moving, turning, static, recovery', () {
    final moving = Track();
    for (var i = 0; i <= 10; i++) {
      moving.add(Pose(ms(i * 100), Pt(0, i * 0.02), 0));
    }
    expect(moving.live().state, MotionState.moving);
    expect(moving.live().direction, Direction.forward);

    final turning = Track();
    for (var i = 0; i <= 10; i++) {
      turning.add(Pose(ms(i * 100), const Pt(0, 0), -i * 0.1));
    }
    expect(turning.live().state, MotionState.turning);
    expect(turning.live().direction, Direction.right);

    final still = Track();
    for (var i = 0; i <= 10; i++) {
      still.add(Pose(ms(i * 100), const Pt(0, 0), 0));
    }
    expect(still.live().state, MotionState.staticBalance);
    expect(still.live(tiltDeg: 8).state, MotionState.recovery);
  });

  test('guidance turn task is judged by angle, not distance', () {
    Measurement m(double turn, Direction d) => Measurement(
      durationS: 5,
      maxAbsTiltDeg: 1,
      faultSeen: false,
      linkGapsS: const [],
      distanceM: 0,
      headingChangeDeg: turn,
      direction: d,
      boxOnBoard: true,
    );
    // Reaction time is checked separately (steps_and_reaction_test.dart).
    expect(
      evaluate(
        TestTask.robotGuidance,
        m(85, Direction.left),
        expected: Direction.left,
      ).checks.where((c) => c.name != 'reaction time').every((c) => c.passed),
      isTrue,
    );
    expect(
      evaluate(
        TestTask.robotGuidance,
        m(30, Direction.left),
        expected: Direction.left,
      ).passed,
      isFalse,
    );
  });
}

double _wrapPi(double a) => atan2(sin(a), cos(a));

void cameraRunTests() {
  group('CameraRun', () {
    test('calibrates after 5 frames then tracks', () {
      final run = CameraRun(camera: camera.model);
      for (var i = 0; i < 5; i++) {
        run.add(ms(i * 100), robot: markerAt(const Pt(0, 0), 0));
      }
      expect(run.calibrated, isTrue);
      expect(run.track.poses, isEmpty);
      run.add(ms(600), robot: markerAt(const Pt(0, 0), 0));
      run.add(ms(2600), robot: markerAt(const Pt(0, 1), 0));
      expect(run.track.summary()!.distanceM, closeTo(1, 1e-3));
    });

    test('box on board only when seen near the robot recently', () {
      expect(CameraRun(camera: camera.model).boxOnBoard(), isNull);
      final run = startedRun();
      run.add(
        ms(600),
        robot: markerAt(const Pt(0, 0), 0),
        box: flatAt(const Pt(0, -0.05), z: 0.30),
      );
      expect(run.boxOnBoard(), isTrue);

      // Box seen again but 0.6 m away on the floor: it fell off.
      run.add(
        ms(3000),
        robot: markerAt(const Pt(0, 0), 0),
        box: flatAt(const Pt(0.6, 0), z: 0.05),
      );
      expect(run.boxOnBoard(), isFalse);
    });
  });
}
