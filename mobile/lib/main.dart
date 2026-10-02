import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'evaluation.dart';
import 'report_store.dart';
import 'sim_robot.dart';
import 'telemetry.dart';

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
  bool? _boxOnBoard;

  DateTime? _runStart;
  final _log = <Telemetry>[];
  Verdict? _verdict;
  String? _hash;
  String? _error;

  @override
  void dispose() {
    _sub?.cancel();
    _clock?.cancel();
    _robot.dispose();
    super.dispose();
  }

  void _connect() {
    _robot.start();
    _sub = _robot.stream.listen((t) {
      setState(() => _last = t);
      if (_runStart != null) _log.add(t);
    });
    // Repaint the link indicator and timer even when no packets arrive.
    _clock = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => setState(() {}),
    );
    setState(() => _connected = true);
  }

  bool get _linkOk =>
      _last != null &&
      DateTime.now().difference(_last!.receivedAt).inMilliseconds <=
          maxLinkGapSeconds * 1000;

  void _startTest() {
    // ponytail: camera recording starts here once the camera module is added (R-D-4).
    setState(() {
      _log.clear();
      _verdict = null;
      _hash = null;
      _error = null;
      _runStart = DateTime.now();
    });
  }

  Future<void> _endTest() async {
    final start = _runStart!;
    final end = DateTime.now();
    setState(() => _runStart = null);
    final m = measure(
      start: start,
      end: end,
      log: List.of(_log),
      boxOnBoard: _boxOnBoard,
    );
    final v = evaluate(_task, m, expected: _expected);
    try {
      final hash = await (await _store).append({
        'task': _task.name,
        if (_task == TestTask.robotGuidance)
          'expected_direction': _expected.name,
        'start_ts': start.toIso8601String(),
        'end_ts': end.toIso8601String(),
        'measurement': m.toJson(),
        'checks': v.checks.map((c) => c.toJson()).toList(),
        'result': v.passed ? 'PASS' : 'FAIL',
        'telemetry': _log.map((t) => t.toJson()).toList(),
        'video': null,
      });
      setState(() {
        _verdict = v;
        _hash = hash;
      });
    } on FileSystemException catch (e) {
      // Not saving the report is a lost result: say so loudly.
      setState(() => _error = 'Report NOT saved: $e');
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
          _TelemetryGrid(
            t: _last,
            elapsed: running ? DateTime.now().difference(_runStart!) : null,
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
            onPressed: !_connected ? null : (running ? _endTest : _startTest),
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
            // ponytail: stand-in for camera load detection (R-D-8); remove once the camera reports it.
            SwitchListTile(
              title: const Text('Box on board (sim only)'),
              value: _boxOnBoard ?? false,
              onChanged: (v) => setState(() => _boxOnBoard = v),
            ),
          ],
        ],
      ),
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
  const _TelemetryGrid({required this.t, required this.elapsed});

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
      // ponytail: motion state and direction come from camera tracking (R-D-5), not built yet.
      'Motion': '-',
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
