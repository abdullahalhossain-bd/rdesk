import 'dart:io';
import 'package:flutter/material.dart';
import '../file_transfer.dart';

/// Lists files received in sessions. Sending happens from the viewer screen.
class FilesPage extends StatefulWidget {
  const FilesPage({super.key});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  late Future<List<FileSystemEntity>> _list = _load();
  Future<List<FileSystemEntity>> _load() async => (await receivedDir()).list().toList();

  @override
  Widget build(BuildContext context) => Column(children: [
        ListTile(
          title: const Text('Received files'),
          trailing: IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _list = _load())),
        ),
        Expanded(
          child: FutureBuilder<List<FileSystemEntity>>(
            future: _list,
            builder: (_, snap) {
              final items = snap.data ?? [];
              if (items.isEmpty) return const Center(child: Text('No files yet'));
              return ListView(children: [
                for (final f in items.whereType<File>())
                  ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(f.uri.pathSegments.last),
                    subtitle: Text('${f.lengthSync()} bytes'),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await f.delete();
                          setState(() => _list = _load());
                        }),
                  ),
              ]);
            },
          ),
        ),
      ]);
}
