import 'dart:async';

import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../app/youtube_transfer_controller.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/recommendations/feed_builder.dart';
import '../../data/settings/app_settings.dart';
import '../../data/youtube/models.dart';
import '../../data/youtube_account/youtube_transfer.dart';
import '../../design/components.dart';
import '../../design/logo.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';
import '../common/labels.dart';
import '../library/library_screen.dart';
import '../search/search_screen.dart';
import 'opening_banner.dart';

final StateProvider<String?> homeCategoryProvider = StateProvider<String?>((Ref ref) => null);

final homeCategoriesProvider = FutureProvider.autoDispose<List<VideoCategory>>((Ref ref) {
  final String region = ref.watch(
    settingsControllerProvider.select((AppSettings s) => s.regionCode),
  );
  return ref.watch(catalogRepositoryProvider).categories(regionCode: region);
});

/// Whether the home feed should be personalized: the setting is on and the
/// on-device profile has positive signals. Database-only, no API quota.
final hasInterestSignalsProvider = FutureProvider.autoDispose<bool>((Ref ref) async {
  ref.watch(recommendationsRevisionProvider);
  final AppSettings settings = ref.read(settingsControllerProvider);
  if (!settings.personalization) return false;
  return (await loadInterestProfile(ref.watch(libraryRepositoryProvider), settings)).hasSignals ||
      (await YouTubeTransfer.feed(ref.read(databaseProvider))).isNotEmpty;
});

final homeFeedProvider = FutureProvider.autoDispose<Page<Video>>((Ref ref) async {
  ref.watch(recommendationsRevisionProvider);
  final String region = ref.watch(
    settingsControllerProvider.select((AppSettings s) => s.regionCode),
  );
  final String? category = ref.watch(homeCategoryProvider);
  final catalog = ref.watch(catalogRepositoryProvider);
  if (category != null) {
    return catalog.popular(regionCode: region, categoryId: category);
  }

  final AppSettings settings = ref.read(settingsControllerProvider);
  final library = ref.watch(libraryRepositoryProvider);
  // New ones arrive in the background and then renew this feed.
  unawaited(ref.read(youTubeTransferProvider.notifier).refreshFeed());
  final List<Video>? personalized = await buildPersonalizedFeed(
    fromYouTube: await YouTubeTransfer.feed(ref.read(databaseProvider)),
    catalog: catalog,
    library: library,
    settings: settings,
    region: region,
  );
  if (personalized != null) {
    return Page<Video>(items: personalized);
  }
  return catalog.popular(regionCode: region);
});

/// What is popular in the region, under the personal recommendations.
final homePopularProvider = FutureProvider.autoDispose<List<Video>>((Ref ref) async {
  final String region = ref.watch(settingsControllerProvider.select((AppSettings s) => s.regionCode));
  return (await ref.watch(catalogRepositoryProvider).popular(regionCode: region)).items;
});

