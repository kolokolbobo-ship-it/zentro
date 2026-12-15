import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/share_links.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../downloads/download_sheet.dart';

/// Copies the Zentro link for [video] (not a third-party watch page).
Future<void> copyVideoLink(BuildContext context, Video video) async {
  await Clipboard.setData(ClipboardData(text: zentroVideoLink(video.id)));
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Zentro link copied')),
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
    builder: (BuildContext sheetContext) {
      final ZScheme c = ZScheme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Share video',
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
                  child: QrImageView(data: link, version: QrVersions.auto, size: 176),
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
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: link));
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            const SnackBar(content: Text('Zentro link copied')),
                          );
                        }
                      },
                      icon: const Icon(Icons.link_rounded, size: 17),
                      label: const Text('Copy link'),
                    ),
                  ),
                  const SizedBox(width: ZSpace.sm),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => shareVideo(video),
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: ZSpace.sm),
              Text(
                'Anyone with this link or QR opens the video in Zentro.',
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
  final library = ref.read(libraryRepositoryProvider);
  final String? categoryId = video.categoryId;
  if (categoryId != null && categoryId.isNotEmpty) {
    await library.blockCategory(categoryId, '');
  } else {
    await library.dismissVideo(video.id);
  }
  ref.invalidate(recommendationsRevisionProvider);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        categoryId != null && categoryId.isNotEmpty
            ? 'Got it — fewer videos like this.'
            : 'Got it — we will show less like this.',
      ),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          if (categoryId != null && categoryId.isNotEmpty) {
            await library.unblockCategory(categoryId);
          } else {
            await library.undismissVideo(video.id);
          }
          ref.invalidate(recommendationsRevisionProvider);
        },
      ),
    ),
  );
}

Future<void> showVideoActions({
  required BuildContext context,
  required WidgetRef ref,
  required Video video,
}) async {
  final library = ref.read(libraryRepositoryProvider);
  final bool liked = await library.isLiked(video.id);
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      final ZScheme c = ZScheme.of(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(ZSpace.sm, 0, ZSpace.sm, ZSpace.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: Icon(
                  liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
                  color: liked ? c.accentStrong : null,
                ),
                title: Text(liked ? 'Liked' : 'Like'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final bool now = await library.toggleLike(video);
                  ref.invalidate(isLikedProvider(video.id));
                  ref.invalidate(recommendationsRevisionProvider);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(now ? 'Liked' : 'Like removed')),
                    );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: const Text('Download'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showDownloadSheet(context: context, ref: ref, video: video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: Text(context.strings.share),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showShareVideoDialog(context: context, video: video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Copy Zentro link'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  copyVideoLink(context, video);
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Not interested'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  notInterestedVideo(context: context, ref: ref, video: video);
                },
              ),
              if (video.channelId.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Open channel'),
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
