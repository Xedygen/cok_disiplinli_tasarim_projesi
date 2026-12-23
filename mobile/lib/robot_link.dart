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

  /// No valid packet this long: rebind the Wi-Fi network and reopen the
  /// socket. The robot sends at 5 Hz, so 3 s is 15 missed packets.
  static const silenceLimit = Duration(seconds: 3);

  final _out = StreamController<Telemetry>.broadcast();
  RawDatagramSocket? _sock;
  Timer? _watchdog;
  DateTime _lastRx = DateTime.now();
  bool _recovering = false, _disposed = false;

  /// Datagrams that were not valid L2 JSON.
  int badPackets = 0;

  /// Times the link was rebuilt after silence or a socket error.
  int reconnects = 0;

  /// Set when the Wi-Fi lock or network binding failed; receiving may still work.
  String? warning;

  @override
  Stream<Telemetry> get stream => _out.stream;

  /// Throws [SocketException] if the port cannot be opened the first time.
  /// After that, failures are retried by the watchdog, never thrown.
  @override
  Future<void> start() async {
    if (_sock != null || _disposed) return;
    await _callWifi('acquire');
    await _open();
    _lastRx = DateTime.now();
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _check());
  }

  Future<void> _callWifi(String method) async {
    try {
      await _wifi.invokeMethod<void>(method);
      warning = null;
    } on PlatformException catch (e) {
      warning = 'Wi-Fi lock/binding failed: ${e.message}';
    } on MissingPluginException {
      // Not Android (tests, desktop): nothing to lock.
    }
  }

  Future<void> _open() async {
    final s = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      telemetryPort,
      reuseAddress: true,
    );
    if (_disposed) {
      s.close();
      return;
    }
    _sock = s;
    s.listen(
      (ev) {
        if (ev != RawSocketEvent.read) return;
        final d = s.receive();
        if (d == null) return;
        final t = parseDatagram(d.data, DateTime.now());
        if (t == null) {
          badPackets++;
        } else {
          _lastRx = t.receivedAt;
          _out.add(t);
        }
      },
      onError: (Object _) => _recover(),
      onDone: () {
        if (identical(_sock, s)) _recover();
      },
    );
  }

  void _check() {
    if (DateTime.now().difference(_lastRx) > silenceLimit) _recover();
  }

  /// Rebinds the network and reopens the socket. A failed bind is left for
  /// the next watchdog tick.
  Future<void> _recover() async {
    if (_recovering || _disposed) return;
    _recovering = true;
    reconnects++;
    final old = _sock;
    _sock = null;
    old?.close();
    try {
      await _callWifi('rebind');
      await _open();
    } on SocketException catch (e) {
      warning = 'UDP $telemetryPort reopen failed: ${e.message}';
    } finally {
      _lastRx = DateTime.now(); // give the new socket a full silence window
      _recovering = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    _sock?.close();
    _sock = null;
    _out.close();
    _wifi.invokeMethod<void>('release').catchError((_) {});
  }
}
