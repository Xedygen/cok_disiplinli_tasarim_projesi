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
// C5 sequence (spec §5.3): wait 5 s with the box, about 1 m with a direction change, wait 5 s at the target.
// The waits get the same ±2 s as every other duration (R-D-8).
const integratedWaitSeconds = 5.0;
const integratedMinTurnDeg = 45.0;
// R-B-4: physical response within 2 s of the glove command.
const reactionLimitSeconds = 2.0;

/// Integrated task steps seen by the camera (C5). Distances and turns are
/// relative to the start pose. Target fields are null when the robot never
/// stopped after moving.
class IntegratedSteps {
  /// Seconds the robot stood still from Start Test until it first moved.
  final double startHoldS;
  final double? targetDistanceM, targetTurnDeg, targetHoldS;

  /// Box seen on the robot, and never seen off it, during the target wait.
  final bool? targetBoxOk;

  const IntegratedSteps({
    required this.startHoldS,
    this.targetDistanceM,
    this.targetTurnDeg,
    this.targetHoldS,
    this.targetBoxOk,
  });

  Map<String, dynamic> toJson() => {
    'start_hold_s': startHoldS,
    'target_distance_m': targetDistanceM,
    'target_turn_deg': targetTurnDeg,
    'target_hold_s': targetHoldS,
    'target_box_ok': targetBoxOk,
  };
}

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

  /// Integrated task only: the C5 steps before docking.
  final IntegratedSteps? steps;

  /// Seconds from the glove command reaching the robot to the camera seeing
  /// motion (R-B-4); null when no new glove command was seen in the run.
  final double? reactionS;

  /// The first new glove command of the run, as an L1 name.
  final String? reactionCmd;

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
    this.steps,
    this.reactionS,
    this.reactionCmd,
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
    'integrated_steps': steps?.toJson(),
    'reaction_s': reactionS,
    'reaction_cmd': reactionCmd,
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
  // R-E-1: the box rides in every test and a dropped box fails it (R-D-8 load condition).
  final checks = <Check>[_link(m), _balanced(m), _box(m)];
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
        ..add(_direction(m, expected))
        ..add(_reaction(m));
    case TestTask.charging:
      checks
        ..add(_chargeStart(m))
        ..add(_docked(m));
    case TestTask.integrated:
      checks
        ..addAll(_steps(m))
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

/// R-B-4. The camera needs a few cm of motion to see it start, so this is a
/// little longer than the true reaction.
Check _reaction(Measurement m) {
  final r = m.reactionS;
  if (r == null && m.reactionCmd != null) {
    return Check('reaction time', false, 'no motion after ${m.reactionCmd}');
  }
  if (r == null) {
    return const Check(
      'reaction time',
      false,
      'no new glove command seen; send STOP before Start Test, then the command',
    );
  }
  return Check(
    'reaction time',
    r <= reactionLimitSeconds,
    '${r.toStringAsFixed(1)} s after ${m.reactionCmd}, limit $reactionLimitSeconds s',
  );
}

/// C5 steps 1-3: wait with the box, drive about 1 m with a turn, wait at the target.
List<Check> _steps(Measurement m) {
  final s = m.steps;
  if (s == null) {
    return const [Check('integrated steps', false, 'no camera measurement')];
  }
  const minWait = integratedWaitSeconds - durationToleranceSeconds;
  final d = s.targetDistanceM, turn = s.targetTurnDeg, hold = s.targetHoldS;
  final reached =
      d != null &&
      turn != null &&
      d >= guidanceMinMetres &&
      d <= guidanceMaxMetres &&
      turn.abs() >= integratedMinTurnDeg;
  return [
    Check(
      'start wait',
      s.startHoldS >= minWait,
      '${s.startHoldS.toStringAsFixed(1)} s still before moving, need $integratedWaitSeconds s ±$durationToleranceSeconds',
    ),
    Check(
      'target reached',
      reached,
      d == null || turn == null
          ? 'robot never stopped after moving'
          : '${d.toStringAsFixed(2)} m, turned ${turn.abs().toStringAsFixed(0)}°; '
                'need $guidanceMinMetres-$guidanceMaxMetres m and ≥ $integratedMinTurnDeg°',
    ),
    Check(
      'target wait',
      hold != null && hold >= minWait && s.targetBoxOk == true,
      hold == null
          ? 'no stop at the target'
          : '${hold.toStringAsFixed(1)} s at target, need $integratedWaitSeconds s ±$durationToleranceSeconds; '
                'box ${switch (s.targetBoxOk) {
                  true => 'on robot',
                  false => 'seen off robot',
                  null => 'not seen',
                }}',
    ),
  ];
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
  IntegratedSteps? steps,
  /// Camera: when the robot first moved at or after the given time.
  DateTime? Function(DateTime from)? firstMotionAfter,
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

  // R-B-4: first change of glove_cmd to a motion command during the run.
  // glove_cmd only holds the last command, so a repeat of the same command is
  // invisible; the operator sends STOP before Start Test.
  DateTime? cmdAt;
  String? cmdName;
  int? before;
  for (final t in log) {
    final g = t.gloveCmd;
    if (g == null) continue;
    if (before != null && g != before && g >= 1 && g <= 4) {
      cmdAt = t.receivedAt;
      cmdName = gloveCmdName(g);
      break;
    }
    before = g;
  }
  double? reaction;
  if (cmdAt != null && firstMotionAfter != null) {
    // Telemetry is 5 Hz, so the command can reach the phone up to one packet
    // after the robot already started moving.
    final moved = firstMotionAfter(cmdAt.subtract(const Duration(milliseconds: 300)));
    if (moved != null) {
      final r = _secs(moved.difference(cmdAt));
      reaction = r < 0 ? 0 : r;
    }
  }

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
    steps: steps,
    reactionS: reaction,
    reactionCmd: cmdName,
  );
}

double _secs(Duration d) => d.inMicroseconds / 1e6;