final homeContinueProvider = FutureProvider.autoDispose<List<HistoryEntry>>((Ref ref) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryRepositoryProvider).continueWatching(limit: 10);
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _allRecommended = false;

  Future<void> _refresh() async {
    unawaited(ref.read(youTubeTransferProvider.notifier).refreshFeed(age: const Duration(minutes: 10)));
    ref.invalidate(homeCategoriesProvider);
    ref.invalidate(homeFeedProvider);
    ref.invalidate(homePopularProvider);
    ref.invalidate(hasInterestSignalsProvider);
    ref.invalidate(homeContinueProvider);
    try {
      await ref.read(homeFeedProvider.future);
    } catch (_) {
      // The error is rendered by the feed section.
    }
  }

  void _watch(Video video) => context.push('/watch/${video.id}');
  void _more(Video video) => showVideoActions(context: context, ref: ref, video: video);

  /// Zentro itself, what was left unfinished, and what comes first in the feed.
  List<OpeningSlide> _slides(AppStrings strings, List<HistoryEntry> recent, List<Video> videos) {
    String line(Video v) => <String>[
      if (v.channelTitle.isNotEmpty) v.channelTitle,
      if (v.duration > Duration.zero) formatDuration(v.duration),
    ].join(', ');
    final HistoryEntry? last = recent.firstOrNull;
    final List<Video> fresh = videos.where((Video v) => v.id != last?.video.id && v.title.isNotEmpty).take(2).toList();
    return <OpeningSlide>[
      OpeningSlide(
        title: strings.heroTitle,
        text: strings.heroText,
        more: strings.heroInfo,
        action: strings.play,
        onPlay: () => videos.isEmpty ? context.go('/search') : _watch(videos.first),
      ),
      if (last != null)
        OpeningSlide(
          video: last.video,
          title: last.video.title.isEmpty ? strings.video : last.video.title,
          text: line(last.video),
          more: strings.timeLeft(formatClock(last.duration - last.position)),
          action: strings.continueFrom(formatClock(last.position)),
          onPlay: () => _watch(last.video),
        ),
      for (final Video v in fresh)
        OpeningSlide(
          video: v,
          title: v.title,
          text: line(v),
          more: <String>[
            if (v.viewCount != null) viewLabel(strings, v.viewCount),
            if (v.publishedAt != null) relativeTime(strings, v.publishedAt),
          ].join(', '),
          action: strings.play,
          onPlay: () => _watch(v),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final bool personal = ref.watch(hasInterestSignalsProvider).valueOrNull ?? false;
    final AsyncValue<Page<Video>> feed = ref.watch(homeFeedProvider);
    final List<HistoryEntry> recent = ref.watch(homeContinueProvider).valueOrNull ?? const <HistoryEntry>[];
    final String? selected = ref.watch(homeCategoryProvider);
    final String region = ref.watch(settingsControllerProvider.select((AppSettings s) => s.regionCode));
    final Set<String> downloaded = ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{};
    final bool opening = selected == null;
    final bool recommended = opening && personal;
    final List<Video> videos = feed.valueOrNull?.items ?? const <Video>[];
    final Set<String> shown = <String>{for (final Video v in videos) v.id};
    final List<Video> popular = !recommended
        ? const <Video>[]
        : (ref.watch(homePopularProvider).valueOrNull ?? const <Video>[])
              .where((Video v) => !shown.contains(v.id))
              .toList();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final bool phone = box.maxWidth < 600;
        final double edge = phone ? ZSpace.md : 28;
        final int columns = videoGridColumns(box.maxWidth - edge * 2);
        // One row, unless nothing else would follow it.
        final int first = columns < 3 ? 4 : columns;
        final bool folds = popular.isNotEmpty && videos.length > first;
        Widget grid(List<Video> items) => SliverVideoGrid(
          videos: items,
          padding: EdgeInsets.symmetric(horizontal: edge),
          downloadedIds: downloaded,
          onTap: _watch,
          onMore: _more,
        );

        return RefreshIndicator(
          onRefresh: _refresh,
          color: c.accentStrong,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(child: _TopBar(edge: edge, onRefresh: _refresh)),
              // Wider windows have these in the menu.
              if (opening && MediaQuery.sizeOf(context).width < ZLayout.tabletBreakpoint)
                SliverToBoxAdapter(child: _Places(edge: edge)),
              if (opening)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(edge, 0, edge, ZSpace.md),
                    child: OpeningBanner(
                      slides: _slides(strings, recent, videos),
                      narrow: box.maxWidth < 680 || MediaQuery.textScalerOf(context).scale(10) > 13,
                    ),
                  ),
                ),
              if (opening && recent.isNotEmpty)
                SliverToBoxAdapter(
                  child: _ContinueShelf(
                    entries: recent,
                    edge: edge,
                    onWatch: _watch,
                    onViewAll: () => openLibrary(context, ref, LibraryTab.history),
                  ),
                ),
              SliverPersistentHeader(
                pinned: true,
                delegate: _CategoryBar(
                  height: 28 + 20 * MediaQuery.textScalerOf(context).scale(14) / 14,
                  background: c.bg,
                  child: _Categories(edge: edge),
                ),
              ),
              SliverToBoxAdapter(
                child: ZSectionHeader(
                  title: !opening
                      ? strings.trendingInCategory
                      : recommended
                      ? strings.recommendations
                      : strings.popular,
                  subtitle: recommended ? strings.forYouSubtitle : strings.regionLabel(regionTitle(strings, region)),
                  padding: EdgeInsets.fromLTRB(edge, ZSpace.lg, edge - (folds ? ZSpace.sm : 0), ZSpace.md),
                  trailing: !folds
                      ? null
                      : TextButton(
                          onPressed: () => setState(() => _allRecommended = !_allRecommended),
                          style: TextButton.styleFrom(foregroundColor: c.accentStrong),
                          child: Text(_allRecommended ? strings.showLess : strings.viewAll),
                        ),
                ),
              ),
              ...feed.when(
                data: (Page<Video> page) => page.items.isEmpty
                    ? <Widget>[
                        SliverToBoxAdapter(
                          child: ZEmptyState(
                            icon: Icons.explore_off_outlined,
                            title: strings.emptyFeed,
                            message: strings.emptyFeedHint,
                            actionLabel: strings.settings,
                            onAction: () => context.go('/settings'),
                          ),
                        ),
                      ]
                    : <Widget>[
                        _FadeIn(
                          key: ValueKey<String?>(selected),
                          sliver: grid(folds && !_allRecommended ? videos.take(first).toList() : videos),
                        ),
                        if (popular.isNotEmpty) ...<Widget>[
                          SliverToBoxAdapter(
                            child: ZSectionHeader(
                              title: strings.popular,
                              subtitle: strings.regionLabel(regionTitle(strings, region)),
                              padding: EdgeInsets.fromLTRB(edge, ZSpace.xl, edge, ZSpace.md),
                            ),
                          ),
                          grid(popular),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
                      ],
                loading: () => <Widget>[_SkeletonGrid(edge: edge)],
                error: (Object error, StackTrace stack) => <Widget>[
                  SliverToBoxAdapter(
                    child: ZErrorView(
                      error: error,
                      onRetry: () => ref.invalidate(homeFeedProvider),
                      secondaryLabel: strings.settings,
                      onSecondary: () => context.go('/settings'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Ways into Zentro that the bar of a phone has no room for.
class _Places extends ConsumerWidget {
  const _Places({required this.edge});

  final double edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool vertical = ref.watch(settingsControllerProvider.select((AppSettings s) => s.vertical));
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(edge, 0, edge, ZSpace.sm),
      child: Row(
        spacing: ZSpace.xs,
        children: <Widget>[
          for (final (IconData icon, String label, String place) in <(IconData, String, String)>[
            (Icons.explore_outlined, strings.overview, '/overview'),
            if (vertical) (Icons.smartphone_outlined, 'Vertical', '/vertical'),
            (Icons.route_outlined, strings.trip, '/trip'),
          ])
            ActionChip(
              avatar: Icon(icon, size: 18, color: c.accentStrong),
              label: Text(label),
              onPressed: () => place == '/overview' ? context.go(place) : context.push(place),
            ),
        ],
      ),
    );
  }
}

// ---- top bar ----

/// Search and the theme, and on a phone the mark that the menu has elsewhere.
class _TopBar extends ConsumerWidget {
  const _TopBar({required this.edge, required this.onRefresh});

  final double edge;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final bool phone = MediaQuery.sizeOf(context).width < ZLayout.tabletBreakpoint;
    final Widget refresh = IconButton(
      tooltip: strings.refresh,
      onPressed: onRefresh,
      icon: const Icon(Icons.refresh_rounded, size: 20),
    );
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Widget theme = IconButton(
      tooltip: dark ? strings.themeLight : strings.themeDark,
      onPressed: () => ref
          .read(settingsControllerProvider.notifier)
          .setTheme(dark ? ThemePreference.light : ThemePreference.dark),
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 21),
    );
    if (phone) {
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, ZSpace.sm, ZSpace.xs, ZSpace.sm),
        child: Row(
          children: <Widget>[
            const ZMark(size: 32),
            const SizedBox(width: ZSpace.sm),
            const Expanded(child: _SearchField()),
            theme,
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, ZSpace.md, edge, ZSpace.md),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: const _SearchField(),
              ),
            ),
          ),
          const SizedBox(width: ZSpace.md),
          theme,
          refresh,
        ],
      ),
    );
  }
}

