import 'package:flutter/material.dart';
import '../app_state.dart';
import 'rdesk_ui.dart';

class ActiveSessionPage extends StatelessWidget {
  const ActiveSessionPage({super.key, required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: state, builder: (context, _) {
    final host = state.host;
    final viewer = state.viewer;
    final session = host ?? viewer;
    if (session == null) return ListView(padding: const EdgeInsets.all(20), children: const [
      RDeskPageHeader(title: 'Active session', subtitle: 'Live connection controls and transfer status.'),
      RDeskEmptyState(icon: Icons.link_off_rounded, title: 'No active session', message: 'Session connection, camera and transfer controls will appear here when a session starts.'),
    ]);
    return ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 30), children: [
      RDeskPageHeader(title: 'Active session', eyebrow: 'LIVE / CONTROL', subtitle: host != null ? 'Sharing this device' : 'Viewing remote device', trailing: const RDeskStatusBadge(label: 'SESSION OPEN', color: Color(0xFF55D6A5))),
      RDeskPanel(accent: true, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('CONNECTION STATUS', style: TextStyle(fontSize: 10, letterSpacing: 1.4, fontWeight: FontWeight.w800)),
        const SizedBox(height: 9),
        ValueListenableBuilder<bool>(valueListenable: session.connected, builder: (_, connected, __) => Text(connected ? 'Connected' : 'Connecting…', style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF55D6A5)))),
        const SizedBox(height: 7),
        ValueListenableBuilder<String>(valueListenable: session.quality, builder: (_, q, __) => Text(q, style: const TextStyle(color: Color(0xFF9BAEA7)))),
        const SizedBox(height: 16),
        Wrap(spacing: 7, runSpacing: 7, children: [for (final cap in session.caps) RDeskStatusBadge(label: cap.toUpperCase(), color: cap == 'camera' ? const Color(0xFFE17878) : const Color(0xFF55D6A5))]),
      ])),
      if (host?.caps.contains('camera') == true) RDeskPanel(child: ValueListenableBuilder<bool>(
        valueListenable: host!.cameraReady,
        builder: (_, ready, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RDeskSectionTitle('Camera controls', trailing: RDeskStatusBadge(label: ready ? 'LIVE' : 'STOPPED', color: ready ? const Color(0xFFE17878) : const Color(0xFFE6B65C))),
          Text(ready ? 'Camera streaming is active. Android privacy indicators remain visible.' : 'Camera is stopped or unavailable. Screen sharing can continue independently.'),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9E4148), foregroundColor: Colors.white), onPressed: ready ? host.stopCamera : null, icon: const Icon(Icons.stop_circle_outlined), label: const Text('Stop camera only'))),
        ]),
      )),

      if (host?.caps.contains('control') == true) RDeskPanel(child: ValueListenableBuilder<bool>(
        valueListenable: host!.locationSharing,
        builder: (_, sharing, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RDeskSectionTitle('Live location', trailing: RDeskStatusBadge(label: sharing ? 'SHARING' : 'OFF', color: sharing ? const Color(0xFF55D6A5) : const Color(0xFFE6B65C))),
          Text(sharing ? 'Your live GPS location is being shared with the controller. Stop it at any time.' : 'Share your live GPS location with the controller during this approved session.'),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: () async {
              try {
                if (sharing) { await host!.stopLocationSharing(); }
                else { await host!.startLocationSharing(); }
              } catch (error) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Location sharing failed: $error')));
              }
            },
            icon: Icon(sharing ? Icons.location_off : Icons.location_on),
            label: Text(sharing ? 'Stop location sharing' : 'Share live location'),
          )),
        ]),
      )),
      if (host != null) RDeskPanel(child: ValueListenableBuilder<bool>(
        valueListenable: host!.voiceEnabled,
        builder: (_, enabled, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RDeskSectionTitle('Voice communication', trailing: RDeskStatusBadge(label: enabled ? 'MIC ON' : 'MIC OFF', color: enabled ? const Color(0xFFE17878) : const Color(0xFFE6B65C))),
          const Text('Enable your microphone to talk with the controller. The microphone stays off until you turn it on.'),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: () async {
              try { await host!.setVoiceEnabled(!enabled); }
              catch (error) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Microphone unavailable: $error'))); }
            },
            icon: Icon(enabled ? Icons.mic_off : Icons.mic),
            label: Text(enabled ? 'Turn microphone off' : 'Enable microphone'),
          )),
        ]),
      )),
      RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RDeskSectionTitle('File transfer'),
        if (session.files == null) const Text('File channel is not ready yet.') else ValueListenableBuilder<String>(valueListenable: session.files!.status, builder: (_, status, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(status.isEmpty ? 'Waiting for a transfer…' : status, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 10),
          ValueListenableBuilder<double?>(valueListenable: session.files!.progress, builder: (_, progress, __) => progress == null ? const SizedBox.shrink() : ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: progress, minHeight: 7))),
        ])),
        const SizedBox(height: 8),
        const Text('Incoming files are saved locally in Received files.', style: TextStyle(fontSize: 11, color: Color(0xFF9BAEA7))),
      ])),
      RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const RDeskSectionTitle('Session safety'),
        const Text('The device owner can end this session at any time. Access is limited to permissions approved for this session.'),
        const SizedBox(height: 13),
        SizedBox(width: double.infinity, child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9E4148), foregroundColor: Colors.white), onPressed: state.endActive, icon: const Icon(Icons.link_off_rounded), label: const Text('End remote session'))),
      ])),
    ]);
  });
}
