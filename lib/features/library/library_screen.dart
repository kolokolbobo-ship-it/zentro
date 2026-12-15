import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../channel/channel_screen.dart';
import '../common/actions.dart';
import '../home/home_screen.dart';
import 'downloaded_tab.dart';

final likedProvider = FutureProvider.autoDispose<List<Video>>((Ref ref) {
  return ref.watch(libraryRepositoryProvider).likedVideos();
});

final libraryHistoryProvider = FutureProvider.autoDispose<List<HistoryEntry>>((Ref ref) {
  return ref.watch(libraryRepositoryProvider).history(limit: 200);
});

final subscriptionsProvider = FutureProvider.autoDispose<List<Channel>>((Ref ref) {
  return ref.watch(libraryRepositoryProvider).subscriptions();
});

enum _LibraryTab { history, liked, subscriptions, downloaded }

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: _LibraryTab.values.length, vsync: this);
  bool _queryApplied = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_queryApplied) return;
    _queryApplied = true;
    final String? requested = GoRouterState.of(context).uri.queryParameters['tab'];
    final _LibraryTab tab = switch (requested) {
      'downloaded' => _LibraryTab.downloaded,
      'liked' || 'favorites' => _LibraryTab.liked,
      'subscriptions' => _LibraryTab.subscriptions,
      _ => _LibraryTab.history,
    };
    _tabs.index = tab.index;
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _refreshAll() {
    ref.invalidate(likedProvider);
    ref.invalidate(libraryHistoryProvider);
    ref.invalidate(subscriptionsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Column(
      children: <Widget>[
        ZPageTitle(
          title: context.strings.library,
          subtitle: 'History, liked videos and subscriptions — stored only on this device.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: 'Refresh library',
                onPressed: _refreshAll,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
              IconButton(
                tooltip: context.strings.settings,
                onPressed: () => context.go('/settings'),
                icon: const Icon(Icons.settings_outlined, size: 20),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
            tabs: <Widget>[
              Tab(text: 'History'),
              Tab(text: 'Liked'),
              Tab(text: 'Subscriptions'),
              Tab(text: 'Downloaded'),
            ],
          ),
        ),
        Divider(height: 1, color: c.border),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: const <Widget>[
              _HistoryTab(),
              _LikedTab(),
              _SubscriptionsTab(),
              DownloadedTab(),
            ],
          ),
        ),
      ],
    );
  }
}

