import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/share_links.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../../playback/play_queue.dart';
import '../downloads/download_sheet.dart';
import 'playlist_sheet.dart';

/// Copies the Zentro link for [video] (not a third-party watch page).
Future<void> copyVideoLink(BuildContext context, Video video) async {
  await Clipboard.setData(ClipboardData(text: zentroVideoLink(video.id)));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.strings.linkCopied)),
    );
  }
}

/// Opens the platform share sheet with the Zentro link for [video].
Future<void> shareVideo(Video video) async {
  await SharePlus.instance.share(
    ShareParams(
      text: zentroVideoLink(video.id),
      subject: video.title,
    ),
  );
}

/// Zentro Share sheet: QR code for the stable video link, copy-to-clipboard
/// and the platform share sheet. The link embeds only the video id, so it
/// never expires with stream URLs.
Future<void> showShareVideoDialog({
  required BuildContext context,
  required Video video,
}) async {
  final String link = zentroVideoLink(video.id);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final ZScheme c = ZScheme.of(sheetContext);
      final AppStrings strings = sheetContext.strings;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                strings.shareVideo,
                style: Theme.of(sheetContext).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: ZSpace.xs),
              Text(
                video.title,
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: ZSpace.md),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(ZSpace.sm),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(ZRadius.md),
                  ),
                  child: QrImageView(
                    data: link,
                    version: QrVersions.auto,
                    size: 176,
                    semanticsLabel: strings.share,
                  ),
                ),
              ),
              const SizedBox(height: ZSpace.md),
              SelectableText(
                link,
                textAlign: TextAlign.center,
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(color: c.textMuted),
              ),
              const SizedBox(height: ZSpace.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        // The message shows under the sheet, so close it first.
                        Navigator.pop(sheetContext);
                        copyVideoLink(context, video);
                      },
                      icon: const Icon(Icons.link_rounded, size: 17),
                      label: Text(strings.copyLink),
                    ),
                  ),
                  const SizedBox(width: ZSpace.sm),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => shareVideo(video),
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: Text(strings.share),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: ZSpace.sm),
              Text(
                strings.shareVideoHint,
                textAlign: TextAlign.center,
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(color: c.textMuted),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Records a "not interested" signal locally and offers Undo.
Future<void> notInterestedVideo({
  required BuildContext context,
  required WidgetRef ref,
  required Video video,
}) async {
  final LibraryRepository library = ref.read(libraryRepositoryProvider);
  // The notifier outlives the screen, so Undo works after leaving it.
  final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
  await library.dismissVideo(video.id);
  feed.state++;
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(context.strings.notInterestedToast),
      persist: false,
      action: SnackBarAction(
        label: context.strings.undo,
        onPressed: () async {
          await library.undismissVideo(video.id);
          feed.state++;
        },
      ),
    ),
  );
}

/// Puts [video] into the play queue, right after the current one or last.
void queueVideo({required BuildContext context, required WidgetRef ref, required Video video, required bool next}) {
  final PlayQueue queue = ref.read(playQueueProvider);
  unawaited(next ? queue.playNext(video) : queue.add(video));
  ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
    SnackBar(
      content: Text(context.strings.queueAdded),
      persist: false,
      action: SnackBarAction(label: context.strings.undo, onPressed: () => unawaited(queue.remove(video.id))),
    ),
  );
}

Future<void> showVideoActions({
  required BuildContext context,
  required WidgetRef ref,
  required Video video,
}) async {
  final LibraryRepository library = ref.read(libraryRepositoryProvider);
  final StateController<int> feed = ref.read(recommendationsRevisionProvider.notifier);
  final bool liked = await library.isLiked(video.id);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) {
      final ZScheme c = ZScheme.of(sheetContext);
      final AppStrings strings = sheetContext.strings;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(ZSpace.sm, 0, ZSpace.sm, ZSpace.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.queue_play_next_rounded),
                title: Text(strings.queuePlayNext),
                onTap: () {
                  Navigator.pop(sheetContext);
                  queueVideo(context: context, ref: ref, video: video, next: true);
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_rounded),
                title: Text(strings.queueAdd),
                onTap: () {
                  Navigator.pop(sheetContext);
                  queueVideo(context: context, ref: ref, video: video, next: false);
                },
              ),
              ListTile(
                leading: Icon(
                  liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
                  color: liked ? c.accentStrong : null,
                ),
                title: Text(liked ? strings.liked : strings.like),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final bool now = await library.toggleLike(video);
                  feed.state++;
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(now ? strings.liked : strings.likeRemoved)),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: Text(strings.saveToPlaylist),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showSaveToPlaylistSheet(context: context, video: video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: Text(strings.download),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showDownloadSheet(context: context, ref: ref, video: video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: Text(strings.share),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showShareVideoDialog(context: context, video: video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: Text(strings.copyLink),
                onTap: () {
                  Navigator.pop(sheetContext);
                  copyVideoLink(context, video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(strings.notInterested),
                onTap: () {
                  Navigator.pop(sheetContext);
                  notInterestedVideo(context: context, ref: ref, video: video);
                },
              ),
              if (video.channelId.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: Text(strings.openChannel),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.push('/channel/${video.channelId}');
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}
