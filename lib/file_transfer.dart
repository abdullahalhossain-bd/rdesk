import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart' as c;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

const maxFileBytes = 200 * 1024 * 1024; // files are buffered in memory: keep a hard cap
const _chunk = 16 * 1024;

String safeFileName(String name) {
  var n = name.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
  n = n.replaceFirst(RegExp(r'^\.+'), '');
  return n.isEmpty ? 'file' : n;
}

Future<Directory> receivedDir() async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/received');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Chunked, hash-verified transfer over a WebRTC data channel (already DTLS-encrypted).
class FileTransfer {
  FileTransfer(this.dc, {required this.allowed}) {
    dc.onMessage = _onMessage;
  }
  final RTCDataChannel dc;
  final bool allowed; // the 'files' capability was granted for this session
  final status = ValueNotifier<String>('');
  final progress = ValueNotifier<double?>(null);

  String? _name, _hash;
  int _size = 0;
  BytesBuilder? _buf;

  Future<void> send(String name, Uint8List bytes) async {
    if (!allowed) { status.value = 'File transfer not permitted in this session'; return; }
    if (bytes.length > maxFileBytes) { status.value = 'File too large (max 200 MB)'; return; }
    final hash = c.sha256.convert(bytes).toString();
    progress.value = 0;
    dc.send(RTCDataChannelMessage(jsonEncode({'k': 'start', 'name': safeFileName(name), 'size': bytes.length, 'sha256': hash})));
    for (var off = 0; off < bytes.length; off += _chunk) {
      while ((dc.bufferedAmount ?? 0) > (1 << 20)) {
        await Future<void>.delayed(const Duration(milliseconds: 20)); // backpressure
      }
      final end = off + _chunk > bytes.length ? bytes.length : off + _chunk;
      dc.send(RTCDataChannelMessage.fromBinary(Uint8List.sublistView(bytes, off, end)));
      progress.value = end / bytes.length;
      status.value = 'Sending ${safeFileName(name)}: ${(end * 100 ~/ bytes.length)}%';
    }
    dc.send(RTCDataChannelMessage(jsonEncode({'k': 'end'})));
    progress.value = 1;
    status.value = 'Sent ${safeFileName(name)}';
  }

  void _onMessage(RTCDataChannelMessage m) {
    if (!allowed) return;
    if (m.isBinary) {
      if (_buf == null) return;
      _buf!.add(m.binary);
      if (_buf!.length > _size) { _abort('received more data than announced'); return; }
      progress.value = _size == 0 ? 1 : _buf!.length / _size;
      status.value = 'Receiving $_name: ${(progress.value! * 100).round()}%';
      return;
    }
    final j = jsonDecode(m.text) as Map<String, dynamic>;
    if (j['k'] == 'start') {
      final size = j['size'];
      if (size is! int || size < 0 || size > maxFileBytes || j['name'] is! String || j['sha256'] is! String) {
        _abort('invalid file header');
        return;
      }
      _name = safeFileName(j['name'] as String);
      _size = size;
      _hash = j['sha256'] as String;
      _buf = BytesBuilder(copy: false);
      progress.value = 0;
      status.value = 'Receiving $_name...';
    } else if (j['k'] == 'end') {
      _finish();
    }
  }

  void _abort(String why) {
    _buf = null;
    progress.value = null;
    status.value = 'Transfer aborted: $why';
  }

  Future<void> _finish() async {
    final buf = _buf, name = _name;
    _buf = null;
    if (buf == null || name == null) return;
    final bytes = buf.takeBytes();
    if (bytes.length != _size || c.sha256.convert(bytes).toString() != _hash) {
      progress.value = null;
      status.value = 'Rejected $name: size/hash mismatch';
      return;
    }
    final dir = await receivedDir();
    var f = File('${dir.path}/$name');
    for (var i = 1; await f.exists(); i++) {
      f = File('${dir.path}/$i-$name');
    }
    await f.writeAsBytes(bytes, flush: true);
    progress.value = 1;
    status.value = 'Received $name (${bytes.length} bytes, hash OK)';
  }

  void dispose() { status.dispose(); progress.dispose(); }
}
