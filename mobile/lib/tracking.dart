// Camera tracking math, R-D-5. Pure Dart: no camera, no OpenCV, so it is testable.
//
// The robot marker is vertical, on the robot's front face (docs/interfaces.md,
// L5). Four corners of one small vertical marker cannot tell the floor from a
// wall, so two facts come from the phone: "up" from its gravity sensor and
// the camera's focal length. At Start Test the robot stands still; the
// average of the first frames fixes the marker's start pose. Every later
// frame fits only heading and position (4 unknowns) to the 8 corner
// coordinates with "up" held fixed, so even a 4.5 cm marker gives a stable
// heading. Positions are of the wheel axle on the floor, in the start pose's
// frame: +y = the robot's start front, +x = its right.
// Limits: the camera must look down at the robot (not level with it) and see
// the marker's face; a marker seen nearly edge-on (> ~70°) is lost.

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

class Pose {
  final Duration t;
  final Pt p; // metres in the calibration plane
  final double headingRad; // 0 = start heading, positive = turned left
  const Pose(this.t, this.p, this.headingRad);
}

class V3 {
  final double x, y, z;
  const V3(this.x, this.y, this.z);
  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  V3 operator -() => V3(-x, -y, -z);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get len => sqrt(dot(this));
  V3 get unit => this * (1 / len);
}

/// Rotation matrix stored as its three columns.
class M3 {
  final V3 c0, c1, c2;
  const M3(this.c0, this.c1, this.c2);
  V3 apply(V3 v) => c0 * v.x + c1 * v.y + c2 * v.z;
  M3 mul(M3 o) => M3(apply(o.c0), apply(o.c1), apply(o.c2));
}

/// Rotation by [angle] (right hand) about the unit vector [axis].
M3 axisAngle(V3 axis, double angle) {
  final c = cos(angle), s = sin(angle);
  V3 rot(V3 v) => v * c + axis.cross(v) * s + axis * (axis.dot(v) * (1 - c));
  return M3(rot(const V3(1, 0, 0)), rot(const V3(0, 1, 0)), rot(const V3(0, 0, 1)));
}

/// Pinhole camera of the analysed frames (raw sensor image, x right, y down,
/// z forward).
class Intrinsics {
  final double f, cx, cy; // pixels
  const Intrinsics(this.f, this.cx, this.cy);
  Pt project(V3 p) => Pt(cx + f * p.x / p.z, cy + f * p.y / p.z);
}

/// Gravity "up" in camera coordinates from an accelerometer reading in
/// Android device coordinates (x right, y up, z out of the screen, phone at
/// rest) and the back camera's sensor orientation (0/90/180/270: how far the
/// raw image must turn clockwise to stand upright on the phone).
V3 upInCamera(List<double> accel, int sensorOrientation) {
  final x = accel[0], y = accel[1], z = accel[2];
  final V3 v = switch (((sensorOrientation % 360) + 360) % 360) {
    0 => V3(x, -y, -z),
    180 => V3(-x, y, -z),
    270 => V3(y, x, -z),
    _ => V3(-y, -x, -z),
  };
  return v.unit;
}

/// What the tracker needs from the phone: focal length and "up".
class CameraModel {
  final Intrinsics k;

  /// "Up" candidates, the one from the declared sensor orientation first.
  /// The others are a fallback if a phone reports its orientation wrongly.
  final List<V3> ups;

  const CameraModel(this.k, this.ups);

  factory CameraModel.fromSensors(
    Intrinsics k,
    List<double> accel,
    int sensorOrientation,
  ) => CameraModel(k, [
    for (final o in [0, 90, 180, 270])
      upInCamera(accel, sensorOrientation + o),
  ]);
}

/// Marker corners (ArUco order) in the marker's own frame: x right, y up,
/// z out of the printed face.
List<V3> _square(double side) {
  final s = side / 2;
  return [V3(-s, s, 0), V3(s, s, 0), V3(s, -s, 0), V3(-s, -s, 0)];
}

List<Pt> projectMarker(M3 r, V3 t, double side, Intrinsics k) => [
  for (final p in _square(side)) k.project(r.apply(p) + t),
];

/// Marker centre in camera coordinates from its corners alone (homography
/// decomposition). The centre is reliable; the orientation of a small marker
/// is not, so it is not returned.
V3? markerCentre(Corners px, double side, Intrinsics k) {
  final s = side / 2;
  final Homography h;
  try {
    h = Homography.fromPoints(
      [Pt(-s, s), Pt(s, s), Pt(s, -s), Pt(-s, -s)],
      [for (final p in px) Pt((p.x - k.cx) / k.f, (p.y - k.cy) / k.f)],
    );
  } on ArgumentError {
    return null;
  }
  final m = h.h;
  final h1 = V3(m[0], m[3], m[6]), h2 = V3(m[1], m[4], m[7]);
  final t = V3(m[2], m[5], m[8]) * (2 / (h1.len + h2.len));
  return t.z < 0 ? -t : t;
}

class _Fit {
  final double psi;
  final V3 t;
  final double err; // sum of squared pixel residuals
  const _Fit(this.psi, this.t, this.err);
  double get rmsPx => sqrt(err / 8);
}

