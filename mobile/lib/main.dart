import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'evaluation.dart';
import 'marker_camera.dart';
import 'report_store.dart';
import 'sim_robot.dart';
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
  final _robot = SimRobot();
  late final Future<ReportStore> _store = getApplicationDocumentsDirectory()
      .then((d) => ReportStore(Directory('${d.path}/reports')));
  StreamSubscription<Telemetry>? _sub;
  Timer? _clock;

  Telemetry? _last;
  bool _connected = false;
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
  }

  Future<void> _openCamera() async {
    try {
      final cam = await MarkerCamera.open();
      _detSub = cam.detections.listen((d) {
        _lastDet = d;
        _run?.add(d.t, robot: d.robot, box: d.box);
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
    _robot.dispose();
    _cam?.dispose();
    super.dispose();
  }

  bool get _markerVisible {
    final d = _lastDet, cam = _cam;
    return d != null &&
        d.robot != null &&
        cam != null &&
        cam.now - d.t < const Duration(milliseconds: 500);
  }

  String get _motionText {
    final run = _run;
    if (run == null) return _markerVisible ? 'ready' : 'no marker';
    if (!run.calibrated) return 'calibrating';
    final m = run.track.live(tiltDeg: _last?.tiltDeg);
    return m.direction == null
        ? m.state.name
        : '${m.state.name} ${m.direction!.name}';
  }

  void _connect() {
    _robot.start();
    _sub = _robot.stream.listen((t) {
      setState(() => _last = t);
      if (_runStart != null) _log.add(t);
    });
    setState(() => _connected = true);
  }

  bool get _linkOk =>
      _last != null &&
      DateTime.now().difference(_last!.receivedAt).inMilliseconds <=
          maxLinkGapSeconds * 1000;

  Future<void> _startTest() async {
    final cam = _cam;
    if (cam == null) return;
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
      _run = CameraRun();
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
    final m = measure(
      start: start,
      end: end,
      log: List.of(_log),
      distanceM: summary?.distanceM,
      headingChangeDeg: summary?.headingChangeDeg,
      direction: summary?.direction,
      boxOnBoard: run.boxOnBoard(),
    );
    final v = evaluate(_task, m, expected: _expected);
    try {
      final store = await _store;
      final file = await _cam!.stopRecording();
      final stamp = start.toIso8601String().replaceAll(':', '-');
      final video = await store.addVideo(file.path, 'video_$stamp.mp4');
      final hash = await store.append({
        'task': _task.name,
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

  @override
  Widget build(BuildContext context) {
    final running = _runStart != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('CDTP Monitor'),
        actions: [
          IconButton(
            tooltip: 'Reports',
            icon: const Icon(Icons.list_alt),
            onPressed: () async {
              final store = await _store;
              if (!context.mounted) return;
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ReportsPage(store: store)),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_connected)
            FilledButton(
              onPressed: _connect,
              child: const Text('Connect to robot (simulated)'),
            )
          else
            _LinkBanner(ok: _linkOk),
          const SizedBox(height: 16),
          _CameraView(
            cam: _cam,
            error: _camError,
            markerVisible: _markerVisible,
          ),
          const SizedBox(height: 16),
          _TelemetryGrid(
            t: _last,
            elapsed: running ? DateTime.now().difference(_runStart!) : null,
            motion: _motionText,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<TestTask>(
            initialValue: _task,
            decoration: const InputDecoration(labelText: 'Task'),
            items: [
              for (final t in TestTask.values)
                DropdownMenuItem(value: t, child: Text(taskLabels[t]!)),
            ],
            onChanged: running ? null : (t) => setState(() => _task = t!),
          ),
          if (_task == TestTask.robotGuidance)
            DropdownButtonFormField<Direction>(
              initialValue: _expected,
              decoration: const InputDecoration(
                labelText: 'Expected direction',
              ),
              items: [
                for (final d in Direction.values)
                  DropdownMenuItem(value: d, child: Text(d.name)),
              ],
              onChanged: running ? null : (d) => setState(() => _expected = d!),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: !_connected || _cam == null
                ? null
                : (running ? _endTest : _startTest),
            child: Text(running ? 'End Test' : 'Start Test'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_verdict != null) _VerdictCard(verdict: _verdict!, hash: _hash!),
          if (_connected) ...[
            const Divider(height: 32),
            Text('Simulator', style: Theme.of(context).textTheme.titleSmall),
            SwitchListTile(
              title: const Text('Docked'),
              value: _robot.docked,
              onChanged: (v) => setState(() => _robot.setDocked(v)),
            ),
            SwitchListTile(
              title: const Text('Drop link'),
              value: _robot.dropLink,
              onChanged: (v) => setState(() => _robot.dropLink = v),
            ),
          ],
        ],
      ),
    );
  }
}

class _CameraView extends StatelessWidget {
  final MarkerCamera? cam;
  final String? error;
  final bool markerVisible;
  const _CameraView({
    required this.cam,
    required this.error,
    required this.markerVisible,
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
        // Fixed height so the controls stay on screen; the preview is cropped
        // to fill it. Portrait preview is 1 : aspectRatio (sensor is landscape).
        SizedBox(
          height: 280,
          width: double.infinity,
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
      ],
    );
  }
}

class _LinkBanner extends StatelessWidget {
  final bool ok;
  const _LinkBanner({required this.ok});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: ok ? cs.primaryContainer : cs.errorContainer,
      child: ListTile(
        leading: Icon(ok ? Icons.link : Icons.link_off),
        title: Text(ok ? 'Connected' : 'Link lost (> 2 s)'),
      ),
    );
  }
}

class _TelemetryGrid extends StatelessWidget {
  final Telemetry? t;
  final Duration? elapsed;
  final String motion;
  const _TelemetryGrid({
    required this.t,
    required this.elapsed,
    required this.motion,
  });

  @override
  Widget build(BuildContext context) {
    String fmt(Duration d) =>
        '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    final cells = {
      'Charging': t == null ? '-' : (t!.charging ? 'Yes' : 'No'),
      'Battery': t == null ? '-' : '${t!.batteryPct}%',
      'Tilt': t == null ? '-' : '${t!.tiltDeg.toStringAsFixed(1)}°',
      'Mode': t?.mode.name ?? '-',
      'Time': elapsed == null ? '--:--' : fmt(elapsed!),
      'Motion': motion,
    };
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1.6,
      children: [
        for (final e in cells.entries)
          Card(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(e.key, style: Theme.of(context).textTheme.labelMedium),
                Text(e.value, style: Theme.of(context).textTheme.titleLarge),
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
      margin: const EdgeInsets.only(top: 16),
      color: verdict.passed ? cs.primaryContainer : cs.errorContainer,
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
    );
  }
}

class ReportsPage extends StatelessWidget {
  final ReportStore store;
  const ReportsPage({super.key, required this.store});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reports')),
    body: FutureBuilder<List<StoredReport>>(
      future: store.loadAll(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Could not read reports: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final reports = snap.data!.reversed.toList();
        if (reports.isEmpty) return const Center(child: Text('No reports yet'));
        return ListView(
          children: [
            for (final r in reports)
              ListTile(
                leading: Icon(
                  r.valid ? Icons.verified : Icons.gpp_bad,
                  color: r.valid ? null : Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  '${r.body['task'] ?? '?'}: ${r.body['result'] ?? '?'}',
                ),
                subtitle: Text(
                  r.valid
                      ? '${r.body['start_ts']}  ·  ${r.hash.substring(0, 12)}'
                      : 'TAMPERED or corrupt: ${r.file}',
                ),
              ),
          ],
        );
      },
    ),
  );
}
