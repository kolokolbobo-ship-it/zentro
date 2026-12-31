import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:window_manager/legacy.dart';

import '../../app/providers.dart';
import '../../core/constants.dart';
import '../../core/failures.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/recommendations/feed_builder.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/settings/app_settings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../../playback/pip_service.dart';
import '../../playback/play_queue.dart';
import '../../playback/player_controller.dart';
import '../../playback/audio_handler.dart';
import '../../playback/player_view.dart';
import '../common/actions.dart';
import '../common/like_button.dart';
import '../common/playlist_sheet.dart';
import '../downloads/download_sheet.dart';
import '../library/library_screen.dart';
import '../phrases/phrase_widgets.dart';
import 'playback_cards.dart';
import 'queue_view.dart';

final videoProvider = FutureProvider.autoDispose.family<Video, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).video(id);
});

final videoChannelProvider = FutureProvider.autoDispose.family<Channel, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channel(id);
});

final moreFromChannelProvider = FutureProvider.autoDispose.family<Page<Video>, String>((Ref ref, String id) {
  return ref.watch(catalogRepositoryProvider).channelPopular(id);
});

/// Personalized recommendations for the watch page (excluding the video
/// being watched). Empty when personalization is off or has no signals.
final watchRecommendationsProvider =
    FutureProvider.autoDispose.family<List<Video>, String>((Ref ref, String videoId) async {
  ref.watch(recommendationsRevisionProvider);
  final AppSettings settings = ref.read(settingsControllerProvider);
  final List<Video>? feed = await buildPersonalizedFeed(
    catalog: ref.watch(catalogRepositoryProvider),
    library: ref.watch(libraryRepositoryProvider),
    settings: settings,
    region: settings.regionCode,
    excludeIds: <String>{videoId},
    limit: 12,
  );
  return feed ?? const <Video>[];
});

class VideoScreen extends ConsumerStatefulWidget {
  const VideoScreen({super.key, required this.videoId});

  final String videoId;

