/// Decides whether a stream of acceleration readings is a deliberate shake.
///
/// Pure Dart (no Flutter, no sensors) so it can be unit-tested with fake
/// numbers. One "peak" = one hard jolt. A shake = [peaksNeeded] peaks
/// inside [window]. After a shake it stays quiet for [cooldown].
class ShakeDetector {
  ShakeDetector({
    this.threshold = 18, // m/s^2, gravity already removed. Walking is ~3-6.
    this.peaksNeeded = 4,
    this.window = const Duration(milliseconds: 2000),
    this.minGap = const Duration(milliseconds: 150),
    this.cooldown = const Duration(seconds: 10),
  });

  final double threshold;
  final int peaksNeeded;
  final Duration window;
  final Duration minGap;
  final Duration cooldown;

  final List<DateTime> _peaks = [];
  DateTime? _lastPeak;
  DateTime? _lastShake;

  /// Feed one reading. Returns true when a shake has just been detected.
  bool addSample(double magnitude, DateTime now) {
    final lastShake = _lastShake;
    if (lastShake != null && now.difference(lastShake) < cooldown) return false;
    if (magnitude < threshold) return false;

    final lastPeak = _lastPeak;
    if (lastPeak != null && now.difference(lastPeak) < minGap) return false;

    _lastPeak = now;
    _peaks.add(now);
    _peaks.removeWhere((t) => now.difference(t) > window);

    if (_peaks.length >= peaksNeeded) {
      _peaks.clear();
      _lastShake = now;
      return true;
    }
    return false;
  }

  void reset() {
    _peaks.clear();
    _lastPeak = null;
    _lastShake = null;
  }
}
