// Robot → phone telemetry, link L2 in docs/interfaces.md.

enum RobotMode { idle, balancing, manual, docking, docked, fault }

class Telemetry {
  final int robotMs;
  final double tiltDeg;
  final bool charging;
  final int batteryPct;
  final RobotMode mode;
  final int lastCmd;

  /// Phone wall-clock time when the packet arrived. Not sent by the robot.
  final DateTime receivedAt;

  const Telemetry({
    required this.robotMs,
    required this.tiltDeg,
    required this.charging,
    required this.batteryPct,
    required this.mode,
    required this.lastCmd,
    required this.receivedAt,
  });

  /// Parses the JSON form of L2. Throws [FormatException] on bad input:
  /// the robot is an external device, so its data is not trusted.
  factory Telemetry.fromJson(Map<String, dynamic> j, DateTime receivedAt) {
    T field<T>(String k) {
      final v = j[k];
      if (v is! T) throw FormatException('telemetry field "$k" invalid: $v');
      return v;
    }

    final modeIdx = field<int>('mode');
    if (modeIdx < 0 || modeIdx >= RobotMode.values.length) {
      throw FormatException('telemetry mode out of range: $modeIdx');
    }
    return Telemetry(
      robotMs: field<int>('t_ms'),
      tiltDeg: field<num>('tilt_deg').toDouble(),
      charging: field<bool>('charging'),
      batteryPct: field<int>('battery_pct').clamp(0, 100),
      mode: RobotMode.values[modeIdx],
      lastCmd: field<int>('last_cmd'),
      receivedAt: receivedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    't_ms': robotMs,
    'tilt_deg': tiltDeg,
    'charging': charging,
    'battery_pct': batteryPct,
    'mode': mode.index,
    'last_cmd': lastCmd,
    'rx': receivedAt.toIso8601String(),
  };
}
