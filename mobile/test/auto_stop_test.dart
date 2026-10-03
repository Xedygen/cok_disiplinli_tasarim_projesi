import 'package:cdtp_monitor/evaluation.dart';
import 'package:cdtp_monitor/tracking.dart';
import 'package:flutter_test/flutter_test.dart';

const m0 = Measurement(
  durationS: 0,
  maxAbsTiltDeg: 0,
  faultSeen: false,
  linkGapsS: [],
);

String? stop(
  TestTask t, {
  int s = 5,
  Measurement m = m0,
  bool moved = false,
  int stillS = 0,
}) => autoStopReason(
  t,
  elapsed: Duration(seconds: s),
  m: m,
  moved: moved,
  stillFor: Duration(seconds: stillS),
);

void main() {
  test('static balance stops just after 30 s', () {
    expect(stop(TestTask.staticBalance, s: 30), isNull);
    expect(stop(TestTask.staticBalance, s: 31), '30 s reached');
  });

  test('guidance stops after moving and then holding 3 s', () {
    expect(stop(TestTask.robotGuidance, stillS: 10), isNull); // never moved
    expect(stop(TestTask.robotGuidance, moved: true, stillS: 2), isNull);
    expect(
      stop(TestTask.robotGuidance, moved: true, stillS: 3),
      'robot stopped',
    );
  });

  test('charging tasks stop once charging starts', () {
    const charged = Measurement(
      durationS: 4,
      maxAbsTiltDeg: 0,
      faultSeen: false,
      linkGapsS: [],
      chargeStartS: 2,
    );
    expect(stop(TestTask.charging), isNull);
    expect(stop(TestTask.integrated, m: charged), 'charging started');
  });

  test('every task has a time limit', () {
    for (final t in TestTask.values) {
      expect(stop(t, s: 120), 'time limit');
    }
  });

  test('stillFor counts time since the last real movement', () {
    final track = Track();
    for (var i = 0; i <= 10; i++) {
      track.add(Pose(Duration(milliseconds: i * 100), Pt(0, i * 0.1), 0));
    }
    for (var i = 1; i <= 30; i++) {
      track.add(
        Pose(Duration(milliseconds: 1000 + i * 100), const Pt(0, 1), 0),
      );
    }
    expect(track.stillFor(), const Duration(seconds: 3));
  });
}
