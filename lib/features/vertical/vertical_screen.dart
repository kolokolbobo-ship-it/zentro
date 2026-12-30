import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Page;

import '../../app/providers.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/settings/app_settings.dart';
import '../../data/vertical/vertical_feed.dart';
import '../../data/vertical/vertical_source.dart';
import '../../data/youtube/engine_data_source.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../playback/player_controller.dart';
import '../../playback/player_view.dart';
import '../../playback/source_manager.dart';
import '../../playback/vertical_players.dart';
import '../common/actions.dart';
import '../common/labels.dart';
import '../common/playlist_sheet.dart';
import '../video/playback_cards.dart';

final Provider<VerticalSource> verticalSourceProvider = Provider<VerticalSource>((Ref ref) => const EngineDataSource());

/// Makes the players of the feed; tests put others in their place.
final Provider<PlaybackController Function(SourceManager)> verticalPlayerProvider =
    Provider<PlaybackController Function(SourceManager)>(
      (Ref ref) => (SourceManager sources) => PlaybackController(
        sourceManager: sources,
        autoplay: false,
        audioLanguage: ref.read(settingsControllerProvider).spokenLanguage,
      )..maxLines = 1080,
    );

/// A source of its own: the main one gives up a video as soon as another is
/// asked for.
final Provider<SourceManager Function()> verticalSourcesProvider = Provider<SourceManager Function()>(
  (Ref ref) => () => SourceManager()..disabled = disabledSources(ref.read(settingsControllerProvider)),
);

/// Upright videos over the whole window, one after another.
class VerticalScreen extends ConsumerStatefulWidget {
  const VerticalScreen({super.key});

  @override
  ConsumerState<VerticalScreen> createState() => _VerticalScreenState();
}

class _VerticalScreenState extends ConsumerState<VerticalScreen> with WidgetsBindingObserver {
  final PageController _pages = PageController();
  late final VerticalPlayers _players;
  VerticalFeed? _feed;

  final List<Video> _videos = <Video>[];
  final Map<String, Page<Comment>> _comments = <String, Page<Comment>>{};
  int _index = 0;
  bool _loading = false;
  bool _ended = false;
  Object? _error;

