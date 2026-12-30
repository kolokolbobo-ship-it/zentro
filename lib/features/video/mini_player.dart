import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../../playback/play_queue.dart';
import '../../playback/player_controller.dart';
import '../../playback/player_view.dart';

final _miniVideoProvider = FutureProvider.autoDispose.family<Video?, String>((Ref ref, String id) async {
  try {
    return await ref.watch(catalogRepositoryProvider).video(id);
  } catch (_) {
    return ref.read(databaseProvider).videos.get(id);
  }
});

/// Internal mini player: shown over the app shell whenever playback is
/// active but the watch page is not on screen. Draggable, tap to expand
/// back to the full player, play/pause and close controls. Position keeps
/// saving while minimized (the watch page normally owns the timer).
class MiniPlayerOverlay extends ConsumerStatefulWidget {
  const MiniPlayerOverlay({super.key});

  @override
  ConsumerState<MiniPlayerOverlay> createState() => _MiniPlayerOverlayState();
}

class _MiniPlayerOverlayState extends ConsumerState<MiniPlayerOverlay> {
  double _dx = 0;
  double _dy = 0;
  final GlobalKey _card = GlobalKey();
  Timer? _progressTimer;

  @override
  void initState() {
    super.initState();
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    super.dispose();
  }

  Future<void> _saveProgress() async {
    final PlaybackController controller = ref.read(playbackControllerProvider);
    final PlaybackSnapshot snapshot = controller.snapshot;
    final String? id = snapshot.videoId;
    if (id == null || snapshot.position <= Duration.zero) return;
    await ref.read(libraryRepositoryProvider).updateProgress(id, snapshot.position, snapshot.duration);
  }

  /// How far up the card may go without leaving the window.
  double _maxDy(Size area, double baseBottom, double cardWidth) {
    final double cardHeight = cardWidth * 9 / 16 + 60;
    return math.max(0, area.height - MediaQuery.paddingOf(context).top - baseBottom - cardHeight - 12);
  }

  void _expand(String videoId) {
    context.push('/watch/$videoId');
  }

  @override
  Widget build(BuildContext context) {
    final PlaybackController controller = ref.watch(playbackControllerProvider);
    final PlayQueue queue = ref.watch(playQueueProvider);
    final GoRouter router = GoRouter.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[controller, queue, router.routerDelegate]),
      builder: (BuildContext context, Widget? _) {
        final PlaybackSnapshot snapshot = controller.snapshot;
        final String? videoId = snapshot.videoId;
        if (videoId == null) return const SizedBox.shrink();

        // Not `GoRouterState.of`: while the menu leaves the screen, it is no
        // longer under a page, and the player can still have news.
        final String path = router.state.uri.path;
        if (path.startsWith('/watch/')) return const SizedBox.shrink();

        final double screenWidth = MediaQuery.sizeOf(context).width;
        final bool desktop = screenWidth >= 900;
        final double cardWidth = desktop ? 340 : math.min(300.0, screenWidth * 0.62);
        final ZScheme c = ZScheme.of(context);
        final AppStrings strings = context.strings;
        final Size area = MediaQuery.sizeOf(context);
        final double baseBottom = MediaQuery.paddingOf(context).bottom + (desktop ? 16 : 84);
        final Video? video = ref.watch(_miniVideoProvider(videoId)).valueOrNull;

        return Positioned.fill(
          child: Stack(
            children: <Widget>[
              Positioned(
                key: _card,
                // The window can shrink after the card was moved.
                right: 12 + _dx.clamp(0, math.max(0, screenWidth - cardWidth - 24)).toDouble(),
                bottom: baseBottom + _dy.clamp(0, _maxDy(area, baseBottom, cardWidth)).toDouble(),
                width: cardWidth,
                child: GestureDetector(
                  onPanUpdate: (DragUpdateDetails details) {
                    setState(() {
                      _dx = (_dx - details.delta.dx)
                          .clamp(0, math.max(0, screenWidth - cardWidth - 24))
                          .toDouble();
                      _dy = (_dy - details.delta.dy)
                          .clamp(0, _maxDy(area, baseBottom, cardWidth))
                          .toDouble();
                    });
                  },
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ZRadius.md),
                        boxShadow: <BoxShadow>[zShadow(c)],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(ZRadius.md),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            GestureDetector(
                              onTap: () => _expand(videoId),
                              child: AspectRatio(
                                aspectRatio: 16 / 9,
                                child: PlayerView(
                                  controller: controller,
                                  fullscreen: false,
                                  pip: true,
                                  title: video?.title ?? '',
                                  onToggleFullscreen: () {},
                                  onRetry: () => unawaited(controller.retry()),
                                ),
                              ),
                            ),
                            Container(
                              color: c.surfaceRaised,
                              padding: const EdgeInsets.fromLTRB(ZSpace.sm, ZSpace.xs, ZSpace.xs, ZSpace.xs),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      snapshot.hasError
                                          ? strings.playbackError
                                          : (video?.title.isNotEmpty ?? false)
                                          ? video!.title
                                          : strings.loading,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: c.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: snapshot.isPlaying ? strings.pause : strings.play,
                                    onPressed: () => unawaited(controller.togglePlay()),
                                    icon: Icon(
                                      snapshot.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                      color: c.text,
                                      size: 20,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  if (!queue.isEmpty)
                                    IconButton(
                                      tooltip: strings.queueNext,
                                      onPressed: () => unawaited(queue.next()),
                                      icon: Icon(Icons.skip_next_rounded, color: c.text, size: 20),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  IconButton(
                                    tooltip: strings.closeMiniPlayer,
                                    onPressed: () => unawaited(controller.stopAndClear()),
                                    icon: Icon(Icons.close_rounded, color: c.textSecondary, size: 18),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                            ),
                            LinearProgressIndicator(
                              value: snapshot.hasError || snapshot.duration > Duration.zero ? snapshot.progress : null,
                              minHeight: 2.5,
                              backgroundColor: c.surfaceAlt,
                              valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
