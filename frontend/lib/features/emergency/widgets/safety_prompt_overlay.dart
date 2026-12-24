import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/safety_timer_provider.dart';
import '../providers/shake_sos_provider.dart';

/// Sits above every screen and shows "Are you safe?" when a timer ends.
class SafetyPromptOverlay extends StatefulWidget {
  const SafetyPromptOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<SafetyPromptOverlay> createState() => _SafetyPromptOverlayState();
}

class _SafetyPromptOverlayState extends State<SafetyPromptOverlay> {
  AuthStatus? _lastAuth;

  void _onShake() {
    if (!mounted) return;
    // Nothing to ask if an SOS already exists.
    if (context.read<EmergencyProvider>().isSosActive) return;
    context.read<SafetyTimerProvider>().promptNow();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>().status;
    final timer = context.watch<SafetyTimerProvider>();

    // Restore only for a logged-in user; logging out clears the timer.
    if (auth != _lastAuth) {
      _lastAuth = auth;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final t = context.read<SafetyTimerProvider>();
        final shake = context.read<ShakeSosProvider>();
        if (auth == AuthStatus.authenticated) {
          t.restore();
          shake.start(_onShake);
        }
        if (auth == AuthStatus.unauthenticated) {
          t.stop();
          shake.stop();
        }
      });
    }

    return Stack(
      children: [
        widget.child,
        if (timer.state == SafetyTimerState.prompting)
          Positioned.fill(
            child: Material(
              color: Colors.black87,
              child: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (timer.isShakePrompt)
                        const Text('Shake detected', style: TextStyle(color: Colors.white70)),
                      const Text('Are you safe?', style: TextStyle(color: Colors.white, fontSize: 28)),
                      const SizedBox(height: 8),
                      Text('${timer.promptLeft.inSeconds} s', style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 24),
                      FilledButton(onPressed: timer.imSafe, child: const Text("I'm safe")),
                      if (timer.mode == SafetyMode.reachSafely && !timer.isShakePrompt)
                        TextButton(
                          onPressed: () => timer.addMinutes(10),
                          child: const Text('Still travelling (+10 min)'),
                        ),
                      TextButton(onPressed: timer.needHelp, child: const Text('I need help')),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
