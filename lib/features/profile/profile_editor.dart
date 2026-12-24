import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../core/failures.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/profile/local_profiles.dart';
import '../../design/tokens.dart';
import '../transfer/transfer_files.dart';
import '../transfer/transfer_widgets.dart';
import 'person_avatar.dart';

/// A profile while it is being edited.
class ProfileDraft {
  ProfileDraft(LocalProfile profile)
    : name = TextEditingController(text: profile.name),
      avatar = profile.avatar,
      photo = profile.photo;

  final TextEditingController name;
  String avatar;
  Uint8List? photo;

  void dispose() => name.dispose();
}

/// Nickname and picture, on the welcome and in Settings alike.
class ProfileFields extends ConsumerStatefulWidget {
  const ProfileFields({super.key, required this.draft, this.onSubmitted});

  final ProfileDraft draft;
  final VoidCallback? onSubmitted;

  @override
  ConsumerState<ProfileFields> createState() => _ProfileFieldsState();
}

class _ProfileFieldsState extends ConsumerState<ProfileFields> {
  bool _reading = false;
  String? _problem;

  ProfileDraft get _draft => widget.draft;

  Future<void> _pick() async {
    final AppStrings strings = context.strings;
    setState(() {
      _reading = true;
      _problem = null;
    });
    String? problem;
    try {
      final ChosenFile? file = await ref.read(transferFilesProvider).pickImage(title: strings.profilePhoto);
      if (file != null) {
        try {
          final Uint8List photo = await preparePhoto(await File(file.path).readAsBytes());
          _draft
            ..photo = photo
            ..avatar = _nameOf(photo);
        } catch (_) {
          problem = strings.profileErrPhoto;
        } finally {
          await file.cleanUp();
        }
      }
    } catch (error) {
      problem = failureText(strings, error);
    }
    if (mounted) {
      setState(() {
        _reading = false;
        _problem = problem;
      });
    }
  }

  static String _nameOf(Uint8List photo) => 'photo:${sha256.convert(photo).toString().substring(0, 16)}';

  Widget _choice(String avatar, String label, {Uint8List? photo}) {
    final ZScheme c = ZScheme.of(context);
    final bool selected = _draft.avatar == avatar;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey<String>('avatar-$avatar'),
        radius: 30,
        onTap: () => setState(() => _draft.avatar = avatar),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(width: 2, color: selected ? c.accentStrong : Colors.transparent),
          ),
          child: PersonAvatar(name: _draft.name.text, avatar: avatar, photo: photo, size: 44),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final Uint8List? photo = _draft.photo;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_problem != null) TransferNotice(text: _problem!, danger: true),
        TextField(
          key: const ValueKey<String>('profile-name'),
          controller: _draft.name,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => widget.onSubmitted?.call(),
          textInputAction: TextInputAction.done,
          inputFormatters: <TextInputFormatter>[LengthLimitingTextInputFormatter(60)],
          decoration: InputDecoration(labelText: strings.nickname),
        ),
        const SizedBox(height: ZSpace.lg),
        Text(strings.profilePicture, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: ZSpace.xs),
        Wrap(
          spacing: ZSpace.xxs,
          runSpacing: ZSpace.xxs,
          children: <Widget>[
            _choice('', strings.profileLetter),
            if (photo != null) _choice(_nameOf(photo), strings.profilePhoto, photo: photo),
            for (int i = 0; i < avatarPresets; i++) _choice('preset:$i', '${strings.profilePicture} ${i + 1}'),
          ],
        ),
        const SizedBox(height: ZSpace.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('avatar-photo'),
            onPressed: _reading ? null : _pick,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 19),
            label: Text(strings.profilePhoto),
          ),
        ),
      ],
    );
  }
}

/// The profile from Settings.
class ProfileEditor extends ConsumerStatefulWidget {
  const ProfileEditor({super.key});

  @override
  ConsumerState<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends ConsumerState<ProfileEditor> {
  late final ProfileDraft _draft = ProfileDraft(ref.read(profileProvider).profile);
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(profileProvider.notifier)
          .edit(name: _draft.name.text, avatar: _draft.avatar, photo: _draft.photo);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = context.strings.errorStorage;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    return AlertDialog(
      title: Text(strings.profileEdit),
      scrollable: true,
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_problem != null) TransferNotice(text: _problem!, danger: true),
            ProfileFields(draft: _draft, onSubmitted: _save),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(strings.cancel)),
        FilledButton(
          key: const ValueKey<String>('profile-save'),
          onPressed: _saving ? null : _save,
          child: Text(strings.save),
        ),
      ],
    );
  }
}
