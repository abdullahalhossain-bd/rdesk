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
  late Future<List<File>> _list = _load();

  Future<List<File>> _load() async {
    final files = (await (await receivedDir()).list().toList())
        .whereType<File>()
        .toList();
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }

  void _refresh() => setState(() => _list = _load());

  Future<void> _delete(File file) async {
    final name = file.uri.pathSegments.last;
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete received file?'),
        content: Text('“$name” will be removed from this device.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (remove != true) return;

    try {
      await file.delete();
      if (mounted) {
        _refresh();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('File deleted')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not delete file: $error')));
      }
    }
  }

  String _size(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1024 * 1024
          ? '${(bytes / 1024).toStringAsFixed(1)} KB'
          : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  IconData _fileIcon(String name) {
    final ext = name.split('.').last.toLowerCase();
    if (const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(ext))
      return Icons.image_outlined;
    if (const {'mp4', 'mov', 'mkv', 'webm'}.contains(ext))
      return Icons.video_file_outlined;
    if (const {'mp3', 'wav', 'm4a', 'ogg'}.contains(ext))
      return Icons.audio_file_outlined;
    if (const {'pdf'}.contains(ext)) return Icons.picture_as_pdf_outlined;
    if (const {'zip', 'rar', '7z', 'tar', 'gz'}.contains(ext))
      return Icons.folder_zip_outlined;
    if (const {'doc', 'docx', 'txt', 'rtf'}.contains(ext))
      return Icons.description_outlined;
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
        children: [
          RDeskPageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RDeskPageHeader(
                  title: 'File library',
                  eyebrow: 'TRANSFER / STORAGE',
                  subtitle:
                      'Files received from remote sessions are stored locally on this device.',
                  trailing: IconButton.filledTonal(
                    tooltip: 'Refresh files',
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ),
                FutureBuilder<List<File>>(
                  future: _list,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return RDeskPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const LinearProgressIndicator(minHeight: 3),
                            const SizedBox(height: 16),
                            Text('Loading received files…',
                                style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: 5),
                            Text('Your local file library will appear here.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant)),
                          ],
                        ),
                      );
                    }

                    if (snapshot.hasError) {
                      return RDeskPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline_rounded,
                                color: Theme.of(context).colorScheme.error,
                                size: 25),
                            const SizedBox(height: 10),
                            Text('Could not load received files',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            SelectableText('${snapshot.error}'),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                                onPressed: _refresh,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Try again')),
                          ],
                        ),
                      );
                    }

                    final items = snapshot.data ?? const <File>[];
                    if (items.isEmpty) {
                      return const RDeskEmptyState(
                        icon: Icons.folder_open_rounded,
                        title: 'Nothing received yet',
                        message:
                            'Files transferred to this device will appear here. Start a remote session and use Send file to transfer something.',
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            '${items.length} FILES RECEIVED',
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ),
                        RDeskPanel(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < items.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                      height: 1,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outlineVariant),
                                Builder(
                                  builder: (context) {
                                    final file = items[i];
                                    final name = file.uri.pathSegments.last;
                                    final bytes = file.lengthSync();
                                    final modified = file.lastModifiedSync();
                                    final colors =
                                        Theme.of(context).colorScheme;
                                    return ListTile(
                                      minVerticalPadding: 12,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 5),
                                      leading: Container(
                                        width: 46,
                                        height: 46,
                                        decoration: BoxDecoration(
                                          color: colors.primary
                                              .withValues(alpha: .11),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Icon(_fileIcon(name),
                                            color: colors.primary, size: 22),
                                      ),
                                      title: Text(name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      subtitle: Text(
                                          '${_size(bytes)} · ${MaterialLocalizations.of(context).formatShortDate(modified)}'),
                                      trailing: IconButton(
                                        tooltip: 'Delete $name',
                                        onPressed: () => _delete(file),
                                        icon: Icon(Icons.delete_outline_rounded,
                                            color: colors.error),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      );
}
