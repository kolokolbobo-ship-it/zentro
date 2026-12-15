import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/local/daos/download_dao.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../../playback/playback_models.dart';

/// Quality picker for offline downloads. Sizes come from HEAD requests
/// against the resolved stream URLs; unknown sizes are shown as unknown.
Future<void> showDownloadSheet({
  required BuildContext context,
  required WidgetRef ref,
  required Video video,
}) async {
  if (video.isLive) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Live streams cannot be downloaded.')),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => _DownloadSheet(video: video),
  );
}

class _DownloadSheet extends ConsumerStatefulWidget {
  const _DownloadSheet({required this.video});

  final Video video;

  @override
  ConsumerState<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends ConsumerState<_DownloadSheet> {
  PlaybackSourceResult? _result;
  Object? _error;
  final Map<String, int?> _sizes = <String, int?>{};
  final Dio _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 10)));

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final PlaybackSourceResult result = await ref
          .read(sourceManagerProvider)
          .resolve(widget.video.id)
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() => _result = result);
      unawaited(_loadSizes(result));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _loadSizes(PlaybackSourceResult result) async {
    final PlaybackSourceResult? r = _result;
    if (r == null) return;
    for (final PlaybackQuality q in r.qualities) {
      int? size;
      try {
        final Response<dynamic> response = await _dio.head<dynamic>(
          q.url,
          options: Options(validateStatus: (_) => true),
        );
        size = int.tryParse(response.headers.value('content-length') ?? '');
      } catch (_) {
        size = null;
      }
      if (!mounted) return;
      setState(() => _sizes[q.id] = size);
    }
  }

  @override
  void dispose() {
    _dio.close(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final DownloadManager manager = ref.watch(downloadManagerProvider);
    return SafeArea(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
              child: Text(
                'Download for offline viewing',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              child: Text(
                widget.video.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
              ),
            ),
            const SizedBox(height: ZSpace.sm),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(ZSpace.lg),
                child: Text(
                  'Could not resolve streams for this video right now.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.danger),
                ),
              )
            else if (_result == null)
              const Padding(
                padding: EdgeInsets.all(ZSpace.lg),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _result!.qualities.length,
                  itemBuilder: (BuildContext context, int index) {
                    final PlaybackQuality q = _result!.qualities[index];
                    final String recordId = '${widget.video.id}@${q.label}';
                    final DownloadRecord? existing = manager.recordFor(recordId);
                    final bool done = existing?.isCompleted ?? false;
                    final int? size = _sizes[q.id];
                    final String sizeText = done
                        ? 'Downloaded · ${formatBytes(existing!.sizeBytes)}'
                        : (size == null ? 'Size unknown' : formatBytes(size));
                    final String meta = <String>[
                      if (q.container != null) q.container!.toUpperCase(),
                      if (q.codec != null) q.codec!,
                      sizeText,
                    ].join(' · ');
                    return ListTile(
                      leading: Icon(
                        done
                            ? Icons.download_done_rounded
                            : (existing != null && existing.isActive
                                ? Icons.hourglass_top_rounded
                                : Icons.download_rounded),
                        color: done ? c.success : null,
                      ),
                      title: Text(q.label),
                      subtitle: Text(meta),
                      trailing: done ? const Icon(Icons.check_rounded) : null,
                      onTap: done
                          ? null
                          : () async {
                              final NavigatorState nav = Navigator.of(context);
                              await ref.read(downloadManagerProvider).enqueue(
                                video: widget.video,
                                quality: q,
                                audioTrack: q.hasAudio ? null : _result!.defaultAudioTrack,
                              );
                              if (!mounted) return;
                              nav.pop();
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Download started — see Library › Downloaded')),
                                );
                              }
                            },
                    );
                  },
                ),
              ),
            const SizedBox(height: ZSpace.md),
          ],
        ),
      ),
    );
  }
}
