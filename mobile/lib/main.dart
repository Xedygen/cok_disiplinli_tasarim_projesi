import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'evaluation.dart';
import 'imu_control.dart';
import 'marker_camera.dart';

import 'package:share_plus/share_plus.dart';

import 'report_store.dart';
import 'robot_link.dart';
import 'telemetry.dart';
import 'tracking.dart';

void main() => runApp(const MonitorApp());

class MonitorApp extends StatelessWidget {
  const MonitorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CDTP Monitor',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    darkTheme: ThemeData(
      colorSchemeSeed: Colors.teal,
      brightness: Brightness.dark,
    ),
    home: const MonitorPage(),
  );
}

class MonitorPage extends StatefulWidget {
  const MonitorPage({super.key});

  @override
  State<MonitorPage> createState() => _MonitorPageState();
}

class _MonitorPageState extends State<MonitorPage> {
  RobotSource? _robot;
  LinkMonitor _link = LinkMonitor();
  late final Future<ReportStore> _store = getApplicationDocumentsDirectory()
      .then((d) => ReportStore(Directory('${d.path}/reports')));
  StreamSubscription<Telemetry>? _sub;
  Timer? _clock;

  Telemetry? get _last => _link.last;
  bool get _connected => _robot != null;
  TestTask _task = TestTask.staticBalance;
  Direction _expected = Direction.forward;

  MarkerCamera? _cam;
  String? _camError;
  StreamSubscription<Detection>? _detSub;
  Detection? _lastDet;
  CameraRun? _run;

