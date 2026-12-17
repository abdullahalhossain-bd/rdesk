import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../protocol.dart';
import '../rtc_session.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.session, required this.peerId});
  final ViewerSession session;
  final String peerId;
  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  Offset? _start;
  DateTime? _startAt;

  /// Maps a touch position on the letterboxed video to 0..1 coordinates of the remote screen.
  Offset? _norm(Offset p, Size box) {
    final v = widget.session.renderer.value;
    if (v.width == 0 || v.height == 0) return null;
    final scale = math.min(box.width / v.width, box.height / v.height);
    final w = v.width * scale, h = v.height * scale;
    final left = (box.width - w) / 2, top = (box.height - h) / 2;
    final x = (p.dx - left) / w, y = (p.dy - top) / h;
    if (x < 0 || x > 1 || y < 0 || y > 1) return null;
    return Offset(x, y);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !s.ended) await s.end('ended_by_user');
        if (!didPop && context.mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Text(formatId(widget.peerId)),
          actions: [
            ValueListenableBuilder<String>(
                valueListenable: s.quality,
                builder: (_, q, __) => Center(child: Padding(padding: const EdgeInsets.all(8), child: Text(q)))),
            if (s.caps.contains('files'))
              IconButton(icon: const Icon(Icons.upload_file), onPressed: _sendFile),
            if (s.canControl) IconButton(icon: const Icon(Icons.keyboard), onPressed: _typeText),
            IconButton(icon: const Icon(Icons.call_end, color: Colors.redAccent), onPressed: () => s.end('ended_by_user')),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  final n = _norm(d.localPosition, box.biggest);
                  if (n != null) s.sendInput({'k': 'tap', 'x': n.dx, 'y': n.dy});
                },
                onLongPressStart: (d) {
                  final n = _norm(d.localPosition, box.biggest);
                  if (n != null) s.sendInput({'k': 'long', 'x': n.dx, 'y': n.dy});
                },
                onPanStart: (d) {
                  _start = d.localPosition;
                  _startAt = DateTime.now();
                },
                onPanEnd: (_) => _finishSwipe(box.biggest),
                onPanUpdate: (d) => _last = d.localPosition,
                onPanCancel: () => _start = null,
                child: ValueListenableBuilder<RTCVideoValue>(
                  valueListenable: s.renderer,
                  builder: (_, __, ___) => RTCVideoView(s.renderer,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
                ),
              ),
            ),
          ),
          ValueListenableBuilder<String>(
            valueListenable: s.files?.status ?? ValueNotifier(''),
            builder: (_, t, __) => t.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.all(4), child: Text(t, style: const TextStyle(color: Colors.white70))),
          ),
          if (s.canControl)
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final a in const [('back', Icons.arrow_back), ('home', Icons.circle_outlined), ('recents', Icons.crop_square)])
                IconButton(color: Colors.white, icon: Icon(a.$2), onPressed: () => s.sendInput({'k': 'nav', 'a': a.$1})),
            ]),
        ]),
      ),
    );
  }

  Offset? _last;

  void _finishSwipe(Size box) {
    final a = _start, b = _last, t = _startAt;
    _start = null;
    if (a == null || b == null || t == null) return;
    final na = _norm(a, box), nb = _norm(b, box);
    if (na == null || nb == null) return;
    final ms = DateTime.now().difference(t).inMilliseconds.clamp(50, 3000);
    widget.session.sendInput({'k': 'swipe', 'x1': na.dx, 'y1': na.dy, 'x2': nb.dx, 'y2': nb.dy, 'ms': ms});
  }

  Future<void> _sendFile() async {
    final files = await FilePicker.pickFiles();
    final f = files.firstOrNull;
    if (f == null) return;
    final bytes = await f.readAsBytes();
    await widget.session.files?.send(f.name, bytes);
  }

  Future<void> _typeText() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Type on remote device'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Send')),
        ],
      ),
    );
    if (text != null && text.isNotEmpty) widget.session.sendInput({'k': 'text', 's': text});
  }
}
