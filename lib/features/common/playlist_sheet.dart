import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/local/daos/library_dao.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/youtube/models.dart';
import '../../design/tokens.dart';

/// Playlists kept on this device, the built-in "Watch later" first.
final playlistsProvider = FutureProvider.autoDispose<List<LocalPlaylist>>((Ref ref) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(libraryRepositoryProvider).playlists();
});

/// The built-in playlist follows the interface language; the user's own
/// playlists keep the name they were given.
String playlistTitle(AppStrings strings, LocalPlaylist playlist) =>
    playlist.id == LibraryDao.watchLaterId ? strings.watchLater : playlist.name;

/// Asks for a playlist name. Returns null when the user changes their mind.
Future<String?> askPlaylistName(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext _) => _PlaylistNameDialog(title: title, action: action, initial: initial),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({required this.title, required this.action, required this.initial});

  final String title;
  final String action;
  final String initial;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 100,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: context.strings.playlistName, counterText: ''),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.strings.cancel)),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _submit,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Puts [video] into playlists or takes it out of them.
Future<void> showSaveToPlaylistSheet({required BuildContext context, required Video video}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext _) => _SaveToPlaylistSheet(video: video),
  );
}

final _containingPlaylistsProvider =
    FutureProvider.autoDispose.family<Set<String>, String>((Ref ref, String videoId) async {
  final List<LocalPlaylist> playlists = await ref.watch(playlistsProvider.future);
  final LibraryRepository library = ref.watch(libraryRepositoryProvider);
  return <String>{
    for (final LocalPlaylist playlist in playlists)
      if (await library.isInPlaylist(playlist.id, videoId)) playlist.id,
  };
});

class _SaveToPlaylistSheet extends ConsumerWidget {
  const _SaveToPlaylistSheet({required this.video});

  final Video video;

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final String? name = await askPlaylistName(
      context,
      title: context.strings.newPlaylist,
      action: context.strings.save,
    );
    if (name == null) return;
    final LibraryRepository library = ref.read(libraryRepositoryProvider);
    final LocalPlaylist playlist = await library.createPlaylist(name: name);
    await library.addToPlaylist(playlist.id, video);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final List<LocalPlaylist> playlists =
        ref.watch(playlistsProvider).valueOrNull ?? const <LocalPlaylist>[];
    final Set<String> containing =
        ref.watch(_containingPlaylistsProvider(video.id)).valueOrNull ?? const <String>{};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.sm),
              child: Text(strings.saveToPlaylist, style: Theme.of(context).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final LocalPlaylist playlist in playlists)
                    CheckboxListTile(
                      value: containing.contains(playlist.id),
                      contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
                      title: Text(
                        playlistTitle(strings, playlist),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onChanged: (bool? value) {
                        final LibraryRepository library = ref.read(libraryRepositoryProvider);
                        if (value ?? false) {
                          library.addToPlaylist(playlist.id, video);
                        } else {
                          library.removeFromPlaylist(playlist.id, video.id);
                        }
                      },
                    ),
                ],
              ),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: ZSpace.lg),
              leading: const Icon(Icons.add_rounded),
              title: Text(strings.newPlaylist),
              onTap: () => _create(context, ref),
            ),
            const SizedBox(height: ZSpace.sm),
          ],
        ),
      ),
    );
  }
}
