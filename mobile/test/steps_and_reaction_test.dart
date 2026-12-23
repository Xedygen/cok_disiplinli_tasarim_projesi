// Integrated task steps (C5) and glove reaction time (R-B-4).

import 'dart:math';

import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/telemetry.dart';
import 'package:cdtp_monitor/tracking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'tracking_test.dart' show camera, flatAt, markerAt, ms;

/// One leg of a scripted run: move to [to] with [heading] over [s] seconds.
typedef Leg = ({double s, Pt to, double heading, bool box, bool station});

Leg leg(double s, Pt to, double headingDeg, {bool box = true, bool station = false}) =>
    (s: s, to: to, heading: headingDeg * pi / 180, box: box, station: station);

const stationAt = Pt(-0.6, 1.25);

/// Feeds 10 frames/s into a CameraRun started at t = 0.
CameraRun play(List<Leg> legs) {
  final run = CameraRun(camera: camera.model, startT: Duration.zero);
  var p = const Pt(0, 0);
  var h = 0.0;
  var t = 0;
  for (final l in legs) {
    final n = (l.s * 10).round();
    for (var k = 1; k <= n; k++) {
      final f = k / n;
      final q = p + (l.to - p) * f;
      final a = h + (l.heading - h) * f;
      t += 100;
      run.add(
        ms(t),
        robot: markerAt(q, a),
        box: l.box ? flatAt(q + Pt(sin(a), -cos(a)) * 0.05, z: 0.30) : null,
        station: l.station ? flatAt(stationAt, z: 0.12) : null,
      );
    }
    p = l.to;
    h = l.heading;
  }
  return run;
}

/// Start → wait → 0.6 m forward → turn left → 0.6 m → wait at target → station.
List<Leg> integrated({double wait = 6, double turn = 90, double hold = 6, bool dropBox = false}) {
  final a = turn * pi / 180;
  final target = Pt(-sin(a) * 0.6, 0.6 + cos(a) * 0.6);
  return [
    leg(wait, const Pt(0, 0), 0),
    leg(2.4, const Pt(0, 0.6), 0),
    leg(1.5, const Pt(0, 0.6), turn),
    leg(2.4, target, turn),
    leg(hold, target, turn, box: !dropBox),
    leg(3, stationAt - const Pt(0, 0.15), 0, station: true),
    leg(4, stationAt - const Pt(0, 0.15), 0, station: true),
  ];
}

Check check(IntegratedSteps? s, String name) {
  final m = Measurement(
    durationS: 30,
    maxAbsTiltDeg: 2,
    faultSeen: false,
    linkGapsS: const [],
    steps: s,
  );
  return evaluate(TestTask.integrated, m).checks.firstWhere((c) => c.name == name);
}

Telemetry glove(double s, int cmd) => Telemetry(
  robotMs: (s * 1000).round(),
  tiltDeg: 1,
  charging: false,
  batteryPct: 80,
  mode: RobotMode.balancing,
  lastCmd: cmd,
  gloveCmd: cmd,
  receivedAt: DateTime(2026, 12, 23).add(Duration(milliseconds: (s * 1000).round())),
);

void main() {
  group('integrated steps', () {
    test('a correct run passes start wait, target and target wait', () {
      final s = play(integrated()).integratedSteps()!;
      expect(s.startHoldS, closeTo(6, 0.3));
      expect(s.targetDistanceM, closeTo(0.85, 0.01));
      expect(s.targetTurnDeg, closeTo(90, 1));
      expect(s.targetHoldS, greaterThan(5));
      expect(s.targetBoxOk, isTrue);
      for (final n in ['start wait', 'target reached', 'target wait']) {
        expect(check(s, n).passed, isTrue, reason: n);
      }
    });

    test('leaving too early fails the start wait', () {
      final s = play(integrated(wait: 1.5)).integratedSteps();
      expect(check(s, 'start wait').passed, isFalse);
    });

    test('no turn fails target reached', () {
      final s = play(integrated(turn: 0)).integratedSteps();
      expect(check(s, 'target reached').passed, isFalse);
    });

    test('short stop at the target fails, docking does not count as the target', () {
      final s = play(integrated(hold: 1.5)).integratedSteps();
      expect(check(s, 'target wait').passed, isFalse);
    });

    test('box off the robot during the wait fails', () {
      final legs = integrated();
      final run = play(legs.sublist(0, 4));
      final target = legs[3].to;
      for (var k = 1; k <= 60; k++) {
        run.add(
          ms(12300 + k * 100),
          robot: markerAt(target, pi / 2),
          box: flatAt(target + const Pt(0.6, 0), z: 0.05),
        );
      }
      expect(check(run.integratedSteps(), 'target wait').passed, isFalse);
    });

    test('no camera data fails instead of passing', () {
      expect(check(null, 'integrated steps').passed, isFalse);
    });
  });

  group('reaction time', () {
    final start = DateTime(2026, 12, 23);
    DateTime at(double s) => start.add(Duration(milliseconds: (s * 1000).round()));
    final log = [glove(0.2, 0), glove(0.4, 0), glove(2.0, 1), glove(2.2, 1)];

    Measurement m(DateTime? Function(DateTime)? moved) => measure(
      start: start,
      end: at(10),
      log: log,
      distanceM: 0.5,
      direction: Direction.forward,
      firstMotionAfter: moved,
    );

    Check reaction(Measurement x) => evaluate(
      TestTask.robotGuidance,
      x,
      expected: Direction.forward,
    ).checks.firstWhere((c) => c.name == 'reaction time');

    test('measured from the command to the first motion', () {
      final x = m((_) => at(2.9));
      expect(x.reactionS, closeTo(0.9, 1e-6));
      expect(x.reactionCmd, 'FORWARD');
      expect(reaction(x).passed, isTrue);
    });

    test('slow response fails', () {
      expect(reaction(m((_) => at(4.5))).passed, isFalse);
    });

    test('command but no motion fails with that reason', () {
      final c = reaction(m((_) => null));
      expect(c.passed, isFalse);
      expect(c.detail, contains('no motion'));
    });

    test('no new command fails', () {
      final x = measure(start: start, end: at(10), log: [glove(1, 1), glove(2, 1)]);
      expect(x.reactionS, isNull);
      expect(reaction(x).passed, isFalse);
    });
  });

  test('CameraRun.firstMotionAfter ignores sway, finds the move', () {
    final run = play([
      leg(2, const Pt(0, 0.02), 0),
      leg(1, const Pt(0, 0), 0),
      leg(2, const Pt(0, 0.5), 0),
    ]);
    final t = run.firstMotionAfter(ms(500))!;
    expect(t, greaterThan(ms(3000)));
    expect(t, lessThan(ms(3600)));
  });
}
