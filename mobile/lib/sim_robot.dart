// Stand-in for the robot until the L2 transport (D3) is chosen.
// Emits L2 JSON at 2 Hz through the same parser the real link will use.

import 'dart:async';
import 'dart:math';

import 'telemetry.dart';

class SimRobot {
  final _out = StreamController<Telemetry>.broadcast();
  final _rng = Random();
  final _t0 = DateTime.now();
  Timer? _timer;
  double _battery = 80;
  bool _docked = false;
  DateTime? _dockedAt;

  /// When true, packets stop: use it to check link-gap detection.
  bool dropLink = false;

  Stream<Telemetry> get stream => _out.stream;
  bool get docked => _docked;

  void start() {
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _tick(),
    );
  }

  void setDocked(bool v) {
    _docked = v;
    _dockedAt = v ? DateTime.now() : null;
  }

  void _tick() {
    if (dropLink) return;
    final now = DateTime.now();
    // Charger IC takes ~1.5 s to assert CHG after contact.
    final charging =
        _docked &&
        now.difference(_dockedAt!) > const Duration(milliseconds: 1500);
    if (charging) {
      _battery = min(100, _battery + 0.2);
    } else {
      _battery = max(0, _battery - 0.01);
    }
    final json = {
      't_ms': now.difference(_t0).inMilliseconds,
      'tilt_deg': _docked ? 4.0 : (_rng.nextDouble() - 0.5) * 3,
      'charging': charging,
      'battery_pct': _battery.round(),
      'mode': (_docked ? RobotMode.docked : RobotMode.balancing).index,
      'last_cmd': 0,
    };
    _out.add(Telemetry.fromJson(json, now));
  }

  void dispose() {
    _timer?.cancel();
    _out.close();
  }
}
