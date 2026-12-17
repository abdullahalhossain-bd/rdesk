import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_state.dart';
import '../protocol.dart';
import 'rdesk_ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});
  final AppState state;
  @override
  State<HomePage> createState() => _HomePageState();
}
class _HomePageState extends State<HomePage> {
  final _id = TextEditingController();
  final _code = TextEditingController();
  final _caps = <String>{'view', 'control'};
  static const _capsInfo = {
    'view': ('Screen', Icons.screen_share_outlined),
    'control': ('Control', Icons.touch_app_outlined),
    'files': ('Files', Icons.folder_outlined),
    'clipboard': ('Clipboard', Icons.content_paste_rounded),
    'camera': ('Camera', Icons.videocam_outlined),
  };
  @override
  void dispose() { _id.dispose(); _code.dispose(); super.dispose(); }
  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Device ID copied')));
  }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.state,
    builder: (context, _) {
      final s = widget.state;
      final online = s.status == 'online';
      final connecting = s.status == 'connecting';
      final status = online ? const Color(0xFF55D6A5) : connecting ? const Color(0xFFE6B65C) : const Color(0xFFE17878);
      return LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final items = <Widget>[
          _identity(s, status, online, connecting),
          if (s.host != null || s.viewer != null) _activeCard(s),
          if (s.host?.caps.contains('camera') == true) _cameraCard(s),
          _connectCard(s, online),
          _pairCard(s, online),
          _quickStats(s),
        ];
        return ListView(padding: EdgeInsets.fromLTRB(wide ? 28 : 18, 18, wide ? 28 : 18, 30), children: [
          RDeskPageHeader(eyebrow: 'REMOTE ACCESS / OVERVIEW', title: 'Device console', subtitle: 'Your identity, connections and access controls.', trailing: RDeskStatusBadge(label: online ? 'ONLINE' : connecting ? 'CONNECTING' : 'OFFLINE', color: status, icon: online ? Icons.wifi : connecting ? Icons.sync : Icons.cloud_off_outlined)),
          if (wide)
            Wrap(spacing: 14, runSpacing: 0, children: [for (final item in items) SizedBox(width: (constraints.maxWidth - 14) / 2, child: item)])
          else ...items,
        ]);
      });
    },
  );
  Widget _identity(AppState s, Color status, bool online, bool connecting) => RDeskPanel(accent: true, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [const Icon(Icons.fingerprint_rounded, size: 19, color: Color(0xFF55D6A5)), const SizedBox(width: 8), const Text('THIS DEVICE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5)), const Spacer(), IconButton(tooltip: 'Copy ID', onPressed: () => _copy(s.identity.deviceId), icon: const Icon(Icons.copy_rounded, size: 18))]),
    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: SelectableText(formatId(s.identity.deviceId), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 1.5))),
    const SizedBox(height: 14),
    Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: status, shape: BoxShape.circle)), const SizedBox(width: 8), Expanded(child: Text(online ? 'Ready to receive a connection' : connecting ? 'Establishing secure signaling…' : 'Offline · retrying automatically', style: TextStyle(color: status, fontWeight: FontWeight.w700, fontSize: 12))), if (connecting) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))]),
    if (s.statusDetail != null && !online) Padding(padding: const EdgeInsets.only(top: 10), child: Text(s.statusDetail!, style: const TextStyle(color: Color(0xFFE6B65C), fontSize: 11))),
  ]));
  Widget _activeCard(AppState s) => RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const RDeskSectionTitle('Active session', trailing: RDeskStatusBadge(label: 'LIVE', color: Color(0xFF55D6A5))),
    Text(s.host != null ? 'This device is sharing its screen or camera.' : 'This device is viewing a remote screen.', style: const TextStyle(fontSize: 13)),
    const SizedBox(height: 12),
    FilledButton.tonalIcon(onPressed: () => s.navKey.currentState?.pushNamed('/active'), icon: const Icon(Icons.open_in_full), label: const Text('Open session dashboard')),
  ]));
  Widget _cameraCard(AppState s) {
    final host = s.host;
    if (host == null) return const SizedBox.shrink();
    return RDeskPanel(child: ValueListenableBuilder<bool>(
      valueListenable: host.captureReady,
      builder: (_, ready, __) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RDeskSectionTitle('Camera control', trailing: RDeskStatusBadge(label: ready ? 'CAMERA LIVE' : 'STARTING', color: ready ? const Color(0xFFE17878) : const Color(0xFFE6B65C))),
        Text(ready ? 'Camera stream is active. Android privacy indicators remain visible.' : 'Waiting for Android camera permission and stream startup.', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9E4148), foregroundColor: Colors.white), onPressed: () => host.end('stopped_by_device_user'), icon: const Icon(Icons.stop_circle_outlined), label: const Text('Stop camera now'))),
      ]),
    ));
  }
  Widget _connectCard(AppState s, bool online) => RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const RDeskSectionTitle('Connect to a device', trailing: Icon(Icons.arrow_outward_rounded, size: 18)),
    TextField(controller: _id, keyboardType: TextInputType.number, maxLength: 9, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)], decoration: const InputDecoration(labelText: '9-digit device ID', hintText: '000 000 000', prefixIcon: Icon(Icons.devices_outlined), counterText: '')),
    const SizedBox(height: 14),
    const Text('REQUEST ACCESS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: Color(0xFF9BAEA7))),
    const SizedBox(height: 8),
    Wrap(spacing: 7, runSpacing: 7, children: [for (final e in _capsInfo.entries) FilterChip(avatar: Icon(e.value.$2, size: 16), label: Text(e.value.$1), selected: _caps.contains(e.key), onSelected: (v) => setState(() { if (v) { _caps.add(e.key); if (e.key == 'camera') { _caps.remove('view'); _caps.remove('control'); } if (e.key == 'view' || e.key == 'control') _caps.remove('camera'); } else { _caps.remove(e.key); } }))]),
    const SizedBox(height: 14),
    SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: online ? () { FocusScope.of(context).unfocus(); s.connectTo(_id.text, _caps.isEmpty ? ['view'] : _caps.toList()); } : null, icon: const Icon(Icons.link_rounded), label: const Text('Request secure connection'))),
    const SizedBox(height: 7),
    Text('The remote device owner must approve the requested permissions.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  ]));
  Widget _pairCard(AppState s, bool online) => RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const RDeskSectionTitle('Trusted device pairing'),
    const Text('Pair devices you recognize. Both sides compare the same authentication number.', style: TextStyle(fontSize: 12, height: 1.45)),
    if (s.pairCode != null) Padding(padding: const EdgeInsets.only(top: 13), child: Container(width: double.infinity, padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: const Color(0xFF1A2925), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('PAIRING CODE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.3)), const SizedBox(height: 5), SelectableText(s.pairCode!, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2))]))),
    const SizedBox(height: 12),
    OutlinedButton.icon(onPressed: online ? s.startPairOffer : null, icon: const Icon(Icons.qr_code_2_rounded), label: const Text('Generate pairing code')),
    const SizedBox(height: 12),
    TextField(controller: _code, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Code from other device', prefixIcon: Icon(Icons.password_rounded))),
    const SizedBox(height: 10),
    SizedBox(width: double.infinity, child: FilledButton.tonal(onPressed: online ? () { FocusScope.of(context).unfocus(); s.claimPair(_id.text, _code.text); } : null, child: const Text('Verify and pair'))),
  ]));
  Widget _quickStats(AppState s) => Row(children: [
    Expanded(child: _stat('TRUSTED', s.paired.length.toString(), Icons.verified_user_outlined)),
    const SizedBox(width: 9),
    Expanded(child: _stat('RECENT', s.recents.length.toString(), Icons.history_rounded)),
    const SizedBox(width: 9),
    Expanded(child: _stat('CAMERA ACCESS', s.cameraConsents.length.toString(), Icons.videocam_outlined)),
  ]);
  Widget _stat(String label, String value, IconData icon) => Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: const Color(0xFF111B19), borderRadius: BorderRadius.circular(14)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: const Color(0xFF55D6A5), size: 17), const SizedBox(height: 10), Text(value, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900)), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, letterSpacing: .7, color: Color(0xFF9BAEA7), fontWeight: FontWeight.w800))]));
}
