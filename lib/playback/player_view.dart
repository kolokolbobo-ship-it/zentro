import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../app/providers.dart';
import '../core/constants.dart';
import '../core/formatters.dart';
import '../core/l10n/app_strings.dart';
import '../design/tokens.dart';
import '../features/video/playback_cards.dart';
import '../features/video/zetti_loading_overlay.dart';
import '../playback/playback_models.dart';
import '../playback/player_controller.dart';
import '../playback/sleep_timer.dart';
import 'audio_handler.dart';
import 'sources/source_utils.dart';

/// Zentro's player surface. It renders the MediaKit video texture and a fully
/// custom control layer built from Zentro's tokens; no media_kit controls or
/// embedded web players are used. In picture-in-picture (`pip`) only the
/// video texture is shown: all controls and gestures are disabled.
class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.controller,
    required this.fullscreen,
    required this.onToggleFullscreen,
    required this.onRetry,
    this.pip = false,
    this.title,
    this.showZetti = true,
    this.zettiSoundEnabled = true,
  });

  final PlaybackController controller;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onRetry;
  final bool pip;
  final String? title;

  /// Show the Zetti loading mascot while a new video loads (main player only;
  /// PiP and the mini player never show it).
  final bool showZetti;
  final bool zettiSoundEnabled;

  /// Stands in for the picture in widget tests, which have no libmpv.
  @visibleForTesting
  static Widget? testPicture;

  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  bool _controlsVisible = true;
  bool _lastPlaying = false;
  Timer? _hideTimer;
  Timer? _feedbackTimer;

  bool _draggingSeek = false;
  double _dragSeconds = 0;
  bool _boosting = false;
  double _dragStartVolume = 100;
  double _dragStartBrightness = 1;
  double _brightness = 1;
  bool _brightnessTouched = false;
  bool _verticalBrightness = false;
  String? _feedbackText;
  IconData _feedbackIcon = Icons.play_arrow_rounded;
  DateTime _lastScroll = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerUpdate);
    _lastPlaying = widget.controller.snapshot.isPlaying;
    if (_lastPlaying) _scheduleHide();
    if (isAndroid) {
      ScreenBrightness().application.then((double value) {
        if (mounted) _brightness = value;
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _feedbackTimer?.cancel();
    widget.controller.removeListener(_onControllerUpdate);
    if (_boosting) unawaited(widget.controller.setBoost(false));
    if (_brightnessTouched) {
      unawaited(ScreenBrightness().resetApplicationScreenBrightness().catchError((Object _) {}));
    }
    super.dispose();
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    final bool playing = snapshot.isPlaying;
    if (playing != _lastPlaying) {
      _lastPlaying = playing;
      if (playing) {
        _scheduleHide();
      } else {
        _hideTimer?.cancel();
      }
    }
    if (snapshot.hasError) _hideTimer?.cancel();
    // Rebuild for every controller notification: position, buffering and
    // selection changes all have to be reflected in the overlay.
    setState(() {
      if (!playing || snapshot.hasError) _controlsVisible = true;
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (_draggingSeek) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !widget.controller.snapshot.isPlaying) return;
      if (_feedbackText != null) {
        _scheduleHide();
        return;
      }
      setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _feedback(String text, IconData icon) {
    _feedbackTimer?.cancel();
    setState(() {
      _feedbackText = text;
      _feedbackIcon = icon;
    });
    _feedbackTimer = Timer(const Duration(milliseconds: 720), () {
      if (mounted) setState(() => _feedbackText = null);
    });
  }

  void _doubleTap(TapDownDetails details, double width) {
    final double dx = details.localPosition.dx;
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    if (snapshot.isLive) return;
    if (dx < width * 0.36) {
      unawaited(widget.controller.seekBy(const Duration(seconds: -10)));
      _feedback(context.strings.seconds('−10'), Icons.replay_10_rounded);
    } else if (dx > width * 0.64) {
      unawaited(widget.controller.seekBy(const Duration(seconds: 10)));
      _feedback(context.strings.seconds('+10'), Icons.forward_10_rounded);
    } else {
      widget.onToggleFullscreen();
    }
  }

  void _startBoost() {
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    if (snapshot.isLive || !snapshot.isPlaying) return;
    _hideTimer?.cancel();
    setState(() {
      _boosting = true;
      _controlsVisible = false;
    });
    unawaited(HapticFeedback.selectionClick());
    unawaited(widget.controller.setBoost(true));
  }

  void _endBoost() {
    if (!_boosting) return;
    setState(() => _boosting = false);
    unawaited(widget.controller.setBoost(false));
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    if (snapshot.isLive) return;
    _hideTimer?.cancel();
    setState(() {
      _draggingSeek = true;
      _dragSeconds = snapshot.position.inMilliseconds / 1000;
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double width) {
    if (!_draggingSeek) return;
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    final double total = snapshot.duration.inMilliseconds / 1000;
    if (total <= 0) return;
    setState(() {
      _dragSeconds = (_dragSeconds + details.delta.dx / width * total).clamp(0, total).toDouble();
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_draggingSeek) return;
    final double seconds = _dragSeconds;
    setState(() => _draggingSeek = false);
    unawaited(widget.controller.seek(Duration(milliseconds: (seconds * 1000).round())));
    _scheduleHide();
  }

  void _onVerticalDragStart(DragStartDetails details, double width) {
    _hideTimer?.cancel();
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    _dragStartVolume = snapshot.muted ? 0 : snapshot.volume;
    _dragStartBrightness = _brightness;
    _verticalBrightness = isAndroid && details.localPosition.dx < width / 2;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double height) {
    final double delta = -details.delta.dy / height;
    if (_verticalBrightness) {
      final double next = (_dragStartBrightness + delta).clamp(0.05, 1).toDouble();
      _dragStartBrightness = next;
      _brightness = next;
      _brightnessTouched = true;
      unawaited(ScreenBrightness().setApplicationScreenBrightness(next).catchError((Object _) {}));
      _feedback(context.strings.brightness('${(next * 100).round()}%'), next < 0.5 ? Icons.brightness_5_rounded : Icons.brightness_6_rounded);
      return;
    }
    final double next = (_dragStartVolume + delta * 100).clamp(0, 100).toDouble();
    _dragStartVolume = next;
    unawaited(widget.controller.setVolume(next));
    _feedback(context.strings.volume('${next.round()}%'), _volumeIcon(next, false));
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    _durationFeedback();
    _scheduleHide();
  }

  void _durationFeedback() {
    _feedbackTimer?.cancel();
    _feedbackTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _feedbackText = null);
    });
  }

  void _onScroll(PointerScrollEvent event) {
    final DateTime now = DateTime.now();
    if (now.difference(_lastScroll).inMilliseconds < 120) return;
    _lastScroll = now;
    final PlaybackSnapshot snapshot = widget.controller.snapshot;
    final double next = (snapshot.volume - event.scrollDelta.dy.sign * 5).clamp(0, 100).toDouble();
    unawaited(widget.controller.setVolume(next));
    _feedback(context.strings.volume('${next.round()}%'), _volumeIcon(next, false));
  }

  IconData _volumeIcon(double volume, bool muted) {
    if (muted || volume <= 0) return Icons.volume_off_rounded;
    if (volume < 50) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  Future<void> _openSettings({bool audioOnly = false}) async {
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (BuildContext context) => _PlayerSettingsSheet(controller: widget.controller, audioOnly: audioOnly),
    );
    if (!mounted) return;
    _showControls();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        final double height = constraints.maxHeight;
        final bool compact = width < 640;
        final PlaybackSnapshot snapshot = widget.controller.snapshot;

        if (widget.pip) {
          return ColoredBox(
            color: Colors.black,
            child: PlayerView.testPicture ?? Video(
              controller: widget.controller.videoController,
              controls: NoVideoControls,
              fit: _boxFit(snapshot.fit),
              fill: Colors.black,
              pauseUponEnteringBackgroundMode: pausesInBackground(),
              wakelock: false,
            ),
          );
        }

        return ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Center(
                child: PlayerView.testPicture ?? Video(
                  controller: widget.controller.videoController,
                  controls: NoVideoControls,
                  fit: _boxFit(snapshot.fit),
                  fill: Colors.black,
                  pauseUponEnteringBackgroundMode: pausesInBackground(),
                  wakelock: true,
                  subtitleViewConfiguration: const SubtitleViewConfiguration(
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                      shadows: <Shadow>[Shadow(blurRadius: 8, color: Colors.black87)],
                    ),
                    textAlign: TextAlign.center,
                    padding: EdgeInsets.fromLTRB(24, 24, 24, 28),
                  ),
                ),
              ),
              Positioned.fill(
                child: MouseRegion(
                  // Every move restarts the timer, so the controls stay while
                  // the pointer is in use.
                  onHover: (PointerHoverEvent _) => _showControls(),
                  child: Listener(
                    onPointerSignal: (PointerSignalEvent event) {
                      if (event is PointerScrollEvent) _onScroll(event);
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleControls,
                      onDoubleTapDown: (TapDownDetails details) => _doubleTap(details, width),
                      onLongPressStart: (LongPressStartDetails _) => _startBoost(),
                      onLongPressEnd: (LongPressEndDetails _) => _endBoost(),
                      onLongPressCancel: _endBoost,
                      onHorizontalDragStart: _onHorizontalDragStart,
                      onHorizontalDragUpdate: (DragUpdateDetails details) =>
                          _onHorizontalDragUpdate(details, width),
                      onHorizontalDragEnd: _onHorizontalDragEnd,
                      onVerticalDragStart: (DragStartDetails details) =>
                          _onVerticalDragStart(details, width),
                      onVerticalDragUpdate: (DragUpdateDetails details) =>
                          _onVerticalDragUpdate(details, height),
                      onVerticalDragEnd: _onVerticalDragEnd,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
              _buildStandardOverlay(snapshot, compact: compact),
              if (widget.showZetti)
                Positioned.fill(
                  child: ZettiLoadingOverlay(
                    snapshot: snapshot,
                    soundEnabled: widget.zettiSoundEnabled,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStandardOverlay(PlaybackSnapshot snapshot, {required bool compact}) {
    if (snapshot.hasError) {
      return _PlayerError(
        snapshot: snapshot,
        onRetry: widget.onRetry,
      );
    }

    final double seconds = _draggingSeek
        ? _dragSeconds
        : snapshot.position.inMilliseconds / 1000;
    final double total = snapshot.duration.inMilliseconds / 1000;
    final double max = total > 0 ? total : 1;
    final double value = seconds.clamp(0, max).toDouble();

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (snapshot.isLoading && !widget.showZetti)
          const Center(
            child: SizedBox.square(
              dimension: 38,
              child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white),
            ),
          ),
        if (snapshot.isEnded)
          Center(
            child: _RoundButton(
              icon: Icons.replay_rounded,
              size: 66,
              tooltip: context.strings.replay,
              onTap: () => unawaited(widget.controller.togglePlay()),
            ),
          )
        else if (!snapshot.isPlaying && !snapshot.isLoading && _controlsVisible)
          Center(
            child: _RoundButton(
              icon: Icons.play_arrow_rounded,
              size: 66,
              tooltip: '${context.strings.play} (${context.strings.keySpace})',
              onTap: () => unawaited(widget.controller.play()),
            ),
          ),
        AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: ZMotion.fast,
          curve: Curves.easeOutCubic,
          child: IgnorePointer(
            ignoring: !_controlsVisible,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (widget.fullscreen)
                  _TopBar(
                    title: widget.title ?? '',
                    onExit: widget.onToggleFullscreen,
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _BottomBar(
                    controller: widget.controller,
                    snapshot: snapshot,
                    compact: compact,
                    fullscreen: widget.fullscreen,
                    value: value,
                    max: max,
                    seconds: seconds,
                    dragging: _draggingSeek,
                    onSeekStart: () {
                      _hideTimer?.cancel();
                      setState(() {
                        _draggingSeek = true;
                        _dragSeconds = value;
                      });
                    },
                    onSeekChanged: (double next) => setState(() => _dragSeconds = next),
                    onSeekEnd: (double next) {
                      setState(() => _draggingSeek = false);
                      unawaited(widget.controller.seek(Duration(milliseconds: (next * 1000).round())));
                      _scheduleHide();
                    },
                    onOpenSettings: _openSettings,
                    onOpenAudio: () => unawaited(_openSettings(audioOnly: true)),
                    onToggleFullscreen: widget.onToggleFullscreen,
                    onSeekRelative: (int delta) =>
                        unawaited(widget.controller.seekBy(Duration(seconds: delta))),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_boosting)
          Align(
            alignment: const Alignment(0, -0.75),
            child: _FeedbackChip(
              icon: Icons.fast_forward_rounded,
              text: formatSpeed(snapshot.playingRate, context.strings.languageCode),
            ),
          )
        else if (_draggingSeek)
          Center(
            child: _FeedbackChip(
              icon: Icons.fast_forward_rounded,
              text:
                  '${formatClock(Duration(milliseconds: (seconds * 1000).round()))} / ${formatClock(Duration(milliseconds: (total * 1000).round()))}',
            ),
          )
        else if (_feedbackText != null)
          Center(child: _FeedbackChip(text: _feedbackText!, icon: _feedbackIcon)),
      ],
    );
  }

  BoxFit _boxFit(PlayerFit fit) {
    return switch (fit) {
      PlayerFit.contain => BoxFit.contain,
      PlayerFit.cover => BoxFit.cover,
      PlayerFit.fill => BoxFit.fill,
    };
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onExit});

  final String title;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: Container(
        padding: EdgeInsets.fromLTRB(ZSpace.md, ZSpace.sm + MediaQuery.paddingOf(context).top, ZSpace.md, ZSpace.xl),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xCC000000), Colors.transparent],
          ),
        ),
        child: Row(
          children: <Widget>[
            _GlassIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: '${context.strings.exitFullscreen} (Esc)',
              onTap: onExit,
            ),
            const SizedBox(width: ZSpace.sm),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.controller,
    required this.snapshot,
    required this.compact,
    required this.fullscreen,
    required this.value,
    required this.max,
    required this.seconds,
    required this.dragging,
    required this.onSeekStart,
    required this.onSeekChanged,
    required this.onSeekEnd,
    required this.onOpenSettings,
    required this.onOpenAudio,
    required this.onToggleFullscreen,
    required this.onSeekRelative,
  });

  final PlaybackController controller;
  final PlaybackSnapshot snapshot;
  final bool compact;
  final bool fullscreen;
  final double value;
  final double max;
  final double seconds;
  final bool dragging;
  final VoidCallback onSeekStart;
  final ValueChanged<double> onSeekChanged;
  final ValueChanged<double> onSeekEnd;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenAudio;
  final VoidCallback onToggleFullscreen;
  final ValueChanged<int> onSeekRelative;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final bool hasSubtitles = snapshot.subtitles.isNotEmpty;
    final String time = formatClock(Duration(milliseconds: (seconds * 1000).round()));
    final String total = formatClock(Duration(milliseconds: (max * 1000).round()));

    return Container(
      padding: EdgeInsets.fromLTRB(
        compact ? ZSpace.xs : ZSpace.md,
        ZSpace.xl,
        compact ? ZSpace.xs : ZSpace.md,
        (fullscreen ? ZSpace.lg : ZSpace.xs) + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Colors.transparent, Color(0xE6000000)],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (!snapshot.isLive)
            Row(
              children: <Widget>[
                Text(
                  time,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: ZScheme.of(context).accentStrong,
                      secondaryActiveTrackColor: Colors.white38,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayColor: Colors.white24,
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                    ),
                    child: Slider(
                      value: value,
                      max: max,
                      secondaryTrackValue: (snapshot.bufferedProgress * max).clamp(0, max).toDouble(),
                      onChangeStart: (_) => onSeekStart(),
                      onChanged: onSeekChanged,
                      onChangeEnd: onSeekEnd,
                    ),
                  ),
                ),
                Text(
                  total,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            )
          else
            Row(
              children: <Widget>[
                const _LiveBadge(),
                const Spacer(),
                Text(
                  time,
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          Row(
            children: <Widget>[
              _FlatIconButton(
                icon: snapshot.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                tooltip: '${snapshot.isPlaying ? strings.pause : strings.play} (${strings.keySpace})',
                onTap: () => unawaited(controller.togglePlay()),
                large: true,
              ),
              if (!compact)
                _FlatIconButton(
                  icon: Icons.replay_10_rounded,
                  tooltip: '${strings.back10} (←)',
                  onTap: () => onSeekRelative(-10),
                ),
              if (!compact)
                _FlatIconButton(
                  icon: Icons.forward_10_rounded,
                  tooltip: '${strings.forward10} (→)',
                  onTap: () => onSeekRelative(10),
                ),
              if (!compact)
                _VolumeControl(
                  volume: snapshot.volume,
                  muted: snapshot.muted,
                  onChanged: (double next) => unawaited(controller.setVolume(next)),
                  onToggleMute: () => unawaited(controller.setMuted(!snapshot.muted)),
                ),
              const SizedBox(width: ZSpace.xs),
              const Spacer(),
              if (snapshot.audioTracks.length > 1)
                _FlatIconButton(
                  key: const ValueKey<String>('player-audio'),
                  icon: Icons.record_voice_over_rounded,
                  tooltip: strings.audioLanguage,
                  active: snapshot.activeAudio != null && !snapshot.activeAudio!.isOriginal,
                  onTap: onOpenAudio,
                ),
              if (hasSubtitles)
                _FlatIconButton(
                  icon: Icons.closed_caption_rounded,
                  tooltip: strings.subtitles,
                  active: snapshot.selectedSubtitleId != null,
                  onTap: onOpenSettings,
                ),
              if (!compact)
                TextButton(
                  onPressed: onOpenSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: ZSpace.xs),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    playbackQualityLabel(strings, snapshot),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              if (!compact)
                TextButton(
                  onPressed: onOpenSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: ZSpace.xs),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    formatSpeed(snapshot.playingRate, strings.languageCode),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              _SleepButton(onTap: onOpenSettings),
              _FlatIconButton(
                icon: Icons.tune_rounded,
                tooltip: strings.playerSettings,
                onTap: onOpenSettings,
              ),
              _FlatIconButton(
                icon: fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                tooltip: '${fullscreen ? strings.exitFullscreen : strings.fullscreen} (F)',
                onTap: onToggleFullscreen,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The time that is left on the sleep timer. Shown only while it runs: it is
/// set in the panel of the player.
class _SleepButton extends ConsumerWidget {
  const _SleepButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SleepTimer timer = ref.watch(sleepTimerProvider);
    return ListenableBuilder(
      listenable: timer,
      builder: (BuildContext context, Widget? _) {
        if (!timer.isActive) return const SizedBox.shrink();
        final AppStrings strings = context.strings;
        if (timer.isUntilEnd) {
          return _FlatIconButton(
            icon: Icons.bedtime_rounded,
            tooltip: '${strings.sleepTimer}: ${strings.sleepUntilEnd}',
            active: true,
            onTap: onTap,
          );
        }
        return Tooltip(
          message: strings.sleepTimer,
          child: TextButton.icon(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.xs),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.bedtime_rounded, size: 15),
            label: Text(
              sleepLabel(strings, timer) ?? '',
              maxLines: 1,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
        );
      },
    );
  }
}

class _VolumeControl extends StatelessWidget {
  const _VolumeControl({
    required this.volume,
    required this.muted,
    required this.onChanged,
    required this.onToggleMute,
  });

  final double volume;
  final bool muted;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _FlatIconButton(
          icon: muted || volume <= 0
              ? Icons.volume_off_rounded
              : (volume < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded),
          tooltip: '${muted ? context.strings.unmute : context.strings.mute} (M)',
          onTap: onToggleMute,
        ),
        SizedBox(
          width: 84,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white30,
              thumbColor: Colors.white,
              overlayColor: Colors.white24,
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
            ),
            child: Slider(
              value: (muted ? 0 : volume).clamp(0, 100).toDouble(),
              max: 100,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _PlayerSettingsSheet extends StatelessWidget {
  const _PlayerSettingsSheet({required this.controller, this.audioOnly = false});

  final PlaybackController controller;

  /// Only the voice-overs, for the button of their own.
  final bool audioOnly;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(context).height * 0.84,
          ),
          child: Container(
            margin: const EdgeInsets.all(ZSpace.sm),
            decoration: BoxDecoration(
              color: c.surfaceRaised,
              borderRadius: BorderRadius.circular(ZRadius.xl),
              border: Border.all(color: c.border),
              boxShadow: <BoxShadow>[zShadow(c)],
            ),
            child: AnimatedBuilder(
              animation: controller,
              builder: (BuildContext context, Widget? child) {
                final PlaybackSnapshot snapshot = controller.snapshot;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.sm, ZSpace.xs),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              audioOnly ? strings.audioLanguage : strings.playerSettings,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded, size: 20),
                            tooltip: strings.close,
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (snapshot.qualities.isNotEmpty && !audioOnly) ...<Widget>[
                              _SectionTitle(strings.quality),
                              for (final PlaybackQuality quality in snapshot.qualities)
                                _OptionTile(
                                  selected: snapshot.selectedQualityId == quality.id,
                                  title: quality.label.isEmpty ? strings.downloaded : quality.label,
                                  subtitle: quality.detailLabel.isEmpty ? null : quality.detailLabel,
                                  onTap: () => unawaited(controller.selectQuality(quality.id)),
                                ),
                              const SizedBox(height: ZSpace.md),
                            ],
                            if (snapshot.audioTracks.isNotEmpty) ...<Widget>[
                              if (!audioOnly) _SectionTitle(strings.audio),
                              _OptionTile(
                                selected: snapshot.selectedAudioId == null,
                                title: strings.audioAuto,
                                subtitle: strings.audioAutoHint,
                                onTap: () => unawaited(controller.selectAudio(null)),
                              ),
                              for (final PlaybackAudioTrack track in _audioOrder(strings, snapshot.audioTracks))
                                _OptionTile(
                                  selected: snapshot.selectedAudioId == track.id,
                                  title: _audioTitle(strings, track),
                                  subtitle: _audioDetail(strings, track),
                                  onTap: () => unawaited(controller.selectAudio(track.id)),
                                ),
                              _OptionTile(
                                selected: snapshot.selectedAudioId == 'off',
                                title: strings.audioOff,
                                onTap: () => unawaited(controller.selectAudio('off')),
                              ),
                              const SizedBox(height: ZSpace.md),
                            ],
                            if (snapshot.subtitles.isNotEmpty && !audioOnly) ...<Widget>[
                              _SectionTitle(strings.subtitles),
                              _OptionTile(
                                selected: snapshot.selectedSubtitleId == null,
                                title: strings.off,
                                onTap: () => unawaited(controller.selectSubtitle(null)),
                              ),
                              for (final PlaybackSubtitle subtitle in snapshot.subtitles)
                                _OptionTile(
                                  selected: snapshot.selectedSubtitleId == subtitle.id,
                                  title: subtitle.label.isEmpty ? strings.subtitles : subtitle.label,
                                  subtitle: subtitle.isAutoGenerated ? strings.autoGenerated : null,
                                  onTap: () => unawaited(controller.selectSubtitle(subtitle.id)),
                                ),
                              const SizedBox(height: ZSpace.md),
                            ],
                            if (!audioOnly) ...<Widget>[
                            const SpeedCard(),
                            const SizedBox(height: ZSpace.xs),
                            const SleepCard(),
                            const SizedBox(height: ZSpace.md),
                            _SectionTitle(strings.videoFit),
                            Wrap(
                              spacing: ZSpace.xs,
                              runSpacing: ZSpace.xs,
                              children: <Widget>[
                                for (final PlayerFit fit in PlayerFit.values)
                                  _ChoiceChip(
                                    label: strings.fitOptions[fit.index],
                                    selected: snapshot.fit == fit,
                                    onTap: () => controller.setFit(fit),
                                  ),
                              ],
                            ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: ZSpace.sm, bottom: ZSpace.xs),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: ZScheme.of(context).textMuted,
              letterSpacing: 1.1,
            ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.selected,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final bool selected;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.md),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: ZSpace.xs + 2),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZRadius.md),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 22,
              child: selected
                  ? Icon(Icons.check_rounded, size: 17, color: c.accentStrong)
                  : null,
            ),
            const SizedBox(width: ZSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                  ),
                  if ((subtitle ?? '').isNotEmpty)
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.surface,
          borderRadius: BorderRadius.circular(ZRadius.pill),
          border: Border.all(color: selected ? c.accent.withValues(alpha: 0.55) : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? c.accentStrong : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _PlayerError extends StatelessWidget {
  const _PlayerError({
    required this.snapshot,
    required this.onRetry,
  });

  final PlaybackSnapshot snapshot;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(Icons.play_disabled_rounded, color: c.danger, size: 38),
        const SizedBox(height: ZSpace.md),
        Text(
          playbackErrorText(context.strings, snapshot.error),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: ZSpace.md),
        FilledButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(context.strings.retry),
        ),
      ],
    );

    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(ZSpace.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: content,
          ),
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xCCFF4D6D),
        borderRadius: BorderRadius.circular(ZRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.circle, size: 6, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            context.strings.live,
            style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1),
          ),
        ],
      ),
    );
  }
}

class _FlatIconButton extends StatelessWidget {
  const _FlatIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.large = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      iconSize: large ? 26 : 20,
      color: active ? ZScheme.of(context).accentStrong : Colors.white,
      hoverColor: Colors.white24,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      icon: Icon(icon),
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.size,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final double size;
  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0x99000000),
            border: Border.all(color: Colors.white24),
          ),
          child: Icon(icon, color: Colors.white, size: size * 0.5),
        ),
      ),
    );
  }
}

