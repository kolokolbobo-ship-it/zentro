import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';

/// One video in a list: history and playlists.
class VideoListRow extends StatelessWidget {
  const VideoListRow({
    super.key,
    required this.video,
    required this.onTap,
    required this.onMore,
    this.index,
    this.progress = 0,
    this.note,
    this.onRemove,
    this.removeTooltip,
  });

  final Video video;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final int? index;
  final double progress;

  /// Shown after the channel name; the video's length when absent.
  final String? note;
  final VoidCallback? onRemove;
  final String? removeTooltip;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final bool narrow = MediaQuery.sizeOf(context).width < 480;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: ZSpace.lg, vertical: ZSpace.sm),
        child: Row(
          children: <Widget>[
            if (index != null && !narrow)
              SizedBox(
                width: 36,
                child: Text(
                  '$index',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                ),
              ),
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.sm),
              child: SizedBox(
                width: narrow ? 112 : 140,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ZNetworkImage(url: video.thumbnailUrl),
                      if (progress > 0)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: LinearProgressIndicator(
                            value: progress.clamp(0, 1).toDouble(),
                            minHeight: 3,
                            backgroundColor: Colors.black26,
                            valueColor: AlwaysStoppedAnimation<Color>(ZScheme.dark.watched),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(width: narrow ? ZSpace.sm : ZSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    video.title.isEmpty ? strings.video : video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    <String>[
                      if (video.channelTitle.isNotEmpty) video.channelTitle,
                      if (note != null)
                        note!
                      else if (video.duration > Duration.zero)
                        formatDuration(video.duration),
                    ].join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                  ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: removeTooltip,
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            IconButton(
              tooltip: strings.more,
              visualDensity: VisualDensity.compact,
              onPressed: onMore,
              icon: const Icon(Icons.more_vert_rounded, size: 19),
            ),
          ],
        ),
      ),
    );
  }
}
