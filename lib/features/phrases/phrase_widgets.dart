import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/phrases/captions.dart';
import '../../data/phrases/phrase_library.dart';
import '../../data/phrases/phrase_store.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../../playback/player_controller.dart';

/// One place where the words are said: the time, and the words marked.
class PhraseRow extends StatelessWidget {
  const PhraseRow({super.key, required this.hit, required this.onTap});

  final CaptionHit hit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final TextTheme text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: ZSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(formatClock(hit.start), style: text.labelLarge?.copyWith(color: c.accentStrong)),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: <InlineSpan>[
                    TextSpan(text: hit.text.substring(0, hit.from)),
                    TextSpan(
                      text: hit.text.substring(hit.from, hit.to),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: c.text,
                        backgroundColor: c.accentStrong.withValues(alpha: 0.3),
                      ),
                    ),
                    TextSpan(text: hit.text.substring(hit.to)),
                  ],
                ),
                style: text.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Finds words in the video that is open.
Future<void> showVideoPhrases(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (BuildContext _) => const _VideoPhrases(),
);

class _VideoPhrases extends ConsumerStatefulWidget {
  const _VideoPhrases();

  @override
  ConsumerState<_VideoPhrases> createState() => _VideoPhrasesState();
}

class _VideoPhrasesState extends ConsumerState<_VideoPhrases> {
  late final Future<List<Caption>?> _captions = ref.read(phraseLibraryProvider).ofOpenVideo();
  String _phrase = '';

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    Widget message(IconData icon, String title) => SingleChildScrollView(child: ZEmptyState(icon: icon, title: title));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: FutureBuilder<List<Caption>?>(
          future: _captions,
          builder: (BuildContext context, AsyncSnapshot<List<Caption>?> loaded) {
            if (loaded.hasError) return ZErrorView(error: loaded.error!);
            if (loaded.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final List<Caption>? captions = loaded.data;
            if (captions == null) return message(Icons.subtitles_off_outlined, strings.phraseNoSubtitles);
            final List<CaptionHit> hits = findPhrase(captions, _phrase);
            return Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
                  child: TextField(
                    key: const ValueKey<String>('phrase-in-video'),
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: strings.phraseInVideo,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    ),
                    onChanged: (String v) => setState(() => _phrase = v),
                  ),
                ),
                Expanded(
                  child: hits.isEmpty && _phrase.trim().isNotEmpty
                      ? message(Icons.search_off_rounded, strings.phraseNothing)
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
                          itemCount: hits.length,
                          itemBuilder: (BuildContext context, int i) => PhraseRow(
                            hit: hits[i],
                            onTap: () {
                              final PlaybackController player = ref.read(playbackControllerProvider);
                              Navigator.pop(context);
                              unawaited(player.seek(hits[i].start));
                            },
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Finds words in everything that was watched or saved.
class PhrasesScreen extends ConsumerStatefulWidget {
  const PhrasesScreen({super.key});

  @override
  ConsumerState<PhrasesScreen> createState() => _PhrasesScreenState();
}

class _PhrasesScreenState extends ConsumerState<PhrasesScreen> {
  late final PhraseLibrary _phrases = ref.read(phraseLibraryProvider)..addListener(_count);
  final TextEditingController _controller = TextEditingController();
  Timer? _typing;
  int _turn = 0;
  List<(Video, List<CaptionHit>)>? _found;
  Object? _error;
  ({int have, int missing})? _state;

  @override
  void initState() {
    super.initState();
    unawaited(_count());
  }

  @override
  void dispose() {
    _phrases.removeListener(_count);
    _typing?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _count() async {
    try {
      final int have = await _phrases.count();
      final int missing = (await _phrases.missing()).length;
      if (mounted) setState(() => _state = (have: have, missing: missing));
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _onChanged(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 250), () => unawaited(_search()));
  }

  Future<void> _search() async {
    _typing?.cancel();
    final int turn = ++_turn;
    final String phrase = _controller.text;
    if (phrase.trim().isEmpty) {
      setState(() => _found = null);
      return;
    }
    try {
      final List<PhraseResult> results = await _phrases.search(phrase);
      final List<(Video, List<CaptionHit>)> found = <(Video, List<CaptionHit>)>[
        for (final PhraseResult r in results)
          (
            await ref.read(databaseProvider).videos.get(r.videoId) ??
                Video(id: r.videoId, title: r.videoId, channelId: '', channelTitle: ''),
            r.hits,
          ),
      ];
      if (!mounted || turn != _turn) return;
      setState(() {
        _found = found;
        _error = null;
      });
    } catch (error) {
      if (mounted && turn == _turn) setState(() => _error = error);
    }
  }

  Future<void> _open(Video video, Duration at) async {
    final PlaybackController player = ref.read(playbackControllerProvider);
    if (player.videoId == video.id && !player.snapshot.hasError) {
      await player.seek(at);
      await player.play();
    } else {
      await ref.read(videoOpenerProvider).open(video.id, play: true, startAt: at);
    }
    if (mounted) unawaited(context.push('/watch/${video.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    final List<(Video, List<CaptionHit>)>? found = _found;
    final ({int have, int missing})? state = _state;
    final ({int all, int done})? filling = _phrases.filling;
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
          onPressed: () => context.canPop() ? context.pop() : context.go('/search'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(strings.phraseSearch),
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
                    TextField(
                      key: const ValueKey<String>('phrase'),
                      controller: _controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: strings.phraseHint,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      ),
                      onChanged: _onChanged,
                      onSubmitted: (_) => unawaited(_search()),
                    ),
                    const SizedBox(height: ZSpace.sm),
                    Text(strings.phraseAbout, style: text.bodySmall?.copyWith(color: c.textMuted)),
                    if (state != null) ...<Widget>[
                      const SizedBox(height: ZSpace.sm),
                      Text(
                        strings.phraseCollected(strings.number(state.have), strings.number(state.have + state.missing)),
                        style: text.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ],
                    if (filling != null) ...<Widget>[
                      const SizedBox(height: ZSpace.sm),
                      LinearProgressIndicator(value: filling.all == 0 ? null : filling.done / filling.all),
                      const SizedBox(height: ZSpace.xs),
                      TextButton(onPressed: _phrases.stopFilling, child: Text(strings.cancel)),
                    ] else if ((state?.missing ?? 0) > 0) ...<Widget>[
                      const SizedBox(height: ZSpace.sm),
                      OutlinedButton.icon(
                        key: const ValueKey<String>('phrase-collect'),
                        onPressed: () => unawaited(_phrases.fill()),
                        icon: const Icon(Icons.subtitles_outlined, size: 18),
                        label: Text(strings.phraseCollect),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (_error != null)
            SliverToBoxAdapter(child: SizedBox(height: 320, child: ZErrorView(error: _error!, onRetry: _search)))
          else if (found != null && found.isEmpty)
            SliverToBoxAdapter(child: ZEmptyState(icon: Icons.search_off_rounded, title: strings.phraseNothing))
          else if (found != null)
            SliverList.builder(
              itemCount: found.length,
              itemBuilder: (BuildContext context, int i) {
                final (Video video, List<CaptionHit> hits) = found[i];
                return narrow(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.lg),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: MediaQuery.sizeOf(context).width < 480 ? 96 : 140,
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ZNetworkImage(
                              url: video.thumbnailUrl,
                              borderRadius: BorderRadius.circular(ZRadius.sm),
                            ),
                          ),
                        ),
                        const SizedBox(width: ZSpace.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm),
                                child: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleSmall),
                              ),
                              for (final CaptionHit hit in hits)
                                PhraseRow(hit: hit, onTap: () => unawaited(_open(video, hit.start))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: ZSpace.xxl)),
        ],
      ),
    );
  }
}
