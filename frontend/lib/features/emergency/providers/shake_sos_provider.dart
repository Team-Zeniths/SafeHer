import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/shake_detector.dart';

/// Listens to the accelerometer while the app is open and calls the
/// callback given to [start] when the phone is shaken hard.
class ShakeSosProvider extends ChangeNotifier {
  ShakeSosProvider() {
    _load();
  }

  static const _kEnabled = 'shake_sos_enabled';

  final ShakeDetector _detector = ShakeDetector();
  StreamSubscription<UserAccelerometerEvent>? _sub;
  VoidCallback? _onShake;

  bool _enabled = true;
  bool _sensorFailed = false;

  bool get enabled => _enabled;
  bool get sensorFailed => _sensorFailed;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_kEnabled) ?? true;
    notifyListeners();
    _listen();
  }

  /// Begin listening (called after login).
  void start(VoidCallback onShake) {
    _onShake = onShake;
    _listen();
  }

  /// Stop listening (called after logout).
  void stop() {
    _onShake = null;
    _sub?.cancel();
    _sub = null;
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, value);
    _listen();
  }

  void _listen() {
    _sub?.cancel();
    _sub = null;
    if (!_enabled || _onShake == null) return;
    _detector.reset();
    _sensorFailed = false;
    _sub = userAccelerometerEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).listen(
      (e) {
        final magnitude = sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        if (_detector.addSample(magnitude, DateTime.now())) {
          _onShake?.call();
        }
      },
      onError: (Object error) {
        debugPrint('Shake sensor error: $error');
        _sensorFailed = true;
        notifyListeners();
      },
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
