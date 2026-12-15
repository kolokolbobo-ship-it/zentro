import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';

final remotePlaylistProvider = FutureProvider.autoDispose.family<Playlist, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).playlist(id);
});

final remotePlaylistVideosProvider = FutureProvider.autoDispose.family<Page<Video>, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).playlistVideos(id);
});

/// Read-only view of a remote playlist (from search or a channel page).
/// Zentro no longer has local playlists; this screen only browses content.
class RemotePlaylistScreen extends ConsumerStatefulWidget {
  const RemotePlaylistScreen({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<RemotePlaylistScreen> createState() => _RemotePlaylistScreenState();
}

class _RemotePlaylistScreenState extends ConsumerState<RemotePlaylistScreen> {
  List<Video> _extra = const <Video>[];
  String? _nextToken;
  bool _loadingMore = false;

  Future<void> _loadMore() async {
    if (_nextToken == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final Page<Video> page = await ref.read(catalogRepositoryProvider).playlistVideos(
        widget.playlistId,
        pageToken: _nextToken,
      );
      if (!mounted) return;
      setState(() {
        _extra = <Video>[..._extra, ...page.items];
        _nextToken = page.nextPageToken;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<Playlist> playlist = ref.watch(remotePlaylistProvider(widget.playlistId));
    final AsyncValue<Page<Video>> videos = ref.watch(remotePlaylistVideosProvider(widget.playlistId));
    return Scaffold(
      backgroundColor: c.bg,
      body: CustomScrollView(
        slivers: <Widget>[
          SliverAppBar(
            pinned: true,
            backgroundColor: c.bg,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/home');
                }
              },
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(playlist.valueOrNull?.title ?? 'Playlist'),
          ),
          SliverToBoxAdapter(
            child: playlist.when(
              data: (Playlist value) => _PlaylistHeader(
                name: value.title,
                description: value.description,
                count: value.itemCount ?? videos.valueOrNull?.items.length ?? 0,
                coverUrl: value.thumbnailUrl,
                subtitle: value.channelTitle,
              ),
              loading: () => const Padding(
                padding: EdgeInsets.all(ZSpace.lg),
                child: ZShimmer(height: 180, borderRadius: ZRadius.lg),
              ),
              error: (Object error, StackTrace stack) => SizedBox(
                height: 180,
                child: ZErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(remotePlaylistProvider(widget.playlistId)),
                ),
              ),
            ),
          ),
          videos.when(
            data: (Page<Video> page) {
              final List<Video> items = <Video>[...page.items, ..._extra];
              _nextToken = _extra.isEmpty ? page.nextPageToken : _nextToken;
              if (items.isEmpty) {
                return const SliverToBoxAdapter(
                  child: ZEmptyState(
                    icon: Icons.playlist_remove_rounded,
                    title: 'This playlist has no available videos',
                  ),
                );
              }
              return SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const Divider(indent: 148),
                itemBuilder: (BuildContext context, int index) {
                  final Video video = items[index];
                  return _PlaylistVideoRow(
                    video: video,
                    index: index + 1,
                    onTap: () => context.push('/watch/${video.id}'),
                    onMore: () => showVideoActions(context: context, ref: ref, video: video),
                  );
                },
              );
            },
            loading: () => const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(ZSpace.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (Object error, StackTrace stack) => SliverToBoxAdapter(
              child: SizedBox(
                height: 260,
                child: ZErrorView(
                  error: error,
                  onRetry: () => ref.invalidate(remotePlaylistVideosProvider(widget.playlistId)),
                ),
              ),
            ),
          ),
          if (_nextToken != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(ZSpace.lg),
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: _loadingMore ? null : _loadMore,
                    child: _loadingMore
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Load more'),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
        ],
      ),
    );
  }
}

class _PlaylistHeader extends StatelessWidget {
  const _PlaylistHeader({
    required this.name,
    required this.description,
    required this.count,
    required this.coverUrl,
    this.subtitle,
  });

  final String name;
  final String description;
  final int count;
  final String coverUrl;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Container(
      margin: const EdgeInsets.all(ZSpace.lg),
      padding: const EdgeInsets.all(ZSpace.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZRadius.xl),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(ZRadius.md),
            child: SizedBox(
              width: 156,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: coverUrl.isEmpty
                    ? ColoredBox(
                        color: c.surfaceAlt,
                        child: Icon(
                          Icons.playlist_play_rounded,
                          color: c.textMuted,
                          size: 32,
                        ),
                      )
                    : ZNetworkImage(url: coverUrl),
              ),
            ),
          ),
          const SizedBox(width: ZSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  '$count ${count == 1 ? 'video' : 'videos'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                ),
                if (description.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: ZSpace.xs),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: c.textSecondary,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistVideoRow extends StatelessWidget {
  const _PlaylistVideoRow({
    required this.video,
    required this.onTap,
    required this.onMore,
    this.index,
  });

  final Video video;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final int? index;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg, vertical: ZSpace.xs),
        child: Row(
          children: <Widget>[
            if (index != null)
              SizedBox(
                width: 28,
                child: Text(
                  '$index',
                  style: TextStyle(color: c.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.sm),
              child: SizedBox(
                width: 128,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ZNetworkImage(url: video.thumbnailUrl),
                ),
              ),
            ),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    <String>[
                      if (video.channelTitle.isNotEmpty) video.channelTitle,
                      if (video.duration > Duration.zero) formatDuration(video.duration),
                    ].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.strings.more,
              onPressed: onMore,
              icon: const Icon(Icons.more_horiz_rounded, size: 19),
            ),
          ],
        ),
      ),
    );
  }
}