  DateTime? _runStart;
  final _log = <Telemetry>[];
  Verdict? _verdict;
  String? _hash;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Repaint link, marker and timer indicators even when nothing arrives.
    _clock = Timer.periodic(const Duration(milliseconds: 250), (_) {
      setState(() {});
      _checkAutoStop();
    });
    _openCamera();
    _connect(); // no button press needed; the link heals itself after this
  }

  Future<void> _openCamera() async {
    try {
      final cam = await MarkerCamera.open();
      _detSub = cam.detections.listen((d) {
        _lastDet = d;
        _run?.add(d.t, robot: d.robot, box: d.box, station: d.station);
      }, onError: (Object e) => setState(() => _camError = 'Detection: $e'));
      setState(() => _cam = cam);
    } on CameraException catch (e) {
      setState(() => _camError = 'Camera: ${e.description ?? e.code}');
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _detSub?.cancel();
    _clock?.cancel();
    _robot?.dispose();
    _cam?.dispose();
    super.dispose();
  }

  bool _fresh(Corners? Function(Detection) pick) {
    final d = _lastDet, cam = _cam;
    return d != null &&
        pick(d) != null &&
        cam != null &&
        cam.now - d.t < const Duration(milliseconds: 500);
  }

  bool get _markerVisible => _fresh((d) => d.robot);
  bool get _stationVisible => _fresh((d) => d.station);

  /// Robot marker side as a fraction of the camera image's long side.
  double? get _markerScale {
    final r = _lastDet?.robot, size = _cam?.controller.value.previewSize;
    if (!_markerVisible || r == null || size == null) return null;
    final side =
        ((r[1] - r[0]).len + (r[2] - r[1]).len + (r[3] - r[2]).len + (r[0] - r[3]).len) / 4;
    return side / max(size.width, size.height);
  }

  /// Why Start Test is disabled; null when a test can start. Starting without
  /// telemetry or without the robot marker would only produce a FAIL report.
  String? get _startBlocker {
    if (!_connected) return 'Not connected to the robot';
    if (_cam == null) return 'Camera not ready';
    if (!_linkOk) return 'No telemetry in the last 2 s';
    if (!_markerVisible) return 'Robot marker not in view';
    return null;
  }

  /// Warning that does not block the start.
  String? get _startWarning {
    final s = _markerScale;
    return s != null && s < minMarkerScale
        ? 'Robot marker looks small: put the phone within 2 m of the robot'
        : null;
  }

  String get _motionText {
    final run = _run;
    if (run == null) return _markerVisible ? 'ready' : 'no marker';
    if (!run.calibrated) return 'calibrating: keep the robot still, front to the camera';
    final m = run.track.live(tiltDeg: _last?.tiltDeg);
    return m.direction == null
        ? m.state.name
        : '${m.state.name} ${m.direction!.name}';
  }

  Future<void> _connect() async {
    final RobotSource src = UdpRobot();
    try {
      await src.start();
    } on SocketException catch (e) {
      src.dispose();
      setState(
        () => _error = 'Cannot listen on UDP $telemetryPort: ${e.message}',
      );
      return;
    }
    _sub = src.stream.listen((t) {
      if (!_link.accept(t)) return; // duplicate or reordered packet
      setState(() {});
      if (_runStart != null) _log.add(t);
    });
    setState(() {
      _robot = src;
      _link = LinkMonitor();
      _error = null;
    });
  }

  void _disconnect() {
    _sub?.cancel();
    _sub = null;
    _robot?.dispose();
    setState(() => _robot = null);
  }

  bool get _linkOk => _link.ok(DateTime.now());

  Future<void> _startTest() async {
    final cam = _cam;
    if (cam == null) return;
    // Phone must be still on its stand: "up" is read once, here.
    final model = await cam.cameraModel();
    if (model == null) {
      setState(() => _error = 'No gravity reading from the phone; try again');
      return;
    }
    try {
      await cam.startRecording();
    } on CameraException catch (e) {
      setState(() => _error = 'Recording did not start: ${e.description}');
      return;
    }
    setState(() {
      _log.clear();
      _verdict = null;
      _hash = null;
      _error = null;
      _run = CameraRun(camera: model, startT: cam.now);
      _runStart = DateTime.now();
    });
  }

  void _checkAutoStop() {
    final start = _runStart, run = _run;
    if (start == null || run == null) return;
    final now = DateTime.now();
    final s = run.track.summary();
    final moved =
        s != null &&
        (s.distanceM >= autoStopMovedMetres ||
            s.headingChangeDeg.abs() >= autoStopTurnedDeg);
    final reason = autoStopReason(
      _task,
      elapsed: now.difference(start),
      m: measure(start: start, end: now, log: _log),
      moved: moved,
      stillFor: run.track.stillFor(),
    );
    if (reason != null) _endTest(reason: reason);
  }

  Future<void> _endTest({String reason = 'manual'}) async {
    final start = _runStart!;
    final end = DateTime.now();
    final run = _run!;
    setState(() {
      _runStart = null;
      _run = null;
    });
    final summary = run.track.summary();
    final camStart = run.startT ?? Duration.zero;
    final m = measure(
      start: start,
      end: end,
      log: List.of(_log),
      distanceM: summary?.distanceM,
      headingChangeDeg: summary?.headingChangeDeg,
      direction: summary?.direction,
      boxOnBoard: run.boxOnBoard(),
      atStation: run.atStation(),
      finalForwardM: summary?.forwardM,
      finalRightM: summary?.rightM,
      steps: _task == TestTask.integrated ? run.integratedSteps() : null,
      firstMotionAfter: (from) {
        final t = run.firstMotionAfter(camStart + from.difference(start));
        return t == null ? null : start.add(t - camStart);
      },
    );
    final v = evaluate(_task, m, expected: _expected);
    try {
      final store = await _store;
      final file = await _cam!.stopRecording();
      final stamp = start.toIso8601String().replaceAll(':', '-');
      final video = await store.addVideo(file.path, 'video_$stamp.mp4');
      final hash = await store.append({
        'report_id': '${_task.name}_$stamp',
        'task': _task.name,
        'source': 'robot',
        if (_task == TestTask.robotGuidance)
          'expected_direction': _expected.name,
        'start_ts': start.toIso8601String(),
        'end_ts': end.toIso8601String(),
        'measurement': m.toJson(),
        'checks': v.checks.map((c) => c.toJson()).toList(),
        'end_reason': reason,
        'result': v.passed ? 'PASS' : 'FAIL',
        'telemetry': _log.map((t) => t.toJson()).toList(),
        'video': {'file': video.name, 'sha256': video.sha256},
      });
      setState(() {
        _verdict = v;
        _hash = hash;
        _saved++;
      });
    } on FileSystemException catch (e) {
      // Not saving the report is a lost result: say so loudly.
      setState(() => _error = 'Report NOT saved: $e');
    } on CameraException catch (e) {
      setState(
        () => _error = 'Report NOT saved, video failed: ${e.description}',
      );
    }
  }

  int _tab = 0;
  int _saved = 0; // bumps the Reports tab so it reloads after a new report

  String _fmt(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _connectHint() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton(onPressed: _connect, child: const Text('Connect')),
      const Padding(
        padding: EdgeInsets.only(top: 4, bottom: 8),
        child: Text(
          'Join the $robotSsid Wi-Fi first. It has no internet; '
          'keep the phone on it when Android asks.',
        ),
      ),
    ],
  );

  Widget _testTab(BuildContext context) {
    final running = _runStart != null;
    final t = _last;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_connected) _connectHint(),
          Expanded(
            child: _verdict != null && !running
                ? _VerdictCard(verdict: _verdict!, hash: _hash!)
                : _CameraView(
                    cam: _cam,
                    error: _camError,
                    markerVisible: _markerVisible,
                    stationVisible: _stationVisible,
                  ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 64,
            child: _Cells(
              columns: 4,
              cells: {
                'Link': !_connected ? 'off' : (_linkOk ? 'ok' : 'LOST'),
                'Time': running
                    ? _fmt(DateTime.now().difference(_runStart!))
                    : '--:--',
                'Motion': _motionText,
                'Battery': t == null ? '-' : '${t.batteryPct}%',
              },
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<TestTask>(
                  initialValue: _task,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Task'),
                  items: [
                    for (final t in TestTask.values)
                      DropdownMenuItem(value: t, child: Text(taskLabels[t]!)),
                  ],
                  onChanged: running ? null : (t) => setState(() => _task = t!),
                ),
              ),
              if (_task == TestTask.robotGuidance) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<Direction>(
                    initialValue: _expected,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Direction'),
                    items: [
                      for (final d in Direction.values)
                        DropdownMenuItem(value: d, child: Text(d.name)),
                    ],
                    onChanged: running
                        ? null
                        : (d) => setState(() => _expected = d!),
                  ),
                ),
              ],
            ],
          ),
          if (!running && (_startBlocker ?? _startWarning) != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                (_startBlocker ?? _startWarning)!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: running
                ? _endTest
                : (_startBlocker == null ? _startTest : null),
            child: Text(running ? 'End Test' : 'Start Test'),
          ),
        ],
      ),
    );
  }

  Widget _robotTab() {
    final t = _last;
    String v(String Function(Telemetry t) f) => t == null ? '-' : f(t);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_connected)
            _connectHint()
          else
            _LinkBanner(
              ok: _linkOk,
              source: 'Robot UDP :$telemetryPort',
              link: _link,
              robot: _robot,
              onDisconnect: _runStart != null ? null : _disconnect,
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _Cells(
              columns: 2,
              cells: {
                'Mode': v((t) => t.mode.name),
                'Charging': v((t) => t.charging ? 'Yes' : 'No'),
                'Battery': v((t) => '${t.batteryPct}%'),
                'Tilt': v((t) => '${t.tiltDeg.toStringAsFixed(1)}°'),
                'Glove': gloveCmdName(t?.gloveCmd),
                'Last command': v((t) => gloveCmdName(t.lastCmd)),
                'Robot uptime': v(
                  (t) => _fmt(Duration(milliseconds: t.robotMs)),
                ),
                'Last packet': v(
                  (t) =>
                      '${DateTime.now().difference(t.receivedAt).inMilliseconds} ms ago',
                ),
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // Three tabs, none of them scrolls (Reports is a list, so it does).
    // IndexedStack keeps the camera and a running test alive across tabs.
    body: SafeArea(
      child: IndexedStack(
        index: _tab,
        children: [
          _testTab(context),
          _robotTab(),
          FutureBuilder<ReportStore>(
            future: _store,
            builder: (context, snap) => snap.hasData
                ? ReportsPage(key: ValueKey(_saved), store: snap.data!)
                : const Center(child: CircularProgressIndicator()),
          ),
          ImuControlPage(active: _tab == 3),
        ],
      ),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (i) => setState(() => _tab = i),
      destinations: [
        const NavigationDestination(icon: Icon(Icons.videocam), label: 'Test'),
        NavigationDestination(
          icon: Icon(_linkOk ? Icons.smart_toy : Icons.link_off),
          label: 'Robot',
        ),
        const NavigationDestination(
          icon: Icon(Icons.list_alt),
          label: 'Reports',
        ),
        const NavigationDestination(icon: Icon(Icons.tune), label: 'IMU'),
      ],
    ),
  );
}

class _CameraView extends StatelessWidget {
  final MarkerCamera? cam;
  final String? error;
  final bool markerVisible, stationVisible;
  const _CameraView({
    required this.cam,
    required this.error,
    required this.markerVisible,
    required this.stationVisible,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (error != null) {
      return Text(error!, style: TextStyle(color: cs.error));
    }
    final c = cam;
    if (c == null) return const Center(child: CircularProgressIndicator());
    return Stack(
      children: [
        // Fills the space the page gives it; the preview is cropped to fill it. Portrait preview is 1 : aspectRatio (sensor is landscape).
        SizedBox.expand(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: 300,
                height: 300 * c.controller.value.aspectRatio,
                child: CameraPreview(c.controller),
              ),
            ),
          ),
        ),
        Positioned(
          left: 8,
          top: 8,
          child: Chip(
            avatar: Icon(markerVisible ? Icons.check_circle : Icons.search),
            label: Text(markerVisible ? 'Robot marker' : 'No robot marker'),
          ),
        ),
        Positioned(
          left: 8,
          bottom: 8,
          child: Chip(
            avatar: Icon(stationVisible ? Icons.check_circle : Icons.search),
            label: Text(stationVisible ? 'Station' : 'No station marker'),
          ),
        ),
      ],
    );
  }
}

