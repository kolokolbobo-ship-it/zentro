import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/collections/topic_sorter.dart';
import '../../data/local/daos/library_dao.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';
import '../video/queue_view.dart';
import 'collection_card.dart';
import 'sort_sheet.dart';
import '../common/playlist_sheet.dart';
import '../common/video_row.dart';
import 'downloaded_tab.dart';

enum LibraryTab { history, liked, playlists, subscriptions, downloaded }

/// Set by other screens that want the library open at a certain tab.
final StateProvider<LibraryTab?> _requestedTabProvider = StateProvider<LibraryTab?>(
  (Ref ref) => null,
);

/// The tab on screen, so that the menu can point at it.
final StateProvider<LibraryTab> libraryTabProvider = StateProvider<LibraryTab>((Ref ref) => LibraryTab.history);

void openLibrary(BuildContext context, WidgetRef ref, LibraryTab tab) {
  ref.read(_requestedTabProvider.notifier).state = tab;
  context.go('/library');
}

/// How many rows a tab shows; it grows with "Load more".
final _limitProvider = StateProvider.autoDispose.family<int, LibraryTab>((Ref ref, LibraryTab tab) => _pageSize);
const int _pageSize = 100;

typedef _Part<T> = ({List<T> items, int total});

final _likedProvider = FutureProvider.autoDispose<_Part<Video>>((Ref ref) async {
  ref.watch(libraryRevisionProvider);
  final library = ref.watch(libraryRepositoryProvider);
  return (
    items: await library.likedVideos(limit: ref.watch(_limitProvider(LibraryTab.liked))),
    total: await library.likeCount(),
  );
});

final _historyProvider = FutureProvider.autoDispose<_Part<HistoryEntry>>((Ref ref) async {
  ref.watch(libraryRevisionProvider);
  final library = ref.watch(libraryRepositoryProvider);
  return (
    items: await library.history(limit: ref.watch(_limitProvider(LibraryTab.history))),
    total: await library.historyCount(),
  );
});

final subscriptionsProvider = FutureProvider.autoDispose<List<Channel>>((Ref ref) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryRepositoryProvider).subscriptions();
});

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: LibraryTab.values.length,
    vsync: this,
    initialIndex: ref.read(_requestedTabProvider)?.index ?? 0,
  );

  void _tell() {
    // Not while the page is being built.
    Future<void>.microtask(() {
      if (mounted) ref.read(libraryTabProvider.notifier).state = LibraryTab.values[_tabs.index];
    });
  }

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_tell);
    _tell();
    ref.listenManual<LibraryTab?>(_requestedTabProvider, (LibraryTab? _, LibraryTab? tab) {
      if (tab == null) return;
      _tabs.index = tab.index;
      // Cleared, so that the same tab can be asked for again.
      Future<void>.microtask(() {
        if (mounted) ref.read(_requestedTabProvider.notifier).state = null;
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    return Column(
      children: <Widget>[
        ZPageTitle(
          title: strings.library,
          subtitle: strings.libraryHint,
          trailing: IconButton(
            key: const ValueKey<String>('open-queue'),
            tooltip: strings.queue,
            onPressed: () => showQueueSheet(context),
            icon: const Icon(Icons.queue_rounded),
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
              Tab(text: strings.history),
              Tab(text: strings.liked),
              Tab(text: strings.collections),
              Tab(text: strings.subscriptions),
              Tab(text: strings.downloaded),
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
              _PlaylistsTab(),
              _SubscriptionsTab(),
              DownloadedTab(),
            ],
          ),
        ),
      ],
    );
  }
}

class _LoadMore extends ConsumerWidget {
  const _LoadMore({required this.tab});

  final LibraryTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.all(ZSpace.lg),
      child: Center(
        child: FilledButton.tonal(
          onPressed: () => ref.read(_limitProvider(tab).notifier).state += _pageSize,
          child: Text(context.strings.loadMore),
        ),
      ),
    );
  }
}

