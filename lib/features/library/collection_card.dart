import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../common/playlist_sheet.dart';

/// Pictures of up to four videos in one. A single one takes all the room.
class CollectionCover extends StatelessWidget {
  const CollectionCover({super.key, required this.covers});

  final List<String> covers;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    Widget cell(int i) => Expanded(
      child: i < covers.length ? ZNetworkImage(url: covers[i]) : ColoredBox(color: c.surfaceAlt),
    );
    Widget pair(int i) => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: <Widget>[cell(i), cell(i + 1)],
      ),
    );
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: switch (covers.length) {
        0 => ColoredBox(
          color: c.surfaceAlt,
          child: Icon(Icons.playlist_play_rounded, color: c.textMuted, size: 36),
        ),
        1 => ZNetworkImage(url: covers.single),
        _ => Column(spacing: 2, children: <Widget>[pair(0), pair(2)]),
      },
    );
  }
}

class CollectionCard extends StatelessWidget {
  const CollectionCard({super.key, required this.collection, required this.onTap});

  final LocalPlaylist collection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(ZRadius.md),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(ZRadius.md),
              child: CollectionCover(covers: collection.covers),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(ZSpace.xs, ZSpace.sm, ZSpace.xs, ZSpace.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      playlistTitle(strings, collection),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                  ),
                  const SizedBox(width: ZSpace.sm),
                  Text(
                    videoCountLabel(strings, collection.itemCount),
                    style: text.bodySmall?.copyWith(color: c.textMuted),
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
