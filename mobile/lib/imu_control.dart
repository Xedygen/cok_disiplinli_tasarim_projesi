import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Phone version of tools/imu-dashboard: talks to the robot's command port
/// directly. The robot streams 50 Hz JSON to whoever last sent a command, so
/// this tab sends "hi" every second while it is visible.
const _robotIp = '192.168.4.1';
const _cmdPort = 4211;
const _modes = ['IDLE', 'BALANCING', 'MANUAL', 'DOCKING', 'DOCKED', 'FAULT'];
const _maxCmdLen = 90; // robot reads 95 bytes per datagram
const _n = 250; // samples per chart, 5 s at 50 Hz

class ImuControlPage extends StatefulWidget {
  /// Keepalive only while the tab is shown, so the PC dashboard can take over.
  final bool active;
  const ImuControlPage({super.key, required this.active});

  @override
  State<ImuControlPage> createState() => _ImuControlPageState();
}

class _Param {
  final String n, d;
  final double v, lo, hi;
  _Param(Map<String, dynamic> j)
    : n = j['n'] as String,
      d = (j['d'] ?? '') as String,
      v = (j['v'] as num).toDouble(),
      lo = (j['lo'] as num).toDouble(),
      hi = (j['hi'] as num).toDouble();
}

class _ImuControlPageState extends State<ImuControlPage> {
  RawDatagramSocket? _sock;
  Timer? _keepalive, _repaint;
  Map<String, dynamic>? _last;
  DateTime _lastAt = DateTime(2000);
  int _count = 0, _hz = 0;
  DateTime _hzAt = DateTime.now();
  List<_Param> _tune = [];
  final _drag = <String, double>{};
  final _fields = <String, TextEditingController>{};
  final _series = <String, List<double>>{
    for (final k in ['tilt', 'acc', 'filt', 'pdps', 'ydps', 'u', 'v']) k: [],
  };
  final _log = <String>[];
  final _cmd = TextEditingController();
  final _com = TextEditingController();
  String? _error;

  bool get _on => DateTime.now().difference(_lastAt).inMilliseconds < 1000;

