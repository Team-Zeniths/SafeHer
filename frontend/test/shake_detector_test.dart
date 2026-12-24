import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/emergency/services/shake_detector.dart';

void main() {
  final t0 = DateTime(2026, 1, 1, 12);
  DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

  test('walking is not a shake', () {
    final d = ShakeDetector();
    for (var ms = 0; ms < 10000; ms += 20) {
      expect(d.addSample(5, at(ms)), false);
    }
  });

  test('four hard jolts in two seconds is a shake', () {
    final d = ShakeDetector();
    expect(d.addSample(25, at(0)), false);
    expect(d.addSample(25, at(250)), false);
    expect(d.addSample(25, at(500)), false);
    expect(d.addSample(25, at(750)), true);
  });

  test('one long jolt is counted once', () {
    final d = ShakeDetector();
    for (var ms = 0; ms < 140; ms += 20) {
      expect(d.addSample(30, at(ms)), false);
    }
  });

  test('slow jolts spread over many seconds do not count', () {
    final d = ShakeDetector();
    for (var i = 0; i < 6; i++) {
      expect(d.addSample(25, at(i * 1500)), false);
    }
  });

  test('after a shake it stays quiet for the cooldown', () {
    final d = ShakeDetector();
    for (var i = 0; i < 4; i++) {
      d.addSample(25, at(i * 250));
    }
    for (var i = 0; i < 6; i++) {
      expect(d.addSample(25, at(1000 + i * 250)), false);
    }
  });
}
