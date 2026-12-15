import 'dart:async';

import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/cancellation.dart';
import '../../core/failures.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';

/// Incremented by the shell when the user asks for search (tab or Ctrl+F) so
/// an already-mounted search field can take focus again.
final StateProvider<int> searchFocusRequestProvider = StateProvider<int>((Ref ref) => 0);

class SearchState {
  const SearchState({
    this.text = '',
    this.kind = SearchKind.videos,
    this.sort = SearchSort.relevance,
    this.date = SearchDateFilter.any,
    this.duration = SearchDurationFilter.any,
    this.hasSearched = false,
    this.loading = false,
    this.loadingMore = false,
    this.videos = const <Video>[],
    this.channels = const <Channel>[],
    this.playlists = const <Playlist>[],
    this.nextPageToken,
    this.error,
  });

  final String text;
  final SearchKind kind;
  final SearchSort sort;
  final SearchDateFilter date;
  final SearchDurationFilter duration;
  final bool hasSearched;
  final bool loading;
  final bool loadingMore;
  final List<Video> videos;
  final List<Channel> channels;
  final List<Playlist> playlists;
  final String? nextPageToken;
  final Object? error;

  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;

  SearchState copyWith({
    String? text,
    SearchKind? kind,
    SearchSort? sort,
    SearchDateFilter? date,
    SearchDurationFilter? duration,
    bool? hasSearched,
    bool? loading,
    bool? loadingMore,
    List<Video>? videos,
    List<Channel>? channels,
    List<Playlist>? playlists,
    String? nextPageToken,
    bool clearNextPageToken = false,
    Object? error,
    bool clearError = false,
  }) {
    return SearchState(
      text: text ?? this.text,
      kind: kind ?? this.kind,
      sort: sort ?? this.sort,
      date: date ?? this.date,
      duration: duration ?? this.duration,
      hasSearched: hasSearched ?? this.hasSearched,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      videos: videos ?? this.videos,
      channels: channels ?? this.channels,
      playlists: playlists ?? this.playlists,
      nextPageToken: clearNextPageToken ? null : (nextPageToken ?? this.nextPageToken),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class SearchController extends StateNotifier<SearchState> {
  SearchController({
    required CatalogRepository catalog,
    required LibraryRepository library,
    required String Function() region,
    required String Function() language,
  }) : _catalog = catalog,
       _library = library,
       _region = region,
       _language = language,
       super(const SearchState());

  final CatalogRepository _catalog;
  final LibraryRepository _library;
  final String Function() _region;
  final String Function() _language;

  RequestCanceller? _canceller;
  int _generation = 0;

  Future<void> submit(String rawText) async {
    final String text = rawText.trim();
    if (text.isEmpty) {
      _canceller?.cancel();
      _generation++;
      state = state.copyWith(
        text: '',
        hasSearched: false,
        loading: false,
        loadingMore: false,
        videos: const <Video>[],
        channels: const <Channel>[],
        playlists: const <Playlist>[],
        clearNextPageToken: true,
        clearError: true,
      );
      return;
    }
    await _run(text, append: false);
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    await _run(state.text, append: true);
  }

  Future<void> _run(String text, {required bool append}) async {
    final RequestCanceller canceller = RequestCanceller();
    _canceller?.cancel();
    _canceller = canceller;
    final int generation = ++_generation;
    final SearchQuery query = SearchQuery(
      text: text,
      kind: state.kind,
      sort: state.sort,
      date: state.date,
      duration: state.duration,
    );
    if (append) {
      state = state.copyWith(loadingMore: true, clearError: true);
    } else {
      state = state.copyWith(
        text: text,
        hasSearched: true,
        loading: true,
        loadingMore: false,
        videos: const <Video>[],
        channels: const <Channel>[],
        playlists: const <Playlist>[],
        clearNextPageToken: true,
        clearError: true,
      );
    }

    try {
      final String? token = append ? state.nextPageToken : null;
      final String region = _region();
      final String language = _language();
      switch (state.kind) {
        case SearchKind.videos:
          final Page<Video> page = await _catalog.searchVideos(
            query,
            regionCode: region,
            language: language,
            pageToken: token,
            canceller: canceller,
          );
          if (generation != _generation) return;
          state = state.copyWith(
            loading: false,
            loadingMore: false,
            videos: append ? <Video>[...state.videos, ...page.items] : page.items,
            nextPageToken: page.nextPageToken,
            clearNextPageToken: !page.hasMore,
          );
        case SearchKind.channels:
          final Page<Channel> page = await _catalog.searchChannels(
            query,
            regionCode: region,
            language: language,
            pageToken: token,
            canceller: canceller,
          );
          if (generation != _generation) return;
          state = state.copyWith(
            loading: false,
            loadingMore: false,
            channels: append ? <Channel>[...state.channels, ...page.items] : page.items,
            nextPageToken: page.nextPageToken,
            clearNextPageToken: !page.hasMore,
          );
        case SearchKind.playlists:
          final Page<Playlist> page = await _catalog.searchPlaylists(
            query,
            regionCode: region,
            language: language,
            pageToken: token,
            canceller: canceller,
          );
          if (generation != _generation) return;
          state = state.copyWith(
            loading: false,
            loadingMore: false,
            playlists: append ? <Playlist>[...state.playlists, ...page.items] : page.items,
            nextPageToken: page.nextPageToken,
            clearNextPageToken: !page.hasMore,
          );
      }
      if (!append && generation == _generation) {
        await _library.recordSearch(text);
      }
    } on AppFailure catch (failure) {
      if (failure.kind == FailureKind.cancelled || generation != _generation) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: failure,
      );
    } catch (error) {
      if (generation != _generation) return;
      state = state.copyWith(loading: false, loadingMore: false, error: error);
    }
  }

  void setKind(SearchKind kind) {
    if (kind == state.kind) return;
    state = state.copyWith(
      kind: kind,
      videos: const <Video>[],
      channels: const <Channel>[],
      playlists: const <Playlist>[],
      clearNextPageToken: true,
      clearError: true,
    );
    if (state.hasSearched) submit(state.text);
  }

  void setSort(SearchSort sort) {
    if (sort == state.sort) return;
    state = state.copyWith(sort: sort);
    if (state.hasSearched) submit(state.text);
  }

  void setDate(SearchDateFilter date) {
    if (date == state.date) return;
    state = state.copyWith(date: date);
    if (state.hasSearched) submit(state.text);
  }

  void setDuration(SearchDurationFilter duration) {
    if (duration == state.duration) return;
    state = state.copyWith(duration: duration);
    if (state.hasSearched) submit(state.text);
  }

  @override
  void dispose() {
    _canceller?.cancel();
    super.dispose();
  }
}

final StateNotifierProvider<SearchController, SearchState> searchControllerProvider =
    StateNotifierProvider<SearchController, SearchState>((Ref ref) {
      return SearchController(
        catalog: ref.watch(catalogRepositoryProvider),
        library: ref.watch(libraryRepositoryProvider),
        region: () => ref.read(settingsControllerProvider).regionCode,
        language: () => ref.read(settingsControllerProvider).languageCode,
      );
    });

final searchHistoryProvider = FutureProvider.autoDispose<List<String>>((Ref ref) {
  return ref.watch(libraryRepositoryProvider).searchHistory(limit: 24);
});

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.text = ref.read(searchControllerProvider).text;
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    _focus.unfocus();
    ref.read(searchControllerProvider.notifier).submit(_controller.text);
    ref.invalidate(searchHistoryProvider);
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final SearchState state = ref.watch(searchControllerProvider);
    ref.listen<int>(searchFocusRequestProvider, (int? previous, int next) {
      if (next > 0) _focus.requestFocus();
    });
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.lg, ZSpace.lg, ZSpace.sm),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      hintText: context.strings.searchHint,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _controller.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              onPressed: () {
                                _controller.clear();
                                ref.read(searchControllerProvider.notifier).submit('');
                                setState(() {});
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: ZSpace.sm),
                FilledButton(
                  onPressed: _submit,
                  child: Text(context.strings.search),
                ),
              ],
            ),
          ),
        ),
        if (!state.hasSearched)
          ..._discovery(context, ref)
        else
          ..._results(context, ref, state, c),
      ],
    );
  }

  List<Widget> _discovery(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<List<String>> history = ref.watch(searchHistoryProvider);
    return <Widget>[
      SliverToBoxAdapter(
        child: ZSectionHeader(
          title: context.strings.recentSearches,
          padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.xl, ZSpace.lg, ZSpace.sm),
          trailing: TextButton(
            onPressed: () async {
              await ref.read(libraryRepositoryProvider).clearSearchHistory();
              ref.invalidate(searchHistoryProvider);
            },
            child: const Text('Clear'),
          ),
        ),
      ),
      history.when(
        data: (List<String> values) {
          if (values.isEmpty) {
            return const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.xl, ZSpace.lg, 0),
                child: ZEmptyState(
                  icon: Icons.manage_search_rounded,
                  title: 'Search Zentro',
                  message: 'Find videos, channels and playlists. Search costs more quota than browsing.',
                ),
              ),
            );
          }
          return SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              child: Wrap(
                spacing: ZSpace.xs,
                runSpacing: ZSpace.xs,
                children: <Widget>[
                  for (final String query in values)
                    ActionChip(
                      avatar: Icon(Icons.history_rounded, size: 15, color: c.textMuted),
                      label: Text(query),
                      onPressed: () {
                        _controller.text = query;
                        _submit();
                      },
                    ),
                ],
              ),
            ),
          );
        },
        loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
        error: (_, _) => const SliverToBoxAdapter(child: SizedBox.shrink()),
      ),
    ];
  }

  List<Widget> _results(BuildContext context, WidgetRef ref, SearchState state, ZScheme c) {
    return <Widget>[
      SliverToBoxAdapter(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.xs, ZSpace.lg, ZSpace.sm),
          child: Row(
            children: <Widget>[
              _KindChip(
                label: 'Videos',
                selected: state.kind == SearchKind.videos,
                onTap: () => ref.read(searchControllerProvider.notifier).setKind(SearchKind.videos),
              ),
              _KindChip(
                label: 'Channels',
                selected: state.kind == SearchKind.channels,
                onTap: () => ref.read(searchControllerProvider.notifier).setKind(SearchKind.channels),
              ),
              _KindChip(
                label: 'Playlists',
                selected: state.kind == SearchKind.playlists,
                onTap: () => ref.read(searchControllerProvider.notifier).setKind(SearchKind.playlists),
              ),
              const SizedBox(width: ZSpace.md),
              _FilterButton(
                label: _sortLabel(state.sort),
                icon: Icons.sort_rounded,
                onTap: () async {
                  final SearchSort? value = await _pick<SearchSort>(
                    context,
                    title: 'Sort by',
                    values: SearchSort.values,
                    selected: state.sort,
                    label: _sortLabel,
                  );
                  if (value != null) ref.read(searchControllerProvider.notifier).setSort(value);
                },
              ),
              _FilterButton(
                label: _dateLabel(state.date),
                icon: Icons.calendar_today_outlined,
                onTap: () async {
                  final SearchDateFilter? value = await _pick<SearchDateFilter>(
                    context,
                    title: 'Upload date',
                    values: SearchDateFilter.values,
                    selected: state.date,
                    label: _dateLabel,
                  );
                  if (value != null) ref.read(searchControllerProvider.notifier).setDate(value);
                },
              ),
              if (state.kind == SearchKind.videos)
                _FilterButton(
                  label: _durationLabel(state.duration),
                  icon: Icons.timelapse_rounded,
                  onTap: () async {
                    final SearchDurationFilter? value = await _pick<SearchDurationFilter>(
                      context,
                      title: 'Duration',
                      values: SearchDurationFilter.values,
                      selected: state.duration,
                      label: _durationLabel,
                    );
                    if (value != null) ref.read(searchControllerProvider.notifier).setDuration(value);
                  },
                ),
            ],
          ),
        ),
      ),
      if (state.loading)
        _SearchSkeleton(kind: state.kind)
      else if (state.error != null)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 340,
            child: ZErrorView(
              error: state.error!,
              onRetry: () => ref.read(searchControllerProvider.notifier).submit(state.text),
            ),
          ),
        )
      else ..._kindResults(context, ref, state, c),
    ];
  }

  List<Widget> _kindResults(BuildContext context, WidgetRef ref, SearchState state, ZScheme c) {
    switch (state.kind) {
      case SearchKind.videos:
        if (state.videos.isEmpty) {
          return <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: ZEmptyState(
                icon: Icons.search_off_rounded,
                title: context.strings.noResults,
                message: context.strings.noResultsHint,
              ),
            ),
          ];
        }
        return <Widget>[
          SliverVideoGrid(
            videos: state.videos,
            downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
            onTap: (Video video) => context.push('/watch/${video.id}'),
            onMore: (Video video) => showVideoActions(context: context, ref: ref, video: video),
          ),
          if (state.hasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(ZSpace.xl),
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: state.loadingMore
                        ? null
                        : () => ref.read(searchControllerProvider.notifier).loadMore(),
                    child: state.loadingMore
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Load more'),
                  ),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
        ];
      case SearchKind.channels:
        if (state.channels.isEmpty) {
          return <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: ZEmptyState(
                icon: Icons.person_search_outlined,
                title: 'No channels found',
                message: context.strings.noResultsHint,
              ),
            ),
          ];
        }
        return <Widget>[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
            sliver: SliverList.separated(
              itemCount: state.channels.length,
              separatorBuilder: (_, _) => const Divider(indent: 84),
              itemBuilder: (BuildContext context, int index) {
                final Channel channel = state.channels[index];
                return ZChannelCard(
                  channel: channel,
                  onTap: () => context.push('/channel/${channel.id}'),
                );
              },
            ),
          ),
          if (state.hasMore)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(ZSpace.xl),
                child: Center(
                  child: FilledButton.tonal(
                    onPressed: state.loadingMore
                        ? null
                        : () => ref.read(searchControllerProvider.notifier).loadMore(),
                    child: const Text('Load more'),
                  ),
                ),
              ),
            ),
        ];
      case SearchKind.playlists:
        if (state.playlists.isEmpty) {
          return <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: ZEmptyState(
                icon: Icons.playlist_remove_rounded,
                title: 'No playlists found',
                message: context.strings.noResultsHint,
              ),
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
                (BuildContext context, int index) => _PlaylistResultCard(
                  playlist: state.playlists[index],
                  onTap: () => context.push('/playlist/${state.playlists[index].id}'),
                ),
                childCount: state.playlists.length,
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
        ];
    }
  }

  String _sortLabel(SearchSort value) => switch (value) {
    SearchSort.relevance => 'Relevance',
    SearchSort.date => 'Newest',
    SearchSort.views => 'Views',
  };

  String _dateLabel(SearchDateFilter value) => switch (value) {
    SearchDateFilter.any => 'Any time',
    SearchDateFilter.hour => 'Last hour',
    SearchDateFilter.today => 'Today',
    SearchDateFilter.week => 'This week',
    SearchDateFilter.month => 'This month',
    SearchDateFilter.year => 'This year',
  };

  String _durationLabel(SearchDurationFilter value) => switch (value) {
    SearchDurationFilter.any => 'Any duration',
    SearchDurationFilter.short => 'Under 4 min',
    SearchDurationFilter.medium => '4–20 min',
    SearchDurationFilter.long => 'Over 20 min',
  };

  Future<T?> _pick<T>(BuildContext context, {
    required String title,
    required List<T> values,
    required T selected,
    required String Function(T value) label,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.xs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(title, style: Theme.of(sheetContext).textTheme.titleMedium),
                ),
              ),
              for (final T value in values)
                RadioListTile<T>(
                  value: value,
                  groupValue: selected,
                  title: Text(label(value)),
                  onChanged: (T? next) => Navigator.pop(sheetContext, next),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _KindChip extends StatelessWidget {
  const _KindChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: ZSpace.xs),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        labelStyle: TextStyle(
          color: selected ? c.bg : c.textSecondary,
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
      ),
    );
  }
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: ZSpace.xs),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZRadius.pill),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZRadius.pill),
            border: Border.all(color: c.border),
            color: c.surfaceAlt,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 14, color: c.textMuted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistResultCard extends StatelessWidget {
  const _PlaylistResultCard({required this.playlist, required this.onTap});

  final Playlist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.md),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ZNetworkImage(url: playlist.thumbnailUrl),
                  const DecoratedBox(decoration: BoxDecoration(color: Color(0x55000000))),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.playlist_play_rounded, color: Colors.white, size: 36),
                        if (playlist.itemCount != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '${playlist.itemCount} videos',
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: ZSpace.sm),
          Text(
            playlist.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(
            playlist.channelTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

class _SearchSkeleton extends StatelessWidget {
  const _SearchSkeleton({required this.kind});

  final SearchKind kind;

  @override
  Widget build(BuildContext context) {
    if (kind != SearchKind.videos) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
        sliver: SliverList.separated(
          itemCount: 8,
          separatorBuilder: (_, _) => const SizedBox(height: ZSpace.sm),
          itemBuilder: (_, _) => const Row(
            children: <Widget>[
              ZShimmer(width: 56, height: 56, borderRadius: 28),
              SizedBox(width: ZSpace.md),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ZShimmer(width: 160, height: 14),
                  SizedBox(height: 6),
                  ZShimmer(width: 90, height: 11),
                ],
              )),
            ],
          ),
        ),
      );
    }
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
                  ZShimmer(width: 220, height: 14),
                  SizedBox(height: 6),
                  ZShimmer(width: 140, height: 12),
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
