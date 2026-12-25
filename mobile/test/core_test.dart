import 'dart:convert';
import 'dart:io';

import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/report_store.dart';
import 'package:cdtp_monitor/telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 10, 2, 12);

Telemetry tel(
  double s, {
  RobotMode mode = RobotMode.balancing,
  bool charging = false,
  double tilt = 1,
  int? glove,
}) => Telemetry(
  robotMs: (s * 1000).round(),
  tiltDeg: tilt,
  charging: charging,
  batteryPct: 80,
  mode: mode,
  lastCmd: 0,
  gloveCmd: glove,
  receivedAt: t0.add(Duration(milliseconds: (s * 1000).round())),
);

List<Telemetry> everySecond(int n) => [
  for (var i = 1; i <= n; i++) tel(i.toDouble()),
];

DateTime at(double s) => t0.add(Duration(milliseconds: (s * 1000).round()));

void main() {
  videoTests();
  group('telemetry parsing', () {
    test('parses valid L2 json', () {
      final t = Telemetry.fromJson({
        't_ms': 5,
        'tilt_deg': 1,
        'charging': true,
        'battery_pct': 150,
        'mode': 4,
        'last_cmd': 0,
      }, t0);
      expect(t.mode, RobotMode.docked);
      expect(t.batteryPct, 100);
    });

    test('rejects bad mode and missing fields', () {
      expect(
        () => Telemetry.fromJson({
          't_ms': 5,
          'tilt_deg': 1,
          'charging': true,
          'battery_pct': 1,
          'mode': 9,
          'last_cmd': 0,
        }, t0),
        throwsFormatException,
      );
      expect(() => Telemetry.fromJson({'t_ms': 5}, t0), throwsFormatException);
    });
  });

  group('evaluation', () {
    test('static balance passes at 30 s with steady 1 Hz link', () {
      final m = measure(
        start: t0,
        end: at(30),
        log: everySecond(30),
        boxOnBoard: true,
      );
      expect(evaluate(TestTask.staticBalance, m).passed, isTrue);
    });

    test('a dropped or unseen box fails the task (R-E-1)', () {
      for (final box in [false, null]) {
        final m = measure(
          start: t0,
          end: at(30),
          log: everySecond(30),
          boxOnBoard: box,
        );
        expect(evaluate(TestTask.staticBalance, m).passed, isFalse);
      }
    });

    test('static balance fails when too short', () {
      final m = measure(start: t0, end: at(20), log: everySecond(20));
      expect(evaluate(TestTask.staticBalance, m).passed, isFalse);
    });

    test('link gap over 2 s fails the run', () {
      final log = everySecond(30)..removeRange(9, 13); // packets 10-13 missing
      final m = measure(start: t0, end: at(30), log: log);
      expect(m.linkGapsS, isNotEmpty);
      expect(evaluate(TestTask.staticBalance, m).passed, isFalse);
    });

    test('fault mode fails balance', () {
      final log = everySecond(30)..[10] = tel(11, mode: RobotMode.fault);
      final m = measure(start: t0, end: at(30), log: log);
      expect(evaluate(TestTask.staticBalance, m).passed, isFalse);
    });

    test('charging measured from first docked packet', () {
      final log = [
        tel(1),
        tel(2, mode: RobotMode.docked),
        tel(3, mode: RobotMode.docked),
        tel(5, mode: RobotMode.docked, charging: true),
      ];
      final m = measure(
        start: t0,
        end: at(6),
        log: log,
        atStation: true,
        boxOnBoard: true,
      );
      expect(m.chargeStartS, closeTo(3, 1e-9));
      expect(evaluate(TestTask.charging, m).passed, isTrue);
    });

    test('charging later than 5 s fails', () {
      final log = [
        for (var i = 1; i <= 8; i++)
          tel(i.toDouble(), mode: RobotMode.docked, charging: i == 8),
      ];
      final m = measure(start: t0, end: at(9), log: log);
      expect(evaluate(TestTask.charging, m).passed, isFalse);
    });

    test('guidance needs distance in 0.8-1.2 m and matching direction', () {
      // STOP, then FORWARD at 2 s; the camera sees motion 0.8 s later.
      Measurement g(double? d, Direction? dir) => measure(
        start: t0,
        end: at(5),
        log: [for (var i = 1; i <= 5; i++) tel(i.toDouble(), glove: i < 2 ? 0 : 1)],
        distanceM: d,
        direction: dir,
        boxOnBoard: true,
        firstMotionAfter: (_) => at(2.8),
      );
      expect(
        evaluate(
          TestTask.robotGuidance,
          g(1.0, Direction.forward),
          expected: Direction.forward,
        ).passed,
        isTrue,
      );
      expect(
        evaluate(
          TestTask.robotGuidance,
          g(1.3, Direction.forward),
          expected: Direction.forward,
        ).passed,
        isFalse,
      );
      expect(
        evaluate(
          TestTask.robotGuidance,
          g(1.0, Direction.backward),
          expected: Direction.forward,
        ).passed,
        isFalse,
      );
      expect(
        evaluate(
          TestTask.robotGuidance,
          g(null, null),
          expected: Direction.forward,
        ).passed,
        isFalse,
      );
    });
  });

  group('report store', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('reports'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('chain verifies and detects edits', () async {
      final store = ReportStore(dir);
      await store.append({'task': 'charging', 'result': 'FAIL'});
      await store.append({'task': 'charging', 'result': 'FAIL'});
      await store.append({'task': 'charging', 'result': 'PASS'});
      expect((await store.loadAll()).every((r) => r.valid), isTrue);

      // Flip the first FAIL to PASS without touching the hash.
      final f = File('${dir.path}/report_00001.json');
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      f.writeAsStringSync(jsonEncode({...j, 'result': 'PASS'}));

      final after = await store.loadAll();
      expect(after.map((r) => r.valid), [false, false, false]);
    });

    test('recomputed hash still breaks the chain for later reports', () async {
      final store = ReportStore(dir);
      await store.append({'result': 'FAIL'});
      await store.append({'result': 'FAIL'});

      final f = File('${dir.path}/report_00001.json');
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>
        ..remove('hash');
      j['result'] = 'PASS';
      f.writeAsStringSync(jsonEncode({...j, 'hash': hashBody(j)}));

      final after = await store.loadAll();
      expect(after[0].valid, isTrue); // self-consistent forgery...
      expect(after[1].valid, isFalse); // ...but the next link no longer matches
    });
  });
}

void videoTests() {
  test('video is moved, hashed and verifiable', () async {
    final dir = Directory.systemTemp.createTempSync('videos');
    addTearDown(() => dir.deleteSync(recursive: true));
    final src = File(
      '${dir.path}/../cdtp_src_${DateTime.now().microsecondsSinceEpoch}.mp4',
    )..writeAsBytesSync([1, 2, 3]);
    final store = ReportStore(Directory('${dir.path}/r'));
    final v = await store.addVideo(src.path, 'v1.mp4');
    expect(src.existsSync(), isFalse);
    expect(await store.verifyVideo(v.name, v.sha256), isTrue);
    File('${dir.path}/r/v1.mp4').writeAsBytesSync([9]);
    expect(await store.verifyVideo(v.name, v.sha256), isFalse);
  });
}
