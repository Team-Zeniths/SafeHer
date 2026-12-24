import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SafetyMode { reachSafely, checkIn }

enum SafetyTimerState { off, running, prompting }

/// "Reach Safely" and check-in timers.
/// off -> running -> (deadline) -> prompting -> (no answer) -> SOS
///
/// We store the deadline (a time), not a ticking number, so a paused app
/// still knows it is late when it wakes up.
class SafetyTimerProvider extends ChangeNotifier {
  SafetyTimerProvider({required this.onSos, DateTime Function()? clock})
      : _now = clock ?? DateTime.now;

  static const promptTime = Duration(seconds: 30);
  // After a shake she may be in danger, so the answer window is shorter.
  static const shakePromptTime = Duration(seconds: 10);
  static const _kMode = 'safety_timer_mode';
  static const _kMinutes = 'safety_timer_minutes';
  static const _kDeadline = 'safety_timer_deadline';

  final VoidCallback onSos;
  final DateTime Function() _now;

  SafetyTimerState _state = SafetyTimerState.off;
  SafetyMode _mode = SafetyMode.reachSafely;
  int _minutes = 15;
  DateTime? _deadline;
  DateTime? _promptEnds;
  Timer? _ticker;
  bool _shakePrompt = false;
  SafetyTimerState _resumeState = SafetyTimerState.off;

  SafetyTimerState get state => _state;
  SafetyMode get mode => _mode;
  Duration get timeLeft => _until(_deadline);
  Duration get promptLeft => _until(_promptEnds);
  bool get isShakePrompt => _shakePrompt && _state == SafetyTimerState.prompting;

  Duration _until(DateTime? end) {
    if (end == null) return Duration.zero;
    final left = end.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Reload a timer that was running when the app was closed.
  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final deadline = prefs.getInt(_kDeadline);
    if (deadline == null || _state != SafetyTimerState.off) return;
    _mode = SafetyMode.values[prefs.getInt(_kMode) ?? 0];
    _minutes = prefs.getInt(_kMinutes) ?? 15;
    _run(DateTime.fromMillisecondsSinceEpoch(deadline));
  }

  Future<void> start(SafetyMode mode, int minutes) async {
    _mode = mode;
    _minutes = minutes;
    _run(_now().add(Duration(minutes: minutes)));
    await _save();
  }

  Future<void> stop() async {
    _ticker?.cancel();
    _shakePrompt = false;
    _state = SafetyTimerState.off;
    _deadline = null;
    _promptEnds = null;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kDeadline);
  }

  /// "I'm safe": Reach Safely ends, check-in starts the next round.
  Future<void> imSafe() async {
    if (_shakePrompt) {
      // A shake prompt only asks a question; it never changes the timer
      // that was (or was not) running before it.
      _shakePrompt = false;
      _promptEnds = null;
      _state = _resumeState;
      if (_state == SafetyTimerState.off) _ticker?.cancel();
      notifyListeners();
      return;
    }
    if (_mode == SafetyMode.reachSafely) {
      await stop();
    } else {
      await start(_mode, _minutes);
    }
  }

  Future<void> addMinutes(int minutes) async {
    _run(_now().add(Duration(minutes: minutes)));
    await _save();
  }

  Future<void> needHelp() async {
    // stop() changes the state at once, before its first await, so this
    // can only run once. The SOS must not wait for the disk write.
    final saved = stop();
    onSos();
    await saved;
  }

  /// Phone was shaken: ask "Are you safe?" now. Ignored if already asking.
  void promptNow() {
    if (_state == SafetyTimerState.prompting) return;
    _resumeState = _state;
    _shakePrompt = true;
    _state = SafetyTimerState.prompting;
    _promptEnds = _now().add(shakePromptTime);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    HapticFeedback.vibrate();
    notifyListeners();
  }

  void _run(DateTime deadline) {
    _shakePrompt = false;
    _deadline = deadline;
    _promptEnds = null;
    _state = SafetyTimerState.running;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    notifyListeners();
  }

  @visibleForTesting
  void tick() {
    if (_state == SafetyTimerState.running && timeLeft == Duration.zero) {
      _state = SafetyTimerState.prompting;
      _promptEnds = _now().add(promptTime);
      HapticFeedback.vibrate();
    } else if (_state == SafetyTimerState.prompting && promptLeft == Duration.zero) {
      // stop() changes the state at once, so this can only happen once.
      needHelp();
      return;
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final deadline = _deadline;
    if (deadline == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kMode, _mode.index);
    await prefs.setInt(_kMinutes, _minutes);
    await prefs.setInt(_kDeadline, deadline.millisecondsSinceEpoch);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
