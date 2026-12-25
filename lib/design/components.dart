import 'dart:ui' show PointerDeviceKind;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:material_ui/material_ui.dart';

import '../core/failures.dart';
import '../core/formatters.dart';
import '../core/l10n/app_strings.dart';
import '../data/youtube/models.dart';
import 'logo_paths.dart';
import 'tokens.dart';
import 'zetti_portrait.dart';

class ZNetworkImage extends StatelessWidget {
  const ZNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.sharperUrl,
    this.cacheWidth = 640,
  });

  final String url;

  /// A larger picture that may not exist; [url] takes its place then.
  final String? sharperUrl;
  final int cacheWidth;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final Widget placeholder = ColoredBox(color: c.surfaceAlt);
    final Widget errorBox = ColoredBox(
      color: c.surfaceAlt,
      child: Center(child: Icon(Icons.image_outlined, size: 22, color: c.textMuted)),
    );
    final Widget image = url.trim().isEmpty
        ? errorBox
        : CachedNetworkImage(
            imageUrl: sharperUrl ?? url,
            fit: fit,
            fadeInDuration: const Duration(milliseconds: 160),
            fadeOutDuration: Duration.zero,
            memCacheWidth: cacheWidth,
            placeholder: (BuildContext context, String url) => placeholder,
            errorWidget: (BuildContext context, String _, Object _) =>
                sharperUrl == null ? errorBox : ZNetworkImage(url: url, fit: fit, cacheWidth: cacheWidth),
          );
    if (borderRadius == null) return image;
    return ClipRRect(borderRadius: borderRadius!, child: image);
  }
}

/// A round channel picture. Without a picture it shows the first letter of the
/// name, so imported channels do not look broken.
class ZAvatar extends StatelessWidget {
  const ZAvatar({super.key, required this.url, required this.name, required this.size});

  final String url;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final String clean = name.trim();
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: url.trim().isNotEmpty
            ? ZNetworkImage(url: url)
            : ColoredBox(
                color: c.surfaceAlt,
                child: Center(
                  child: clean.isEmpty
                      ? Icon(Icons.person_outline_rounded, size: size * 0.5, color: c.textMuted)
                      : Text(
                          clean.characters.first.toUpperCase(),
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontSize: size * 0.42,
                            fontWeight: FontWeight.w700,
                            color: c.textSecondary,
                          ),
                        ),
                ),
              ),
      ),
    );
  }
}

class ZShimmer extends StatefulWidget {
  const ZShimmer({super.key, this.borderRadius = ZRadius.md, this.width, this.height});

  final double borderRadius;
  final double? width;
  final double? height;

  @override
  State<ZShimmer> createState() => _ZShimmerState();
}

class _ZShimmerState extends State<ZShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(-1 + _controller.value * 2, 0),
              end: Alignment(1 + _controller.value * 2, 0),
              colors: <Color>[c.skeletonBase, c.skeletonHighlight, c.skeletonBase],
            ),
          ),
        );
      },
    );
  }
}

/// Hears that somebody is about to open a video: the mouse rests on it, or a
/// finger is down on it.
class ZVideoIntent extends InheritedWidget {
  const ZVideoIntent({super.key, required this.onIntent, required this.onEnd, required super.child});

  /// [started] videos go on from where they were left.
  final void Function(Video video, {required bool touch, required bool started}) onIntent;
  final VoidCallback onEnd;

  static ZVideoIntent? of(BuildContext context) => context.getInheritedWidgetOfExactType<ZVideoIntent>();

  @override
  bool updateShouldNotify(ZVideoIntent old) => false;
}

class ZVideoCard extends StatefulWidget {
  const ZVideoCard({
    super.key,
    required this.video,
    required this.onTap,
    this.onMore,
    this.progress,
    this.compact = false,
    this.downloaded = false,
  });

  final Video video;
  final VoidCallback onTap;
  final VoidCallback? onMore;
  final double? progress;
  final bool compact;
  final bool downloaded;

  @override
  State<ZVideoCard> createState() => _ZVideoCardState();
}

class _ZVideoCardState extends State<ZVideoCard> {
  bool _hovering = false;

