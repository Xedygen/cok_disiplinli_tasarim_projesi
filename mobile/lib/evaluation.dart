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
// R-D-6 docked posture: the robot leans onto the pins, then the motors stop. ponytail: 20° is a guess, measure the
// real resting tilt on the station and tighten it.
const dockedTiltMaxDeg = 20.0;
// battery_pct may dip a little on contact; a real fall while "charging" means it is not charging.
const batteryDropMaxPct = 3;

/// Values captured during one run. Camera-derived fields are null when the
/// marker was not tracked; the evaluator then fails the check that needs them
/// instead of guessing.
class Measurement {
  final double durationS;

  /// Seconds from start until the robot fell or reported FAULT; null = never.
  final double? fallS;
  final double maxAbsTiltDeg;
  final bool faultSeen;

  /// Telemetry gaps over 2 s: length, and seconds after start when each began.
  final List<double> linkGapsS;
  final List<double> linkGapAtS;

  /// Seconds from mode == docked to charging == true; null if never both.
  final double? chargeStartS;

  /// Tilt when charging started, and battery_pct lost between docking and the end.
  final double? dockedTiltDeg;
  final int? batteryDropPct;

  /// Camera: robot marker next to the station marker at the end (R-D-6).
  final bool? atStation;

  /// Camera: final position relative to the start pose, metres.
  final double? finalForwardM, finalRightM;
  final double? distanceM;
  final double? headingChangeDeg;
  final Direction? direction;
  final bool? boxOnBoard;

  const Measurement({
    required this.durationS,
    required this.maxAbsTiltDeg,
    required this.faultSeen,
    required this.linkGapsS,
    this.linkGapAtS = const [],
    this.fallS,
    this.chargeStartS,
    this.dockedTiltDeg,
    this.batteryDropPct,
    this.atStation,
    this.finalForwardM,
    this.finalRightM,
    this.distanceM,
    this.headingChangeDeg,
    this.direction,
    this.boxOnBoard,
  });

  /// Field names follow L4 in docs/interfaces.md.
  Map<String, dynamic> toJson() => {
    'duration_s': durationS,
    'fall_s': fallS,
    'max_abs_tilt_deg': maxAbsTiltDeg,
    'fault_seen': faultSeen,
    'link_gaps': [
      for (var i = 0; i < linkGapsS.length; i++)
        {
          'at_s': i < linkGapAtS.length ? linkGapAtS[i] : null,
          'gap_s': linkGapsS[i],
        },
    ],
    'charging_detected_s': chargeStartS,
    'docked_tilt_deg': dockedTiltDeg,
    'battery_drop_pct': batteryDropPct,
    'distance_m': distanceM,
    'heading_change_deg': headingChangeDeg,
    'direction': direction?.name,
    'final_position': {
      'forward_m': finalForwardM,
      'right_m': finalRightM,
      'at_station': atStation,
    },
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
      final up = m.fallS ?? m.durationS;
      checks.add(
        Check(
          'duration',
          up >= staticBalanceSeconds - durationToleranceSeconds,
          '${up.toStringAsFixed(1)} s upright, need $staticBalanceSeconds s ±$durationToleranceSeconds',
        ),
      );
    case TestTask.robotGuidance:
      final turn = expected == Direction.left || expected == Direction.right;
      checks
        ..add(turn ? _turn(m) : _distance(m))
        ..add(_direction(m, expected));
    case TestTask.charging:
      checks
        ..add(_chargeStart(m))
        ..add(_docked(m));
    case TestTask.integrated:
      checks
        ..add(_box(m))
        ..add(_chargeStart(m))
        ..add(_docked(m));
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

/// R-D-6: docked = camera puts the robot at the station, docked posture,
/// charging reported, and the battery not falling meanwhile.
Check _docked(Measurement m) {
  const name = 'docked at station';
  final at = m.atStation, tilt = m.dockedTiltDeg;
  if (at == null) return const Check(name, false, 'station marker not seen');
  if (tilt == null) {
    return const Check(name, false, 'never docked and charging');
  }
  final drop = m.batteryDropPct ?? 0;
  final posture = tilt.abs() <= dockedTiltMaxDeg;
  final battery = drop <= batteryDropMaxPct;
  return Check(
    name,
    at && posture && battery,
    '${at ? 'at' : 'NOT at'} station, tilt ${tilt.toStringAsFixed(1)}° '
    '(max $dockedTiltMaxDeg), battery ${drop > 0 ? '-$drop' : '+${-drop}'} %',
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
  bool? atStation,
  double? finalForwardM,
  double? finalRightM,
}) {
  final gaps = <double>[], gapAt = <double>[];
  var prev = start;
  var maxTilt = 0.0;
  var fault = false;
  double? fall;
  DateTime? dockedAt;
  int? dockBattery;
  double? chargeStart, dockedTilt;

  void gap(DateTime from, DateTime to) {
    final g = _secs(to.difference(from));
    if (g > maxLinkGapSeconds) {
      gaps.add(g);
      gapAt.add(_secs(from.difference(start)));
    }
  }

  for (final t in log) {
    gap(prev, t.receivedAt);
    prev = t.receivedAt;
    if (t.tiltDeg.abs() > maxTilt) maxTilt = t.tiltDeg.abs();
    if (t.mode == RobotMode.fault) fault = true;
    if (fall == null &&
        (t.mode == RobotMode.fault || t.tiltDeg.abs() >= fallTiltDeg)) {
      fall = _secs(t.receivedAt.difference(start));
    }
    if (t.mode == RobotMode.docked) {
      if (dockedAt == null) {
        dockedAt = t.receivedAt;
        dockBattery = t.batteryPct;
      }
      if (t.charging && chargeStart == null) {
        chargeStart = _secs(t.receivedAt.difference(dockedAt));
        dockedTilt = t.tiltDeg;
      }
    } else {
      // Left the dock before charging started: the 5 s clock restarts on next dock.
      if (chargeStart == null) dockedAt = null;
    }
  }
  gap(prev, end);

  return Measurement(
    durationS: _secs(end.difference(start)),
    fallS: fall,
    maxAbsTiltDeg: maxTilt,
    faultSeen: fault,
    linkGapsS: gaps,
    linkGapAtS: gapAt,
    chargeStartS: chargeStart,
    dockedTiltDeg: dockedTilt,
    batteryDropPct: chargeStart == null || dockBattery == null
        ? null
        : dockBattery - log.last.batteryPct,
    atStation: atStation,
    finalForwardM: finalForwardM,
    finalRightM: finalRightM,
    distanceM: distanceM,
    headingChangeDeg: headingChangeDeg,
    direction: direction,
    boxOnBoard: boxOnBoard,
  );
}

double _secs(Duration d) => d.inMicroseconds / 1e6;