  @override
  ConsumerState<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends ConsumerState<VideoScreen> {
  late final PlaybackController _playback;
  late final PlayQueue _queue = ref.read(playQueueProvider);

  /// The video this page shows. The queue changes it without another page, so
  /// that the full screen and the mini window stay as they are.
  late String _videoId = widget.videoId;
  bool _owned = false;
  late final LibraryRepository _library = ref.read(libraryRepositoryProvider);
  Timer? _progressTimer;
  bool _recordedStart = false;
  bool _wasEnded = false;
  bool _fullscreen = false;
  bool _pipWindow = false;
  Size? _sizeBeforePip;
  bool _starting = false;
  bool _wasCurrent = true;
  bool _descriptionExpanded = false;

  @override
  void initState() {
    super.initState();
    // App-wide controller: popping this page shrinks playback into the mini
    // player instead of disposing the engine.
    _playback = ref.read(playbackControllerProvider)..addListener(_onPlaybackChanged);
    PipService.instance.init();
    PipService.instance.inPip.addListener(_onPipChanged);
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
    _attachPip();
    // The queue has already written down what it started.
    _recordedStart = _queue.startedId == _videoId && _ownsPlayback;
    _owned = _ownsPlayback;
    unawaited(_startPlayback());
  }

  /// The player is shared by the whole app. Only the page whose video is in it
  /// may show it and save its position.
  bool get _ownsPlayback => _playback.videoId == _videoId;

  void _pipToggle() => unawaited(_playback.togglePlay());
  void _pipClose() => unawaited(_playback.stopAndClear());

  void _attachPip() {
    PipService.instance.onToggleAction = _pipToggle;
    PipService.instance.onCloseAction = _pipClose;
    if (isAndroid) unawaited(PipService.instance.setEnabled(true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool current = ModalRoute.isCurrentOf(context) ?? true;
    if (current == _wasCurrent) return;
    _wasCurrent = current;
    if (!current) {
      // Another page may take the player over: keep the position first.
      unawaited(_saveProgress());
      return;
    }
    _attachPip();
    // Back from another video: this page plays its own video again.
    final String? playing = _playback.videoId;
    if (playing != null && playing != _videoId) unawaited(_startPlayback());
  }

  Future<void> _startPlayback() async {
    if (_starting) return;
    _starting = true;
    try {
      await _openVideo();
    } finally {
      _starting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _openVideo() async {
    // Re-entering the same video from the mini player: keep the position.
    if (_playback.videoId == _videoId && !_playback.snapshot.hasError) {
      return;
    }
    await ref.read(videoOpenerProvider).open(_videoId, wanted: () => mounted);
  }

  /// The queue has gone on to the next video, and this page goes with it.
  void _follow(String id) {
    setState(() {
      _videoId = id;
      _handled = null;
      _recordedStart = true; // by the queue
      _descriptionExpanded = false;
    });
  }

  void _onPlaybackChanged() {
    final String? playing = _playback.videoId;
    if (playing != null && playing != _videoId && _owned && _queue.startedId == playing) _follow(playing);
    _owned = _ownsPlayback;
    final bool ended = _ownsPlayback && _playback.snapshot.isEnded;
    if (ended && !_wasEnded) {
      // A finished watch is the strongest completion signal; refresh the
      // personalized feed for when the user returns home.
      ref.read(recommendationsRevisionProvider.notifier).state++;
    }
    _wasEnded = ended;
    if (mounted) setState(() {});
  }

  Future<void> _saveProgress({bool notify = false}) async {
    if (!_recordedStart || !_ownsPlayback) return;
    final PlaybackSnapshot snapshot = _playback.snapshot;
    if (snapshot.position <= Duration.zero) return;
    await _library.updateProgress(
      _videoId,
      snapshot.position,
      snapshot.duration,
      notify: notify,
    );
  }

  Video? _handled;

  void _onMetadata(Video video) {
    activeAudioHandler?.updateMetadata(video);
    _playback.markMetadataReceived();
    ref.read(speedMemoryProvider).learn(video);
    if (!_recordedStart) {
      _recordedStart = true;
      unawaited(
        _library.recordWatchStart(
          video,
          position: _ownsPlayback ? _playback.snapshot.position : Duration.zero,
        ),
      );
    }
    // Live metadata arrives after the first resolve; ask the source manager
    // for the live manifest instead of the VOD streams.
    if (video.isLive && _ownsPlayback && !_playback.snapshot.isLive) {
      unawaited(_playback.load(video.id, live: true));
    }
  }

  void _onPipChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _togglePipWindow() async {
    if (!isDesktop) return;
    final bool next = !_pipWindow;
    if (next) {
      _sizeBeforePip = await windowManager.getSize();
      await windowManager.setMinimumSize(const Size(480, 320));
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(512, 360));
    } else {
      await _restoreWindow();
    }
    if (mounted) setState(() => _pipWindow = next);
  }

  Future<void> _restoreWindow() async {
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setSize(_sizeBeforePip ?? const Size(1440, 920));
    await windowManager.setMinimumSize(const Size(1000, 700));
  }

  Future<void> _toggleFullscreen() async {
    final bool next = !_fullscreen;
    if (isAndroid) {
      if (next) {
        await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } else if (isDesktop) {
      await windowManager.setFullScreen(next);
    }
    if (mounted) setState(() => _fullscreen = next);
  }

  Future<void> _toggleLike(Video video) async {
    await _library.toggleLike(video);
    if (mounted) ref.read(recommendationsRevisionProvider.notifier).state++;
  }

  Future<void> _subscribe(Channel channel) async {
    if (channel.id.isEmpty) return;
    final bool subscribed = await _library.isSubscribed(channel.id);
    if (subscribed) {
      await _library.unsubscribe(channel.id);
    } else {
      await _library.subscribe(channel);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            subscribed
                ? context.strings.unsubscribedToast
                : context.strings.subscribedToast(channel.title),
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    unawaited(_saveProgress(notify: true));
    _playback.removeListener(_onPlaybackChanged);
    PipService.instance.inPip.removeListener(_onPipChanged);
    // A page below this one may already have taken picture-in-picture back.
    if (PipService.instance.onToggleAction == _pipToggle) {
      PipService.instance.onToggleAction = null;
      PipService.instance.onCloseAction = null;
      unawaited(PipService.instance.setEnabled(false));
    }
    if (isDesktop && _pipWindow) unawaited(_restoreWindow());
    // The controller is app-wide (mini player); do not dispose it here.
    if (isAndroid) {
      unawaited(SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]));
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    } else if (isDesktop && _fullscreen) {
      unawaited(windowManager.setFullScreen(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AsyncValue<Video> videoAsync = ref.watch(videoProvider(_videoId));
    final Video video = videoAsync.valueOrNull ??
        Video(
          id: _videoId,
          title: '',
          channelId: '',
          channelTitle: '',
        );

    // The details can already be loaded when the page opens, so this cannot
    // rely on a change alone.
    final Video? loaded = videoAsync.valueOrNull;
    if (loaded != null && !identical(loaded, _handled)) {
      _handled = loaded;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onMetadata(loaded);
      });
    }

    final Widget player = _ownsPlayback
        ? PlayerView(
            controller: _playback,
            fullscreen: _fullscreen,
            title: video.title,
            zettiSoundEnabled: ref.watch(
              settingsControllerProvider.select((AppSettings s) => s.zettiSound),
            ),
            onToggleFullscreen: () => unawaited(_toggleFullscreen()),
            onRetry: () => unawaited(_playback.retry()),
          )
        : _IdlePlayer(onPlay: _starting ? null : () => unawaited(_startPlayback()));

    // Android system PiP: texture only, the tiny window shows nothing else.
    if (PipService.instance.inPip.value) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: PlayerView(
          controller: _playback,
          fullscreen: false,
          pip: true,
          title: video.title,
          onToggleFullscreen: () {},
          onRetry: () => unawaited(_playback.retry()),
        ),
      );
    }

    // Desktop mini window: small always-on-top window with the video only.
    if (_pipWindow) {
      return CallbackShortcuts(
        bindings: _shortcuts(),
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: <Widget>[
                GestureDetector(
                  onTap: () => unawaited(_playback.togglePlay()),
                  child: PlayerView(
                    controller: _playback,
                    fullscreen: false,
                    pip: true,
                    title: video.title,
                    onToggleFullscreen: () {},
                    onRetry: () => unawaited(_playback.retry()),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton(
                    tooltip: '${context.strings.restoreWindow} (Esc)',
                    onPressed: () => unawaited(_togglePipWindow()),
                    style: IconButton.styleFrom(backgroundColor: const Color(0xAA000000)),
                    icon: const Icon(Icons.picture_in_picture_alt_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_fullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? result) {
          if (!didPop) _toggleFullscreen();
        },
        child: CallbackShortcuts(
          bindings: _shortcuts(),
          child: Focus(
            autofocus: true,
            child: Scaffold(backgroundColor: Colors.black, body: player),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: _shortcuts(),
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.bg,
          appBar: AppBar(
            leading: IconButton(
              tooltip: context.strings.back,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/home');
                }
              },
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            title: Text(
              video.title.isEmpty ? context.strings.video : video.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            actions: <Widget>[
              if (isDesktop)
                IconButton(
                  tooltip: context.strings.miniWindow,
                  onPressed: () => unawaited(_togglePipWindow()),
                  icon: const Icon(Icons.picture_in_picture_alt_outlined, size: 19),
                ),
            ],
          ),
          body: CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: ZLayout.playerMaxWidth),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isDesktop ? ZSpace.lg : 0,
                        vertical: isDesktop ? ZSpace.md : 0,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(isDesktop ? ZRadius.lg : 0),
                        child: AspectRatio(aspectRatio: 16 / 9, child: player),
                      ),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: ZLayout.playerMaxWidth),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, ZSpace.md),
                      child: videoAsync.when(
                        data: (Video value) => _VideoDetails(
                          video: value,
                          expanded: _descriptionExpanded,
                          onToggleDescription: () => setState(() => _descriptionExpanded = !_descriptionExpanded),
                          onLike: () => _toggleLike(value),
                          onShare: () => showShareVideoDialog(context: context, video: value),
                          onCopy: () => copyVideoLink(context, value),
                          onSave: () => showSaveToPlaylistSheet(context: context, video: value),
                          downloaded:
                              ref.watch(downloadedIdsProvider).valueOrNull?.contains(value.id) ?? false,
                          onDownload: () {
                            if (ref.read(downloadedIdsProvider).valueOrNull?.contains(value.id) ?? false) {
                              openLibrary(context, ref, LibraryTab.downloaded);
                            } else {
                              showDownloadSheet(context: context, ref: ref, video: value);
                            }
                          },
                          onChannel: () => context.push('/channel/${value.channelId}'),
                          onSubscribe: () => _subscribe(
                            ref.read(videoChannelProvider(value.channelId)).valueOrNull ??
                                Channel(id: value.channelId, title: value.channelTitle),
                          ),
                          channelAsync: value.channelId.isEmpty
                              ? null
                              : ref.watch(videoChannelProvider(value.channelId)),
                          likedAsync: ref.watch(isLikedProvider(value.id)),
                          subscribedAsync: value.channelId.isEmpty
                              ? null
                              : ref.watch(isSubscribedProvider(value.channelId)),
                        ),
                        loading: () => const _MetadataSkeleton(),
                        error: (Object error, StackTrace stack) => _MetadataError(
                          error: error,
                          onRetry: () => ref.invalidate(videoProvider(_videoId)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const QueueSliver(),
              ..._moreFromChannel(video, videoAsync),
              ..._recommended(videoAsync),
              const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _recommended(AsyncValue<Video> videoAsync) {
    final AsyncValue<List<Video>> recommended = ref.watch(watchRecommendationsProvider(_videoId));
    return recommended.maybeWhen(
      data: (List<Video> items) {
        if (items.isEmpty) return const <Widget>[];
        return <Widget>[
          SliverToBoxAdapter(
            child: ZSectionHeader(
              title: context.strings.forYou,
              subtitle: context.strings.forYouSubtitle,
            ),
          ),
          SliverVideoGrid(
            videos: items,
            downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
            onTap: (Video item) => context.push('/watch/${item.id}'),
            onMore: (Video item) => showVideoActions(context: context, ref: ref, video: item),
          ),
        ];
      },
      orElse: () => const <Widget>[],
    );
  }

  List<Widget> _moreFromChannel(Video video, AsyncValue<Video> videoAsync) {
    final String channelId = videoAsync.valueOrNull?.channelId ?? '';
    if (channelId.isEmpty) return const <Widget>[];
    final AsyncValue<Page<Video>> more = ref.watch(moreFromChannelProvider(channelId));
    return <Widget>[
      SliverToBoxAdapter(
        child: ZSectionHeader(
          title: context.strings.moreFrom(videoAsync.valueOrNull?.channelTitle ?? ''),
          trailing: TextButton(
            onPressed: () => context.push('/channel/$channelId'),
            child: Text(context.strings.openChannel),
          ),
        ),
      ),
      more.when(
        data: (Page<Video> page) {
          final List<Video> items = page.items
              .where((Video item) => item.id != video.id)
              .take(8)
              .toList(growable: false);
          if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
          return SliverVideoGrid(
            videos: items,
            downloadedIds: ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{},
            onTap: (Video item) => context.push('/watch/${item.id}'),
            onMore: (Video item) => showVideoActions(context: context, ref: ref, video: item),
          );
        },
        loading: () => const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(ZSpace.lg),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
        error: (_, _) => const SliverToBoxAdapter(child: SizedBox.shrink()),
      ),
    ];
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): () => unawaited(_playback.togglePlay()),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekRelative(-10),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekRelative(10),
      const SingleActivator(LogicalKeyboardKey.keyM): () {
        unawaited(_playback.setMuted(!_playback.snapshot.muted));
      },
      const SingleActivator(LogicalKeyboardKey.keyN, shift: true): () => unawaited(_queue.next()),
      const SingleActivator(LogicalKeyboardKey.keyF): () => unawaited(_toggleFullscreen()),
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_pipWindow) {
          unawaited(_togglePipWindow());
        } else if (_fullscreen) {
          unawaited(_toggleFullscreen());
        }
      },
    };
  }

  void _seekRelative(int seconds) {
    unawaited(_playback.seekBy(Duration(seconds: seconds)));
  }
}

/// Stands in while the shared player belongs to another video or is stopped.
class _IdlePlayer extends StatelessWidget {
  const _IdlePlayer({required this.onPlay});

  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: onPlay == null
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: context.strings.play,
                onPressed: onPlay,
                iconSize: 44,
                color: Colors.white,
                icon: const Icon(Icons.play_arrow_rounded),
              ),
      ),
    );
  }
}

class _VideoDetails extends StatelessWidget {
  const _VideoDetails({
    required this.video,
    required this.expanded,
    required this.onToggleDescription,
    required this.onLike,
    required this.onShare,
    required this.onCopy,
    required this.onSave,
    required this.downloaded,
    required this.onDownload,
    required this.onChannel,
    required this.onSubscribe,
    required this.channelAsync,
    required this.likedAsync,
    required this.subscribedAsync,
  });

  final Video video;
  final bool expanded;
  final VoidCallback onToggleDescription;
  final VoidCallback onLike;
  final VoidCallback onShare;
  final VoidCallback onCopy;
  final VoidCallback onSave;
  final bool downloaded;
  final VoidCallback onDownload;
  final VoidCallback onChannel;
  final VoidCallback onSubscribe;
  final AsyncValue<Channel>? channelAsync;
  final AsyncValue<bool> likedAsync;
  final AsyncValue<bool>? subscribedAsync;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final bool liked = likedAsync.valueOrNull ?? false;
    final bool subscribed = subscribedAsync?.valueOrNull ?? false;
    final Channel? channel = channelAsync?.valueOrNull;
    final String channelTitle = channel?.title ?? video.channelTitle;
    final String subscribers = channel == null
        ? ''
        : subscriberLabel(
            strings,
            count: channel.subscriberCount,
            hidden: channel.hiddenSubscriberCount,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(video.title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: ZSpace.xs),
        Text(
          <String>[
            if (video.viewCount != null) viewLabel(strings, video.viewCount),
            if (video.publishedAt != null) relativeTime(strings, video.publishedAt),
            if (video.isLive) strings.liveNow,
          ].join(', '),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
        ),
        const SizedBox(height: ZSpace.md),
        Container(
          padding: const EdgeInsets.all(ZSpace.sm),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ZRadius.lg),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: <Widget>[
              // Flexible title area: long channel names must ellipsize
              // instead of painting underneath the subscribe button.
              Expanded(
                child: InkWell(
                  onTap: onChannel,
                  borderRadius: BorderRadius.circular(ZRadius.pill),
                  child: Row(
                    children: <Widget>[
                      ZAvatar(
                        url: (channel != null && channel.avatarUrl.isNotEmpty)
                            ? channel.avatarUrl
                            : video.channelAvatarUrl,
                        name: channelTitle,
                        size: 44,
                      ),
                      const SizedBox(width: ZSpace.sm),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              channelTitle.isEmpty ? strings.unknownChannel : channelTitle,
                              style: Theme.of(context).textTheme.titleSmall,
                              // With large text two lines would break inside a word.
                              maxLines: MediaQuery.textScalerOf(context).scale(10) > 12 ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (subscribers.isNotEmpty)
                              Text(
                                subscribers,
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (video.channelId.isNotEmpty) const SizedBox(width: ZSpace.sm),
              if (video.channelId.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.45),
                  child: FilledButton(
                    onPressed: onSubscribe,
                    style: subscribed
                        ? FilledButton.styleFrom(
              backgroundColor: c.surfaceRaised,
              foregroundColor: c.text,
              side: BorderSide(color: c.border),
            )
                        : null,
                    child: Text(
                      subscribed ? strings.subscribed : strings.subscribe,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: ZSpace.md),
        Wrap(
          spacing: ZSpace.xs,
          runSpacing: ZSpace.xs,
          children: <Widget>[
            LikeButton(
              videoId: video.id,
              likeCount: video.likeCount,
              liked: liked,
              onToggle: () async => onLike(),
            ),
            _ActionButton(
              icon: downloaded ? Icons.download_done_rounded : Icons.download_rounded,
              label: downloaded ? strings.downloaded : strings.download,
              onTap: onDownload,
            ),
            _ActionButton(
              icon: Icons.playlist_add_rounded,
              label: strings.saveToPlaylist,
              onTap: onSave,
            ),
            _ActionButton(
              icon: Icons.share_outlined,
              label: context.strings.share,
              onTap: onShare,
            ),
            _ActionButton(
              icon: Icons.link_rounded,
              label: strings.copyLink,
              onTap: onCopy,
            ),
            if (!video.isLive)
              _ActionButton(
                icon: Icons.manage_search_rounded,
                label: strings.phraseInVideo,
                onTap: () => showVideoPhrases(context),
              ),
          ],
        ),
        const SizedBox(height: ZSpace.md),
        const PlaybackCards(),
        if (video.description.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: ZSpace.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(ZSpace.md),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(ZRadius.lg),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  video.description,
                  maxLines: expanded ? null : 4,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: c.textSecondary,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: ZSpace.xs),
                TextButton(
                  onPressed: onToggleDescription,
                  child: Text(expanded ? strings.showLess : strings.showMore),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.md, vertical: 9),
        decoration: BoxDecoration(
          color: c.surfaceAlt,
          borderRadius: BorderRadius.circular(ZRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 16, color: c.textSecondary),
            const SizedBox(width: 7),
            // A long label in large text goes on in a second line.
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetadataSkeleton extends StatelessWidget {
  const _MetadataSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ZShimmer(width: 520, height: 24),
        SizedBox(height: ZSpace.sm),
        ZShimmer(width: 240, height: 13),
        SizedBox(height: ZSpace.lg),
        ZShimmer(height: 72, borderRadius: ZRadius.lg),
      ],
    );
  }
}

class _MetadataError extends StatelessWidget {
  const _MetadataError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(ZSpace.md),
      decoration: BoxDecoration(
        color: c.dangerSoft,
        borderRadius: BorderRadius.circular(ZRadius.lg),
        border: Border.all(color: c.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.info_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: ZSpace.sm),
          Expanded(
            child: Text(
              failureText(context.strings, error),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(context.strings.retry)),
        ],
      ),
    );
  }
}
