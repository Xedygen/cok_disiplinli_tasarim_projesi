// Camera tracking math, R-D-5. Pure Dart: no camera, no OpenCV, so it is testable.
//
// The robot marker lies flat on top of the robot (see docs/interfaces.md, L5).
// Its four corners in the first frames, together with the known side length,
// give a homography from image pixels to metres on the plane the marker moves
// in. The robot stays upright, so that plane stays at the same height for the
// whole run and the same homography measures every later position.
// ponytail: one small marker extrapolated to ~1 m loses accuracy at the edges;
// average more frames or use a larger marker if measured 1 m is off by >10 %.

import 'dart:math';

import 'evaluation.dart';

class Pt {
  final double x, y;
  const Pt(this.x, this.y);
  Pt operator -(Pt o) => Pt(x - o.x, y - o.y);
  Pt operator +(Pt o) => Pt(x + o.x, y + o.y);
  Pt operator *(double k) => Pt(x * k, y * k);
  double get len => sqrt(x * x + y * y);
}

/// 3x3 projective transform with h33 = 1.
class Homography {
  final List<double> h; // row-major, 9 entries
  const Homography(this.h);

  Pt apply(Pt p) {
    final w = h[6] * p.x + h[7] * p.y + h[8];
    return Pt(
      (h[0] * p.x + h[1] * p.y + h[2]) / w,
      (h[3] * p.x + h[4] * p.y + h[5]) / w,
    );
  }

  /// Direct linear transform from exactly four point pairs.
  /// Throws [ArgumentError] when the points are degenerate (collinear).
  factory Homography.fromPoints(List<Pt> src, List<Pt> dst) {
    if (src.length != 4 || dst.length != 4) {
      throw ArgumentError('need exactly 4 point pairs');
    }
    final a = <List<double>>[];
    for (var i = 0; i < 4; i++) {
      final s = src[i], d = dst[i];
      a.add([s.x, s.y, 1, 0, 0, 0, -d.x * s.x, -d.x * s.y, d.x]);
      a.add([0, 0, 0, s.x, s.y, 1, -d.y * s.x, -d.y * s.y, d.y]);
    }
    return Homography([..._solve(a), 1]);
  }
}

/// Gaussian elimination with partial pivoting on an n x (n+1) augmented matrix.
List<double> _solve(List<List<double>> m) {
  final n = m.length;
  for (var c = 0; c < n; c++) {
    var p = c;
    for (var r = c + 1; r < n; r++) {
      if (m[r][c].abs() > m[p][c].abs()) p = r;
    }
    if (m[p][c].abs() < 1e-12) throw ArgumentError('degenerate points');
    final tmp = m[c];
    m[c] = m[p];
    m[p] = tmp;
    for (var r = 0; r < n; r++) {
      if (r == c) continue;
      final f = m[r][c] / m[c][c];
      for (var k = c; k <= n; k++) {
        m[r][k] -= f * m[c][k];
      }
    }
  }
  return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
}

/// Marker corners in ArUco order: top-left, top-right, bottom-right,
/// bottom-left. The marker's "up" edge points to the robot's front.
typedef Corners = List<Pt>;

/// Builds the image → plane homography from one detection of the robot
/// marker. Plane origin is the marker centre at that moment, +y = robot front.
Homography calibrate(Corners px, double sideM) {
  final s = sideM / 2;
  return Homography.fromPoints(px, [
    Pt(-s, s),
    Pt(s, s),
    Pt(s, -s),
    Pt(-s, -s),
  ]);
}

class Pose {
  final Duration t;
  final Pt p; // metres in the calibration plane
  final double headingRad; // 0 = start heading, positive = turned left
  const Pose(this.t, this.p, this.headingRad);
}

Pose poseOf(Duration t, Corners px, Homography h) {
  final c = px.map(h.apply).toList();
  final centre = (c[0] + c[1] + c[2] + c[3]) * 0.25;
  final front = (c[0] + c[1]) * 0.5 - (c[3] + c[2]) * 0.5;
  // atan2 from +y: zero when facing the start direction, CCW (left) positive.
  return Pose(t, centre, atan2(-front.x, front.y));
}

enum MotionState { staticBalance, moving, turning, recovery }

const movingSpeedMps = 0.05;
const turningRateDps = 20.0;
const recoveryTiltDeg = 5.0;
const _window = Duration(milliseconds: 500);
const _stillMoveM = 0.03;
const _stillTurnRad = 5 * pi / 180;

class Motion {
  final MotionState state;
  final Direction? direction;
  const Motion(this.state, this.direction);
}

class Summary {
  final double distanceM; // net displacement from first to last pose
  final double headingChangeDeg; // unwrapped, left positive
  final Direction? direction;
  final double forwardM, rightM; // final position in the start pose's frame
  const Summary(
    this.distanceM,
    this.headingChangeDeg,
    this.direction, {
    this.forwardM = 0,
    this.rightM = 0,
  });
}

/// Accumulates poses for one run.
class Track {
  final List<Pose> poses = [];
  double _unwrapped = 0;

