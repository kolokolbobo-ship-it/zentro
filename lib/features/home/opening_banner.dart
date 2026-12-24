import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';

/// One thing Zentro offers to start with.
@immutable
class OpeningSlide {
  const OpeningSlide({
    required this.title,
    required this.text,
    required this.more,
    required this.action,
    required this.onPlay,
    this.video,
  });

  final String title;
  final String text;

  /// Takes the place of [text] when asked for.
  final String more;
  final String action;
  final VoidCallback onPlay;

  /// Without one the night over the city is shown.
  final Video? video;
}

/// The wide picture at the top of the home page. It is dark in both themes and
/// never moves on by itself.
class OpeningBanner extends StatefulWidget {
  const OpeningBanner({super.key, required this.slides, required this.narrow});

  final List<OpeningSlide> slides;
  final bool narrow;

  @override
  State<OpeningBanner> createState() => _OpeningBannerState();
}

class _OpeningBannerState extends State<OpeningBanner> {
  static const Color _night = Color(0xFF05010D);
  static const double _phonePicture = 236;

  int _at = 0;
  bool _more = false;

  void _show(int index) => setState(() {
    _at = index % widget.slides.length;
    _more = false;
  });

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final bool narrow = widget.narrow;
    // The list can get shorter while the page is open.
    final int at = _at.clamp(0, widget.slides.length - 1);
    final OpeningSlide slide = widget.slides[at];
    final bool several = widget.slides.length > 1;
    final Widget controls = _Controls(count: widget.slides.length, at: at, spread: narrow, onShow: _show);

    final Widget words = Padding(
      padding: narrow
          ? const EdgeInsets.fromLTRB(18, _phonePicture - 40, 18, 12)
          : const EdgeInsets.fromLTRB(36, 48, 36, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              slide.title,
              maxLines: narrow ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: zText(size: narrow ? 30 : 44, weight: 800, height: 1.08, spacing: narrow ? -0.9 : -1.5, color: Colors.white),
            ),
          ),
          SizedBox(height: narrow ? ZSpace.xs : ZSpace.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _more ? slide.more : slide.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: zText(size: narrow ? 15 : 16.5, height: 1.4, color: const Color(0xFFDDD2FA)),
              ),
            ),
          ),
          SizedBox(height: narrow ? ZSpace.md : 20),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: FilledButton.icon(
                  key: const ValueKey<String>('opening-play'),
                  onPressed: slide.onPlay,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1A0B40),
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.fromLTRB(18, 8, 22, 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.lg)),
                    textStyle: zText(size: 15.5, weight: 600),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 24),
                  label: Text(slide.action, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: ZSpace.xs),
              IconButton(
                key: const ValueKey<String>('opening-more'),
                tooltip: strings.details,
                isSelected: _more,
                onPressed: () => setState(() => _more = !_more),
                style: IconButton.styleFrom(
                  backgroundColor: _more ? const Color(0xFF4A2A9C) : const Color(0xFF2A1658),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.square(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.lg)),
                ),
                icon: const Icon(Icons.info_outline_rounded, size: 22),
              ),
            ],
          ),
          if (narrow && several) Padding(padding: const EdgeInsets.only(top: ZSpace.sm), child: controls),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(ZRadius.xl),
      child: ColoredBox(
        color: _night,
        child: GestureDetector(
          onHorizontalDragEnd: !several
              ? null
              : (DragEndDetails details) {
                  final double speed = details.primaryVelocity ?? 0;
                  if (speed.abs() > 200) _show(at + (speed < 0 ? 1 : -1));
                },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: narrow ? 440 : 348),
            child: Stack(
              alignment: AlignmentDirectional.bottomStart,
              children: <Widget>[
                Positioned.fill(
                  bottom: narrow ? null : 0,
                  child: SizedBox(
                    height: narrow ? _phonePicture : null,
                    child: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : ZMotion.slow,
                      child: _Picture(key: ValueKey<String>(slide.video?.id ?? ''), video: slide.video, narrow: narrow),
                    ),
                  ),
                ),
                words,
                if (!narrow && several) Positioned(right: 20, bottom: 20, child: controls),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({super.key, required this.video, required this.narrow});

  final Video? video;
  final bool narrow;

  /// Not every video has a picture this large; the usual one takes its place.
  static String? _sharper(Video video) =>
      RegExp(r'^[\w-]{11}$').hasMatch(video.id) && video.thumbnailUrl.contains('ytimg.com')
      ? 'https://i.ytimg.com/vi/${video.id}/maxresdefault.jpg'
      : null;

  @override
  Widget build(BuildContext context) {
    final Video? video = this.video;
    if (video == null) {
      return SizedBox.expand(
        child: Image.asset('assets/branding/night.webp', fit: BoxFit.cover, alignment: Alignment.bottomRight),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: narrow ? 1 : 0.66,
        heightFactor: 1,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ZNetworkImage(url: video.thumbnailUrl, sharperUrl: _sharper(video), cacheWidth: 1280),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: narrow ? Alignment.bottomCenter : Alignment.centerLeft,
                  end: narrow ? Alignment.topCenter : Alignment.centerRight,
                  colors: const <Color>[_OpeningBannerState._night, Color(0x9905010D), Color(0x0005010D)],
                  stops: const <double>[0, 0.35, 0.8],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.count, required this.at, required this.spread, required this.onShow});

  final int count;
  final int at;
  final bool spread;
  final ValueChanged<int> onShow;

  @override
  Widget build(BuildContext context) {
    Widget arrow(IconData icon, String tooltip, int to) => IconButton(
      tooltip: tooltip,
      onPressed: () => onShow(to),
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xFF1B0D3E),
        foregroundColor: Colors.white,
        minimumSize: const Size.square(44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZRadius.md)),
      ),
      icon: Icon(icon, size: 24),
    );
    return Row(
      mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
      children: <Widget>[
        Semantics(
          label: '${at + 1} / $count',
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (int i = 0; i < count; i++)
                AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : ZMotion.normal,
                  curve: ZMotion.emphasized,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  width: i == at ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == at ? Colors.white : const Color(0xFFA48FD8),
                    borderRadius: BorderRadius.circular(ZRadius.pill),
                  ),
                ),
            ],
          ),
        ),
        if (spread) const Spacer() else const SizedBox(width: ZSpace.sm),
        arrow(Icons.chevron_left_rounded, context.strings.previousSlide, at + count - 1),
        const SizedBox(width: ZSpace.xs),
        arrow(Icons.chevron_right_rounded, context.strings.nextSlide, at + 1),
      ],
    );
  }
}
