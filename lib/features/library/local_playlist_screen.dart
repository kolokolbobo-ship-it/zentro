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
import '../common/actions.dart';
import '../common/playlist_sheet.dart';
import '../common/video_row.dart';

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
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: ZSpace.xxl),
            itemCount: value.videos.length + 1,
            itemBuilder: (BuildContext context, int row) {
              if (row == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.xs, ZSpace.lg, ZSpace.xs),
                  child: Text(
                    videoCountLabel(strings, value.videos.length),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              final Video video = value.videos[row - 1];
              if (video.title.isEmpty) ref.read(videoDetailsLoaderProvider).request(video.id);
              return VideoListRow(
                video: video,
                index: row,
                removeTooltip: strings.removeFromPlaylist,
                onTap: () => context.push('/watch/${video.id}'),
                onRemove: () => unawaited(
                  ref.read(libraryRepositoryProvider).removeFromPlaylist(playlistId, video.id),
                ),
                onMore: () => showVideoActions(context: context, ref: ref, video: video),
              );
            },
          );
        },
      ),
    );
  }
}
