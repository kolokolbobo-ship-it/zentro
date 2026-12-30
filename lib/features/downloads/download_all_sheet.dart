import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';

/// About how many bytes a second of video takes, sound included. Only for a
/// rough idea of the size before anything is asked of the network.
const Map<int, int> downloadBytesPerSecond = <int, int>{1080: 330000, 720: 170000, 480: 95000, 360: 60000};

/// Downloads all of [videos] that are not on the device yet.
Future<void> showDownloadAllSheet({
  required BuildContext context,
  required WidgetRef ref,
  required List<Video> videos,
}) async {
  final DownloadManager manager = ref.read(downloadManagerProvider);
  final AppStrings strings = context.strings;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  await manager.init();
  await manager.keep(videos);
  final List<Video> missing = manager.missing(videos);
  if (!context.mounted) return;
  if (missing.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text(strings.downloadAllDone)));
    return;
  }
  final int seconds = missing.fold(0, (int sum, Video v) => sum + v.duration.inSeconds);
  // Without every duration the sum would promise too little.
  final bool measured = missing.every((Video v) => v.duration > Duration.zero);
  final int? lines = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (BuildContext context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '${strings.downloadAll}: ${strings.videosCount(missing.length)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: ZSpace.xs),
                Text(
                  strings.downloadAllHint,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZScheme.of(context).textMuted),
                ),
              ],
            ),
          ),
          for (final MapEntry<int, int> quality in downloadBytesPerSecond.entries)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              leading: const Icon(Icons.download_rounded),
              title: Text('${quality.key}p'),
              subtitle: Text(measured ? '≈ ${formatBytes(strings, seconds * quality.value)}' : strings.sizeUnknown),
              onTap: () => Navigator.pop(context, quality.key),
            ),
          const SizedBox(height: ZSpace.md),
        ],
      ),
    ),
  );
  if (lines == null) return;
  await manager.enqueueAll(missing, maxLines: lines);
  if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(strings.downloadStarted)));
}
