import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/services/api_service.dart';

enum EmergencyStatus { idle, counting, active, sent }

/// Manages SOS / emergency feature state, siren audio, and flashlight.
class EmergencyProvider extends ChangeNotifier {
  EmergencyStatus _status = EmergencyStatus.idle;
  int _countdown = 5;
  bool _isSirenOn = false;
  bool _isFlashlightOn = false;
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _lastError;

  // One SOS event = one ID, one time. Retries reuse both.
  String? _eventId;
  DateTime? _triggeredAt;
  bool _saved = false;
  bool _sending = false;
  int _countdownRun = 0; // lets an old countdown loop know it is stale

  /// True only after the backend accepted the record.
  bool get isSaved => _saved;
  bool get isSending => _sending;

  EmergencyStatus get status => _status;
  int get countdown => _countdown;
  bool get isSirenOn => _isSirenOn;
  bool get isFlashlightOn => _isFlashlightOn;
  bool get isSosActive => _status == EmergencyStatus.active;
  /// Non-null when the last SOS log call failed to reach the backend.
  /// The siren/UI still stay active — this is surfaced so the screen can
  /// show a small "not confirmed sent" banner without blocking the flow.
  String? get lastError => _lastError;

  /// Start the SOS countdown and automatically start the loud emergency siren.
  Future<void> startCountdown() async {
    // Ignore if a countdown or an SOS is already running.
    if (_status != EmergencyStatus.idle) return;
    final run = ++_countdownRun;
    _status = EmergencyStatus.counting;
    _countdown = 5;
    notifyListeners();

    // Automate siren sound immediately on SOS button click
    await startSiren();

    bool stillMine() => run == _countdownRun && _status == EmergencyStatus.counting;

    while (_countdown > 0 && stillMine()) {
      await Future.delayed(const Duration(seconds: 1));
      if (!stillMine()) return;
      _countdown--;
      notifyListeners();
    }

    if (stillMine()) await triggerSos();
  }

  void cancelCountdown() {
    if (_status == EmergencyStatus.counting) {
      _countdownRun++;
      _status = EmergencyStatus.idle;
      _countdown = 5;
      stopSiren();
      notifyListeners();
    }
  }

  /// Activate SOS. [silent] means no siren (used by the safety timers).
  /// Calling it again while an SOS is active does nothing.
  Future<void> triggerSos({bool silent = false}) async {
    if (_status == EmergencyStatus.active) return;
    _status = EmergencyStatus.active;
    _eventId = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    _triggeredAt = DateTime.now().toUtc();
    _saved = false;
    _sending = false;
    _lastError = null;
    notifyListeners();

    if (!silent && !_isSirenOn) await startSiren();
    await sendSos();

    // TODO: Alert guardians (Phase 2)
  }

  /// Save the active SOS to the backend, trying up to 3 times.
  Future<void> sendSos() async {
    final id = _eventId;
    if (id == null || _sending || _saved) return;
    _sending = true;
    _lastError = null;
    notifyListeners();

    bool cancelled() => _eventId != id;

    for (var attempt = 1; attempt <= 3 && !cancelled(); attempt++) {
      try {
        final position = await _getCurrentPosition();
        if (cancelled()) break;
        await ApiService.instance.post(
          'accounts/sos-log/',
          data: {
            'client_id': id,
            'location_lat': position.latitude,
            'location_lng': position.longitude,
            'triggered_at': _triggeredAt!.toIso8601String(),
          },
        );
        if (cancelled()) {
          // She cancelled while the request was on its way.
          await _notifyCancel(id);
        } else {
          _saved = true;
          _lastError = null;
        }
        break;
      } catch (e) {
        debugPrint('SOS log failed (attempt $attempt): $e');
        if (cancelled()) break;
        _lastError = 'SOS not saved. Check location and internet.';
        if (attempt < 3) await Future.delayed(const Duration(seconds: 3));
      }
    }

    if (!cancelled()) {
      _sending = false;
      notifyListeners();
    }
  }

  Future<void> cancelSos() async {
    if (_status != EmergencyStatus.active) return;
    final id = _eventId!;
    _eventId = null;
    _saved = false;
    _sending = false;
    _status = EmergencyStatus.idle;
    await stopSiren();
    notifyListeners();
    await _notifyCancel(id);
  }

  Future<void> _notifyCancel(String id) async {
    try {
      await ApiService.instance.post('accounts/sos-log/cancel/', data: {'client_id': id});
    } catch (e) {
      debugPrint('SOS cancel notify failed: $e');
    }
  }

  /// Ask for location access while she is looking at the phone, not later
  /// during an unattended SOS.
  Future<bool> ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return permission == LocationPermission.whileInUse || permission == LocationPermission.always;
  }

  /// Requests location permission if needed and returns the current
  /// position. Throws if permission is permanently denied or location
  /// services are off — callers must catch this.
  Future<Position> _getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Location permission denied.');
      }
    }
    if (permission == LocationPermission.deniedForever) {
      throw Exception('Location permission permanently denied.');
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      // No fresh GPS fix: an older location is better than none.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return last;
      rethrow;
    }
  }

  /// Start loud emergency siren audio in loop mode.
  Future<void> startSiren() async {
    _isSirenOn = true;
    notifyListeners();
    try {
      await _audioPlayer.stop();
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.setVolume(1.0);
      await _audioPlayer.play(AssetSource('sounds/siren.wav'));
    } catch (e) {
      debugPrint('Siren audio play error: $e');
    }
  }

  /// Stop siren audio.
  Future<void> stopSiren() async {
    _isSirenOn = false;
    notifyListeners();
    try {
      await _audioPlayer.stop();
    } catch (e) {
      debugPrint('Siren audio stop error: $e');
    }
  }

  /// Toggle siren audio on/off.
  Future<void> toggleSiren() async {
    if (_isSirenOn) {
      await stopSiren();
    } else {
      await startSiren();
    }
  }

  void toggleFlashlight() {
    _isFlashlightOn = !_isFlashlightOn;
    notifyListeners();
  }

  void reset() {
    _countdownRun++;
    _eventId = null;
    _saved = false;
    _sending = false;
    _lastError = null;
    _status = EmergencyStatus.idle;
    _countdown = 5;
    stopSiren();
    _isFlashlightOn = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    super.dispose();
  }
}
