import 'dart:io';

import 'package:flutter/material.dart';

import '../file_transfer.dart';
import 'rdesk_ui.dart';

class FilesPage extends StatefulWidget {
  const FilesPage({super.key});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  late Future<List<FileSystemEntity>> _list = _load();
  Future<List<FileSystemEntity>> _load() async => (await receivedDir()).list().toList();
  void _refresh() => setState(() => _list = _load());

  Future<void> _delete(File file) async {
    await file.delete();
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
    children: [
      RDeskPageHeader(
        title: 'File library',
        eyebrow: 'TRANSFER / STORAGE',
        subtitle: 'Received files saved locally from remote sessions.',
        trailing: IconButton.filledTonal(tooltip: 'Refresh files', onPressed: _refresh, icon: const Icon(Icons.refresh_rounded)),
      ),
      FutureBuilder<List<FileSystemEntity>>(
        future: _list,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return RDeskPanel(child: Column(children: [
              const LinearProgressIndicator(),
              const SizedBox(height: 16),
              Text('Loading received files…', style: Theme.of(context).textTheme.bodyMedium),
            ]));
          }
          if (snapshot.hasError) {
            return RDeskPanel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.error_outline_rounded, color: Colors.redAccent),
              const SizedBox(height: 8),
              const Text('Could not load received files', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              SelectableText('${snapshot.error}'),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded), label: const Text('Try again')),
            ]));
          }
          final items = (snapshot.data ?? []).whereType<File>().toList()..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
          if (items.isEmpty) {
            return const RDeskEmptyState(icon: Icons.folder_open_rounded, title: 'Nothing received yet', message: 'Files transferred to this device will be listed here.');
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(items.length.toString() + ' FILES RECEIVED', style: const TextStyle(fontSize: 10, letterSpacing: 1.3, fontWeight: FontWeight.w800, color: Color(0xFF9BAEA7)))),
            RDeskPanel(padding: EdgeInsets.zero, child: Column(children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              Builder(builder: (context) {
                final file = items[i];
                final name = file.uri.pathSegments.last;
                final bytes = file.lengthSync();
                final size = bytes < 1024 ? '$bytes B' : bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    width: 42, height: 42,
                    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: .11), borderRadius: BorderRadius.circular(13)),
                    child: Icon(Icons.insert_drive_file_outlined, color: Theme.of(context).colorScheme.primary),
                  ),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(size),
                  trailing: IconButton(tooltip: 'Delete file', onPressed: () => _delete(file), icon: const Icon(Icons.delete_outline_rounded)),
                );
              }),
            ],
          ])),
          ]);
        },
      ),
    ],
  );
}