  void add(Pose p) {
    if (poses.isNotEmpty) {
      _unwrapped += _wrap(p.headingRad - poses.last.headingRad);
      poses.add(Pose(p.t, p.p, _unwrapped));
    } else {
      _unwrapped = p.headingRad;
      poses.add(p);
    }
  }

  /// Live state over the last half second. [tiltDeg] comes from telemetry.
  Motion live({double? tiltDeg}) {
    if (poses.length < 2) return const Motion(MotionState.staticBalance, null);
    final last = poses.last;
    final first = poses.lastWhere(
      (p) => last.t - p.t >= _window,
      orElse: () => poses.first,
    );
    final dt = (last.t - first.t).inMicroseconds / 1e6;
    if (dt <= 0) return const Motion(MotionState.staticBalance, null);
    final d = last.p - first.p;
    final yawDps = (last.headingRad - first.headingRad) * 180 / pi / dt;
    if (yawDps.abs() > turningRateDps) {
      return Motion(
        MotionState.turning,
        yawDps > 0 ? Direction.left : Direction.right,
      );
    }
    if (d.len / dt > movingSpeedMps) {
      return Motion(MotionState.moving, _linear(d, first.headingRad));
    }
    if (tiltDeg != null && tiltDeg.abs() > recoveryTiltDeg) {
      return const Motion(MotionState.recovery, null);
    }
    return const Motion(MotionState.staticBalance, null);
  }

  /// How long the robot has been still: time since the latest pose that
  /// differs from the current one by more than a few cm or degrees.
  Duration stillFor() {
    if (poses.length < 2) return Duration.zero;
    final last = poses.last;
    for (var i = poses.length - 2; i >= 0; i--) {
      final p = poses[i];
      if ((last.p - p.p).len > _stillMoveM ||
          (last.headingRad - p.headingRad).abs() > _stillTurnRad) {
        return last.t - poses[i + 1].t;
      }
    }
    return last.t - poses.first.t;
  }

  Summary? summary() {
    if (poses.length < 2) return null;
    final d = poses.last.p - poses.first.p;
    final turn = (poses.last.headingRad - poses.first.headingRad) * 180 / pi;
    final h0 = poses.first.headingRad;
    final Direction dir;
    if (turn.abs() > 45 && d.len < 0.3) {
      dir = turn > 0 ? Direction.left : Direction.right;
    } else {
      dir = _linear(d, h0);
    }
    return Summary(
      d.len,
      turn,
      dir,
      forwardM: -d.x * sin(h0) + d.y * cos(h0),
      rightM: d.x * cos(h0) + d.y * sin(h0),
    );
  }
}

Direction _linear(Pt d, double headingRad) {
  final fwd = Pt(-sin(headingRad), cos(headingRad));
  return d.x * fwd.x + d.y * fwd.y >= 0
      ? Direction.forward
      : Direction.backward;
}

double _wrap(double a) {
  while (a > pi) {
    a -= 2 * pi;
  }
  while (a < -pi) {
    a += 2 * pi;
  }
  return a;
}

// Marker ids and size, link L5 in docs/interfaces.md.
const robotMarkerId = 0;
const boxMarkerId = 1;
const stationMarkerId = 2;
const markerSideM = 0.10;

/// Robot marker side / image long side below which the phone is too far.
/// At 720p a 10 cm marker is this small at about 2 m; beyond that the 1 m
/// measurement came out 10-30 % short in synthetic-image tests.
const minMarkerScale = 0.035;

/// R-D-6: robot marker within [maxSides] station-marker sides of the station
/// marker in the image (both 10 cm, so 3 sides ≈ 30 cm). Pixel ratio, so it
/// needs no calibration and works even if the station is off the robot's plane.
bool nearStation(Corners robot, Corners station, {double maxSides = 3}) {
  Pt centre(Corners c) => (c[0] + c[1] + c[2] + c[3]) * 0.25;
  final side =
      ((station[1] - station[0]).len + (station[2] - station[3]).len) / 2;
  if (side <= 0) return false;
  return (centre(robot) - centre(station)).len / side <= maxSides;
}

const _calibrationFrames = 5;
// A balancing robot sways a few cm while "still"; anything beyond this is motion.
const _holdMoveM = 0.05;
const _holdTurnRad = 8 * pi / 180;

bool _differs(Pose a, Pose b) =>
    (a.p - b.p).len > _holdMoveM ||
    (a.headingRad - b.headingRad).abs() > _holdTurnRad;

double _s(Duration d) => d.inMicroseconds / 1e6;
const _boxRecent = Duration(seconds: 1);
const _boxMaxOffsetM = 0.25;

/// One test run's camera state: calibrates on the first few robot-marker
/// detections (robot is stationary at Start Test), then tracks.
class CameraRun {
  final double sideM;
  final List<Corners> _calib = [];
  Homography? homography;
  final Track track = Track();
  Duration? _lastBoxNearRobot, _lastAtStation;
  bool _stationSeen = false;
  Duration _now = Duration.zero;

  /// Camera time of Start Test; poses only begin after calibration.
  final Duration? startT;