/// Searches from the home page. Earlier searches are offered while typing.
class _SearchField extends ConsumerWidget {
  const _SearchField();

  void _submit(BuildContext context, WidgetRef ref, String text) {
    if (text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(ref.read(searchControllerProvider.notifier).submit(text));
    context.go('/search');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => Autocomplete<String>(
        optionsBuilder: (TextEditingValue value) async {
          final String prefix = value.text.trim();
          if (prefix.isEmpty) return const <String>[];
          return ref.read(libraryRepositoryProvider).searchSuggestions(prefix, limit: 6);
        },
        onSelected: (String text) => _submit(context, ref, text),
        fieldViewBuilder: (
          BuildContext context,
          TextEditingController controller,
          FocusNode focus,
          VoidCallback _,
        ) => TextField(
          key: const ValueKey<String>('home-search'),
          controller: controller,
          focusNode: focus,
          textInputAction: TextInputAction.search,
          onSubmitted: (String text) => _submit(context, ref, text),
          decoration: InputDecoration(
            hintText: context.strings.searchHint,
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
          ),
        ),
        optionsViewBuilder: (
          BuildContext context,
          AutocompleteOnSelected<String> choose,
          Iterable<String> options,
        ) => Align(
          alignment: AlignmentDirectional.topStart,
          child: Padding(
            padding: const EdgeInsets.only(top: ZSpace.xxs),
            child: Material(
              color: c.surfaceRaised,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: c.border),
                borderRadius: BorderRadius.circular(ZRadius.md),
              ),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: box.maxWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final String option in options)
                      ListTile(
                        dense: true,
                        leading: Icon(Icons.history_rounded, size: 18, color: c.textMuted),
                        title: Text(option, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => choose(option),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- categories ----

/// Stays at the top while the feed scrolls, so the topic can be changed from
/// anywhere.
class _CategoryBar extends SliverPersistentHeaderDelegate {
  const _CategoryBar({required this.height, required this.background, required this.child});

  final double height;
  final Color background;
  final Widget child;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      border: Border(bottom: BorderSide(color: ZScheme.of(context).border)),
    ),
    child: SizedBox.expand(child: child),
  );

  @override
  bool shouldRebuild(_CategoryBar old) =>
      old.height != height || old.background != background || old.child != child;
}

class _Categories extends ConsumerWidget {
  const _Categories({required this.edge});

  final double edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final String? selected = ref.watch(homeCategoryProvider);
    void choose(String? id) => ref.read(homeCategoryProvider.notifier).state = id;
    return ref.watch(homeCategoriesProvider).when(
      skipLoadingOnReload: true,
      data: (List<VideoCategory> values) => ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: edge - ZSpace.sm),
        children: <Widget>[
          _CategoryTab(label: strings.all, selected: selected == null, onTap: () => choose(null)),
          for (final VideoCategory category in values)
            _CategoryTab(
              label: topicTitle(strings, category.id, category.title),
              selected: selected == category.id,
              onTap: () => choose(category.id),
            ),
        ],
      ),
      loading: () => ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: edge),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(width: ZSpace.lg),
        itemBuilder: (_, int i) => Center(child: ZShimmer(width: i.isEven ? 58 : 80, height: 12)),
      ),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

class _CategoryTab extends StatelessWidget {
  const _CategoryTab({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
          child: IntrinsicWidth(
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: selected ? c.text : c.textMuted,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0,
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : ZMotion.normal,
                    curve: ZMotion.emphasized,
                    child: Container(height: 3, color: c.accentStrong),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---- what was left unfinished ----

class _Thumb extends StatelessWidget {
  const _Thumb({required this.video, this.progress});

  final Video video;
  final double? progress;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(ZRadius.md),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ZNetworkImage(url: video.thumbnailUrl),
          if (progress != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: const Color(0x99000000),
                valueColor: AlwaysStoppedAnimation<Color>(ZScheme.dark.watched),
              ),
            )
          else
            Positioned(right: 6, bottom: 6, child: ZVideoBadges(video: video)),
        ],
      ),
    ),
  );
}

class _ViewAll extends StatelessWidget {
  const _ViewAll(this.onPressed);

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.strings.viewAll,
    onPressed: onPressed,
    icon: const Icon(Icons.chevron_right_rounded),
  );
}