class _LinkBanner extends StatelessWidget {
  final bool ok;
  final String source;
  final LinkMonitor link;
  final RobotSource? robot;
  final VoidCallback? onDisconnect;
  const _LinkBanner({
    required this.ok,
    required this.source,
    required this.link,
    required this.robot,
    required this.onDisconnect,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = robot;
    final details = [
      source,
      '${link.received} packets',
      if (link.gaps.isNotEmpty) '${link.gaps.length} gaps > 2 s',
      if (link.stale > 0) '${link.stale} stale',
      if (r is UdpRobot && r.badPackets > 0) '${r.badPackets} bad',
      if (r is UdpRobot && r.reconnects > 0) '${r.reconnects} reconnects',
      if (r is UdpRobot && r.warning != null) r.warning!,
    ].join('  ·  ');
    return Card(
      color: ok ? cs.primaryContainer : cs.errorContainer,
      child: ListTile(
        leading: Icon(ok ? Icons.link : Icons.link_off),
        title: Text(
          ok
              ? 'Connected'
              : link.last == null
              ? 'Waiting for telemetry'
              : 'Link lost (> 2 s)',
        ),
        subtitle: Text(details),
        trailing: TextButton(
          onPressed: onDisconnect,
          child: const Text('Disconnect'),
        ),
      ),
    );
  }
}

/// Fills its box with equal cards, [columns] per row: no scrolling, no fixed aspect.
class _Cells extends StatelessWidget {
  final Map<String, String> cells;
  final int columns;
  const _Cells({required this.cells, required this.columns});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final e = cells.entries.toList();
    return Column(
      children: [
        for (var i = 0; i < e.length; i += columns)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = i; j < i + columns; j++)
                  Expanded(
                    child: j >= e.length
                        ? const SizedBox()
                        : Card(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Column(
                                  children: [
                                    Text(e[j].key, style: tt.labelMedium),
                                    Text(e[j].value, style: tt.titleLarge),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _VerdictCard extends StatelessWidget {
  final Verdict verdict;
  final String hash;
  const _VerdictCard({required this.verdict, required this.hash});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: verdict.passed ? cs.primaryContainer : cs.errorContainer,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                verdict.passed ? 'PASS' : 'FAIL',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              for (final c in verdict.checks)
                Text('${c.passed ? '✓' : '✗'} ${c.name}: ${c.detail}'),
              const SizedBox(height: 8),
              SelectableText(
                'Record hash: ${hash.substring(0, 12)}',
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ReportsPage extends StatefulWidget {
  final ReportStore store;
  const ReportsPage({super.key, required this.store});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late Future<List<StoredReport>> _reports = widget.store.loadAll();

  /// Video check per report file after Verify; absent until then.
  Map<String, bool?>? _video;
  bool _verifying = false;

  Future<void> _verify() async {
    setState(() => _verifying = true);
    try {
      final all = await widget.store.verifyAll();
      final broken = all.where((e) => !e.report.valid).length;
      final badVideo = all.where((e) => e.video == false).length;
      setState(() {
        _reports = Future.value([for (final e in all) e.report]);
        _video = {for (final e in all) e.report.file: e.video};
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            broken == 0 && badVideo == 0
                ? 'All ${all.length} reports and videos verified'
                : '$broken reports fail the hash chain, $badVideo videos missing or changed',
          ),
        ),
      );
    } on FileSystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Verify failed: $e')));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _share(StoredReport r) async {
    final files = [XFile(widget.store.fileOf(r.file).path)];
    final v = r.body['video'];
    if (v is Map && v['file'] is String) {
      try {
        final f = widget.store.fileOf(v['file'] as String);
        if (await f.exists()) files.add(XFile(f.path));
      } on ArgumentError {
        // Bad name in a tampered report: share the JSON only.
      }
    }
    await SharePlus.instance.share(
      ShareParams(files: files, subject: 'CDTP report ${r.file}'),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Reports'),
      actions: [
        TextButton(
          onPressed: _verifying ? null : _verify,
          child: Text(_verifying ? 'Verifying' : 'Verify'),
        ),
      ],
    ),
    body: FutureBuilder<List<StoredReport>>(
      future: _reports,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Could not read reports: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final reports = snap.data!.reversed.toList();
        if (reports.isEmpty) return const Center(child: Text('No reports yet'));
        final err = Theme.of(context).colorScheme.error;
        return ListView(
          children: [
            for (final r in reports)
              Builder(
                builder: (context) {
                  final video = _video?[r.file];
                  final ok = r.valid && video != false;
                  return ListTile(
                    leading: Icon(
                      ok ? Icons.verified : Icons.gpp_bad,
                      color: ok ? null : err,
                    ),
                    title: Text(
                      '${r.body['task'] ?? '?'}: ${r.body['result'] ?? '?'}',
                    ),
                    subtitle: Text(
                      !r.valid
                          ? 'TAMPERED or corrupt: ${r.file}'
                          : video == false
                          ? 'Video missing or changed: ${r.file}'
                          : '${r.body['start_ts']}  ·  ${r.hash.substring(0, 12)}'
                                '${video == true ? '  ·  video ok' : ''}',
                    ),
                    trailing: const Icon(Icons.share),
                    onTap: () => _share(r),
                  );
                },
              ),
          ],
        );
      },
    ),
  );
}
