import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/recommendations/feed_builder.dart';
import '../../data/recommendations/interest_profile.dart';
import '../../data/settings/app_settings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';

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
  final library = ref.watch(libraryRepositoryProvider);
  final InterestProfile profile = computeInterestProfile(
    history: await library.history(limit: 300),
    likes: await library.likedWithTimes(),
    now: DateTime.now(),
    resetAtMs: settings.recommendationResetAtMs,
  );
  return profile.hasSignals;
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
  final List<Video>? personalized = await buildPersonalizedFeed(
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

final homeContinueProvider = FutureProvider.autoDispose<List<HistoryEntry>>((Ref ref) {
  return ref.watch(libraryRepositoryProvider).continueWatching(limit: 10);
});

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(homeCategoriesProvider);
    ref.invalidate(homeFeedProvider);
    ref.invalidate(hasInterestSignalsProvider);
    ref.invalidate(homeContinueProvider);
    try {
      await ref.read(homeFeedProvider.future);
    } catch (_) {
      // The error is rendered by the feed section.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<Page<Video>> feed = ref.watch(homeFeedProvider);
    final AsyncValue<List<VideoCategory>> categories = ref.watch(homeCategoriesProvider);
    final AsyncValue<List<HistoryEntry>> recent = ref.watch(homeContinueProvider);
    final String? selected = ref.watch(homeCategoryProvider);
    final String region = ref.watch(settingsControllerProvider.select((s) => s.regionCode));

    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      color: c.accent,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: ZPageTitle(
              title: '${greetingFor(context.strings)}.',
              subtitle: context.strings.worthWatchingToday,
              trailing: IconButton(
                tooltip: 'Refresh',
                onPressed: () => _refresh(ref),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ),
          ),
          recent.maybeWhen(
            data: (List<HistoryEntry> entries) {
              if (entries.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
              return SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ZSectionHeader(
                      title: context.strings.continueWatching,
                      trailing: TextButton(
                        onPressed: () => context.go('/library?tab=history'),
                        child: const Text('View all'),
                      ),
                    ),
                    SizedBox(
                      height: 250 * 9 / 16 +
                          ZSpace.sm +
                          2 +
                          (14 * 1.35 * 2 + 12.5 * 1.45) *
                              (MediaQuery.textScalerOf(context).scale(14) / 14) +
                          8,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const SizedBox(width: ZSpace.md),
                        itemBuilder: (BuildContext context, int index) {
                          final HistoryEntry entry = entries[index];
                          return _ContinueCard(
                            entry: entry,
                            onTap: () => context.push('/watch/${entry.video.id}'),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
            orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: ZSpace.md),
              child: SizedBox(
                height: 42,
                child: categories.when(
                  data: (List<VideoCategory> values) {
                    return ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                      children: <Widget>[
                        _CategoryChip(
                          label: context.strings.all,
                          selected: selected == null,
                          onTap: () => ref.read(homeCategoryProvider.notifier).state = null,
                        ),
                        for (final VideoCategory category in values)
                          _CategoryChip(
                            label: category.title,
                            selected: selected == category.id,
                            onTap: () => ref.read(homeCategoryProvider.notifier).state = category.id,
                          ),
                      ],
                    );
                  },
                  loading: () => ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                    children: const <Widget>[
                      ZShimmer(width: 74, height: 34, borderRadius: ZRadius.pill),
                      SizedBox(width: ZSpace.xs),
                      ZShimmer(width: 96, height: 34, borderRadius: ZRadius.pill),
                      SizedBox(width: ZSpace.xs),
                      ZShimmer(width: 84, height: 34, borderRadius: ZRadius.pill),
                    ],
                  ),
                  error: (_, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: ZSectionHeader(
              title: selected != null
                  ? 'Trending in this category'
                  : ((ref.watch(hasInterestSignalsProvider).valueOrNull ?? false)
                      ? context.strings.forYou
                      : context.strings.trending),
              subtitle: selected != null
                  ? 'Popular with viewers in $region'
                  : ((ref.watch(hasInterestSignalsProvider).valueOrNull ?? false)
                      ? context.strings.forYouSubtitle
                      : 'Popular with viewers in $region'),
            ),
          ),
          ...feed.when(
            data: (Page<Video> page) {
              if (page.items.isEmpty) {
                return <Widget>[
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ZEmptyState(
                      icon: Icons.explore_off_outlined,
                      title: 'No trending videos found',
                      message: 'Try another category or region in Settings.',
                      actionLabel: context.strings.settings,
                      onAction: () => context.go('/settings'),
                    ),
                  ),
                ];
              }
              return <Widget>[
                SliverVideoGrid(
                  videos: page.items,
                  downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
                  onTap: (Video video) => context.push('/watch/${video.id}'),
                  onMore: (Video video) => showVideoActions(context: context, ref: ref, video: video),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
              ];
            },
            loading: () => <Widget>[_SkeletonGrid()],
            error: (Object error, StackTrace stack) => <Widget>[
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 360,
                  child: ZErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(homeFeedProvider),
                    secondaryLabel: context.strings.settings,
                    onSecondary: () => context.go('/settings'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: ZSpace.xs),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZRadius.pill),
        child: AnimatedContainer(
          duration: ZMotion.fast,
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
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.entry, required this.onTap});

  final HistoryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return SizedBox(
      width: 250,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZRadius.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.md),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ZNetworkImage(url: entry.video.thumbnailUrl),
                    const DecoratedBox(decoration: BoxDecoration(color: Color(0x33000000))),
                    Center(
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xCC000000)),
                        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: entry.progress,
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ZSpace.sm),
            Text(
              entry.video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 2),
            Text(
              '${formatClock(entry.position)} / ${formatClock(entry.duration)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonGrid extends StatelessWidget {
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
              mainAxisExtent: (width - ZSpace.md * (columns - 1)) / columns * 9 / 16 +
                  videoCardTextAllowance(context),
            ),
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int index) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const AspectRatio(aspectRatio: 16 / 9, child: ZShimmer(borderRadius: ZRadius.md)),
                  const SizedBox(height: ZSpace.sm),
                  const ZShimmer(width: 220, height: 14),
                  const SizedBox(height: 6),
                  const ZShimmer(width: 140, height: 12),
                ],
              ),
              childCount: 8,
            ),
          ),
        );
      },
    );
  }
}
