import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/collections/topic_sorter.dart';
import '../../data/local/daos/library_dao.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';
import '../common/labels.dart';
import '../common/playlist_sheet.dart';
import 'collection_card.dart';

/// What could be sorted: likes and "Watch later". Collections somebody made by
/// hand are in order already, and are left out.
final sortOfferProvider = FutureProvider.autoDispose<SortOffer>((Ref ref) async {
  final AppStrings strings = stringsForLocale(
    ref.watch(settingsControllerProvider.select((settings) => settings.languageCode)),
  );
  final List<LocalPlaylist> playlists = await ref.watch(playlistsProvider.future);
  final LibraryRepository library = ref.watch(libraryRepositoryProvider);
  final List<Video> videos = <Video>[
    ...await library.likedVideos(limit: 5000),
    ...await library.playlistItems(LibraryDao.watchLaterId),
  ];
  final Set<String> names = <String>{for (final String id in topicIds) topicTitle(strings, id).toLowerCase()};
  return offerTopics(
    videos,
    names: (String id) => topicTitle(strings, id),
    existing: <String, (String, Set<String>)>{
      for (final LocalPlaylist p in playlists)
        if (!p.isSystem && names.contains(p.name.toLowerCase()))
          p.name.toLowerCase(): (
            p.id,
            <String>{for (final Video v in await library.playlistItems(p.id)) v.id},
          ),
    },
  );
});

/// Shows the offer. Nothing is put anywhere until the button is pressed.
Future<void> showSortSheet(BuildContext context, SortOffer offer) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (BuildContext _) => _SortSheet(offer: offer),
);

class _SortSheet extends ConsumerStatefulWidget {
  const _SortSheet({required this.offer});

  final SortOffer offer;

  @override
  ConsumerState<_SortSheet> createState() => _SortSheetState();
}

class _SortSheetState extends ConsumerState<_SortSheet> {
  late final Set<String> _chosen = <String>{for (final TopicProposal p in widget.offer.proposals) p.topicId};
  bool _busy = false;

  Future<void> _sort() async {
    setState(() => _busy = true);
    final AppStrings strings = context.strings;
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    try {
      final Future<void> Function() undo = await ref.read(libraryRepositoryProvider).fillCollections(
        <({String? id, String name, List<Video> videos})>[
          for (final TopicProposal p in widget.offer.proposals)
            if (_chosen.contains(p.topicId))
              (id: p.collectionId, name: topicTitle(strings, p.topicId), videos: p.videos),
        ],
      );
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(strings.sortDone),
            persist: false,
            action: SnackBarAction(label: strings.undo, onPressed: () => unawaited(undo())),
          ),
        );
      navigator.pop();
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppStrings strings = context.strings;
    final TextTheme text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(strings.sortOffer, style: text.titleMedium),
                        const SizedBox(height: ZSpace.xs),
                        Text(strings.sortNothingMoves, style: text.bodySmall?.copyWith(color: c.textMuted)),
                      ],
                    ),
                  ),
                  for (final TopicProposal p in widget.offer.proposals)
                    CheckboxListTile(
                      value: _chosen.contains(p.topicId),
                      contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg, vertical: ZSpace.xs),
                      secondary: ClipRRect(
                        borderRadius: BorderRadius.circular(ZRadius.sm),
                        child: SizedBox(
                          width: 80,
                          child: CollectionCover(
                            covers: <String>[
                              for (final Video v in p.videos.take(4))
                                if (v.thumbnailUrl.isNotEmpty) v.thumbnailUrl,
                            ],
                          ),
                        ),
                      ),
                      title: Text(topicTitle(strings, p.topicId)),
                      subtitle: Text(strings.videosCount(p.videos.length)),
                      onChanged: _busy
                          ? null
                          : (bool? value) => setState(
                              () => value ?? false ? _chosen.add(p.topicId) : _chosen.remove(p.topicId),
                            ),
                    ),
                  if (widget.offer.unknown > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.sm, ZSpace.lg, 0),
                      child: Text(
                        strings.sortUnknown(widget.offer.unknown),
                        style: text.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(ZSpace.lg),
              child: FilledButton(
                key: const ValueKey<String>('sort-agree'),
                onPressed: _busy || _chosen.isEmpty ? null : () => unawaited(_sort()),
                child: Text(strings.sortOffer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