class _LikedTab extends ConsumerWidget {
  const _LikedTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(_likedProvider).when(
      skipLoadingOnReload: true,
      data: (_Part<Video> liked) {
        if (liked.items.isEmpty) {
          return ZEmptyState(
            icon: Icons.thumb_up_outlined,
            title: context.strings.noLikes,
            message: context.strings.noLikesHint,
          );
        }
        return CustomScrollView(
          slivers: <Widget>[
            const SliverToBoxAdapter(child: SizedBox(height: ZSpace.md)),
            SliverVideoGrid(
              videos: liked.items,
              downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
              onIncomplete: (Video v) => ref.read(videoDetailsLoaderProvider).request(v.id),
              onTap: (Video video) => context.push('/watch/${video.id}'),
              onMore: (Video video) => showVideoActions(context: context, ref: ref, video: video),
            ),
            if (liked.items.length < liked.total)
              const SliverToBoxAdapter(child: _LoadMore(tab: LibraryTab.liked)),
            const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
          ],
        );
      },
      loading: () => const _RowsSkeleton(),
      error: (Object error, StackTrace _) =>
          ZErrorView(error: error, onRetry: () => ref.invalidate(_likedProvider)),
    );
  }
}

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab();

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final String? name = await askPlaylistName(
      context,
      title: context.strings.newPlaylist,
      action: context.strings.save,
    );
    if (name != null) await ref.read(libraryRepositoryProvider).createPlaylist(name: name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    return ref.watch(playlistsProvider).when(
      skipLoadingOnReload: true,
      data: (List<LocalPlaylist> all) {
        // The built-in list only takes up room once it holds something.
        final List<LocalPlaylist> playlists = <LocalPlaylist>[
          for (final LocalPlaylist p in all)
            if (p.id != LibraryDao.watchLaterId || p.itemCount > 0) p,
        ];
        final SortOffer? offer = ref.watch(sortOfferProvider).valueOrNull;
        if (playlists.isEmpty && (offer == null || offer.proposals.isEmpty)) {
          return ZEmptyState(
            icon: Icons.playlist_add_rounded,
            title: strings.noPlaylists,
            message: strings.noPlaylistsHint,
            actionLabel: strings.newPlaylist,
            onAction: () => _create(context, ref),
          );
        }
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            const double gap = ZSpace.lg;
            final double room = box.maxWidth - ZSpace.lg * 2;
            final int columns = (room / 300).floor().clamp(1, 6);
            final double width = (room - gap * (columns - 1)) / columns;
            return ListView(
              padding: const EdgeInsets.symmetric(vertical: ZSpace.sm),
              children: <Widget>[
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                  leading: const Icon(Icons.add_rounded),
                  title: Text(strings.newPlaylist),
                  onTap: () => _create(context, ref),
                ),
                if (offer != null && offer.proposals.isNotEmpty)
                  ListTile(
                    key: const ValueKey<String>('sort-offer'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                    leading: Icon(Icons.auto_awesome_mosaic_rounded, color: c.accent),
                    title: Text(strings.sortOffer),
                    subtitle: Text(strings.sortOfferHint),
                    onTap: () => showSortSheet(context, offer),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.sm, ZSpace.lg, ZSpace.xxl),
                  child: Wrap(
                    spacing: gap,
                    runSpacing: ZSpace.sm,
                    children: <Widget>[
                      for (final LocalPlaylist p in playlists)
                        SizedBox(
                          width: width,
                          child: CollectionCard(
                            collection: p,
                            onTap: () => context.push('/my-playlist/${Uri.encodeComponent(p.id)}'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
      loading: () => const _RowsSkeleton(),
      error: (Object error, StackTrace _) =>
          ZErrorView(error: error, onRetry: () => ref.invalidate(playlistsProvider)),
    );
  }
}

class _SubscriptionsTab extends ConsumerWidget {
  const _SubscriptionsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    return ref.watch(subscriptionsProvider).when(
      skipLoadingOnReload: true,
      data: (List<Channel> channels) {
        if (channels.isEmpty) {
          return ZEmptyState(
            icon: Icons.subscriptions_outlined,
            title: strings.emptySubscriptions,
            message: strings.emptySubscriptionsHint,
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(ZSpace.md, ZSpace.sm, ZSpace.md, ZSpace.xxl),
          itemCount: channels.length,
          separatorBuilder: (_, _) => const Divider(indent: 80),
          itemBuilder: (BuildContext context, int index) {
            final Channel channel = channels[index];
            return ZChannelCard(
              channel: channel,
              onTap: () => context.push('/channel/${channel.id}'),
              trailing: IconButton(
                tooltip: strings.unsubscribe,
                onPressed: () async {
                  final library = ref.read(libraryRepositoryProvider);
                  await library.unsubscribe(channel.id);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(strings.unsubscribedToast),
                        persist: false,
                        action: SnackBarAction(
                          label: strings.undo,
                          onPressed: () => unawaited(library.subscribe(channel)),
                        ),
                      ),
                    );
                },
                icon: const Icon(Icons.person_remove_outlined, size: 19),
              ),
            );
          },
        );
      },
      loading: () => const _RowsSkeleton(),
      error: (Object error, StackTrace _) =>
          ZErrorView(error: error, onRetry: () => ref.invalidate(subscriptionsProvider)),
    );
  }
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    return ref.watch(_historyProvider).when(
      skipLoadingOnReload: true,
      data: (_Part<HistoryEntry> history) {
        final List<HistoryEntry> entries = history.items;
        if (entries.isEmpty) {
          return ZEmptyState(
            icon: Icons.history_rounded,
            title: strings.emptyHistory,
            message: strings.emptyHistoryHint,
          );
        }
        return CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, 0),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: ZSpace.md,
                  children: <Widget>[
                    Text(
                      strings.watchedCount(history.total),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        if (!await confirmClearHistory(context)) return;
                        await ref.read(libraryRepositoryProvider).clearHistory();
                        ref.read(recommendationsRevisionProvider.notifier).state++;
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                      label: Text(strings.clearHistory),
                    ),
                  ],
                ),
              ),
            ),
            SliverList.separated(
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(indent: ZSpace.lg, endIndent: ZSpace.lg),
              itemBuilder: (BuildContext context, int index) {
                final HistoryEntry entry = entries[index];
                if (entry.video.title.isEmpty) {
                  ref.read(videoDetailsLoaderProvider).request(entry.video.id);
                }
                return VideoListRow(
                  video: entry.video,
                  progress: entry.progress,
                  note: relativeTime(strings, entry.watchedAt),
                  removeTooltip: strings.removeFromHistory,
                  onTap: () => context.push('/watch/${entry.video.id}'),
                  onRemove: () =>
                      unawaited(ref.read(libraryRepositoryProvider).removeHistory(entry.video.id)),
                  onMore: () => showVideoActions(context: context, ref: ref, video: entry.video),
                );
              },
            ),
            if (entries.length < history.total)
              const SliverToBoxAdapter(child: _LoadMore(tab: LibraryTab.history)),
            const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
          ],
        );
      },
      loading: () => const _RowsSkeleton(),
      error: (Object error, StackTrace _) =>
          ZErrorView(error: error, onRetry: () => ref.invalidate(_historyProvider)),
    );
  }
}

class _RowsSkeleton extends StatelessWidget {
  const _RowsSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(ZSpace.lg),
      itemCount: 8,
      separatorBuilder: (_, _) => const SizedBox(height: ZSpace.md),
      itemBuilder: (_, _) => const Row(
        children: <Widget>[
          ZShimmer(width: 112, height: 63, borderRadius: ZRadius.sm),
          SizedBox(width: ZSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ZShimmer(width: 180, height: 14),
                SizedBox(height: 7),
                ZShimmer(width: 110, height: 11),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmClearHistory(BuildContext context) async {
  final AppStrings strings = context.strings;
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: Text('${strings.clearHistory}?'),
      content: Text(strings.clearHistoryText),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(strings.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: ZScheme.of(dialogContext).danger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(strings.clear),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
