import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/recommendations/interest_profile.dart';
import '../../data/settings/app_settings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';

class _InterestsData {
  const _InterestsData({
    required this.profile,
    required this.categoryTitles,
    required this.blocked,
    required this.dismissedCount,
  });

  final InterestProfile profile;
  final Map<String, String> categoryTitles;
  final List<({String id, String title})> blocked;
  final int dismissedCount;
}

final _interestsDataProvider = FutureProvider.autoDispose<_InterestsData>((Ref ref) async {
  ref.watch(recommendationsRevisionProvider);
  final AppSettings settings = ref.read(settingsControllerProvider);
  final String region = ref.read(
    settingsControllerProvider.select((AppSettings s) => s.regionCode),
  );
  final library = ref.read(libraryRepositoryProvider);
  final InterestProfile profile = computeInterestProfile(
    history: await library.history(limit: 500),
    likes: await library.likedWithTimes(),
    now: DateTime.now(),
    resetAtMs: settings.recommendationResetAtMs,
  );
  final Map<String, String> titles = <String, String>{};
  try {
    final List<VideoCategory> categories = await ref
        .read(catalogRepositoryProvider)
        .categories(regionCode: region);
    for (final VideoCategory c in categories) {
      titles[c.id] = c.title;
    }
  } catch (_) {
    // Titles are cosmetic; ids still work without them.
  }
  return _InterestsData(
    profile: profile,
    categoryTitles: titles,
    blocked: await library.blockedCategories(),
    dismissedCount: await library.dismissedCount(),
  );
});

/// Shows what the on-device recommendation profile has learned, and lets the
/// user hide categories or reset controls. Everything here is local.
class InterestsScreen extends ConsumerWidget {
  const InterestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<_InterestsData> data = ref.watch(_interestsDataProvider);
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        leading: IconButton(
          tooltip: context.strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/settings'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Your interests'),
      ),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object error, StackTrace stack) => Center(
          child: ZErrorView(error: error, onRetry: () => ref.invalidate(_interestsDataProvider)),
        ),
        data: (_InterestsData value) {
          final InterestProfile profile = value.profile;
          final List<MapEntry<String, double>> positives = profile.categoryScores.entries
              .where((MapEntry<String, double> e) => e.value > 0)
              .toList()
            ..sort((MapEntry<String, double> a, MapEntry<String, double> b) =>
                b.value.compareTo(a.value));
          final double maxScore = positives.isEmpty ? 1 : positives.first.value;
          return ListView(
            padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, ZSpace.xxl),
            children: <Widget>[
              Text(
                'Zentro learns only from what you do inside Zentro: videos you '
                'finish, rewatch, skip, like or mark not interested. Categories '
                'and channels come from the metadata of those videos; nothing '
                'is tracked outside the app and nothing leaves this device.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: c.textSecondary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: ZSpace.lg),
              Text('Interests', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: ZSpace.sm),
              if (positives.isEmpty)
                Text(
                  'No interests yet. Watch a few videos and this page will show what Zentro learned.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.textMuted),
                )
              else
                for (final MapEntry<String, double> entry in positives)
                  Padding(
                    padding: const EdgeInsets.only(bottom: ZSpace.sm),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          flex: 3,
                          child: Text(
                            value.categoryTitles[entry.key] ?? entry.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: LinearProgressIndicator(
                            value: (entry.value / maxScore).clamp(0, 1).toDouble(),
                            minHeight: 6,
                            backgroundColor: c.surfaceAlt,
                            valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await ref
                                .read(libraryRepositoryProvider)
                                .blockCategory(entry.key, value.categoryTitles[entry.key] ?? '');
                            ref.read(recommendationsRevisionProvider.notifier).state++;
                            ref.invalidate(_interestsDataProvider);
                          },
                          child: const Text('Hide'),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: ZSpace.lg),
              Text('Hidden categories', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: ZSpace.sm),
              if (value.blocked.isEmpty)
                Text(
                  'Nothing hidden.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.textMuted),
                )
              else
                for (final ({String id, String title}) blocked in value.blocked)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.visibility_off_outlined),
                    title: Text(blocked.title.isNotEmpty ? blocked.title : blocked.id),
                    trailing: TextButton(
                      onPressed: () async {
                        await ref.read(libraryRepositoryProvider).unblockCategory(blocked.id);
                        ref.read(recommendationsRevisionProvider.notifier).state++;
                        ref.invalidate(_interestsDataProvider);
                      },
                      child: const Text('Show again'),
                    ),
                  ),
              const SizedBox(height: ZSpace.lg),
              Text('Dismissed videos', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: ZSpace.xs),
              Text(
                '${value.dismissedCount} video(s) marked not interested.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.textMuted),
              ),
              if (value.dismissedCount > 0) ...<Widget>[
                const SizedBox(height: ZSpace.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () async {
                      await ref.read(libraryRepositoryProvider).clearDismissed();
                      ref.read(recommendationsRevisionProvider.notifier).state++;
                      ref.invalidate(_interestsDataProvider);
                    },
                    child: const Text('Clear dismissed'),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