/// What the person left unfinished: a row to swipe through.
class _ContinueShelf extends StatelessWidget {
  const _ContinueShelf({
    required this.entries,
    required this.edge,
    required this.onWatch,
    required this.onViewAll,
  });

  final List<HistoryEntry> entries;
  final double edge;
  final ValueChanged<Video> onWatch;
  final VoidCallback onViewAll;

  static const double _width = 232;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final TextTheme type = Theme.of(context).textTheme;
    final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ZSectionHeader(
          title: context.strings.continueWatching,
          padding: EdgeInsets.fromLTRB(edge, ZSpace.md, edge, ZSpace.xs),
          trailing: _ViewAll(onViewAll),
        ),
        SizedBox(
          height: _width * 9 / 16 + ZSpace.xs + (14 * 1.35 * 2 + 12.5 * 1.45) * scale + 12,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: edge),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: ZSpace.sm),
            itemBuilder: (BuildContext context, int index) {
              final HistoryEntry entry = entries[index];
              return SizedBox(
                width: _width,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onWatch(entry.video),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _Thumb(video: entry.video, progress: entry.progress),
                      const SizedBox(height: ZSpace.xs),
                      Text(
                        entry.video.title.isEmpty ? context.strings.video : entry.video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type.titleSmall,
                      ),
                      Text(
                        context.strings.timeLeft(formatClock(entry.duration - entry.position)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---- waiting ----

/// New content appears softly instead of jumping in.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.sliver});

  final Widget sliver;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: MediaQuery.disableAnimationsOf(context) ? 1 : 0, end: 1),
    duration: ZMotion.normal,
    curve: ZMotion.enter,
    builder: (BuildContext context, double value, Widget? child) => SliverOpacity(opacity: value, sliver: child),
    child: sliver,
  );
}

class _SkeletonGrid extends StatelessWidget {
  const _SkeletonGrid({required this.edge});

  final double edge;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (BuildContext context, SliverConstraints constraints) => SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: edge),
      sliver: SliverGrid(
        gridDelegate: videoGridDelegate(context, constraints.crossAxisExtent - edge * 2),
        delegate: SliverChildBuilderDelegate(
          (BuildContext context, int index) => const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AspectRatio(aspectRatio: 16 / 9, child: ZShimmer()),
              SizedBox(height: ZSpace.sm),
              ZShimmer(width: 220, height: 14),
              SizedBox(height: 6),
              ZShimmer(width: 140, height: 12),
            ],
          ),
          childCount: 8,
        ),
      ),
    ),
  );
}