  @override
  void initState() {
    super.initState();
    _open();
    _keepalive = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!widget.active) return;
      if (_sock == null) _open();
      _send(_tune.isEmpty ? 'tunejson' : 'hi');
    });
    _repaint = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (widget.active && mounted) setState(() {});
    });
  }

  Future<void> _open() async {
    try {
      // Same binding the Robot tab uses: route sockets over the robot's no-internet Wi-Fi.
      await const MethodChannel('cdtp/wifi').invokeMethod<void>('acquire');
    } catch (_) {
      // Not Android, or binding failed: sending may still work.
    }
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      if (!mounted) {
        s.close();
        return;
      }
      _sock = s;
      _error = null;
      s.listen(
        (ev) {
          if (ev != RawSocketEvent.read) return;
          final d = s.receive();
          if (d != null) _onDatagram(utf8.decode(d.data, allowMalformed: true));
        },
        onError: (Object e) => _drop('$e'),
        onDone: () => _drop(null),
      );
    } on SocketException catch (e) {
      _error = 'UDP açılamadı: ${e.message}';
    }
  }

  void _drop(String? err) {
    _sock?.close();
    _sock = null;
    _error = err;
  }

  void _send(String cmd) {
    if (cmd.isEmpty || cmd.length > _maxCmdLen) return;
    try {
      _sock?.send(utf8.encode(cmd), InternetAddress(_robotIp), _cmdPort);
    } on SocketException catch (e) {
      _drop('gönderilemedi: ${e.message}');
    }
  }

  void _addLog(String s) {
    _log.insert(0, s);
    if (_log.length > 200) _log.removeLast();
  }

  void _onDatagram(String text) {
    Object? obj;
    try {
      obj = jsonDecode(text);
    } on FormatException {
      obj = null;
    }
    if (obj is Map<String, dynamic> && obj['imu'] != null) {
      _onImu(obj);
    } else if (obj is Map<String, dynamic> && obj['tune'] is List) {
      _tune = [for (final p in obj['tune'] as List) _Param(p as Map<String, dynamic>)];
      _drag.clear();
      for (final p in _tune) {
        final text = p.v.toStringAsPrecision(4);
        if (p.n == 'trim') _com.text = p.v.toString();
        (_fields[p.n] ??= TextEditingController()).text = text;
      }
    } else {
      _addLog(text.trim());
    }
  }

  double _d(Object? x) => x is num ? x.toDouble() : double.nan;

  void _push(String k, double v) {
    final a = _series[k]!;
    a.add(v);
    if (a.length > _n) a.removeAt(0);
  }

  void _onImu(Map<String, dynamic> d) {
    _last = d;
    _lastAt = DateTime.now();
    _count++;
    if (_lastAt.difference(_hzAt).inMilliseconds >= 1000) {
      _hz = _count;
      _count = 0;
      _hzAt = _lastAt;
    }
    final trim = _d(d['pitch']) - _d(d['tilt']);
    _push('tilt', _d(d['tilt']));
    _push('acc', _d(d['accel_pitch']) - trim);
    _push('filt', _d(d['pitch']) - trim);
    _push('pdps', _d(d['pitch_dps']));
    _push('ydps', _d(d['yaw_dps']));
    _push('u', _d(d['u']));
    _push('v', _d(d['v']));
  }

  void _set(String n, double v) {
    _send('set $n ${double.parse(v.toStringAsPrecision(5))}');
    Future.delayed(const Duration(milliseconds: 250), () => _send('tunejson'));
  }

  void _setCom(double? v) {
    if (v == null || !(v >= -20 && v <= 20)) {
      _addLog('! ağırlık merkezi -20..20° arası olmalı');
      return;
    }
    _set('trim', (v * 100).round() / 100);
  }

  @override
  void dispose() {
    _keepalive?.cancel();
    _repaint?.cancel();
    _sock?.close();
    _cmd.dispose();
    _com.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _f(Object? x, [int n = 2]) => x is num ? x.toStringAsFixed(n) : '-';

  @override
  Widget build(BuildContext context) {
    final d = _last;
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        // Status and DURDUR stay on screen while the rest scrolls.
        Container(
          color: cs.surfaceContainerHighest,
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d == null ? '--' : '${_f(d['tilt'])}°',
                      style: const TextStyle(fontSize: 36, fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                    Text(
                      _on
                          ? 'bağlı, $_hz Hz · ${_modes.elementAtOrNull(_d(d?['mode']).toInt()) ?? '?'}'
                                '${d?['bench'] == 1 ? ' [bench]' : ''} · ${_f(d?['vbat'])} V'
                          : (_error ?? 'bağlantı yok (CDTP-Robot Wi-Fi?)'),
                      style: TextStyle(color: _on ? null : cs.error),
                    ),
                  ],
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(120, 64),
                ),
                onPressed: () => _send('kill'),
                child: const Text('DURDUR', style: TextStyle(fontSize: 20)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(onPressed: () => _send('exit'), child: const Text('Dengeyi başlat')),
                  OutlinedButton(onPressed: () => _send('cal'), child: const Text('Gyro kalibre')),
                  OutlinedButton(onPressed: () => _send('tunejson'), child: const Text('Robottan yenile')),
                ],
              ),
              _chart('açı (°): acc / filtre / tilt', [('acc', Colors.blue), ('filt', Colors.green), ('tilt', Colors.orange)], 3),
              _chart('pitch / yaw hızı (°/s)', [('pdps', Colors.orange), ('ydps', Colors.blue)], 10),
              _chart('motor u / hız v', [('u', Colors.green), ('v', Colors.purple)], 0.2),
              const Divider(),
              Text('Ağırlık merkezi (denge açısı, °)', style: Theme.of(context).textTheme.titleSmall),
              Row(
                children: [
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _com,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      onSubmitted: (s) => _setCom(double.tryParse(s)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => d == null ? _addLog('! robottan veri yok') : _setCom(_d(d['pitch'])),
                    child: const Text('Şu anki açıyı al'),
                  ),
                  if (d?['at'] != null) Text('oto ${_f(d!['at'])}°'),
                ],
              ),
              const Divider(),
              if (_tune.isEmpty) const Text('Parametreler bekleniyor…'),
              for (final p in _tune.where((p) => p.n != 'trim')) _paramRow(p),
              const Divider(),
              if (d != null) _kv(d),
              const Divider(),
              TextField(
                controller: _cmd,
                decoration: const InputDecoration(labelText: 'Konsol komutu (help)'),
                onSubmitted: (s) {
                  s = s.trim();
                  if (s.isEmpty) return;
                  _addLog('> $s');
                  _send(s);
                  _cmd.clear();
                },
              ),
              for (final l in _log.take(60))
                Text(l, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _paramRow(_Param p) {
    final v = (_drag[p.n] ?? p.v).clamp(p.lo, p.hi);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('${p.n}  ${p.d}', style: const TextStyle(fontSize: 12))),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _fields[p.n],
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                style: const TextStyle(fontSize: 14),
                onSubmitted: (s) {
                  final x = double.tryParse(s);
                  if (x != null && x >= p.lo && x <= p.hi) {
                    _set(p.n, x);
                  } else {
                    _addLog('! ${p.n}: ${p.lo}..${p.hi}');
                  }
                },
              ),
            ),
          ],
        ),
        Slider(
          value: v,
          min: p.lo,
          max: p.hi,
          onChanged: (x) => setState(() => _drag[p.n] = x),
          onChangeEnd: (x) => _set(p.n, x),
        ),
      ],
    );
  }

  Widget _kv(Map<String, dynamic> d) {
    List<double> l(String k) => [for (final x in (d[k] as List? ?? [])) _d(x)];
    final rows = <(String, String)>[
      ('IMU', d['ok'] == 1 ? 'ok' : 'KAYIP'),
      ('filtreli açı', '${_f(d['pitch'])}°'),
      ('ivmeölçer açısı', '${_f(d['accel_pitch'])}°'),
      ('yön', '${_f(d['heading'], 1)}°'),
      ('motor u', _f(d['u'], 3)),
      ('hız / konum', '${_f(d['v'], 3)} m/s  ${_f(d['x'], 3)} m'),
      if (d['emf'] != null) ('EMF sol/sağ', l('emf').map((x) => x.toStringAsFixed(2)).join(' / ')),
      if (d['i'] != null) ('akım sol/sağ', l('i').map((x) => x.toStringAsFixed(2)).join(' / ')),
      ('gyro X/Y/Z', l('gyro').map((x) => x.toStringAsFixed(1)).join(' ')),
      ('geç döngü', '${d['late']}'),
      ('reset / brownout', '${d['rst']} / ${d['bo']}'),
    ];
    return Column(
      children: [
        for (final (k, v) in rows)
          Row(children: [Expanded(child: Text(k)), Text(v)]),
      ],
    );
  }

  Widget _chart(String title, List<(String, Color)> lines, double fixed) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 12)),
        SizedBox(
          height: 110,
          width: double.infinity,
          child: CustomPaint(
            painter: _ChartPainter(
              [for (final (k, c) in lines) (_series[k]!, c)],
              fixed,
              Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ChartPainter extends CustomPainter {
  final List<(List<double>, Color)> lines;
  final double fixed;
  final Color grid;
  _ChartPainter(this.lines, this.fixed, this.grid);

  @override
  void paint(Canvas canvas, Size size) {
    var lo = -fixed, hi = fixed;
    for (final (a, _) in lines) {
      for (final v in a) {
        if (v.isFinite) {
          lo = min(lo, v);
          hi = max(hi, v);
        }
      }
    }
    final pad = (hi - lo) * 0.1;
    lo -= pad;
    hi += pad;
    double y(double v) => size.height - (v - lo) / (hi - lo) * size.height;
    final g = Paint()..color = grid;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), g);
    for (final v in [lo + pad, hi - pad]) {
      final tp = TextPainter(
        text: TextSpan(text: v.toStringAsFixed(2), style: TextStyle(color: grid, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(2, y(v) - (v > 0 ? 0 : tp.height)));
    }
    for (final (a, c) in lines) {
      if (a.length < 2) continue;
      final path = Path();
      for (var i = 0; i < a.length; i++) {
        final x = size.width * (i + _n - a.length) / (_n - 1);
        final v = a[i].isFinite ? a[i] : 0.0;
        i == 0 ? path.moveTo(x, y(v)) : path.lineTo(x, y(v));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