class _FeedbackChip extends StatelessWidget {
  const _FeedbackChip({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: ZSpace.md, vertical: ZSpace.sm),
      decoration: BoxDecoration(
        color: const Color(0xCC0B0E15),
        borderRadius: BorderRadius.circular(ZRadius.pill),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: ZSpace.xs),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

/// "1080p", or the wording for a source without separate qualities.
String playbackQualityLabel(AppStrings strings, PlaybackSnapshot snapshot) {
  final PlaybackQuality? quality = snapshot.selectedQuality;
  if (quality == null) return strings.qualityAuto;
  return quality.label.isEmpty ? strings.downloaded : quality.label;
}

String playbackErrorText(AppStrings strings, PlaybackError? error) {
  return switch (error) {
    PlaybackError.noStream => strings.playbackNoStream,
    PlaybackError.rejected => strings.playbackRejected,
    PlaybackError.timeout => strings.playbackTimeout,
    PlaybackError.failed || null => strings.playbackFailed,
  };
}

/// The original first, descriptions for the blind last, the rest by name.
List<PlaybackAudioTrack> _audioOrder(AppStrings strings, List<PlaybackAudioTrack> tracks) {
  int rank(PlaybackAudioTrack t) => t.isDescriptive ? 2 : (t.isOriginal ? 0 : 1);
  return tracks.toList()..sort((PlaybackAudioTrack a, PlaybackAudioTrack b) {
    final int order = rank(a).compareTo(rank(b));
    return order != 0 ? order : _audioTitle(strings, a).compareTo(_audioTitle(strings, b));
  });
}

String _audioTitle(AppStrings strings, PlaybackAudioTrack track) {
  // Every language under its own name, whatever the source calls it.
  final String name = languageName(track.language);
  if (track.language.isNotEmpty && name != track.language.split('-').first.toUpperCase()) {
    final List<String> parts = track.language.split('-');
    return parts.length > 1 && parts[1].length != 4 ? '$name (${parts[1].toUpperCase()})' : name;
  }
  if (track.label.isNotEmpty) return track.label;
  return track.isOriginal ? strings.audioOriginal : strings.audioDefault;
}

String? _audioDetail(AppStrings strings, PlaybackAudioTrack track) {
  final List<String> parts = <String>[
    if (track.isOriginal && track.language.isNotEmpty) strings.audioOriginal,
    if (track.bitrate != null) '${(track.bitrate! / 1000).round()} kbps',
    if (track.isDescriptive) strings.audioDescriptive,
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// The picture of [player] with nothing on it.
class PlainPicture extends StatelessWidget {
  const PlainPicture({super.key, required this.player});

  final PlaybackController player;

  @override
  Widget build(BuildContext context) =>
      PlayerView.testPicture ??
      Video(
        controller: player.videoController,
        controls: NoVideoControls,
        fill: Colors.black,
        pauseUponEnteringBackgroundMode: false,
      );
}
