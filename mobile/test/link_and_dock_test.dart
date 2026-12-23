// UDP datagram parsing, live link monitoring, station/docking judgement (R-D-2, R-D-6),
// and report verification (R-D-9).
import 'dart:convert';
import 'dart:io';

import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/report_store.dart';
import 'package:cdtp_monitor/telemetry.dart';
import 'package:cdtp_monitor/tracking.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 11, 20, 12);
DateTime at(double s) => t0.add(Duration(milliseconds: (s * 1000).round()));

Telemetry tel(
  double s, {
  int? robotMs,
  RobotMode mode = RobotMode.balancing,
  bool charging = false,
  double tilt = 1,
  int battery = 80,
}) => Telemetry(
  robotMs: robotMs ?? (s * 1000).round(),
  tiltDeg: tilt,
  charging: charging,
  batteryPct: battery,
  mode: mode,
  lastCmd: 0,
  receivedAt: at(s),
);

/// Axis-aligned square marker in image pixels.
Corners sq(double cx, double cy, double side) {
  final h = side / 2;
  return [
    Pt(cx - h, cy - h),
    Pt(cx + h, cy - h),
    Pt(cx + h, cy + h),
    Pt(cx - h, cy + h),
  ];
}

void main() {
  group('UDP datagram', () {
    test('parses the exact firmware packet', () {
      // Byte-for-byte what link_send() in firmware/robot/src/link.cpp prints.
      const raw =
          '{"t_ms":1234,"tilt_deg":-0.40,"charging":false,"battery_pct":87,"mode":1,"last_cmd":0,"glove_cmd":3}';
      final t = parseDatagram(utf8.encode(raw), t0)!;
      expect(t.robotMs, 1234);
      expect(t.tiltDeg, closeTo(-0.4, 1e-9));
      expect(t.charging, isFalse);
      expect(t.batteryPct, 87);
      expect(t.mode, RobotMode.balancing);
      expect(t.lastCmd, 0);
      expect(t.gloveCmd, 3);
      expect(gloveCmdName(t.gloveCmd), 'LEFT');
      expect(t.receivedAt, t0);
    });

    test('every firmware mode 0-5 maps, 6 is rejected', () {
      String pkt(int mode) =>
          '{"t_ms":1,"tilt_deg":0,"charging":true,"battery_pct":5,"mode":$mode,"last_cmd":255}';
      for (var m = 0; m <= 5; m++) {
        expect(parseDatagram(utf8.encode(pkt(m)), t0)!.mode.index, m);
      }
      expect(parseDatagram(utf8.encode(pkt(6)), t0), isNull);
    });

    test('garbage is null, not an exception', () {
      for (final bad in [
        [0xff, 0xfe, 0x00],
        utf8.encode('not json'),
        utf8.encode('[1,2,3]'),
        utf8.encode('{"t_ms":1}'),
        utf8.encode(
          '{"t_ms":"x","tilt_deg":0,"charging":false,'
          '"battery_pct":1,"mode":0,"last_cmd":0}',
        ),
      ]) {
        expect(parseDatagram(bad, t0), isNull);
      }
    });
  });

  group('LinkMonitor', () {
    test('5 Hz stream has no gaps and is ok', () {
      final l = LinkMonitor();
      for (var i = 0; i < 25; i++) {
        expect(l.accept(tel(i * 0.2)), isTrue);
      }
      expect(l.gaps, isEmpty);
      expect(l.received, 25);
      expect(l.ok(at(4.8 + 1.9)), isTrue);
      expect(l.ok(at(4.8 + 2.1)), isFalse);
    });

    test('records a gap over 2 s with its start time', () {
      final l = LinkMonitor()
        ..accept(tel(1))
        ..accept(tel(1.2))
        ..accept(tel(3.6));
      expect(l.gaps, hasLength(1));
      expect(l.gaps.single.at, at(1.2));
      expect(l.gaps.single.length, const Duration(milliseconds: 2400));
    });

    test('exactly 2 s is not a gap', () {
      final l = LinkMonitor()
        ..accept(tel(1))
        ..accept(tel(3));
      expect(l.gaps, isEmpty);
    });

    test('drops duplicates and reordered packets', () {
      final l = LinkMonitor()..accept(tel(1));
      expect(l.accept(tel(1.1, robotMs: 1000)), isFalse); // duplicate
      expect(l.accept(tel(1.2, robotMs: 800)), isFalse); // older
      expect(l.stale, 2);
      expect(l.last!.robotMs, 1000);
    });

    test('robot reboot (uptime restarts) is accepted', () {
      final l = LinkMonitor()..accept(tel(60, robotMs: 60000));
      expect(l.accept(tel(61, robotMs: 300)), isTrue);
      expect(l.last!.robotMs, 300);
    });

    test('quick reboot (uptime < 10 s) is accepted after a silence', () {
      final l = LinkMonitor()..accept(tel(10, robotMs: 8000));
      expect(l.accept(tel(10.1, robotMs: 7900)), isFalse); // reordered
      expect(l.accept(tel(14, robotMs: 1500)), isTrue); // rebooted, 4 s gap
      expect(l.gaps, hasLength(1));
    });
  });

  group('station marker', () {
    test('near when centres are within 3 station sides', () {
      final station = sq(500, 500, 40);
      expect(nearStation(sq(560, 500, 40), station), isTrue); // 1.5 sides
      expect(nearStation(sq(500, 619, 40), station), isTrue); // 2.98 sides
      expect(nearStation(sq(500, 621, 40), station), isFalse);
      expect(nearStation(sq(700, 700, 40), station), isFalse);
    });

    test('rule scales with distance to the camera', () {
      // Camera twice as far away: everything half the size, same verdict.
      expect(nearStation(sq(530, 500, 20), sq(500, 500, 20)), isTrue);
      expect(nearStation(sq(570, 500, 20), sq(500, 500, 20)), isFalse);
    });

    test('CameraRun.atStation: null unseen, needs a recent sighting', () {
      Duration ms(int v) => Duration(milliseconds: v);
      final run = CameraRun();
      run.add(ms(0), robot: sq(100, 100, 40));
      expect(run.atStation(), isNull);
      run.add(ms(100), robot: sq(100, 100, 40), station: sq(400, 400, 40));
      expect(run.atStation(), isFalse);
      run.add(ms(200), robot: sq(410, 400, 40), station: sq(400, 400, 40));
      expect(run.atStation(), isTrue);
      run.add(ms(900)); // nothing detected, still within 1 s
      expect(run.atStation(), isTrue);
      run.add(ms(1300));
      expect(run.atStation(), isFalse);
    });
  });

  group('docking judgement', () {
    List<Telemetry> dockLog({double tilt = 6, int endBattery = 41}) => [
      tel(1, battery: 40),
      tel(2, mode: RobotMode.docking, battery: 40),
      tel(3, mode: RobotMode.docked, tilt: tilt, battery: 40),
      tel(4, mode: RobotMode.docked, tilt: tilt, charging: true, battery: 40),
      tel(
        6,
        mode: RobotMode.docked,
        tilt: tilt,
        charging: true,
        battery: endBattery,
      ),
    ];
    Check docked(Measurement m) => evaluate(
      TestTask.charging,
      m,
    ).checks.firstWhere((c) => c.name == 'docked at station');

    test('passes at the station, leaning onto the pins, battery steady', () {
      final m = measure(start: t0, end: at(7), log: dockLog(), atStation: true);
      expect(m.dockedTiltDeg, 6);
      expect(m.batteryDropPct, -1);
      expect(docked(m).passed, isTrue);
      expect(evaluate(TestTask.charging, m).passed, isTrue);
    });

    test('fails when the camera never saw the station', () {
      final m = measure(start: t0, end: at(7), log: dockLog());
      expect(docked(m).passed, isFalse);
      expect(docked(m).detail, contains('station marker not seen'));
    });

    test('fails away from the station even if charging is reported', () {
      final m = measure(
        start: t0,
        end: at(7),
        log: dockLog(),
        atStation: false,
      );
      expect(docked(m).passed, isFalse);
    });

    test('fails when lying over (tilt beyond the docked posture)', () {
      final m = measure(
        start: t0,
        end: at(7),
        log: dockLog(tilt: dockedTiltMaxDeg + 5),
        atStation: true,
      );
      expect(docked(m).passed, isFalse);
    });

    test('fails when the battery falls while "charging"', () {
      final m = measure(
        start: t0,
        end: at(7),
        log: dockLog(endBattery: 40 - batteryDropMaxPct - 1),
        atStation: true,
      );
      expect(docked(m).passed, isFalse);
    });
  });

  group('measurement', () {
    test('static balance counts time until the fall, not the run length', () {
      final log = [
        for (var i = 1; i <= 35; i++) tel(i.toDouble(), tilt: i >= 20 ? 60 : 1),
      ];
      final m = measure(start: t0, end: at(35), log: log);
      expect(m.fallS, 20);
      expect(evaluate(TestTask.staticBalance, m).passed, isFalse);
    });

    test('a 31 s run without a fall passes static balance', () {
      final log = [for (var i = 1; i <= 31; i++) tel(i.toDouble())];
      final m = measure(start: t0, end: at(31), log: log);
      expect(m.fallS, isNull);
      expect(evaluate(TestTask.staticBalance, m).passed, isTrue);
    });

    test('link gaps are logged with their start time in the report', () {
      final log = [tel(1), tel(2), tel(5.5), tel(6)];
      final m = measure(start: t0, end: at(6.5), log: log);
      final gaps = m.toJson()['link_gaps'] as List;
      expect(gaps, hasLength(1));
      expect(gaps.single, {'at_s': 2.0, 'gap_s': 3.5});
    });

    test('final position comes from the camera summary', () {
      final run = CameraRun();
      // Robot drives 1 m straight ahead along the image's -y (top of image).
      Corners marker(double y) => sq(500, 500 - y * 400, 40);
      for (var i = 0; i < 5; i++) {
        run.add(Duration(milliseconds: i * 100), robot: marker(0));
      }
      run.add(const Duration(milliseconds: 600), robot: marker(0));
      run.add(const Duration(seconds: 3), robot: marker(1));
      final s = run.track.summary()!;
      expect(s.forwardM, closeTo(1, 1e-6));
      expect(s.rightM, closeTo(0, 1e-6));
      expect(s.direction, Direction.forward);
    });
  });

  group('report verify', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('verify'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('verifyAll checks chain and video per report', () async {
      final store = ReportStore(dir);
      File('${dir.path}/v1.mp4').writeAsBytesSync([1, 2, 3]);
      expect(await store.verifyVideo('v1.mp4', 'wrong'), isFalse);
      await store.append({'result': 'PASS'});
      await store.append({
        'result': 'PASS',
        'video': {
          'file': 'v1.mp4',
          'sha256': // SHA-256 of bytes 01 02 03
              '039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81',
        },
      });
      var all = await store.verifyAll();
      expect(all.map((e) => e.report.valid), [true, true]);
      expect(all.map((e) => e.video), [null, true]);

      File('${dir.path}/v1.mp4').writeAsBytesSync([1, 2, 4]);
      all = await store.verifyAll();
      expect(all.last.report.valid, isTrue);
      expect(all.last.video, isFalse);
    });

    test('video names from report JSON cannot escape the folder', () async {
      final store = ReportStore(dir);
      for (final bad in ['../x.mp4', '/etc/passwd', 'a/b.mp4', '..', '']) {
        expect(() => store.fileOf(bad), throwsArgumentError);
        expect(await store.verifyVideo(bad, 'x'), isFalse);
      }
      expect(store.fileOf('v.mp4').path, '${dir.path}/v.mp4');
    });
  });
}