/// Levenberg-Marquardt fit of heading [psi] about [up] and position [t] of a
/// marker whose start orientation is [base].
_Fit _fit(Corners px, double side, Intrinsics k, M3 base, V3 up, double psi, V3 t) {
  List<double>? res(List<double> x) {
    if (x[3] <= 0) return null; // behind the camera
    final pts = projectMarker(axisAngle(up, x[0]).mul(base), V3(x[1], x[2], x[3]), side, k);
    return [
      for (var i = 0; i < 4; i++) ...[pts[i].x - px[i].x, pts[i].y - px[i].y],
    ];
  }

  double sq(List<double> r) => r.fold(0.0, (a, v) => a + v * v);
  var x = [psi, t.x, t.y, t.z];
  var r = res(x);
  if (r == null) return _Fit(psi, t, double.infinity);
  var e = sq(r);
  var lambda = 1e-3;
  for (var it = 0; it < 30; it++) {
    const step = 1e-7;
    final jac = [
      for (var j = 0; j < 4; j++)
        (() {
          final xp = [...x]..[j] += step;
          final rp = res(xp) ?? r!;
          return [for (var i = 0; i < 8; i++) (rp[i] - r![i]) / step];
        })(),
    ];
    final jtj = [
      for (var a = 0; a < 4; a++)
        [for (var b = 0; b < 4; b++) _dot(jac[a], jac[b])],
    ];
    final g = [for (var a = 0; a < 4; a++) -_dot(jac[a], r!)];
    var improved = false;
    while (lambda < 1e8) {
      final m = [
        for (var a = 0; a < 4; a++)
          [
            for (var b = 0; b < 4; b++) jtj[a][b] * (a == b ? 1 + lambda : 1),
            g[a],
          ],
      ];
      List<double> dx;
      try {
        dx = _solve(m);
      } on ArgumentError {
        lambda *= 10;
        continue;
      }
      final xn = [for (var a = 0; a < 4; a++) x[a] + dx[a]];
      final rn = res(xn);
      if (rn != null && sq(rn) < e) {
        final done = dx.every((d) => d.abs() < 1e-10);
        x = xn;
        r = rn;
        e = sq(rn);
        lambda = max(lambda / 10, 1e-9);
        improved = !done;
        break;
      }
      lambda *= 10;
    }
    if (!improved) break;
  }
  return _Fit(x[0], V3(x[1], x[2], x[3]), e);
}

double _dot(List<double> a, List<double> b) {
  var s = 0.0;
  for (var i = 0; i < a.length; i++) {
    s += a[i] * b[i];
  }
  return s;
}

/// Start pose of the robot marker: its orientation (x right, y = up,
/// z = robot front) and centre, in camera coordinates.
class MarkerFrame {
  final M3 base;
  final V3 t0;
  final double rmsPx;
  const MarkerFrame(this.base, this.t0, this.rmsPx);
  V3 get up => base.c1;

  /// Robot front (horizontal) after turning [psi] left from the start.
  V3 front(double psi) => axisAngle(up, psi).apply(base.c2);
}

/// Finds the start pose of a vertical marker from (averaged) corners, given
/// "up". Tries headings across ±80° from facing the camera, keeps the best.
MarkerFrame? calibrateFront(Corners px, double side, Intrinsics k, V3 up) {
  final c = markerCentre(px, side, k);
  if (c == null) return null;
  final toward = -c; // marker → camera
  final z = toward - up * toward.dot(up);
  if (z.len < 1e-9) return null; // camera straight above: no front to see
  final front = z.unit;
  final base = M3(up.cross(front), up, front);
  _Fit? best;
  for (var d = -80; d <= 80; d += 20) {
    final f = _fit(px, side, k, base, up, d * pi / 180, c);
    if (best == null || f.err < best.err) best = f;
  }
  return MarkerFrame(axisAngle(up, best!.psi).mul(base), best.t, best.rmsPx);
}

/// Wheel axle sits this far behind the marker's face (measure on the robot).
/// Zero tracks the marker itself; then an in-place turn shows as a small move.
const markerAheadOfAxleM = 0.0;

/// Frames whose corners the fitted pose misses by more than this are a bad
/// detection (glare, motion blur) and are skipped.
const maxFitRmsPx = 3.0;

/// Pose of the robot from each robot-marker detection after calibration.
class FrontTracker {
  final MarkerFrame frame;
  final double side;
  final Intrinsics k;
  double? _psi;
  V3? _t;
  Duration? _lastT;

  FrontTracker(this.frame, this.side, this.k);

  V3 _axle(double psi, V3 t) => t - frame.front(psi) * markerAheadOfAxleM;

