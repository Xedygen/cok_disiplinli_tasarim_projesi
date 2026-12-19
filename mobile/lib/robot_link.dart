// Telemetry source: the real robot over Wi-Fi (L2).

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'telemetry.dart';

/// L2: the robot broadcasts JSON to 192.168.4.255 on this port.
const telemetryPort = 4210;
const robotSsid = 'CDTP-Robot';

abstract class RobotSource {
  Stream<Telemetry> get stream;
  Future<void> start();
  void dispose();
}

/// Listens for the robot's UDP broadcasts. The phone must be joined to the
/// robot's SoftAP. On Android, MainActivity holds a multicast lock (otherwise
/// broadcasts are filtered while the screen is off or on some phones) and binds
/// the app to the Wi-Fi network even though it has no internet.
class UdpRobot implements RobotSource {
  static const _wifi = MethodChannel('cdtp/wifi');
  final _out = StreamController<Telemetry>.broadcast();
  RawDatagramSocket? _sock;

  /// Datagrams that were not valid L2 JSON.
  int badPackets = 0;

  /// Set when the Wi-Fi lock or network binding failed; receiving may still work.
  String? warning;

  @override
  Stream<Telemetry> get stream => _out.stream;

  /// Throws [SocketException] if the port cannot be opened.
  @override
  Future<void> start() async {
    if (_sock != null) return;
    try {
      await _wifi.invokeMethod<void>('acquire');
    } on PlatformException catch (e) {
      warning = 'Wi-Fi lock/binding failed: ${e.message}';
    } on MissingPluginException {
      // Not Android (tests, desktop): nothing to lock.
    }
    final s = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      telemetryPort,
      reuseAddress: true,
    );
    _sock = s;
    s.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      final d = s.receive();
      if (d == null) return;
      final t = parseDatagram(d.data, DateTime.now());
      if (t == null) {
        badPackets++;
      } else {
        _out.add(t);
      }
    });
  }

  @override
  void dispose() {
    _sock?.close();
    _out.close();
    _wifi.invokeMethod<void>('release').catchError((_) {});
  }
}
