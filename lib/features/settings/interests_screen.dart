import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/recommendations/feed_builder.dart';
import '../../data/recommendations/interest_profile.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/library_import/library_importer.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/labels.dart';

class _InterestsData {
  const _InterestsData({
    required this.profile,
    required this.blocked,
    required this.dismissedCount,
    required this.hasImported,
    required this.imported,
  });

  final InterestProfile profile;
  final List<({String id, String title})> blocked;
  final int dismissedCount;
  final bool hasImported;
  final ImportSummary? imported;
}

final _interestsDataProvider = FutureProvider.autoDispose<_InterestsData>((Ref ref) async {
  ref.watch(recommendationsRevisionProvider);
  ref.watch(libraryRevisionProvider);
  final LibraryRepository library = ref.watch(libraryRepositoryProvider);
  return _InterestsData(
    profile: await loadInterestProfile(library, ref.read(settingsControllerProvider)),
    blocked: await library.blockedCategories(),
    dismissedCount: await library.dismissedCount(),
    hasImported: (await library.interestSeeds()).any((InterestSeed s) => s.source != InterestSeed.sourceOverview),
    imported: ImportSummary.decode(
      await ref.watch(databaseProvider).settings.get(LibraryImporter.summaryKey),
    ),
  );
});

/// Shows what the on-device recommendation profile holds, and lets the user
/// hide topics or remove imported interests. Everything here is local.
class InterestsScreen extends ConsumerWidget {
  const InterestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    final LibraryRepository library = ref.read(libraryRepositoryProvider);

    Future<void> change(Future<void> action) async {
      final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
      await action;
      feed.state++;
    }

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/settings'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(strings.interests),
      ),
      body: ref.watch(_interestsDataProvider).when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace _) =>
            ZErrorView(error: error, onRetry: () => ref.invalidate(_interestsDataProvider)),
        data: (_InterestsData value) {
          final InterestProfile profile = value.profile;
          final Set<String> hidden = <String>{for (final b in value.blocked) b.id};
          final List<String> topics = <String>[
            for (final String id in profile.topCategories(count: 12))
              if (!hidden.contains(id)) id,
          ];
          final List<String> channels = <String>[
            for (final String id in profile.topChannels(count: 12))
              if ((profile.channelTitles[id] ?? '').isNotEmpty) id,
          ];
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, ZSpace.xxl),
                children: <Widget>[
                  Text(
                    strings.interestsIntro,
                    style: text.bodyMedium?.copyWith(color: c.textSecondary, height: 1.5),
                  ),
                  if (value.imported case final ImportSummary imported) ...<Widget>[
                    const SizedBox(height: ZSpace.md),
                    Text(
                      strings.importedOn(
                        MaterialLocalizations.of(context).formatShortDate(imported.at),
                      ),
                      style: text.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.confidenceOptions[imported.confidence.index],
                      style: text.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                  if (value.hasImported) ...<Widget>[
                    const SizedBox(height: ZSpace.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
                        onPressed: () => change(() async {
                          await ref.read(databaseProvider).settings.remove(LibraryImporter.summaryKey);
                          await library.clearInterestSeeds();
                        }()),
                        child: Text(strings.removeImported),
                      ),
                    ),
                  ],
                  const SizedBox(height: ZSpace.lg),
                  if (topics.isEmpty && channels.isEmpty)
                    ZEmptyState(
                      icon: Icons.interests_outlined,
                      title: strings.noInterests,
                      message: strings.noInterestsHint,
                    ),
                  if (topics.isNotEmpty) ...<Widget>[
                    Text(strings.interestTopics, style: text.titleMedium),
                    const SizedBox(height: ZSpace.xs),
                    for (final String id in topics)
                      InterestBar(
                        title: topicTitle(strings, id),
                        fraction: profile.categoryScores[id]! / profile.categoryScores[topics.first]!,
                        trailing: TextButton(
                          onPressed: () => change(library.blockCategory(id, '')),
                          child: Text(strings.hide),
                        ),
                      ),
                    const SizedBox(height: ZSpace.lg),
                  ],
                  if (channels.isNotEmpty) ...<Widget>[
                    Text(strings.channels, style: text.titleMedium),
                    const SizedBox(height: ZSpace.xs),
                    for (final String id in channels)
                      InterestBar(
                        title: profile.channelTitles[id]!,
                        fraction: profile.channelScores[id]! / profile.channelScores[channels.first]!,
                        onTap: () => context.push('/channel/$id'),
                      ),
                    const SizedBox(height: ZSpace.lg),
                  ],
                  Text(strings.hiddenTopics, style: text.titleMedium),
                  const SizedBox(height: ZSpace.xs),
                  if (value.blocked.isEmpty)
                    Text(strings.nothingHidden, style: text.bodyMedium?.copyWith(color: c.textMuted))
                  else
                    for (final ({String id, String title}) blocked in value.blocked)
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              topicTitle(strings, blocked.id, blocked.title),
                              style: text.titleSmall,
                            ),
                          ),
                          TextButton(
                            onPressed: () => change(library.unblockCategory(blocked.id)),
                            child: Text(strings.showAgain),
                          ),
                        ],
                      ),
                  if (value.dismissedCount > 0) ...<Widget>[
                    const SizedBox(height: ZSpace.lg),
                    Text(strings.dismissedVideos, style: text.titleMedium),
                    const SizedBox(height: ZSpace.xs),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            strings.dismissedCount(value.dismissedCount),
                            style: text.bodyMedium?.copyWith(color: c.textMuted),
                          ),
                        ),
                        TextButton(
                          onPressed: () => change(library.clearDismissed()),
                          child: Text(strings.clear),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// An interest and how strong it is next to the strongest one.
class InterestBar extends StatelessWidget {
  const InterestBar({super.key, required this.title, required this.fraction, this.trailing, this.onTap});

  final String title;
  final double fraction;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: <Widget>[
            Expanded(
              flex: 4,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: ZSpace.sm),
            Expanded(
              flex: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ZRadius.pill),
                child: LinearProgressIndicator(
                  value: fraction.clamp(0, 1).toDouble(),
                  minHeight: 6,
                  backgroundColor: c.surfaceAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