  /// Per pose in [track]: box seen near the robot (true), seen off it
  /// (false), not seen (null); and robot next to the station marker.
  final List<bool?> _boxAt = [];
  final List<bool> _stationAt = [];

  CameraRun({this.sideM = markerSideM, this.startT});

  bool get calibrated => homography != null;

  void add(Duration t, {Corners? robot, Corners? box, Corners? station}) {
    _now = t;
    if (station != null) _stationSeen = true;
    if (robot != null && station != null && nearStation(robot, station)) {
      _lastAtStation = t;
    }
    if (robot == null) return;
    final h = homography;
    if (h == null) {
      _calib.add(robot);
      if (_calib.length == _calibrationFrames) {
        homography = calibrate(_average(_calib), sideM);
      }
      return;
    }
    final pose = poseOf(t, robot, h);
    track.add(pose);
    bool? boxNear;
    if (box != null) {
      final b = poseOf(t, box, h);
      boxNear = (b.p - pose.p).len <= _boxMaxOffsetM;
      if (boxNear) _lastBoxNearRobot = t;
    }
    _boxAt.add(boxNear);
    _stationAt.add(station != null && nearStation(robot, station));
  }

  /// Camera time of the first pose at or after [from] that has moved away
  /// from where the robot was at [from]; null if it did not move.
  Duration? firstMotionAfter(Duration from) {
    final ps = track.poses;
    if (ps.isEmpty) return null;
    var ref = ps.first;
    for (final p in ps) {
      if (p.t > from) break;
      ref = p;
    }
    for (final p in ps) {
      if (p.t >= from && _differs(ref, p)) return p.t;
    }
    return null;
  }

  /// C5 steps 1-3 for the Integrated Task. The target is the first stop
  /// after moving that is long enough and about 1 m away with a turn; if
  /// there is none, the longest stop, so the report shows what went wrong.
  /// Stops next to the station marker are the docking, not the target.
  IntegratedSteps? integratedSteps() {
    final ps = track.poses;
    if (ps.isEmpty) return null;
    final p0 = ps.first;
    final move = ps.indexWhere((p) => _differs(p0, p));
    final startHold = _s((move < 0 ? ps.last.t : ps[move].t) - (startT ?? p0.t));
    if (move < 0) return IntegratedSteps(startHoldS: startHold);

    final minHold = Duration(
      milliseconds:
          ((integratedWaitSeconds - durationToleranceSeconds) * 1000).round(),
    );
    // A stop's first and last frames can be the tail of the approach or the
    // start of the departure, so a stop is judged by its average pose.
    Pose rest(int i, int j) {
      final seg = ps.sublist(i, j + 1);
      var p = const Pt(0, 0);
      var h = 0.0;
      for (final q in seg) {
        p = p + q.p * (1 / seg.length);
        h += q.headingRad / seg.length;
      }
      return Pose(ps[j].t, p, h);
    }

    double dist(Pose p) => (p.p - p0.p).len;
    double turn(Pose p) => (p.headingRad - p0.headingRad) * 180 / pi;
    bool target(Pose p) =>
        dist(p) >= guidanceMinMetres &&
        dist(p) <= guidanceMaxMetres &&
        turn(p).abs() >= integratedMinTurnDeg;

    ({int i, int j})? pick;
    for (var i = move; i < ps.length;) {
      var j = i;
      while (j + 1 < ps.length && !_differs(ps[i], ps[j + 1])) {
        j++;
      }
      final hold = ps[j].t - ps[i].t;
      final docked = _stationAt.sublist(i, j + 1).any((x) => x);
      if (!docked && hold > Duration.zero) {
        if (hold >= minHold && target(rest(i, j))) {
          pick = (i: i, j: j);
          break;
        }
        if (pick == null || hold > ps[pick.j].t - ps[pick.i].t) {
          pick = (i: i, j: j);
        }
      }
      i = j + 1;
    }
    if (pick == null) return IntegratedSteps(startHoldS: startHold);
    final a = rest(pick.i, pick.j);
    final box = _boxAt.sublist(pick.i, pick.j + 1);
    return IntegratedSteps(
      startHoldS: startHold,
      targetDistanceM: dist(a),
      targetTurnDeg: turn(a),
      targetHoldS: _s(a.t - ps[pick.i].t),
      targetBoxOk: box.contains(false) ? false : (box.contains(true) ? true : null),
    );
  }

  /// Null when the robot was never tracked; otherwise whether the box marker
  /// was seen on the robot within the last second.
  bool? boxOnBoard() {
    if (!calibrated) return null;
    final seen = _lastBoxNearRobot;
    return seen != null && _now - seen <= _boxRecent;
  }

  /// Null when the station marker was never seen; otherwise whether the robot
  /// was next to it within the last second.
  bool? atStation() {
    if (!_stationSeen) return null;
    final at = _lastAtStation;
    return at != null && _now - at <= _boxRecent;
  }
}

Corners _average(List<Corners> all) => [
  for (var i = 0; i < 4; i++)
    all.map((c) => c[i]).reduce((a, b) => a + b) * (1 / all.length),
];