  void _intend({required bool touch}) =>
      ZVideoIntent.of(context)?.onIntent(widget.video, touch: touch, started: (widget.progress ?? 0) > 0);

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final Video video = widget.video;
    final String meta = <String>[
      if (video.viewCount != null) viewLabel(strings, video.viewCount),
      if (video.publishedAt != null) relativeTime(strings, video.publishedAt),
    ].join(', ');

    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovering = true);
        _intend(touch: false);
      },
      onExit: (_) {
        setState(() => _hovering = false);
        ZVideoIntent.of(context)?.onEnd();
      },
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (TapDownDetails details) {
          if (details.kind == PointerDeviceKind.touch) _intend(touch: true);
        },
        onTapCancel: () => ZVideoIntent.of(context)?.onEnd(),
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.lg),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ZNetworkImage(url: video.thumbnailUrl),
                    ZPlayHint(shown: _hovering),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: ZVideoBadges(video: video, downloaded: widget.downloaded),
                    ),
                    if (widget.progress != null && widget.progress! > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: widget.progress!.clamp(0.0, 1.0),
                          minHeight: 5,
                          backgroundColor: Colors.white24,
                          valueColor: AlwaysStoppedAnimation<Color>(ZScheme.dark.watched),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ZSpace.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        video.title.isEmpty ? strings.video : video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15.5, height: 1.3),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        video.channelTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                if (widget.onMore != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: IconButton(
                      onPressed: widget.onMore,
                      tooltip: strings.more,
                      iconSize: 18,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.more_vert_rounded),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A play button over a picture under the mouse.
class ZPlayHint extends StatelessWidget {
  const ZPlayHint({super.key, required this.shown, this.size = 44});

  final bool shown;
  final double size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : ZMotion.fast,
      child: ColoredBox(
        color: const Color(0x52000000),
        child: Center(
          child: CustomPaint(size: Size(size * 0.9, size), painter: const _PlayPainter()),
        ),
      ),
    ),
  );
}

class _PlayPainter extends CustomPainter {
  const _PlayPainter();

  static final Path _shape = zentroPlayPath();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / 100);
    canvas.drawPath(_shape, Paint()..color = ZBrand.snow);
  }

  @override
  bool shouldRepaint(_PlayPainter old) => false;
}

/// Everything worth knowing before pressing play, in one corner: saved on this
/// device, live, or how long it is.
class ZVideoBadges extends StatelessWidget {
  const ZVideoBadges({super.key, required this.video, this.downloaded = false});

  final Video video;
  final bool downloaded;

  static const Color _shade = Color(0xE6000000);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: ZSpace.xxs,
    children: <Widget>[
      if (downloaded)
        Tooltip(
          message: context.strings.offlineBadge,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
            decoration: BoxDecoration(color: _shade, borderRadius: BorderRadius.circular(ZRadius.xs)),
            child: const Icon(Icons.download_done_rounded, size: 13, color: Colors.white),
          ),
        ),
      if (video.isLive)
        _Badge(
          text: context.strings.live,
          background: const Color(0xFFCF3049),
          foreground: Colors.white,
        )
      else if (video.duration > Duration.zero)
        _Badge(text: formatDuration(video.duration), background: _shade, foreground: Colors.white),
    ],
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.background, required this.foreground});

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(ZRadius.xs),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          height: 1.25,
        ),
      ),
    );
  }
}

/// Vertical space reserved under a video thumbnail for the two-line title
/// and the lines for the channel and the numbers. Grows with the accessibility text scale so large
/// text cannot overflow the fixed-extent grid cells.
double videoCardTextAllowance(BuildContext context) {
  final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  // +6px absorbs real font ascent/descent beyond the nominal line heights.
  final double needed = ZSpace.sm + 4 + (15.5 * 1.3 * 2 + 13 * 1.45 * 2) * scale + 6;
  return needed > 96 ? needed : 96;
}

int videoGridColumns(double width) => width >= 1560
    ? 5
    : width >= 1000
    ? 4
    : width >= 760
    ? 3
    : width >= 520
    ? 2
    : 1;

/// Columns and card height for a grid of videos in [width].
SliverGridDelegate videoGridDelegate(BuildContext context, double width) {
  final int columns = videoGridColumns(width);
  const double spacing = ZSpace.md;
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    crossAxisSpacing: spacing,
    mainAxisSpacing: ZSpace.lg,
    mainAxisExtent: (width - spacing * (columns - 1)) / columns * 9 / 16 + videoCardTextAllowance(context),
  );
}

class SliverVideoGrid extends StatelessWidget {
  const SliverVideoGrid({
    super.key,
    required this.videos,
    required this.onTap,
    this.onMore,
    this.progressFor,
    this.onIncomplete,
    this.downloadedIds = const <String>{},
    this.padding = const EdgeInsets.symmetric(horizontal: ZSpace.lg),
  });

  final List<Video> videos;
  final ValueChanged<Video> onTap;
  final ValueChanged<Video>? onMore;
  final double Function(Video video)? progressFor;

