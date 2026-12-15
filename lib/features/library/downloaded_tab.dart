import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/local/daos/download_dao.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';

/// Library tab listing offline downloads stored in private app storage.
class DownloadedTab extends ConsumerWidget {
  const DownloadedTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final DownloadManager manager = ref.watch(downloadManagerProvider);
    return ListenableBuilder(
      listenable: manager,
      builder: (BuildContext context, Widget? _) {
        final List<DownloadRecord> records = manager.records;
        if (records.isEmpty) {
          return const CustomScrollView(
            physics: AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverFillRemaining(
                hasScrollBody: false,
                child: ZEmptyState(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Nothing downloaded yet',
                  message: 'Use Download on any video to keep it on this device for offline viewing.',
                ),
              ),
            ],
          );
        }
        return CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, ZSpace.sm),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${records.length} download(s) · ${formatBytes(manager.totalBytes)}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final bool? confirmed = await showDialog<bool>(
                          context: context,
                          builder: (BuildContext dialogContext) => AlertDialog(
                            title: const Text('Delete all downloads?'),
                            content: const Text('All offline files on this device will be removed.'),
                            actions: <Widget>[
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext, false),
                                child: Text(context.strings.cancel),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: c.danger),
                                onPressed: () => Navigator.pop(dialogContext, true),
                                child: const Text('Delete all'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) await manager.deleteAll();
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                      label: const Text('Delete all'),
                    ),
                  ],
                ),
              ),
            ),
            SliverList.separated(
              itemCount: records.length,
              separatorBuilder: (_, _) => const Divider(indent: 176),
              itemBuilder: (BuildContext context, int index) {
                final DownloadRecord record = records[index];
                return _DownloadRow(record: record, manager: manager);
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
          ],
        );
      },
    );
  }
}

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({required this.record, required this.manager});

  final DownloadRecord record;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final File? thumbFile = record.thumbPath == null ? null : File(record.thumbPath!);
    final bool hasThumb = thumbFile != null && thumbFile.existsSync();
    final String statusText = switch (record.status) {
      'completed' => '${record.qualityLabel} · ${formatBytes(record.sizeBytes)}',
      'downloading' =>
        '${record.qualityLabel} · ${(record.progress * 100).round()}% of ${record.totalBytes == null ? '…' : formatBytes(record.totalBytes!)}',
      'queued' => '${record.qualityLabel} · Queued',
      'paused' => '${record.qualityLabel} · Paused at ${(record.progress * 100).round()}%',
      'error' => record.error ?? 'Failed',
      _ => record.status,
    };
    return InkWell(
      onTap: record.isCompleted ? () => context.push('/watch/${record.videoId}') : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg, vertical: ZSpace.sm),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.sm),
              child: SizedBox(
                width: 140,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: hasThumb
                      ? Image.file(thumbFile, fit: BoxFit.cover)
                      : ZNetworkImage(url: record.thumbnailUrl),
                ),
              ),
            ),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    record.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: record.status == 'error' ? c.danger : c.textMuted,
                    ),
                  ),
                  if (record.isActive || record.status == 'paused') ...<Widget>[
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: record.totalBytes == null || record.totalBytes == 0 ? null : record.progress,
                      minHeight: 4,
                      backgroundColor: c.surfaceAlt,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                    ),
                  ],
                ],
              ),
            ),
            if (record.status == 'downloading')
              IconButton(
                tooltip: 'Pause',
                onPressed: () => manager.pause(record.id),
                icon: const Icon(Icons.pause_rounded, size: 20),
              )
            else if (record.status == 'paused' || record.status == 'error' || record.status == 'queued')
              IconButton(
                tooltip: 'Resume',
                onPressed: () => manager.resume(record.id),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
              ),
            IconButton(
              tooltip: 'Delete download',
              onPressed: () => manager.delete(record.id),
              icon: const Icon(Icons.delete_outline_rounded, size: 19),
            ),
          ],
        ),
      ),
    );
  }
}
