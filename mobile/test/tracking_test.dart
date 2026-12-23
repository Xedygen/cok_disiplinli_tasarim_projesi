import 'dart:math';

import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/tracking.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake camera: plane metres → pixels through a fixed oblique projection,
/// so tests exercise the real homography rather than a scale factor.
final camera = Homography([420, 60, 640, 15, -260, 600, 0.02, 0.35, 1]);

/// Corners of a [side] marker at [c] facing [heading] (0 = +y, left positive).
Corners markerAt(Pt c, double heading, {double side = 0.1}) {
  final s = side / 2;
  final f = Pt(-sin(heading), cos(heading)); // front
  final r = Pt(cos(heading), sin(heading)); // right
  return [
    c + f * s - r * s, // top-left
    c + f * s + r * s, // top-right
    c - f * s + r * s, // bottom-right
    c - f * s - r * s, // bottom-left
  ].map(camera.apply).toList();
}

Duration ms(int v) => Duration(milliseconds: v);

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

  test('1 m forward through an oblique camera measures 1 m forward', () {
    final h = calibrate(markerAt(const Pt(0, 0), 0), 0.1);
    final track = Track();
    for (var i = 0; i <= 20; i++) {
      track.add(poseOf(ms(i * 100), markerAt(Pt(0, i * 0.05), 0), h));
    }
    final s = track.summary()!;
    expect(s.distanceM, closeTo(1.0, 1e-6));
    expect(s.direction, Direction.forward);
    expect(s.headingChangeDeg, closeTo(0, 1e-6));
  });

  test('backward is detected relative to robot heading', () {
    final h = calibrate(markerAt(const Pt(0, 0), 0), 0.1);
    final track = Track()
      ..add(poseOf(ms(0), markerAt(const Pt(0, 0), 0), h))
      ..add(poseOf(ms(2000), markerAt(const Pt(0, -0.9), 0), h));
    expect(track.summary()!.direction, Direction.backward);
  });

  test('90° left turn in place', () {
    final h = calibrate(markerAt(const Pt(0, 0), 0), 0.1);
    final track = Track();
    for (var i = 0; i <= 10; i++) {
      track.add(poseOf(ms(i * 200), markerAt(const Pt(0, 0), i * pi / 20), h));
    }
    final s = track.summary()!;
    expect(s.headingChangeDeg, closeTo(90, 1e-6));
    expect(s.direction, Direction.left);
  });

  test('heading unwraps across ±180°', () {
    final h = calibrate(markerAt(const Pt(0, 0), 0), 0.1);
    final track = Track();
    for (var i = 0; i <= 24; i++) {
      track.add(poseOf(ms(i * 200), markerAt(const Pt(0, 0), -i * pi / 12), h));
    }
    expect(track.summary()!.headingChangeDeg, closeTo(-360, 1e-6));
  });

  test('live state: moving, turning, static, recovery', () {
    final h = calibrate(markerAt(const Pt(0, 0), 0), 0.1);
    final moving = Track();
    for (var i = 0; i <= 10; i++) {
      moving.add(poseOf(ms(i * 100), markerAt(Pt(0, i * 0.02), 0), h));
    }
    expect(moving.live().state, MotionState.moving);
    expect(moving.live().direction, Direction.forward);

    final turning = Track();
    for (var i = 0; i <= 10; i++) {
      turning.add(poseOf(ms(i * 100), markerAt(const Pt(0, 0), -i * 0.1), h));
    }
    expect(turning.live().state, MotionState.turning);
    expect(turning.live().direction, Direction.right);

    final still = Track();
    for (var i = 0; i <= 10; i++) {
      still.add(poseOf(ms(i * 100), markerAt(const Pt(0, 0), 0), h));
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

void cameraRunTests() {
  group('CameraRun', () {
    test('calibrates after 5 frames then tracks', () {
      final run = CameraRun();
      for (var i = 0; i < 5; i++) {
        run.add(ms(i * 100), robot: markerAt(const Pt(0, 0), 0));
      }
      expect(run.calibrated, isTrue);
      expect(run.track.poses, isEmpty);
      run.add(ms(600), robot: markerAt(const Pt(0, 0), 0));
      run.add(ms(2600), robot: markerAt(const Pt(0, 1), 0));
      expect(run.track.summary()!.distanceM, closeTo(1, 1e-6));
    });

    test('box on board only when seen near the robot recently', () {
      final run = CameraRun();
      expect(run.boxOnBoard(), isNull);
      for (var i = 0; i < 5; i++) {
        run.add(ms(i * 100), robot: markerAt(const Pt(0, 0), 0));
      }
      run.add(
        ms(600),
        robot: markerAt(const Pt(0, 0), 0),
        box: markerAt(const Pt(0.05, 0), 0, side: 0.1),
      );
      expect(run.boxOnBoard(), isTrue);

      // Box seen again but 0.6 m away: it fell off.
      run.add(
        ms(3000),
        robot: markerAt(const Pt(0, 0), 0),
        box: markerAt(const Pt(0.6, 0), 0),
      );
      expect(run.boxOnBoard(), isFalse);
    });
  });
}