  /// Null when the detection does not fit a vertical marker.
  ({Pose pose, V3 centre})? add(Duration t, Corners px) {
    final last = _lastT;
    final recent = last != null && t - last <= const Duration(milliseconds: 700);
    final seeds = recent
        ? [_psi!, _psi! + 0.6, _psi! - 0.6]
        : [for (var d = -180; d < 180; d += 30) (_psi ?? 0) + d * pi / 180];
    final tSeed = recent ? _t! : (markerCentre(px, side, k) ?? frame.t0);
    _Fit? best;
    for (final s in seeds) {
      final f = _fit(px, side, k, frame.base, frame.up, s, tSeed);
      if (best == null || f.err < best.err) best = f;
    }
    if (best == null || best.rmsPx > maxFitRmsPx) return null;
    _psi = best.psi;
    _t = best.t;
    _lastT = t;
    final f0 = frame.front(0);
    final right = f0.cross(frame.up);
    final d = _axle(best.psi, best.t) - _axle(0, frame.t0);
    return (
      pose: Pose(t, Pt(d.dot(right), d.dot(f0)), best.psi),
      centre: best.t,
    );
  }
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
const markerSideM = 0.045;

/// Robot marker side / image long side below which the phone is too far.
/// At 1080p a 4.5 cm marker is this small at about 2.3 m (~29 px). In
/// synthetic-image tests the 1 m drive was measured within 2 % from there.
const minMarkerScale = 0.015;

/// R-D-6 "at the station": robot and station marker centres this close.
const nearStationM = 0.30;

bool nearStation(V3 robot, V3 station) => (robot - station).len <= nearStationM;

const _calibrationFrames = 5;
// A balancing robot sways a few cm while "still"; anything beyond this is motion.
const _holdMoveM = 0.05;
const _holdTurnRad = 8 * pi / 180;

bool _differs(Pose a, Pose b) =>
    (a.p - b.p).len > _holdMoveM ||
    (a.headingRad - b.headingRad).abs() > _holdTurnRad;

double _s(Duration d) => d.inMicroseconds / 1e6;
const _boxRecent = Duration(seconds: 1);
const _boxMaxOffsetM = 0.30;
// Poses within this window are averaged: per-frame jitter is 1-3 cm.
const _smoothWindow = Duration(milliseconds: 250);

/// One test run's camera state: calibrates on the first few robot-marker
/// detections (robot is stationary at Start Test), then tracks.
class CameraRun {
  final double sideM;
  final CameraModel camera;
  final List<Corners> _calib = [];
  MarkerFrame? frame;
  FrontTracker? _tracker;
  final Track track = Track();
  final List<Pose> _recent = [];
  Duration? _lastBoxNearRobot, _lastAtStation;
  bool _stationSeen = false;
  Duration _now = Duration.zero;

  /// Camera time of Start Test; poses only begin after calibration.
  final Duration? startT;

  /// Per pose in [track]: box seen near the robot (true), seen off it
  /// (false), not seen (null); and robot next to the station marker.
  final List<bool?> _boxAt = [];
  final List<bool> _stationAt = [];

  CameraRun({required this.camera, this.sideM = markerSideM, this.startT});

  bool get calibrated => frame != null;

  void add(Duration t, {Corners? robot, Corners? box, Corners? station}) {
    _now = t;
    final k = camera.k;
    final robotC = robot == null ? null : markerCentre(robot, sideM, k);
    var atStationNow = false;
    if (station != null) {
      _stationSeen = true;
      final s = markerCentre(station, sideM, k);
      atStationNow = robotC != null && s != null && nearStation(robotC, s);
      if (atStationNow) _lastAtStation = t;
    }
    if (robot == null) return;
    final tracker = _tracker;
    if (tracker == null) {
      _calib.add(robot);
      if (_calib.length == _calibrationFrames) {
        final f = _calibrate(_average(_calib));
        if (f == null) {
          _calib.clear();
        } else {
          frame = f;
          _tracker = FrontTracker(f, sideM, k);
        }
      }
      return;
    }
    final r = tracker.add(t, robot);
    if (r == null) return;
    track.add(_smooth(r.pose));
    bool? boxNear;
    if (box != null) {
      final b = markerCentre(box, sideM, k);
      boxNear = b != null && (b - r.centre).len <= _boxMaxOffsetM;
      if (boxNear) _lastBoxNearRobot = t;
    }
    _boxAt.add(boxNear);
    _stationAt.add(atStationNow);
  }

  /// Declared sensor orientation first; the others only if it does not fit.
  MarkerFrame? _calibrate(Corners px) {
    MarkerFrame? best;
    for (final (i, up) in camera.ups.indexed) {
      final f = calibrateFront(px, sideM, camera.k, up);
      if (f == null) continue;
      if (i == 0 && f.rmsPx <= maxFitRmsPx / 2) return f;
      if (best == null || f.rmsPx < best.rmsPx) best = f;
    }
    return best == null || best.rmsPx > maxFitRmsPx ? null : best;
  }

  Pose _smooth(Pose p) {
    _recent
      ..add(p)
      ..removeWhere((q) => p.t - q.t > _smoothWindow);
    var c = const Pt(0, 0);
    var dh = 0.0;
    for (final q in _recent) {
      c = c + q.p * (1 / _recent.length);
      dh += _wrap(q.headingRad - p.headingRad) / _recent.length;
    }
    return Pose(p.t, c, p.headingRad + dh);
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
