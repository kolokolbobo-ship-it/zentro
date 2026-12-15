import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/constants.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/logo.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';

final channelProvider = FutureProvider.autoDispose.family<Channel, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channel(id);
});

final channelUploadsProvider = FutureProvider.autoDispose.family<Page<Video>, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channelUploads(channelId: id);
});

final channelPopularProvider = FutureProvider.autoDispose.family<Page<Video>, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channelPopular(id);
});

final channelPlaylistsProvider = FutureProvider.autoDispose.family<Page<Playlist>, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channelPlaylists(id);
});

final channelSubscribedProvider = FutureProvider.autoDispose.family<bool, String>((Ref ref, String id) {
  return ref.watch(libraryRepositoryProvider).isSubscribed(id);
});

enum _ChannelTab { uploads, popular, playlists }

class ChannelScreen extends ConsumerStatefulWidget {
  const ChannelScreen({super.key, required this.channelId});

  final String channelId;

  @override
  ConsumerState<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends ConsumerState<ChannelScreen> {
  _ChannelTab _tab = _ChannelTab.uploads;
  List<Video> _extraVideos = const <Video>[];
  List<Playlist> _extraPlaylists = const <Playlist>[];
  String? _nextToken;
  bool _loadingMore = false;

  void _selectTab(_ChannelTab tab) {
    if (_tab == tab) return;
    setState(() {
      _tab = tab;
      _extraVideos = const <Video>[];
      _extraPlaylists = const <Playlist>[];
      _nextToken = null;
    });
  }

  Future<void> _loadMore() async {
    if (_nextToken == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    final CatalogRepository catalog = ref.read(catalogRepositoryProvider);
    try {
      if (_tab == _ChannelTab.playlists) {
        final Page<Playlist> page = await catalog.channelPlaylists(
          widget.channelId,
          pageToken: _nextToken,
        );
        if (!mounted) return;
        setState(() {
          _extraPlaylists = <Playlist>[..._extraPlaylists, ...page.items];
          _nextToken = page.nextPageToken;
          _loadingMore = false;
        });
      } else {
        final Page<Video> page = _tab == _ChannelTab.uploads
            ? await catalog.channelUploads(channelId: widget.channelId, pageToken: _nextToken)
            : await catalog.channelPopular(widget.channelId, pageToken: _nextToken);
        if (!mounted) return;
        setState(() {
          _extraVideos = <Video>[..._extraVideos, ...page.items];
          _nextToken = page.nextPageToken;
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _toggleSubscribe(Channel channel) async {
    final library = ref.read(libraryRepositoryProvider);
    final bool subscribed = await library.isSubscribed(channel.id);
    if (subscribed) {
      await library.unsubscribe(channel.id);
    } else {
      await library.subscribe(channel);
    }
    ref.invalidate(channelSubscribedProvider(channel.id));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(subscribed ? 'Unsubscribed' : 'Subscribed to ${channel.title}')),
      );
    }
  }

  void _refresh() {
    ref.invalidate(channelProvider(widget.channelId));
    ref.invalidate(channelUploadsProvider(widget.channelId));
    ref.invalidate(channelPopularProvider(widget.channelId));
    ref.invalidate(channelPlaylistsProvider(widget.channelId));
    setState(() {
      _extraVideos = const <Video>[];
      _extraPlaylists = const <Playlist>[];
      _nextToken = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<Channel> channelAsync = ref.watch(channelProvider(widget.channelId));
    return Scaffold(
      backgroundColor: c.bg,
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        color: c.accent,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: channelAsync.when(
                data: (Channel channel) => _ChannelHeader(
                  channel: channel,
                  subscribed: ref.watch(channelSubscribedProvider(channel.id)).valueOrNull ?? false,
                  onSubscribe: () => _toggleSubscribe(channel),
                  onBack: () => _back(context),
                  onRefresh: _refresh,
                ),
                loading: () => _HeaderSkeleton(onBack: () => _back(context)),
                error: (Object error, StackTrace stack) => SizedBox(
                  height: 260,
                  child: Stack(
                    children: <Widget>[
                      ZErrorView(
                        error: error,
                        onRetry: () => ref.invalidate(channelProvider(widget.channelId)),
                      ),
                      Positioned(
                        left: ZSpace.sm,
                        top: ZSpace.sm,
                        child: IconButton(
                          onPressed: () => _back(context),
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                child: Row(
                  children: <Widget>[
                    _TabButton(
                      label: 'Uploads',
                      selected: _tab == _ChannelTab.uploads,
                      onTap: () => _selectTab(_ChannelTab.uploads),
                    ),
                    _TabButton(
                      label: 'Popular',
                      selected: _tab == _ChannelTab.popular,
                      onTap: () => _selectTab(_ChannelTab.popular),
                    ),
                    _TabButton(
                      label: 'Playlists',
                      selected: _tab == _ChannelTab.playlists,
                      onTap: () => _selectTab(_ChannelTab.playlists),
                    ),
                  ],
                ),
              ),
            ),
            ..._content(channelAsync),
            const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(AsyncValue<Channel> channelAsync) {
    if (!channelAsync.hasValue) return const <Widget>[];
    final Channel channel = channelAsync.value!;
    if (_tab == _ChannelTab.playlists) {
      final AsyncValue<Page<Playlist>> playlists = ref.watch(channelPlaylistsProvider(channel.id));
      return playlists.when(
        data: (Page<Playlist> page) {
          final List<Playlist> items = <Playlist>[...page.items, ..._extraPlaylists];
          _nextToken = _extraPlaylists.isEmpty ? page.nextPageToken : _nextToken;
          if (items.isEmpty) {
            return <Widget>[
              const SliverToBoxAdapter(
                child: ZEmptyState(icon: Icons.playlist_remove_rounded, title: 'This channel has no public playlists'),
              ),
            ];
          }
          return <Widget>[
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 320,
                  mainAxisSpacing: ZSpace.lg,
                  crossAxisSpacing: ZSpace.md,
                  childAspectRatio: 0.94,
                ),
                delegate: SliverChildBuilderDelegate(
                  (BuildContext context, int index) => ZRemotePlaylistCard(
                    playlist: items[index],
                    onTap: () => context.push('/playlist/${items[index].id}'),
                  ),
                  childCount: items.length,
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
          ];
        },
        loading: () => <Widget>[_ChannelSkeleton()],
        error: (Object error, StackTrace stack) => <Widget>[
          SliverToBoxAdapter(
            child: SizedBox(
              height: 300,
              child: ZErrorView(
                error: error,
                onRetry: () => ref.invalidate(channelPlaylistsProvider(channel.id)),
              ),
            ),
          ),
        ],
      );
    }

    final AsyncValue<Page<Video>> feed = _tab == _ChannelTab.uploads
        ? ref.watch(channelUploadsProvider(channel.id))
        : ref.watch(channelPopularProvider(channel.id));
    return feed.when(
      data: (Page<Video> page) {
        final List<Video> items = <Video>[...page.items, ..._extraVideos];
        _nextToken = _extraVideos.isEmpty ? page.nextPageToken : _nextToken;
        if (items.isEmpty) {
          return <Widget>[
            SliverToBoxAdapter(
              child: ZEmptyState(
                icon: Icons.video_library_outlined,
                title: _tab == _ChannelTab.uploads ? 'No uploads available' : 'No popular videos available',
              ),
            ),
          ];
        }
        return <Widget>[
          SliverVideoGrid(
            videos: items,
            downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
            onTap: (Video video) => context.push('/watch/${video.id}'),
            onMore: (Video video) => showVideoActions(context: context, ref: ref, video: video),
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
        ];
      },
      loading: () => <Widget>[_ChannelSkeleton()],
      error: (Object error, StackTrace stack) => <Widget>[
        SliverToBoxAdapter(
          child: SizedBox(
            height: 300,
            child: ZErrorView(
              error: error,
              onRetry: () {
                if (_tab == _ChannelTab.uploads) {
                  ref.invalidate(channelUploadsProvider(channel.id));
                } else {
                  ref.invalidate(channelPopularProvider(channel.id));
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }
}

class _ChannelHeader extends StatelessWidget {
  const _ChannelHeader({
    required this.channel,
    required this.subscribed,
    required this.onSubscribe,
    required this.onBack,
    required this.onRefresh,
  });

  final Channel channel;
  final bool subscribed;
  final VoidCallback onSubscribe;
  final VoidCallback onBack;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          height: isDesktop ? 190 : 130,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (channel.bannerUrl.isNotEmpty)
                ZNetworkImage(url: channel.bannerUrl)
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[c.surfaceAlt, c.surface, c.accentSoft],
                    ),
                  ),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Color(0x66000000), Color(0xAA080A0F)],
                  ),
                ),
              ),
              Positioned(
                left: ZSpace.sm,
                top: ZSpace.sm,
                child: _OverlayIcon(icon: Icons.arrow_back_rounded, tooltip: 'Back', onTap: onBack),
              ),
              Positioned(
                right: ZSpace.sm,
                top: ZSpace.sm,
                child: _OverlayIcon(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: onRefresh),
              ),
              if (channel.bannerUrl.isEmpty)
                Center(child: ZMark(size: 54, color: Colors.white.withValues(alpha: 0.18))),
            ],
          ),
        ),
        Transform.translate(
          offset: const Offset(0, -34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: c.bg, shape: BoxShape.circle),
                  child: ClipOval(
                    child: SizedBox.square(
                      dimension: 84,
                      child: ZNetworkImage(url: channel.avatarUrl),
                    ),
                  ),
                ),
                const SizedBox(width: ZSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        channel.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        <String>[
                          if (channel.handle.isNotEmpty) channel.handle,
                          if (channel.subscriberLabel.isNotEmpty) channel.subscriberLabel,
                          if (channel.videoCountLabel.isNotEmpty) channel.videoCountLabel,
                        ].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: ZSpace.sm),
                FilledButton(
                  onPressed: onSubscribe,
                  style: subscribed
                      ? FilledButton.styleFrom(backgroundColor: c.surfaceRaised, foregroundColor: c.text)
                      : null,
                  child: Text(subscribed ? context.strings.subscribed : context.strings.subscribe),
                ),
              ],
            ),
          ),
        ),
        if (channel.description.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
            child: Text(
              channel.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textSecondary, height: 1.5),
            ),
          ),
      ],
    );
  }
}

class _OverlayIcon extends StatelessWidget {
  const _OverlayIcon({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(color: Color(0x88000000), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 19),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.pill),
      child: Container(
        margin: const EdgeInsets.only(top: ZSpace.lg, right: ZSpace.xs),
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.md, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.text : c.surfaceAlt,
          borderRadius: BorderRadius.circular(ZRadius.pill),
          border: Border.all(color: selected ? c.text : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? c.bg : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        const ZShimmer(width: double.infinity, height: 150, borderRadius: 0),
        Padding(
          padding: const EdgeInsets.all(ZSpace.lg),
          child: Row(
            children: <Widget>[
              const ZShimmer(width: 84, height: 84, borderRadius: 42),
              const SizedBox(width: ZSpace.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ZShimmer(width: 200, height: 22),
                    SizedBox(height: 8),
                    ZShimmer(width: 140, height: 12),
                  ],
                ),
              ),
              IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChannelSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (BuildContext context, SliverConstraints constraints) {
        final double width = constraints.crossAxisExtent - ZSpace.lg * 2;
        final int columns = width >= 1320
            ? 4
            : width >= 980
            ? 3
            : width >= 620
            ? 2
            : 1;
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: ZSpace.md,
              mainAxisSpacing: ZSpace.lg,
              mainAxisExtent: (width - ZSpace.md * (columns - 1)) / columns * 9 / 16 + 84,
            ),
            delegate: SliverChildBuilderDelegate(
              (_, _) => const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AspectRatio(aspectRatio: 16 / 9, child: ZShimmer(borderRadius: ZRadius.md)),
                  SizedBox(height: ZSpace.sm),
                  ZShimmer(width: 200, height: 14),
                  SizedBox(height: 6),
                  ZShimmer(width: 120, height: 11),
                ],
              ),
              childCount: 6,
            ),
          ),
        );
      },
    );
  }
}