  /// Called for a video that is on screen without a title.
  final ValueChanged<Video>? onIncomplete;
  final Set<String> downloadedIds;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (BuildContext context, SliverConstraints constraints) {
        return SliverPadding(
          padding: padding,
          sliver: SliverGrid(
            gridDelegate: videoGridDelegate(context, constraints.crossAxisExtent - padding.horizontal),
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int index) {
                final Video video = videos[index];
                if (video.title.isEmpty) onIncomplete?.call(video);
                return ZVideoCard(
                  video: video,
                  onTap: () => onTap(video),
                  onMore: onMore == null ? null : () => onMore!(video),
                  progress: progressFor?.call(video),
                  downloaded: downloadedIds.contains(video.id),
                );
              },
              childCount: videos.length,
            ),
          ),
        );
      },
    );
  }
}

class ZChannelCard extends StatelessWidget {
  const ZChannelCard({
    super.key,
    required this.channel,
    required this.onTap,
    this.trailing,
  });

  final Channel channel;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final String subscribers = subscriberLabel(
      context.strings,
      count: channel.subscriberCount,
      hidden: channel.hiddenSubscriberCount,
    );
    final String meta = <String>[
      if (channel.handle.isNotEmpty) channel.handle,
      if (subscribers.isNotEmpty) subscribers,
    ].join(', ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.lg),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: ZSpace.sm),
        child: Row(
          children: <Widget>[
            ZAvatar(url: channel.avatarUrl, name: channel.title, size: 56),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    channel.title.isEmpty ? context.strings.unknownChannel : channel.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (meta.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class ZRemotePlaylistCard extends StatelessWidget {
  const ZRemotePlaylistCard({
    super.key,
    required this.playlist,
    required this.onTap,
  });

  final Playlist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZRadius.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(ZRadius.md),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ZNetworkImage(url: playlist.thumbnailUrl),
                  const DecoratedBox(decoration: BoxDecoration(color: Color(0x55000000))),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.playlist_play_rounded, color: Colors.white, size: 36),
                        if (playlist.itemCount != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            videoCountLabel(context.strings, playlist.itemCount),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: ZSpace.sm),
          Text(
            playlist.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (playlist.channelTitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              playlist.channelTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class ZEmptyState extends StatelessWidget {
  const ZEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ZSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox.square(
              dimension: 124,
              child: Stack(
                children: <Widget>[
                  ClipOval(
                    child: ColoredBox(
                      color: c.accent,
                      child: const SizedBox.square(
                        dimension: 116,
                        child: OverflowBox(
                          maxWidth: 164,
                          maxHeight: 164,
                          alignment: Alignment.topCenter,
                          child: ZettiPortrait(width: 164),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: c.surfaceAlt,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.bg, width: 3),
                      ),
                      child: Icon(icon, color: c.accentStrong, size: 20),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: ZSpace.md),
            Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            if (message != null) ...<Widget>[
              const SizedBox(height: ZSpace.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: ZSpace.md),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

class ZErrorView extends StatelessWidget {
  const ZErrorView({
    super.key,
    required this.error,
    this.onRetry,
    this.secondaryLabel,
    this.onSecondary,
  });

  final Object error;
  final VoidCallback? onRetry;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final String message = failureText(strings, error);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(ZSpace.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.error_outline_rounded,
                size: 34,
                color: ZScheme.of(context).warning,
              ),
              const SizedBox(height: ZSpace.md),
              Text(
                strings.errorTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: ZSpace.xs),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: ZScheme.of(context).textSecondary,
                ),
              ),
              const SizedBox(height: ZSpace.lg),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (onRetry != null)
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(strings.retry),
                    ),
                  if (secondaryLabel != null && onSecondary != null) ...<Widget>[
                    if (onRetry != null) const SizedBox(width: ZSpace.sm),
                    OutlinedButton(onPressed: onSecondary, child: Text(secondaryLabel!)),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ZSectionHeader extends StatelessWidget {
  const ZSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.lg, ZSpace.lg, ZSpace.sm),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    // Large text on a phone: side by side, the title would break inside a word.
    final bool stacked =
        trailing != null &&
        MediaQuery.sizeOf(context).width < 600 &&
        MediaQuery.textScalerOf(context).scale(10) > 12;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
                if (stacked) ?trailing,
              ],
            ),
          ),
          if (!stacked) ?trailing,
        ],
      ),
    );
  }
}

class ZPageTitle extends StatelessWidget {
  const ZPageTitle({super.key, required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.lg, ZSpace.lg, ZSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: Theme.of(context).textTheme.headlineMedium),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
