import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/recommendations/overview.dart';
import '../../data/settings/app_settings.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/actions.dart';
import '../common/labels.dart';

class OverviewController extends AutoDisposeAsyncNotifier<List<OverviewItem>> {
  /// What stays in place when the answers change the rest.
  List<OverviewItem> _kept = const <OverviewItem>[];

  @override
  Future<List<OverviewItem>> build() async {
    ref.watch(recommendationsRevisionProvider);
    ref.watch(settingsControllerProvider.select((AppSettings s) => (s.regionCode, s.personalization)));
    final List<OverviewItem> now = await buildOverview(
      catalog: ref.watch(catalogRepositoryProvider),
      library: ref.watch(libraryRepositoryProvider),
      settings: ref.read(settingsControllerProvider),
      now: DateTime.now(),
    );
    return keepPlace(_kept, now);
  }

  void refresh() {
    _kept = const <OverviewItem>[];
    ref.invalidateSelf();
  }

  /// Returns what takes the answer back.
  Future<Future<void> Function()> answer(OverviewItem item, {required bool more}) async {
    // Both outlive this page.
    final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
    final Future<void> Function() undo = await ref
        .read(libraryRepositoryProvider)
        .answerOverview(item.video, item.topic, more: more);
    final List<OverviewItem> shown = state.valueOrNull ?? const <OverviewItem>[];
    final int at = shown.indexWhere((OverviewItem i) => i.video.id == item.video.id);
    if (at >= 0) {
      _kept = <OverviewItem>[
        ...shown.take(at),
        if (more) OverviewItem(item.video, OverviewReason.asked, topic: item.topic),
      ];
    }
    feed.state++;
    return () async {
      await undo();
      _kept = const <OverviewItem>[];
      feed.state++;
    };
  }
}

final AutoDisposeAsyncNotifierProvider<OverviewController, List<OverviewItem>> overviewProvider =
    AsyncNotifierProvider.autoDispose<OverviewController, List<OverviewItem>>(OverviewController.new);

/// Topics and channels that the usual feed does not show.
class OverviewScreen extends ConsumerWidget {
  const OverviewScreen({super.key});

  Future<void> _answer(BuildContext context, WidgetRef ref, OverviewItem item, {required bool more}) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final AppStrings strings = context.strings;
    final Future<void> Function() undo = await ref.read(overviewProvider.notifier).answer(item, more: more);
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(more ? strings.moreLikeThisToast : strings.notInterestedToast),
          persist: false,
          action: SnackBarAction(label: strings.undo, onPressed: () => unawaited(undo())),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final AsyncValue<List<OverviewItem>> items = ref.watch(overviewProvider);
    final Set<String> downloaded = ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{};
    void refresh() => ref.read(overviewProvider.notifier).refresh();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double edge = box.maxWidth < 600 ? ZSpace.md : 28;
        return RefreshIndicator(
          color: ZScheme.of(context).accentStrong,
          onRefresh: () async {
            refresh();
            try {
              await ref.read(overviewProvider.future);
            } catch (_) {
              // Shown on the page.
            }
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: ZSectionHeader(
                  title: strings.overview,
                  subtitle: strings.overviewHint,
                  padding: EdgeInsets.fromLTRB(edge, ZSpace.lg, edge - ZSpace.sm, ZSpace.md),
                  trailing: IconButton(
                    tooltip: strings.refresh,
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                  ),
                ),
              ),
              ...items.when(
                skipLoadingOnReload: true,
                loading: () => const <Widget>[
                  SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator())),
                ],
                error: (Object error, StackTrace _) => <Widget>[
                  SliverToBoxAdapter(child: ZErrorView(error: error, onRetry: refresh)),
                ],
                data: (List<OverviewItem> items) => <Widget>[
                  if (items.isEmpty)
                    SliverToBoxAdapter(
                      child: ZEmptyState(
                        icon: Icons.explore_off_outlined,
                        title: strings.emptyFeed,
                        message: strings.emptyFeedHint,
                        actionLabel: strings.refresh,
                        onAction: refresh,
                      ),
                    )
                  else
                    _grid(context, ref, items, edge, box.maxWidth - edge * 2, downloaded),
                  const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _grid(
    BuildContext context,
    WidgetRef ref,
    List<OverviewItem> items,
    double edge,
    double width,
    Set<String> downloaded,
  ) {
    final SliverGridDelegateWithFixedCrossAxisCount cards = videoGridDelegate(context, width);
    final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final double footer = 40 * scale.clamp(1, 1.6) + 13 * 1.45 * scale + 8;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: edge),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cards.crossAxisCount,
          crossAxisSpacing: cards.crossAxisSpacing,
          mainAxisSpacing: cards.mainAxisSpacing,
          mainAxisExtent: cards.mainAxisExtent! + footer,
        ),
        delegate: SliverChildBuilderDelegate(
          (BuildContext context, int i) {
            final OverviewItem item = items[i];
            return Column(
              key: ValueKey<String>('overview-${item.video.id}'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  height: cards.mainAxisExtent,
                  child: ZVideoCard(
                    video: item.video,
                    downloaded: downloaded.contains(item.video.id),
                    onTap: () => context.push('/watch/${item.video.id}'),
                    onMore: () => showVideoActions(context: context, ref: ref, video: item.video),
                  ),
                ),
                Expanded(
                  child: _Footer(
                    item: item,
                    onMore: () => unawaited(_answer(context, ref, item, more: true)),
                    onLess: () => unawaited(_answer(context, ref, item, more: false)),
                  ),
                ),
              ],
            );
          },
          childCount: items.length,
          findChildIndexCallback: (Key key) {
            final int at = items.indexWhere((OverviewItem i) => key == ValueKey<String>('overview-${i.video.id}'));
            return at < 0 ? null : at;
          },
        ),
      ),
    );
  }
}

/// Why the video is here, and what to do about it.
class _Footer extends StatelessWidget {
  const _Footer({required this.item, required this.onMore, required this.onLess});

  final OverviewItem item;
  final VoidCallback onMore;
  final VoidCallback onLess;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final String topic = item.topic == null ? item.video.channelTitle : topicTitle(strings, item.topic!);
    final String why = switch (item.reason) {
      OverviewReason.newTopic => strings.whyNewTopic(topic),
      OverviewReason.newChannel => strings.whyNewChannel(topic),
      OverviewReason.asked => strings.whyAsked(topic),
      OverviewReason.start => strings.whyStart(topic),
      OverviewReason.popular => strings.whyPopular,
    };
    Widget button(IconData icon, String label, VoidCallback onPressed) => Flexible(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: c.textSecondary,
          padding: const EdgeInsets.symmetric(horizontal: ZSpace.xs),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[Icon(icon, size: 18), const SizedBox(width: 6), Text(label, maxLines: 1)],
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          why,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.accentStrong),
        ),
        Expanded(
          child: Row(
            children: <Widget>[
              button(Icons.add_rounded, strings.moreLikeThis, onMore),
              button(Icons.block_rounded, strings.notInterested, onLess),
            ],
          ),
        ),
      ],
    );
  }
}
