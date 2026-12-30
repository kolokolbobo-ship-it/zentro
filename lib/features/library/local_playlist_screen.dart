import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../../playback/play_queue.dart';
import '../common/actions.dart';
import '../common/playlist_sheet.dart';
import '../common/video_row.dart';
import '../downloads/download_all_sheet.dart';

final _localPlaylistProvider = FutureProvider.autoDispose
    .family<({LocalPlaylist? playlist, List<Video> videos}), String>((Ref ref, String id) async {
  ref.watch(libraryRevisionProvider);
  final LibraryRepository library = ref.watch(libraryRepositoryProvider);
  return (playlist: await library.playlist(id), videos: await library.playlistItems(id));
});

/// A playlist kept on this device.
class LocalPlaylistScreen extends ConsumerWidget {
  const LocalPlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  void _back(BuildContext context) => context.canPop() ? context.pop() : context.go('/library');

  Future<void> _rename(BuildContext context, WidgetRef ref, LocalPlaylist playlist) async {
    final String? name = await askPlaylistName(
      context,
      title: context.strings.rename,
      action: context.strings.save,
      initial: playlist.name,
    );
    if (name != null) await ref.read(libraryRepositoryProvider).updatePlaylist(playlistId, name: name);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final AppStrings strings = context.strings;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(strings.deletePlaylistTitle),
        content: Text(strings.deletePlaylistText),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ZScheme.of(dialogContext).danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final LibraryRepository library = ref.read(libraryRepositoryProvider);
    _back(context);
    await library.deletePlaylist(playlistId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final AsyncValue<({LocalPlaylist? playlist, List<Video> videos})> data = ref.watch(
      _localPlaylistProvider(playlistId),
    );
    final LocalPlaylist? playlist = data.valueOrNull?.playlist;
    return Scaffold(
      backgroundColor: ZScheme.of(context).bg,
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => _back(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(playlist == null ? strings.playlist : playlistTitle(strings, playlist)),
        actions: <Widget>[
          if (playlist != null && !playlist.isSystem) ...<Widget>[
            IconButton(
              tooltip: strings.rename,
              onPressed: () => _rename(context, ref, playlist),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: strings.delete,
              onPressed: () => _delete(context, ref),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
            ),
            const SizedBox(width: ZSpace.xs),
          ],
        ],
      ),
      body: data.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) =>
            ZErrorView(error: error, onRetry: () => ref.invalidate(_localPlaylistProvider(playlistId))),
        data: (({LocalPlaylist? playlist, List<Video> videos}) value) {
          if (value.videos.isEmpty) {
            return ZEmptyState(icon: Icons.playlist_remove_rounded, title: strings.playlistEmpty);
          }
          return _CollectionItems(playlistId: playlistId, videos: value.videos);
        },
      ),
    );
  }
}

/// The videos of a collection, in the order somebody gave them.
class _CollectionItems extends ConsumerStatefulWidget {
  const _CollectionItems({required this.playlistId, required this.videos});

  final String playlistId;
  final List<Video> videos;

  @override
  ConsumerState<_CollectionItems> createState() => _CollectionItemsState();
}

class _CollectionItemsState extends ConsumerState<_CollectionItems> {
  /// Shown at once; the database follows.
  late List<Video> _videos = widget.videos;

  @override
  void didUpdateWidget(_CollectionItems old) {
    super.didUpdateWidget(old);
    _videos = widget.videos;
  }

  void _move(int from, int to) {
    setState(() {
      _videos = <Video>[..._videos];
      _videos.insert(to, _videos.removeAt(from));
    });
    unawaited(
      ref.read(libraryRepositoryProvider).reorderPlaylist(widget.playlistId, <String>[
        for (final Video v in _videos) v.id,
      ]),
    );
  }

  /// What waited in the queue stays there and plays after the collection.
  Future<void> _playAll() async {
    final PlayQueue queue = ref.read(playQueueProvider);
    final Video first = _videos.first;
    await queue.addAll(_videos, next: true);
    await queue.play(first);
    if (mounted) unawaited(context.push('/watch/${first.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.xs, ZSpace.lg, ZSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(videoCountLabel(strings, _videos.length), style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: ZSpace.sm),
                Wrap(
                  spacing: ZSpace.sm,
                  runSpacing: ZSpace.sm,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const ValueKey<String>('play-all'),
                      onPressed: () => unawaited(_playAll()),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(strings.playAll),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('download-all'),
                      onPressed: () => showDownloadAllSheet(context: context, ref: ref, videos: _videos),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(strings.downloadAll),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SliverReorderableList(
          itemCount: _videos.length,
          onReorderItem: _move,
          itemBuilder: (BuildContext context, int i) {
            final Video video = _videos[i];
            if (video.title.isEmpty) ref.read(videoDetailsLoaderProvider).request(video.id);
            return Material(
              key: ValueKey<String>('item-${video.id}'),
              color: Colors.transparent,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: VideoListRow(
                      video: video,
                      index: i + 1,
                      removeTooltip: strings.removeFromPlaylist,
                      onTap: () => context.push('/watch/${video.id}'),
                      onRemove: () => unawaited(
                        ref.read(libraryRepositoryProvider).removeFromPlaylist(widget.playlistId, video.id),
                      ),
                      onMore: () => showVideoActions(context: context, ref: ref, video: video),
                    ),
                  ),
                  ZDragHandle(index: i),
                ],
              ),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
      ],
    );
  }
}