  /// The video that is being made ready after the current one.
  String? _ahead;
  Timer? _settled;
  Timer? _break;
  bool _heldByLeaving = false;
  DateTime _lastTurn = DateTime(0);
  double _wheel = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final SourceManager sources = ref.read(verticalSourcesProvider)();
    final PlaybackController Function(SourceManager) create = ref.read(verticalPlayerProvider);
    _players = VerticalPlayers(
      create: () => create(sources),
      sources: sources,
      main: ref.read(playbackControllerProvider),
      sleep: ref.read(sleepTimerProvider),
      mayLoadAhead: _mayLoadAhead,
    )..addListener(_onPlayer);
    final int minutes = ref.read(settingsControllerProvider).verticalReminderMinutes;
    if (minutes > 0) _break = Timer(Duration(minutes: minutes), _suggestBreak);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_feed != null) return;
    final AppStrings strings = context.strings;
    _feed = VerticalFeed(
      source: ref.read(verticalSourceProvider),
      library: ref.read(libraryRepositoryProvider),
      store: ref.read(databaseProvider).settings,
      settings: ref.read(settingsControllerProvider),
      topicNames: <String, String>{for (final String id in topicIds) id: topicTitle(strings, id)},
    );
    unawaited(_more());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settled?.cancel();
    _break?.cancel();
    _players
      ..removeListener(_onPlayer)
      ..dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!isAndroid) return;
    if (state == AppLifecycleState.paused && (_players.current?.wantsToPlay ?? false)) {
      _heldByLeaving = true;
      unawaited(_players.hold());
    } else if (state == AppLifecycleState.resumed && _heldByLeaving) {
      _heldByLeaving = false;
      unawaited(_players.resume());
    }
  }

  bool _mayLoadAhead() {
    if (!mounted) return false;
    final AppSettings settings = ref.read(settingsControllerProvider);
    if (!settings.preload) return false;
    final List<ConnectivityResult> network =
        ref.read(connectivityProvider).valueOrNull ?? const <ConnectivityResult>[];
    final bool mobile = network.contains(ConnectivityResult.mobile) && !network.contains(ConnectivityResult.wifi);
    return !mobile || settings.verticalAheadOnMobile;
  }

  Video? get _video => _index < _videos.length ? _videos[_index] : null;

  Future<void> _more() async {
    if (_loading || _ended) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<Video> more = await _feed!.more();
      if (!mounted) return;
      final bool waiting = _video == null;
      setState(() {
        _videos.addAll(more);
        _ended = more.isEmpty;
        _loading = false;
      });
      if (waiting && _video != null) unawaited(_present());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _onPage(int index) {
    setState(() => _index = index);
    _settled?.cancel();
    unawaited(_players.current?.pause());
    unawaited(_present());
    if (index >= _videos.length - 4) unawaited(_more());
  }

  /// Plays the video on the screen, once its picture is known to be upright.
  Future<void> _present() async {
    final Video? video = _video;
    if (video == null) return;
    if (_players.holding(video.id) == null) {
      final bool? upright = await _players.isUpright(video.id);
      if (!mounted || _video?.id != video.id) return;
      if (upright == false) {
        setState(() => _videos.removeAt(_index));
        if (_index >= _videos.length - 4) unawaited(_more());
        return _present();
      }
    }
    unawaited(_feed!.seen(video.id));
    // Whoever only scrolls past does not cause more questions.
    _settled = Timer(const Duration(milliseconds: 600), () {
      unawaited(_describe(video.id));
      unawaited(_loadComments(video.id));
    });
    await _players.show(video.id);
  }

  /// The channel and the likes, which the lists do not tell.
  Future<void> _describe(String id) async {
    try {
      final Video full = await ref.read(catalogRepositoryProvider).video(id);
      final int at = _videos.indexWhere((Video v) => v.id == id);
      if (!mounted || at < 0) return;
      setState(() => _videos[at] = full.copyWith(thumbnailUrl: _videos[at].thumbnailUrl));
    } catch (_) {
      // It plays without them.
    }
  }

  Future<void> _loadComments(String id) async {
    if (_comments.containsKey(id)) return;
    try {
      final Page<Comment> page = await ref.read(verticalSourceProvider).comments(id);
      if (mounted) setState(() => _comments[id] = page);
    } catch (_) {
      // No comments, no button.
    }
  }

  void _onPlayer() {
    if (!mounted) return;
    setState(() {});
    // The next one waits until this one plays, so it never slows it down.
    if (_players.current?.snapshot.isPlaying ?? false) unawaited(_prepareNext());
  }

  Future<void> _prepareNext() async {
    while (mounted && _index + 1 < _videos.length) {
      final Video next = _videos[_index + 1];
      if (_ahead == next.id) return;
      _ahead = next.id;
      final bool? upright = await _players.isUpright(next.id);
      if (!mounted || _ahead != next.id) return;
      final int at = _videos.indexWhere((Video v) => v.id == next.id);
      if (upright == false && at > _index) {
        setState(() => _videos.removeAt(at));
        continue;
      }
      if (at == _index + 1) await _players.prepare(next.id);
      return;
    }
  }

  void _turn(int by) {
    final int to = _index + by;
    if (to < 0 || to >= _videos.length || !_pages.hasClients) return;
    final DateTime now = DateTime.now();
    if (now.difference(_lastTurn) < const Duration(milliseconds: 350)) return;
    _lastTurn = now;
    if (MediaQuery.disableAnimationsOf(context)) return _pages.jumpToPage(to);
    unawaited(_pages.animateToPage(to, duration: ZMotion.normal, curve: Curves.easeOutCubic));
  }

  /// One notch of the wheel is one video, and so is one stroke on a touchpad.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (PointerSignalEvent event) {
      final double delta = (event as PointerScrollEvent).scrollDelta.dy;
      if (delta.sign != _wheel.sign) _wheel = 0;
      _wheel += delta;
      if (_wheel.abs() < 40) return;
      _turn(_wheel > 0 ? 1 : -1);
      _wheel = 0;
    });
  }

  Future<void> _like(Video video) async {
    final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
    await ref.read(libraryRepositoryProvider).toggleLike(video);
    feed.state++;
  }

  Future<void> _suggestBreak() async {
    if (!mounted) return;
    final AppStrings strings = context.strings;
    await _players.hold();
    if (!mounted) return;
    final bool? leave = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(strings.breakTitle),
        content: Text(strings.breakText),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.breakStay)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.breakLeave)),
        ],
      ),
    );
    if (!mounted) return;
    leave ?? false ? _leave() : unawaited(_players.resume());
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/home');

  void _showSleep() => unawaited(
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(ZSpace.md, 0, ZSpace.md, ZSpace.md),
          child: SleepCard(),
        ),
      ),
    ),
  );

  void _showComments(String id) => unawaited(
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext _) => _CommentsSheet(
        first: _comments[id]!,
        load: (String token) => ref.read(verticalSourceProvider).comments(id, pageToken: token),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    // Always dark, like the picture around which it is.
    return Theme(
      data: Theme.of(context).copyWith(iconTheme: const IconThemeData(color: Colors.white)),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.arrowDown): () => _turn(1),
            const SingleActivator(LogicalKeyboardKey.pageDown): () => _turn(1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _turn(-1),
            const SingleActivator(LogicalKeyboardKey.pageUp): () => _turn(-1),
            const SingleActivator(LogicalKeyboardKey.space): () => unawaited(_players.toggle()),
            const SingleActivator(LogicalKeyboardKey.keyM): () => unawaited(_players.setMuted(!_players.muted)),
            const SingleActivator(LogicalKeyboardKey.escape): _leave,
          },
          child: Focus(
            autofocus: true,
            child: SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (_videos.isNotEmpty)
                    PageView.builder(
                      controller: _pages,
                      scrollDirection: Axis.vertical,
                      onPageChanged: _onPage,
                      itemCount: _videos.length,
                      itemBuilder: (BuildContext context, int i) => Listener(onPointerSignal: _onSignal, child: _page(i)),
                    )
                  else if (_error != null)
                    Center(child: ZErrorView(error: _error!, onRetry: () => unawaited(_more())))
                  else if (_ended)
                    Center(
                      child: ZEmptyState(
                        icon: Icons.check_circle_outline_rounded,
                        title: strings.verticalEnd,
                        message: strings.emptyFeedHint,
                      ),
                    )
                  else
                    const Center(child: CircularProgressIndicator()),
                  Positioned(
                    top: ZSpace.xs,
                    left: ZSpace.xs,
                    right: ZSpace.xs,
                    child: Row(
                      children: <Widget>[
                        _RoundButton(icon: Icons.arrow_back_rounded, label: strings.back, onTap: _leave),
                        const Spacer(),
                        _RoundButton(icon: Icons.bedtime_outlined, label: strings.sleepTimer, onTap: _showSleep),
                        const SizedBox(width: ZSpace.xs),
                        _RoundButton(
                          icon: _players.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                          label: _players.muted ? strings.unmute : strings.mute,
                          onTap: () => unawaited(_players.setMuted(!_players.muted)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(int i) {
    final Video video = _videos[i];
    final PlaybackController? player = _players.holding(video.id);
    return LayoutBuilder(
      key: ValueKey<String>('vertical-${video.id}'),
      builder: (BuildContext context, BoxConstraints box) {
        final double width = (box.maxHeight * 9 / 16).clamp(0, box.maxWidth).toDouble();
        final bool beside = box.maxWidth - width > 2 * 96;
        final Widget buttons = _Buttons(
          video: video,
          comments: _comments[video.id]?.items.isNotEmpty ?? false,
          onLike: () => unawaited(_like(video)),
          onComments: () => _showComments(video.id),
          onSave: () => unawaited(showSaveToPlaylistSheet(context: context, video: video)),
          onShare: () => unawaited(showShareVideoDialog(context: context, video: video)),
        );
        final Widget page = SizedBox(
          width: beside ? width : box.maxWidth,
          child: _Picture(
            video: video,
            player: player,
            current: i == _index,
            // Room for the buttons on the picture.
            textInset: beside ? ZSpace.md : 76,
            onTap: () => unawaited(_players.toggle()),
            onChannel: video.channelId.isEmpty
                ? null
                : () {
                    unawaited(_players.hold());
                    context.push('/channel/${video.channelId}');
                  },
            onRetry: () => unawaited(player?.retry()),
          ),
        );
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            page,
            Positioned(
              right: beside ? (box.maxWidth - width) / 2 - 84 : ZSpace.xs,
              bottom: beside ? ZSpace.lg : 56,
              child: buttons,
            ),
          ],
        );
      },
    );
  }
}

/// The video with what belongs to it at the bottom.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.video,
    required this.player,
    required this.current,
    required this.textInset,
    required this.onTap,
    required this.onChannel,
    required this.onRetry,
  });

  final Video video;
  final PlaybackController? player;
  final bool current;
  final double textInset;
  final VoidCallback onTap;
  final VoidCallback? onChannel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final PlaybackController? player = this.player;
    final PlaybackSnapshot? s = player?.snapshot;
    final bool started = s != null && s.duration > Duration.zero;
    const List<Shadow> shadow = <Shadow>[Shadow(blurRadius: 6, color: Colors.black)];
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (!started) ZNetworkImage(url: video.thumbnailUrl),
        if (player != null)
          Opacity(
            opacity: started ? 1 : 0,
            child: PlainPicture(player: player),
          ),
        Semantics(
          button: true,
          label: (s?.isPlaying ?? false) ? strings.pause : strings.play,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap),
        ),
        if (current && s != null && s.hasError)
          Center(
            child: FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(strings.retry),
            ),
          )
        else if (current && (s == null || s.isLoading))
          const Center(child: CircularProgressIndicator(color: Colors.white70))
        else if (current && !s!.isPlaying)
          const IgnorePointer(child: Center(child: Icon(Icons.play_arrow_rounded, size: 76, color: Colors.white70))),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Colors.transparent, Color(0xB3000000)],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(ZSpace.md, ZSpace.xl, ZSpace.md, ZSpace.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.only(right: textInset - ZSpace.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (video.channelTitle.isNotEmpty)
                          InkWell(
                            onTap: onChannel,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(
                                video.channelTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: zText(size: 14.5, weight: 600, color: Colors.white).copyWith(shadows: shadow),
                              ),
                            ),
                          ),
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: zText(size: 14, height: 1.35, color: Colors.white).copyWith(shadows: shadow),
                        ),
                      ],
                    ),
                  ),
                  if (started) _TimeBar(player: player!) else const SizedBox(height: 34),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How far the video is. A press or a stroke goes to that place.
