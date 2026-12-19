import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:material_ui/material_ui.dart';

import '../core/failures.dart';
import '../core/formatters.dart';
import '../core/l10n/app_strings.dart';
import '../data/youtube/models.dart';
import 'tokens.dart';

class ZNetworkImage extends StatelessWidget {
  const ZNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  final String url;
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
            imageUrl: url,
            fit: fit,
            fadeInDuration: const Duration(milliseconds: 160),
            fadeOutDuration: Duration.zero,
            memCacheWidth: 640,
            placeholder: (BuildContext context, String url) => placeholder,
            errorWidget: (BuildContext context, String url, Object _) => errorBox,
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

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final Video video = widget.video;
    final String meta = <String>[
      if (video.channelTitle.isNotEmpty) video.channelTitle,
      if (video.viewCount != null) viewLabel(strings, video.viewCount),
      if (video.publishedAt != null) relativeTime(strings, video.publishedAt),
    ].join('  ·  ');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.md),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    ZNetworkImage(url: video.thumbnailUrl),
                    if (_hovering)
                      Center(
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xCC000000),
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                        ),
                      ),
                    if (video.isLive)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: _Badge(
                          text: strings.live,
                          background: c.danger,
                          foreground: Colors.white,
                        ),
                      ),
                    if (video.duration > Duration.zero && !video.isLive)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: _Badge(
                          text: formatDuration(video.duration),
                          background: const Color(0xCC000000),
                          foreground: Colors.white,
                        ),
                      ),
                    if (widget.downloaded)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xCC000000),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(Icons.download_done_rounded, size: 11, color: Colors.white),
                              const SizedBox(width: 3),
                              Text(
                                strings.offlineBadge,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (widget.progress != null && widget.progress! > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: widget.progress!.clamp(0.0, 1.0),
                          minHeight: 3,
                          backgroundColor: Colors.white24,
                          valueColor: AlwaysStoppedAnimation<Color>(c.accent),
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
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(height: 1.35),
                      ),
                      const SizedBox(height: 4),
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
                      icon: const Icon(Icons.more_horiz_rounded),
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
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1.2,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Vertical space reserved under a video thumbnail for the two-line title
/// and one-line meta row. Grows with the accessibility text scale so large
/// text cannot overflow the fixed-extent grid cells.
double videoCardTextAllowance(BuildContext context) {
  final double scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  // +6px absorbs real font ascent/descent beyond the nominal line heights.
  final double needed = ZSpace.sm + 4 + (14 * 1.35 * 2 + 12.5 * 1.45) * scale + 6;
  return needed > 84 ? needed : 84;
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
        final double width = constraints.crossAxisExtent - padding.horizontal;
        final int columns = width >= 1320
            ? 4
            : width >= 980
            ? 3
            : width >= 620
            ? 2
            : 1;
        final double spacing = columns == 1 ? 0 : ZSpace.md;
        final double cardWidth = (width - spacing * (columns - 1)) / columns;
        final double cardHeight = cardWidth * 9 / 16 + videoCardTextAllowance(context);
        return SliverPadding(
          padding: padding,
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: ZSpace.lg,
              mainAxisExtent: cardHeight,
            ),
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
    ].join('  ·  ');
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
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: c.surfaceAlt,
                shape: BoxShape.circle,
                border: Border.all(color: c.border),
              ),
              child: Icon(icon, color: c.textMuted, size: 28),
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
