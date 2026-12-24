import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/emergency/providers/safety_timer_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an ignored prompt triggers exactly one SOS', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 1, 1, 12);
    var sosCount = 0;
    final timer = SafetyTimerProvider(onSos: () => sosCount++, clock: () => now);

    await timer.start(SafetyMode.reachSafely, 1);
    now = now.add(const Duration(minutes: 1));
    timer.tick();
    expect(timer.state, SafetyTimerState.prompting);

    now = now.add(const Duration(seconds: 31));
    timer.tick();
    timer.tick();
    expect(sosCount, 1);
    expect(timer.state, SafetyTimerState.off);
    timer.dispose();
  });

  test('an ignored shake prompt triggers exactly one SOS after 10 seconds', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 1, 1, 12);
    var sosCount = 0;
    final timer = SafetyTimerProvider(onSos: () => sosCount++, clock: () => now);

    timer.promptNow();
    timer.promptNow(); // a second shake changes nothing
    expect(timer.state, SafetyTimerState.prompting);
    expect(timer.isShakePrompt, true);

    now = now.add(const Duration(seconds: 5));
    timer.tick();
    expect(sosCount, 0);

    now = now.add(const Duration(seconds: 6));
    timer.tick();
    timer.tick();
    expect(sosCount, 1);
    expect(timer.state, SafetyTimerState.off);
    timer.dispose();
  });

  test('"I am safe" after a shake sends nothing and keeps the old timer', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 1, 1, 12);
    var sosCount = 0;
    final timer = SafetyTimerProvider(onSos: () => sosCount++, clock: () => now);

    await timer.start(SafetyMode.checkIn, 15);
    timer.promptNow();
    await timer.imSafe();

    expect(sosCount, 0);
    expect(timer.state, SafetyTimerState.running);
    expect(timer.mode, SafetyMode.checkIn);
    timer.dispose();
  });
}
