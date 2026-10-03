// Automatic pass/fail decision, R-D-8. Pure logic: no I/O, no Flutter.

import 'telemetry.dart';

enum TestTask { staticBalance, robotGuidance, charging, integrated }

const taskLabels = {
  TestTask.staticBalance: 'Static Balance',
  TestTask.robotGuidance: 'Robot Guidance',
  TestTask.charging: 'Charging',
  TestTask.integrated: 'Integrated Task',
};

enum Direction { forward, backward, left, right }

// Spec v14 §5.2 and §8.
const staticBalanceSeconds = 30.0;
const durationToleranceSeconds = 2.0;
const guidanceMinMetres = 0.8;
const guidanceMaxMetres = 1.2;
const chargeStartLimitSeconds = 5.0;
const maxLinkGapSeconds = 2.0;
// ponytail: spec only says "about 90°"; tolerance is a guess until the advisors answer (requirements.md Q2).
const turnTargetDeg = 90.0;
const turnToleranceDeg = 30.0;
// ponytail: fixed fall threshold; replace with the robot's own FAULT once firmware reports it reliably.
const fallTiltDeg = 45.0;

/// Values captured during one run. Camera-derived fields are null when the
/// marker was not tracked; the evaluator then fails the check that needs them
/// instead of guessing.
class Measurement {
  final double durationS;
  final double maxAbsTiltDeg;
  final bool faultSeen;
  final List<double> linkGapsS;

  /// Seconds from mode == docked to charging == true; null if never both.
  final double? chargeStartS;
  final double? distanceM;
  final double? headingChangeDeg;
  final Direction? direction;
  final bool? boxOnBoard;

  const Measurement({
    required this.durationS,
    required this.maxAbsTiltDeg,
    required this.faultSeen,
    required this.linkGapsS,
    this.chargeStartS,
    this.distanceM,
    this.headingChangeDeg,
    this.direction,
    this.boxOnBoard,
  });

  Map<String, dynamic> toJson() => {
    'duration_s': durationS,
    'max_abs_tilt_deg': maxAbsTiltDeg,
    'fault_seen': faultSeen,
    'link_gaps_s': linkGapsS,
    'charge_start_s': chargeStartS,
    'distance_m': distanceM,
    'heading_change_deg': headingChangeDeg,
    'direction': direction?.name,
    'box_on_board': boxOnBoard,
  };
}

class Check {
  final String name;
  final bool passed;
  final String detail;
  const Check(this.name, this.passed, this.detail);

  Map<String, dynamic> toJson() => {
    'name': name,
    'passed': passed,
    'detail': detail,
  };
}

class Verdict {
  final List<Check> checks;
  const Verdict(this.checks);
  bool get passed => checks.every((c) => c.passed);
}

Verdict evaluate(TestTask task, Measurement m, {Direction? expected}) {
  final checks = <Check>[_link(m), _balanced(m)];
  switch (task) {
    case TestTask.staticBalance:
      checks.add(
        Check(
          'duration',
          m.durationS >= staticBalanceSeconds - durationToleranceSeconds,
          '${m.durationS.toStringAsFixed(1)} s, need $staticBalanceSeconds s ±$durationToleranceSeconds',
        ),
      );
    case TestTask.robotGuidance:
      final turn = expected == Direction.left || expected == Direction.right;
      checks
        ..add(turn ? _turn(m) : _distance(m))
        ..add(_direction(m, expected));
    case TestTask.charging:
      checks.add(_chargeStart(m));
    case TestTask.integrated:
      checks
        ..add(_box(m))
        ..add(_chargeStart(m));
  }
  return Verdict(checks);
}

Check _link(Measurement m) {
  final worst = m.linkGapsS.fold<double>(0, (a, b) => b > a ? b : a);
  return Check(
    'telemetry link',
    worst <= maxLinkGapSeconds,
    'longest gap ${worst.toStringAsFixed(1)} s, limit $maxLinkGapSeconds s',
  );
}

Check _balanced(Measurement m) {
  final ok = !m.faultSeen && m.maxAbsTiltDeg < fallTiltDeg;
  return Check(
    'balance kept',
    ok,
    'max |tilt| ${m.maxAbsTiltDeg.toStringAsFixed(1)}°${m.faultSeen ? ', robot reported FAULT' : ''}',
  );
}