class _LikedTab extends ConsumerWidget {
  const _LikedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Video>> liked = ref.watch(likedProvider);
    final ZScheme c = ZScheme.of(context);
    return RefreshIndicator(
      color: c.accent,
      onRefresh: () async => ref.invalidate(likedProvider),
      child: liked.when(
        data: (List<Video> videos) {
          if (videos.isEmpty) {
            return const CustomScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ZEmptyState(
                    icon: Icons.thumb_up_outlined,
                    title: 'No liked videos yet',
                    message: 'Tap the thumb on a video and it will be kept here, on this device.',
                  ),
                ),
              ],
            );
          }
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              const SliverToBoxAdapter(child: SizedBox(height: ZSpace.md)),
              SliverVideoGrid(
                videos: videos,
                downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
                onTap: (Video video) => context.push('/watch/${video.id}'),
                onMore: (Video video) => showVideoActions(context: context, ref: ref, video: video),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
            ],
          );
        },
        loading: () => const CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(child: SizedBox(height: ZSpace.lg)),
            SliverToBoxAdapter(child: _LibraryGridSkeleton()),
          ],
        ),
        error: (Object error, StackTrace stack) => CustomScrollView(
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: ZErrorView(error: error, onRetry: () => ref.invalidate(likedProvider)),
            ),
          ],
        ),
      ),
    );
  }
}
class _SubscriptionsTab extends ConsumerWidget {
  const _SubscriptionsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Channel>> subscriptions = ref.watch(subscriptionsProvider);
    final ZScheme c = ZScheme.of(context);
    return RefreshIndicator(
      color: c.accent,
      onRefresh: () async => ref.invalidate(subscriptionsProvider),
      child: subscriptions.when(
        data: (List<Channel> channels) {
          if (channels.isEmpty) {
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ZEmptyState(
                    icon: Icons.subscriptions_outlined,
                    title: context.strings.emptySubscriptions,
                    message: context.strings.emptySubscriptionsHint,
                  ),
                ),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg, vertical: ZSpace.sm),
            itemCount: channels.length,
            separatorBuilder: (_, _) => const Divider(indent: 72),
            itemBuilder: (BuildContext context, int index) {
              final Channel channel = channels[index];
              return ZChannelCard(
                channel: channel,
                onTap: () => context.push('/channel/${channel.id}'),
                trailing: IconButton(
                  tooltip: context.strings.unsubscribe,
                  onPressed: () async {
                    await ref.read(libraryRepositoryProvider).unsubscribe(channel.id);
                    ref.invalidate(subscriptionsProvider);
                    ref.invalidate(channelSubscribedProvider(channel.id));
                  },
                  icon: const Icon(Icons.notifications_active_outlined, size: 19),
                ),
              );
            },
          );
        },
        loading: () => ListView.separated(
          padding: const EdgeInsets.all(ZSpace.lg),
          itemCount: 8,
          separatorBuilder: (_, _) => const SizedBox(height: ZSpace.md),
          itemBuilder: (_, _) => const Row(
            children: <Widget>[
              ZShimmer(width: 56, height: 56, borderRadius: 28),
              SizedBox(width: ZSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ZShimmer(width: 180, height: 15),
                    SizedBox(height: 6),
                    ZShimmer(width: 110, height: 11),
                  ],
                ),
              ),
            ],
          ),
        ),
        error: (Object error, StackTrace stack) => ZErrorView(
          error: error,
          onRetry: () => ref.invalidate(subscriptionsProvider),
        ),
      ),
    );
  }
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<HistoryEntry>> history = ref.watch(libraryHistoryProvider);
    final ZScheme c = ZScheme.of(context);
    return RefreshIndicator(
      color: c.accent,
      onRefresh: () async => ref.invalidate(libraryHistoryProvider),
      child: history.when(
        data: (List<HistoryEntry> entries) {
          if (entries.isEmpty) {
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ZEmptyState(
                    icon: Icons.history_rounded,
                    title: context.strings.emptyHistory,
                    message: context.strings.emptyHistoryHint,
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
                  padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, 0),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${entries.length} watched videos',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final bool confirmed = await _confirmClearHistory(context);
                          if (confirmed) {
                            await ref.read(libraryRepositoryProvider).clearHistory();
                            ref.invalidate(libraryHistoryProvider);
                            ref.invalidate(homeContinueProvider);
                          }
                        },
                        icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                        label: Text(context.strings.clearAllHistory),
                      ),
                    ],
                  ),
                ),
              ),
              SliverList.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(indent: 176),
                itemBuilder: (BuildContext context, int index) {
                  final HistoryEntry entry = entries[index];
                  return _HistoryRow(
                    entry: entry,
                    onTap: () => context.push('/watch/${entry.video.id}'),
                    onRemove: () async {
                      await ref.read(libraryRepositoryProvider).removeHistory(entry.video.id);
                      ref.invalidate(libraryHistoryProvider);
                      ref.invalidate(homeContinueProvider);
                    },
                    onMore: () => showVideoActions(context: context, ref: ref, video: entry.video),
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
            ],
          );
        },
        loading: () => ListView.separated(
          padding: const EdgeInsets.all(ZSpace.lg),
          itemCount: 8,
          separatorBuilder: (_, _) => const SizedBox(height: ZSpace.md),
          itemBuilder: (_, _) => const Row(
            children: <Widget>[
              ZShimmer(width: 140, height: 79, borderRadius: ZRadius.sm),
              SizedBox(width: ZSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ZShimmer(width: 220, height: 14),
                    SizedBox(height: 7),
                    ZShimmer(width: 130, height: 11),
                  ],
                ),
              ),
            ],
          ),
        ),
        error: (Object error, StackTrace stack) => ZErrorView(
          error: error,
          onRetry: () => ref.invalidate(libraryHistoryProvider),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.onTap,
    required this.onRemove,
    required this.onMore,
  });

  final HistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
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
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ZNetworkImage(url: entry.video.thumbnailUrl),
                      if (entry.progress > 0)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LinearProgressIndicator(
                            value: entry.progress,
                            minHeight: 3,
                            backgroundColor: Colors.black26,
                            valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    entry.video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${entry.video.channelTitle}  ·  ${relativeTime(entry.watchedAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove from history',
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, size: 18),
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

class _LibraryGridSkeleton extends StatelessWidget {
  const _LibraryGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 320,
          mainAxisSpacing: ZSpace.lg,
          crossAxisSpacing: ZSpace.md,
          childAspectRatio: 0.94,
        ),
        itemCount: 6,
        itemBuilder: (_, _) => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(aspectRatio: 16 / 9, child: ZShimmer(borderRadius: ZRadius.md)),
            SizedBox(height: ZSpace.sm),
            ZShimmer(width: 200, height: 14),
            SizedBox(height: 6),
            ZShimmer(width: 120, height: 11),
          ],
        ),
      ),
    );
  }
}

Future<bool> _confirmClearHistory(BuildContext context) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Clear watch history?'),
      content: const Text('This removes watch history and resume points from this device. Likes and subscriptions are kept.'),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.strings.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ZScheme.of(dialogContext).danger),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Clear history'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
