import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../../playback/playback_models.dart';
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

  void _expand(String videoId) {
    context.push('/watch/$videoId');
  }

  @override
  Widget build(BuildContext context) {
    final PlaybackController controller = ref.watch(playbackControllerProvider);
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        final PlaybackSnapshot snapshot = controller.snapshot;
        final String? videoId = snapshot.videoId;
        if (videoId == null) return const SizedBox.shrink();

        final String path = GoRouterState.of(context).uri.path;
        if (path.startsWith('/watch/')) return const SizedBox.shrink();

        final double screenWidth = MediaQuery.sizeOf(context).width;
        final bool desktop = screenWidth >= 900;
        final double cardWidth = desktop ? 340 : math.min(300.0, screenWidth * 0.62);
        final double baseBottom = MediaQuery.paddingOf(context).bottom + (desktop ? 16 : 84);
        final Video? video = ref.watch(_miniVideoProvider(videoId)).valueOrNull;

        return Positioned.fill(
          child: Stack(
            children: <Widget>[
              Positioned(
                right: 12 + _dx,
                bottom: baseBottom + _dy,
                width: cardWidth,
                child: GestureDetector(
                  onPanUpdate: (DragUpdateDetails details) {
                    setState(() {
                      _dx = (_dx - details.delta.dx).clamp(0.0, screenWidth - 160);
                      _dy = (_dy - details.delta.dy).clamp(0.0, 420.0);
                    });
                  },
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ZRadius.md),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6)),
                        ],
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
                              color: const Color(0xFF14171F),
                              padding: const EdgeInsets.fromLTRB(ZSpace.sm, ZSpace.xs, ZSpace.xs, ZSpace.xs),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      video?.title ?? (snapshot.status == PlaybackStatus.error ? 'Playback error' : 'Loading…'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: snapshot.isPlaying ? 'Pause' : 'Play',
                                    onPressed: () => unawaited(controller.togglePlay()),
                                    icon: Icon(
                                      snapshot.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  IconButton(
                                    tooltip: 'Close mini player',
                                    onPressed: () => unawaited(controller.stopAndClear()),
                                    icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ],
                              ),
                            ),
                            LinearProgressIndicator(
                              value: snapshot.duration > Duration.zero ? snapshot.progress : null,
                              minHeight: 2.5,
                              backgroundColor: const Color(0xFF14171F),
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF7C6CFF)),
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
