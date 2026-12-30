import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/downloads/download_manager.dart';
import '../../data/youtube/models.dart';
import '../../design/components.dart';
import '../../design/tokens.dart';
import '../../playback/play_queue.dart';
import '../common/video_row.dart';

/// The videos that play next: dragged by the handle, removed one by one or all
/// at once. A sliver, for the page of a video and for the sheet. With nothing
/// waiting it takes no room.
class QueueSliver extends ConsumerWidget {
  const QueueSliver({super.key, this.maxWidth = ZLayout.playerMaxWidth});

  final double maxWidth;

  void _clear(BuildContext context, PlayQueue queue) {
    final List<Video> before = queue.clear();
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
      SnackBar(
        content: Text(context.strings.queueCleared),
        persist: false,
        action: SnackBarAction(label: context.strings.undo, onPressed: () => unawaited(queue.addAll(before, next: true))),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PlayQueue queue = ref.watch(playQueueProvider);
    final AppStrings strings = context.strings;
    final Set<String> here = ref.watch(downloadedIdsProvider).valueOrNull ?? const <String>{};
    final bool online = ref.watch(isOnlineProvider);
    final Set<String> early = ref.read(downloadManagerProvider).early;
    Widget narrow(Widget child) => Center(
      heightFactor: 1,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    );
    return ListenableBuilder(
      listenable: queue,
      builder: (BuildContext context, Widget? _) {
        final List<Video> items = queue.items;
        if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        return SliverMainAxisGroup(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: narrow(
                ZSectionHeader(
                  title: strings.queueUpNext,
                  subtitle: strings.videosCount(items.length),
                  trailing: TextButton(
                    key: const ValueKey<String>('queue-clear'),
                    onPressed: () => _clear(context, queue),
                    child: Text(strings.clear),
                  ),
                ),
              ),
            ),
            SliverReorderableList(
              itemCount: items.length,
              onReorderItem: (int from, int to) => unawaited(queue.move(from, to)),
              itemBuilder: (BuildContext context, int i) {
                final Video video = items[i];
                return Material(
                  key: ValueKey<String>('queue-${video.id}'),
                  color: Colors.transparent,
                  child: narrow(
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: VideoListRow(
                            video: video,
                            note: early.contains(video.id) && here.contains(video.id)
                                ? strings.savedAhead
                                : here.contains(video.id)
                                ? strings.downloaded
                                : online
                                ? null
                                : strings.notHere,
                            removeTooltip: strings.queueRemove,
                            onTap: () => unawaited(queue.play(video)),
                            onRemove: () => unawaited(queue.remove(video.id)),
                          ),
                        ),
                        ZDragHandle(index: i),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// The queue with no video open, for example after a restart.
Future<void> showQueueSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (BuildContext context) => FractionallySizedBox(
    heightFactor: 0.8,
    child: Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) {
        final PlayQueue queue = ref.watch(playQueueProvider);
        final AppStrings strings = context.strings;
        return ListenableBuilder(
          listenable: queue,
          builder: (BuildContext context, Widget? list) => queue.isEmpty
              ? ZEmptyState(icon: Icons.queue_rounded, title: strings.queueEmpty, message: strings.queueEmptyHint)
              : Column(
                  children: <Widget>[
                    Expanded(child: list!),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(ZSpace.md),
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            unawaited(queue.next());
                          },
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(strings.play),
                        ),
                      ),
                    ),
                  ],
                ),
          child: const CustomScrollView(slivers: <Widget>[QueueSliver(maxWidth: 640)]),
        );
      },
    ),
  ),
);
