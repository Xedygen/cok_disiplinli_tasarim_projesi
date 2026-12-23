// Robot → phone telemetry, link L2 in docs/interfaces.md.

import 'dart:convert';

enum RobotMode { idle, balancing, manual, docking, docked, fault }

class Telemetry {
  final int robotMs;
  final double tiltDeg;
  final bool charging;
  final int batteryPct;
  final RobotMode mode;
  final int lastCmd;

  /// Last glove command the robot received, applied or not; 255 = no glove
  /// for 2 s. Null when the robot firmware does not send it.
  final int? gloveCmd;

  /// Phone wall-clock time when the packet arrived. Not sent by the robot.
  final DateTime receivedAt;

  const Telemetry({
    required this.robotMs,
    required this.tiltDeg,
    required this.charging,
    required this.batteryPct,
    required this.mode,
    required this.lastCmd,
    this.gloveCmd,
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
      gloveCmd: j.containsKey('glove_cmd') ? field<int>('glove_cmd') : null,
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
    if (gloveCmd != null) 'glove_cmd': gloveCmd,
    'rx': receivedAt.toIso8601String(),
  };
}

/// L1 command names; 255 means no glove packet for 2 s.
String gloveCmdName(int? c) => switch (c) {
  null => '-',
  0 => 'STOP',
  1 => 'FORWARD',
  2 => 'BACK',
  3 => 'LEFT',
  4 => 'RIGHT',
  255 => 'offline',
  _ => '?',
};

/// Parses one UDP datagram (one JSON object, L2). Returns null for anything
/// that is not valid telemetry; the caller counts those.
Telemetry? parseDatagram(List<int> bytes, DateTime receivedAt) {
  try {
    final j = jsonDecode(utf8.decode(bytes));
    return j is Map<String, dynamic> ? Telemetry.fromJson(j, receivedAt) : null;
  } on FormatException {
    return null;
  }
}

/// Live link bookkeeping (R-D-2): drops duplicate or reordered UDP packets,
/// records gaps longer than [maxGap].
class LinkMonitor {
  final Duration maxGap;
  LinkMonitor({this.maxGap = const Duration(seconds: 2)});

  /// Robot uptime going back further than this is a reboot, not reordering.
  static const rebootJumpMs = 10000;

  Telemetry? last;
  int received = 0, stale = 0;
  final gaps = <({DateTime at, Duration length})>[];

  /// Returns false when [t] is older than or equal to the last packet.
  bool accept(Telemetry t) {
    final prev = last;
    if (prev != null) {
      final back = prev.robotMs - t.robotMs;
      final gap = t.receivedAt.difference(prev.receivedAt);
      // Older uptime after a silence is a quick reboot, not a reordered packet.
      if (back >= 0 && back < rebootJumpMs && gap <= maxGap) {
        stale++;
        return false;
      }
      if (gap > maxGap) gaps.add((at: prev.receivedAt, length: gap));
    }
    last = t;
    received++;
    return true;
  }

  bool ok(DateTime now) {
    final l = last;
    return l != null && now.difference(l.receivedAt) <= maxGap;
  }
}