Check _distance(Measurement m) {
  final d = m.distanceM;
  if (d == null) return const Check('distance', false, 'no camera measurement');
  return Check(
    'distance',
    d >= guidanceMinMetres && d <= guidanceMaxMetres,
    '${d.toStringAsFixed(2)} m, need $guidanceMinMetres-$guidanceMaxMetres m',
  );
}

Check _turn(Measurement m) {
  final a = m.headingChangeDeg;
  if (a == null) {
    return const Check('turn angle', false, 'no camera measurement');
  }
  return Check(
    'turn angle',
    (a.abs() - turnTargetDeg).abs() <= turnToleranceDeg,
    '${a.abs().toStringAsFixed(0)}°, need $turnTargetDeg° ±$turnToleranceDeg',
  );
}

Check _direction(Measurement m, Direction? expected) {
  if (expected == null) {
    return const Check('direction', false, 'no expected direction selected');
  }
  if (m.direction == null) {
    return const Check('direction', false, 'no camera measurement');
  }
  return Check(
    'direction',
    m.direction == expected,
    'saw ${m.direction!.name}, expected ${expected.name}',
  );
}

Check _chargeStart(Measurement m) {
  final s = m.chargeStartS;
  if (s == null) {
    return const Check('charging start', false, 'never docked and charging');
  }
  return Check(
    'charging start',
    s <= chargeStartLimitSeconds,
    '${s.toStringAsFixed(1)} s after docking, limit $chargeStartLimitSeconds s',
  );
}

Check _box(Measurement m) {
  final b = m.boxOnBoard;
  if (b == null) {
    return const Check('box delivered', false, 'no load measurement');
  }
  return Check('box delivered', b, b ? 'box on robot at end' : 'box lost');
}

const autoStopStillSeconds = 3.0; // C1.2/C1.3: "stop for 3 s"
const autoStopMovedMetres = 0.3;
const autoStopTurnedDeg = 45.0;
const taskTimeLimit = Duration(minutes: 2);

/// Returns why the run should end now, or null to keep going (R-D-7).
/// [moved]: the robot has travelled or turned enough to count as a motion.
String? autoStopReason(
  TestTask task, {
  required Duration elapsed,
  required Measurement m,
  required bool moved,
  required Duration stillFor,
}) {
  if (elapsed >= taskTimeLimit) return 'time limit';
  switch (task) {
    case TestTask.staticBalance:
      final need = Duration(
        milliseconds: (staticBalanceSeconds * 1000).round(),
      );
      if (elapsed >= need + const Duration(seconds: 1)) return '30 s reached';
    case TestTask.robotGuidance:
      final still = stillFor.inMilliseconds / 1000 >= autoStopStillSeconds;
      if (moved && still) return 'robot stopped';
    case TestTask.charging:
    case TestTask.integrated:
      if (m.chargeStartS != null) return 'charging started';
  }
  return null;
}

/// Builds a [Measurement] from the telemetry log of one run.
Measurement measure({
  required DateTime start,
  required DateTime end,
  required List<Telemetry> log,
  double? distanceM,
  double? headingChangeDeg,
  Direction? direction,
  bool? boxOnBoard,
}) {
  final gaps = <double>[];
  var prev = start;
  var maxTilt = 0.0;
  var fault = false;
  DateTime? dockedAt;
  double? chargeStart;

  for (final t in log) {
    gaps.add(_secs(t.receivedAt.difference(prev)));
    prev = t.receivedAt;
    if (t.tiltDeg.abs() > maxTilt) maxTilt = t.tiltDeg.abs();
    if (t.mode == RobotMode.fault) fault = true;
    if (t.mode == RobotMode.docked) {
      dockedAt ??= t.receivedAt;
      if (t.charging && chargeStart == null) {
        chargeStart = _secs(t.receivedAt.difference(dockedAt));
      }
    } else {
      // Left the dock before charging started: the 5 s clock restarts on next dock.
      if (chargeStart == null) dockedAt = null;
    }
  }
  gaps.add(_secs(end.difference(prev)));

  return Measurement(
    durationS: _secs(end.difference(start)),
    maxAbsTiltDeg: maxTilt,
    faultSeen: fault,
    linkGapsS: gaps.where((g) => g > maxLinkGapSeconds).toList(),
    chargeStartS: chargeStart,
    distanceM: distanceM,
    headingChangeDeg: headingChangeDeg,
    direction: direction,
    boxOnBoard: boxOnBoard,
  );
}

double _secs(Duration d) => d.inMicroseconds / 1e6;
