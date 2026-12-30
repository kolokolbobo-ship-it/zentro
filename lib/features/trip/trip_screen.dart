import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/trip/trip.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../../playback/play_queue.dart';
import '../common/video_row.dart';
import '../downloads/download_all_sheet.dart';

/// Chooses videos for exactly the time that somebody travels.
class TripScreen extends ConsumerStatefulWidget {
  const TripScreen({super.key});

  static const int longestMinutes = 180;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  double _minutes = 20;

  /// For which time [_trip] was made.
  Duration _wanted = Duration.zero;
  TripPool? _pool;
  List<TripItem>? _trip;
  final Set<String> _turned = <String>{};
  bool _busy = false;
  Object? _error;

  Future<void> _make() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final TripPool pool = _pool ??= await gatherTrip(
        catalog: ref.read(catalogRepositoryProvider),
        library: ref.read(libraryRepositoryProvider),
        speeds: ref.read(databaseProvider).speeds,
        settings: ref.read(settingsControllerProvider),
      );
      if (!mounted) return;
      final Duration wanted = Duration(minutes: _minutes.round());
      setState(() {
        _wanted = wanted;
        _trip = pool.pick(wanted);
        _turned.clear();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _replace(TripItem old) {
    final List<TripItem> trip = _trip!;
    _turned.add(old.video.id);
    final TripItem? other = _pool!.replace(trip, old, _wanted, turned: _turned);
    if (other == null) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.strings.tripNoOther)));
      return;
    }
    setState(() => _trip = <TripItem>[for (final TripItem i in trip) identical(i, old) ? other : i]);
  }

  List<Video> get _videos => <Video>[for (final TripItem i in _trip!) i.video];

  Future<void> _play() async {
    final PlayQueue queue = ref.read(playQueueProvider);
    final List<Video> videos = _videos;
    // What waited before stays behind the trip.
    await queue.addAll(videos, next: true);
    await queue.play(videos.first);
    if (mounted) unawaited(context.push('/watch/${videos.first.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    final List<TripItem>? trip = _trip;
    Widget narrow(Widget child) => Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(strings.trip),
      ),
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: narrow(
              Padding(
                padding: const EdgeInsets.all(ZSpace.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(strings.tripHint, style: text.bodyMedium?.copyWith(color: c.textSecondary)),
                    const SizedBox(height: ZSpace.lg),
                    Wrap(
                      spacing: ZSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: <Widget>[
                        Text(strings.tripTime, style: text.titleSmall),
                        Text(
                          strings.minutesShort(_minutes.round()),
                          style: text.headlineSmall?.copyWith(color: c.accentStrong),
                        ),
                      ],
                    ),
                    Slider(
                      key: const ValueKey<String>('trip-time'),
                      value: _minutes,
                      min: 5,
                      max: TripScreen.longestMinutes.toDouble(),
                      divisions: TripScreen.longestMinutes - 5,
                      label: strings.minutesShort(_minutes.round()),
                      semanticFormatterCallback: (double v) => strings.minutesShort(v.round()),
                      onChanged: (double v) => setState(() => _minutes = v),
                    ),
                    Wrap(
                      spacing: ZSpace.xs,
                      runSpacing: ZSpace.xs,
                      children: <Widget>[
                        for (final int m in const <int>[10, 20, 30, 45, 60, 90])
                          ChoiceChip(
                            label: Text(strings.minutesShort(m)),
                            selected: _minutes.round() == m,
                            onSelected: (_) => setState(() => _minutes = m.toDouble()),
                          ),
                      ],
                    ),
                    const SizedBox(height: ZSpace.md),
                    FilledButton.icon(
                      key: const ValueKey<String>('trip-make'),
                      onPressed: _busy ? null : _make,
                      icon: _busy
                          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.route_rounded, size: 18),
                      label: Text(trip == null ? strings.tripMake : strings.tripAgain),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_error != null)
            SliverToBoxAdapter(
              child: SizedBox(height: 320, child: ZErrorView(error: _error!, onRetry: _make)),
            )
          else if (trip != null && trip.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(ZSpace.lg),
                child: ZEmptyState(icon: Icons.route_rounded, title: strings.tripEmpty, message: strings.emptyFeedHint),
              ),
            )
          else if (trip != null) ...<Widget>[
            SliverToBoxAdapter(
              child: narrow(
                Padding(
                  padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${strings.videosCount(trip.length)}, ${strings.tripTotal(formatClock(tripTime(trip)))}',
                        style: text.titleMedium,
                      ),
                      if (!tripFits(trip, _wanted))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(strings.tripShort, style: text.bodySmall?.copyWith(color: c.textMuted)),
                        ),
                      const SizedBox(height: ZSpace.sm),
                      Wrap(
                        spacing: ZSpace.sm,
                        runSpacing: ZSpace.xs,
                        children: <Widget>[
                          FilledButton.tonalIcon(
                            key: const ValueKey<String>('trip-play'),
                            onPressed: () => unawaited(_play()),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: Text(strings.playAll),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey<String>('trip-download'),
                            onPressed: () => unawaited(showDownloadAllSheet(context: context, ref: ref, videos: _videos)),
                            icon: const Icon(Icons.download_rounded, size: 18),
                            label: Text(strings.downloadAll),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverList.builder(
              itemCount: trip.length,
              itemBuilder: (BuildContext context, int i) {
                final TripItem item = trip[i];
                final bool here = ref.watch(downloadedIdsProvider).valueOrNull?.contains(item.video.id) ?? false;
                return narrow(
                  Row(
                    key: ValueKey<String>('trip-${item.video.id}'),
                    children: <Widget>[
                      Expanded(
                        child: VideoListRow(
                          video: item.video,
                          note: here
                              ? strings.downloaded
                              : switch (item.source) {
                                  TripSource.collection => strings.fromCollections,
                                  TripSource.subscription => strings.fromSubscriptions,
                                  TripSource.recommended => strings.fromRecommended,
                                },
                          onTap: () => context.push('/watch/${item.video.id}'),
                        ),
                      ),
                      IconButton(
                        tooltip: strings.tripReplace,
                        onPressed: () => _replace(item),
                        icon: const Icon(Icons.swap_horiz_rounded),
                      ),
                      const SizedBox(width: ZSpace.xs),
                    ],
                  ),
                );
              },
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
        ],
      ),
    );
  }
}
