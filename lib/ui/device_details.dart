import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../live_location.dart';
import '../native.dart';
import '../protocol.dart';
import '../rtc_session.dart';
import 'location_map.dart';
import 'rdesk_ui.dart';

const _permissions = <(String, IconData, String)>[
  (
    'view',
    Icons.visibility_outlined,
    'They can see your screen, not touch it.'
  ),
  ('control', Icons.touch_app_outlined, 'They can tap, swipe and type.'),
  ('camera', Icons.videocam_outlined, 'They can open your camera.'),
  ('location', Icons.location_on_outlined, 'They can see where this phone is.'),
  ('audio', Icons.mic_none_rounded, 'Voice calls during a session.'),
  ('files', Icons.folder_outlined, 'They can send and receive files.'),
];

/// One paired device: what you can do with it, where it is, and what it may do
/// on this phone.
class DeviceDetailsPage extends StatefulWidget {
  const DeviceDetailsPage({super.key, required this.state, required this.peer});
  final AppState state;
  final Peer peer;

  @override
  State<DeviceDetailsPage> createState() => _DeviceDetailsPageState();
}

class _DeviceDetailsPageState extends State<DeviceDetailsPage>
    with WidgetsBindingObserver {
  /// Selection before the first save. Everything starts enabled.
  final _draft = <String>{...capNames};
  final _osMissing = <String>{};
  ViewerSession? _locationSession;
  LiveLocation? _fix;
  bool _autoLocationDone = false;
  bool _connectInFlight = false;

  AppState get _state => widget.state;
  Peer get _peer => widget.peer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.addListener(_onState);
    _state.refreshTrust(_peer);
    // This native cache belongs to the local device. A cached fix for the
    // remote peer must arrive via the session/signaling payload instead.
    unawaited(_checkOsPermissions());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onState());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) {
      unawaited(_checkOsPermissions());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.removeListener(_onState);
    _locationSession?.remoteLocation.removeListener(_onFix);
    // Ending a session notifies listeners, so do it after this frame.
    final state = _state, id = _peer.id;
    Future(() => state.closeEmbedded(id));
    super.dispose();
  }

  Future<void> _checkOsPermissions() async {
    final missing = <String>{};
    for (final cap in const ['camera', 'location', 'audio']) {
      try {
        if (!await Native.trustedPermissionsGranted([cap])) missing.add(cap);
      } catch (_) {
        // Unknown is not the same as denied.
      }
    }
    if (!mounted) return;
    setState(() {
      _osMissing
        ..clear()
        ..addAll(missing);
    });
  }

  bool get _idle =>
      !_connectInFlight &&
      _state.status == 'online' &&
      _state.host == null &&
      _state.outgoingTarget == null &&
      (_state.viewer == null || _state.viewerPeerId == _peer.id);

  void _onState() {
    if (!mounted) return;
    final session = _state.viewerPeerId == _peer.id ? _state.viewer : null;
    if (!identical(session, _locationSession) &&
        (session == null || session.caps.contains('location'))) {
      _locationSession?.remoteLocation.removeListener(_onFix);
      _locationSession = session;
      session?.remoteLocation.addListener(_onFix);
    }
    // Show the location without a tap when they already allowed it.
    final allowed =
        _state.remoteGrantFor(_peer.id, _peer.pub)?.contains('location') ==
            true;
    if (!_autoLocationDone &&
        allowed &&
        _idle &&
        _state.viewer == null &&
        ModalRoute.of(context)?.isCurrent == true) {
      _autoLocationDone = true;
      scheduleMicrotask(_requestLocation);
    }
    setState(() {
      if (_connectInFlight && _state.outgoingTarget == null) {
        _connectInFlight = false;
      }
    });
  }

  void _onFix() {
    final fix = _locationSession?.remoteLocation.value;
    if (mounted && fix != null) setState(() => _fix = fix);
  }

  void _requestLocation() {
    if (!mounted || !_idle || _state.viewer != null || _state.host != null)
      return;
    setState(() => _connectInFlight = true);
    _state.connectTo(
      _peer.id,
      sessionCapsFor(SessionMode.location),
      embedded: true,
    );
    if (_state.outgoingTarget == null && mounted) {
      setState(() => _connectInFlight = false);
    }
  }

  Future<void> _start(SessionMode mode) async {
    if (!_idle || _state.viewer != null || _state.host != null) return;
    if (_locationSession != null) {
      await _state.closeEmbedded(_peer.id);
      // The other phone rejects a new request while it is still cleaning up.
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
    }
    if (!_idle || _state.viewer != null || _state.host != null) return;
    setState(() => _connectInFlight = true);
    _state.connectTo(
      _peer.id,
      sessionCapsFor(
        mode,
        remoteGrant: _state.remoteGrantFor(_peer.id, _peer.pub),
        files: _state.remoteGrantFor(_peer.id, _peer.pub)?.contains('files') ==
            true,
      ),
    );
    if (_state.outgoingTarget == null && mounted) {
      setState(() => _connectInFlight = false);
    }
  }

  Future<void> _setPermissions(Set<String> caps) => _state.grantUnattended(
        _peer,
        caps.toList(),
        name: _state.trustedDeviceFor(_peer.id, _peer.pub)?.name ??
            'Device ${formatId(_peer.id)}',
      );

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this device?'),
        content: Text(
            '${formatId(_peer.id)} loses all saved permissions. You would need to pair again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove device')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final navigator = Navigator.of(context);
    await _state.removePaired(_peer);
    navigator.pop();
  }

  Future<void> _rename() async {
    final controller = TextEditingController(
      text: _state.deviceDisplayName(_peer),
    );
    final nextName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename device'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Device name',
            hintText: 'Leave blank to use default ID',
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (nextName == null || !mounted) return;
    await _state.renameDevice(_peer, nextName);
  }

  @override
  Widget build(BuildContext context) {
    final grant = _state.trustedDeviceFor(_peer.id, _peer.pub);
    return Scaffold(
      appBar: AppBar(
        title: Text(_state.deviceDisplayName(_peer)),
        actions: [
          IconButton(
            tooltip: 'Rename device',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _rename,
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'rename') {
                await _rename();
              } else if (value == 'copy') {
                await Clipboard.setData(ClipboardData(text: _peer.id));
              } else if (value == 'camera') {
                await _state.revokeCameraConsent(_peer);
              } else {
                await _remove();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                  value: 'rename', child: Text('Rename device')),
              const PopupMenuItem(value: 'copy', child: Text('Copy device ID')),
              if (_state.hasCameraConsent(_peer.id, _peer.pub))
                const PopupMenuItem(
                    value: 'camera',
                    child: Text('Revoke remembered camera consent')),
              const PopupMenuItem(
                  value: 'remove', child: Text('Remove device')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
          children: [
            RDeskPageBody(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'ID ${formatId(_peer.id)}',
                    style: const TextStyle(color: RDeskTokens.muted),
                  ),
                  const SizedBox(height: 14),
                  _actions(),
                  const SizedBox(height: 8),
                  _location(),
                  _permissionPanel(grant),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions() {
    final theirs = _state.remoteGrantFor(_peer.id, _peer.pub) ?? const [];
    Widget action(SessionMode mode, String title, IconData icon, Color color) {
      final ready =
          isAllowedByGrant(sessionCapsFor(mode, remoteGrant: theirs), theirs);
      return Card(
        child: ListTile(
          enabled: _idle,
          leading: Icon(icon, color: _idle ? color : null),
          title:
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(!ready
              ? 'They have to approve'
              : mode == SessionMode.camera
                  ? 'Allowed, connects right away'
                  : 'Allowed. Android still asks them to start sharing'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _start(mode),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        action(SessionMode.watch, 'Screen Watch', Icons.visibility_outlined,
            RDeskTokens.watch),
        action(SessionMode.control, 'Screen Control', Icons.touch_app_rounded,
            RDeskTokens.control),
        action(SessionMode.camera, 'Camera', Icons.videocam_outlined,
            RDeskTokens.accent),
      ],
    );
  }

  Widget _location() {
    final fix = _fix;
    final live = _locationSession != null;
    final waiting = _state.outgoingTarget == _peer.id;
    final updated = fix == null
        ? null
        : TimeOfDay.fromDateTime(
                DateTime.fromMillisecondsSinceEpoch(fix.timestamp))
            .format(context);
    return RDeskPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RDeskSectionTitle('Location'),
          if (fix != null) ...[
            LiveLocationMap(location: fix),
            const SizedBox(height: 10),
            SelectableText(
                '${fix.latitude.toStringAsFixed(6)}, ${fix.longitude.toStringAsFixed(6)}'),
            Text(
              '${fix.lastKnown || !live ? 'Last known' : 'Live'}, accurate to ${fix.accuracy.round()} m, updated $updated',
              style: const TextStyle(color: RDeskTokens.muted, fontSize: 12),
            ),
          ] else
            Text(
              live || waiting
                  ? 'Waiting for the other phone’s location…'
                  : _state.status != 'online'
                      ? 'You are offline.'
                      : 'No location yet.',
              style: const TextStyle(color: RDeskTokens.muted),
            ),
          if (!live && !waiting) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed:
                  _idle && _state.viewer == null ? _requestLocation : null,
              icon: const Icon(Icons.my_location_rounded),
              label: Text(fix == null ? 'Get location' : 'Update location'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _permissionPanel(TrustedDevice? grant) {
    final pending = _state.pendingGrantCapsFor(_peer.id, _peer.pub);
    final saved = pending ?? grant?.caps;
    final selected = saved?.toSet() ?? _draft;
    final online = _state.status == 'online';
    return RDeskPanel(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const RDeskSectionTitle('What this device may do on your phone'),
            Text(
              pending != null
                  ? 'Saving…'
                  : grant != null
                      ? 'Saved. Switched-on items start without asking you in RDesk.'
                      : 'Not saved yet. Nothing is allowed until you tap Trust this device.',
              style: const TextStyle(color: RDeskTokens.muted, fontSize: 12),
            ),
            for (final (cap, icon, description) in _permissions)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(icon,
                    color: switch (cap) {
                      'view' => RDeskTokens.watch,
                      'control' => RDeskTokens.control,
                      _ => null,
                    }),
                title: Text(capLabel(cap)),
                subtitle: Text(
                  _osMissing.contains(cap) && selected.contains(cap)
                      ? 'Android permission is off. Turn it on in Android Settings.'
                      : description,
                ),
                value: selected.contains(cap),
                onChanged: pending != null || (grant != null && !online)
                    ? null
                    : (on) {
                        final next = {...selected};
                        on ? next.add(cap) : next.remove(cap);
                        if (grant == null) {
                          setState(
                              () => on ? _draft.add(cap) : _draft.remove(cap));
                        } else {
                          // Turning the last switch off removes the trust.
                          if (next.isEmpty) _draft.clear();
                          unawaited(_setPermissions(next));
                        }
                      },
              ),
            if ((grant?.caps.contains('control') ??
                    selected.contains('control')) &&
                !_state.accessibilityOn) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: RDeskTokens.warning.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: RDeskTokens.warning),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Control is granted, but Android AccessibilityService is disabled.',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'RDesk cannot perform remote control until the RDesk Accessibility service is enabled.',
                      style: TextStyle(fontSize: 12),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: Native.openAccessibilitySettings,
                        child: const Text('Open Accessibility settings'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (selected.contains('view') || selected.contains('control'))
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Android itself asks you to start screen sharing every time. Apps cannot switch that off, so keep RDesk open.',
                  style: TextStyle(color: RDeskTokens.muted, fontSize: 12),
                ),
              ),
            if (grant == null)
              FilledButton.icon(
                onPressed: online && pending == null && _draft.isNotEmpty
                    ? () => _setPermissions({..._draft})
                    : null,
                icon: const Icon(Icons.verified_user_outlined),
                label: const Text('Trust this device'),
              ),
          ],
        ),
      ),
    );
  }
}
