import 'package:flutter/material.dart';

import '../rtc_session.dart';
import 'rdesk_ui.dart';

/// Microphone switch shown on the Camera, Screen Watch and Screen Control
/// interfaces. Voice always starts off.
class MicButton extends StatelessWidget {
  const MicButton({super.key, required this.session});
  final RtcSession session;

  Future<void> _toggle(BuildContext context, bool enable) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!session.caps.contains('audio')) {
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'The other phone did not allow the microphone for this session.')));
      return;
    }
    try {
      await session.setVoiceEnabled(enable);
    } catch (error) {
      messenger.showSnackBar(
          SnackBar(content: Text('Microphone unavailable: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed = session.caps.contains('audio');
    return ListenableBuilder(
      listenable:
          Listenable.merge([session.voiceEnabled, session.connected]),
      builder: (context, _) {
        final on = session.voiceEnabled.value;
        final label = !allowed
            ? 'Mic not allowed'
            : on
                ? 'Mic on'
                : 'Mic off';
        return Semantics(
          button: true,
          toggled: on,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(168, 52),
              backgroundColor:
                  on ? RDeskTokens.danger : RDeskTokens.surfaceHigh,
              foregroundColor: on
                  ? RDeskTokens.background
                  : allowed
                      ? RDeskTokens.foreground
                      : RDeskTokens.muted,
              shape: const StadiumBorder(),
            ),
            // Turning the mic on needs a live connection; off always works.
            onPressed: !allowed || on || session.connected.value
                ? () => _toggle(context, !on)
                : null,
            icon: Icon(on ? Icons.mic_rounded : Icons.mic_off_rounded),
            label: Text(label),
          ),
        );
      },
    );
  }
}
