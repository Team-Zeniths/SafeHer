import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_sizes.dart';
import '../providers/emergency_provider.dart';
import '../providers/safety_timer_provider.dart';
import '../providers/shake_sos_provider.dart';

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Card on the Journey tab to start and stop the safety timers.
class SafetyTimerCard extends StatefulWidget {
  const SafetyTimerCard({super.key});

  @override
  State<SafetyTimerCard> createState() => _SafetyTimerCardState();
}

class _SafetyTimerCardState extends State<SafetyTimerCard> {
  int _minutes = 15;

  Future<void> _start(SafetyMode mode) async {
    final timer = context.read<SafetyTimerProvider>();
    final messenger = ScaffoldMessenger.of(context);
    var allowed = false;
    try {
      allowed = await context.read<EmergencyProvider>().ensureLocationPermission();
    } catch (e) {
      debugPrint('Location permission check failed: $e');
    }
    if (!allowed) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Turn on location and allow access first.')),
      );
      return;
    }
    await timer.start(mode, _minutes);
  }

  @override
  Widget build(BuildContext context) {
    final timer = context.watch<SafetyTimerProvider>();
    final ep = context.watch<EmergencyProvider>();
    final shake = context.watch<ShakeSosProvider>();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Safety Timer', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSizes.sm),
            if (ep.isSosActive) ...[
              Text(ep.isSaved
                  ? 'SOS saved. No one has been notified yet. Call a trusted contact.'
                  : (ep.isSending ? 'Saving SOS...' : 'SOS not saved. Check location and internet.')),
              Wrap(
                spacing: AppSizes.sm,
                children: [
                  if (!ep.isSaved && !ep.isSending)
                    TextButton(onPressed: ep.sendSos, child: const Text('Retry')),
                  TextButton(onPressed: ep.cancelSos, child: const Text('Cancel SOS')),
                ],
              ),
            ] else if (timer.state == SafetyTimerState.off) ...[
              const Text('If you do not respond, an SOS is saved. Keep the app open.'),
              DropdownButton<int>(
                value: _minutes,
                items: [1, 5, 15, 30, 60]
                    .map((m) => DropdownMenuItem(value: m, child: Text('$m min')))
                    .toList(),
                onChanged: (m) => setState(() => _minutes = m!),
              ),
              Wrap(
                spacing: AppSizes.sm,
                children: [
                  FilledButton(
                    onPressed: () => _start(SafetyMode.reachSafely),
                    child: const Text('Reach Safely'),
                  ),
                  OutlinedButton(
                    onPressed: () => _start(SafetyMode.checkIn),
                    child: const Text('Check-in'),
                  ),
                ],
              ),
            ] else ...[
              Text(timer.mode == SafetyMode.reachSafely
                  ? 'Reach Safely: ${_clock(timer.timeLeft)} left'
                  : 'Next check-in in ${_clock(timer.timeLeft)}'),
              TextButton(
                onPressed: timer.stop,
                child: Text(timer.mode == SafetyMode.reachSafely ? "I've arrived" : 'Stop check-ins'),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Shake to SOS'),
              subtitle: Text(shake.sensorFailed
                  ? 'Shake sensor not available on this phone.'
                  : 'Shake hard 4 times. Works only while the app is open.'),
              value: shake.enabled,
              onChanged: shake.setEnabled,
            ),
          ],
        ),
      ),
    );
  }
}