class _TimeBar extends StatelessWidget {
  const _TimeBar({required this.player});

  final PlaybackController player;

  @override
  Widget build(BuildContext context) {
    final PlaybackSnapshot s = player.snapshot;
    void go(double x, double width) => unawaited(player.seek(s.duration * (x / width).clamp(0, 1).toDouble()));
    return Row(
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) => Semantics(
              slider: true,
              value: '${formatClock(s.position)} / ${formatClock(s.duration)}',
              child: GestureDetector(
                key: const ValueKey<String>('vertical-time'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (TapUpDetails d) => go(d.localPosition.dx, box.maxWidth),
                onHorizontalDragUpdate: (DragUpdateDetails d) => go(d.localPosition.dx, box.maxWidth),
                child: SizedBox(
                  height: 34,
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(ZRadius.pill),
                      child: LinearProgressIndicator(
                        value: s.progress,
                        minHeight: 4,
                        color: ZScheme.of(context).accentStrong,
                        backgroundColor: Colors.white30,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: ZSpace.sm),
        ExcludeSemantics(
          child: Text(
            '${formatClock(s.position)} / ${formatClock(s.duration)}',
            style: zText(size: 12, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

class _Buttons extends ConsumerWidget {
  const _Buttons({
    required this.video,
    required this.comments,
    required this.onLike,
    required this.onComments,
    required this.onSave,
    required this.onShare,
  });

  final Video video;
  final bool comments;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onSave;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final bool liked = ref.watch(isLikedProvider(video.id)).valueOrNull ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: ZSpace.sm,
      children: <Widget>[
        _RoundButton(
          icon: liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
          label: liked ? strings.liked : strings.like,
          selected: liked,
          onTap: onLike,
        ),
        if (comments) _RoundButton(icon: Icons.mode_comment_outlined, label: strings.comments, onTap: onComments),
        _RoundButton(icon: Icons.playlist_add_rounded, label: strings.saveToPlaylist, onTap: onSave),
        _RoundButton(icon: Icons.share_outlined, label: strings.share, onTap: onShare),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.selected = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    isSelected: selected,
    iconSize: 24,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    style: IconButton.styleFrom(
      backgroundColor: const Color(0x8C000000),
      foregroundColor: selected ? ZScheme.of(context).accentStrong : Colors.white,
    ),
    icon: Icon(icon),
  );
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({required this.first, required this.load});

  final Page<Comment> first;
  final Future<Page<Comment>> Function(String token) load;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  late final List<Comment> _items = <Comment>[...widget.first.items];
  late String? _next = widget.first.nextPageToken;
  bool _busy = false;

  Future<void> _more() async {
    final String? token = _next;
    if (token == null || _busy) return;
    setState(() => _busy = true);
    try {
      final Page<Comment> page = await widget.load(token);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _next = page.items.isEmpty ? null : page.nextPageToken;
      });
    } catch (_) {
      // The button stays for another try.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              child: Text(strings.comments, style: text.titleMedium),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(ZSpace.lg),
                itemCount: _items.length + (_next == null ? 0 : 1),
                itemBuilder: (BuildContext context, int i) {
                  if (i == _items.length) {
                    return Center(
                      child: TextButton(onPressed: _busy ? null : _more, child: Text(strings.loadMore)),
                    );
                  }
                  final Comment one = _items[i];
                  final String meta = <String>[
                    if (one.author.isNotEmpty) one.author,
                    if (one.publishedAt != null) relativeTime(strings, one.publishedAt),
                  ].join(', ');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: ZSpace.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ClipOval(child: SizedBox.square(dimension: 34, child: ZNetworkImage(url: one.avatarUrl))),
                        const SizedBox(width: ZSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(meta, style: text.bodySmall?.copyWith(color: c.textMuted)),
                              const SizedBox(height: 2),
                              Text(one.text, style: text.bodyMedium),
                              if ((one.likes ?? 0) > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Row(
                                    children: <Widget>[
                                      Icon(Icons.thumb_up_outlined, size: 13, color: c.textMuted),
                                      const SizedBox(width: 4),
                                      Text(strings.number(one.likes!), style: text.bodySmall?.copyWith(color: c.textMuted)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
