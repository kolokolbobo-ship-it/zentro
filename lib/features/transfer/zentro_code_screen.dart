import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/import_control.dart';
import '../../data/zentro_code/zentro_code_container.dart';
import '../../data/zentro_code/zentro_code_payload.dart';
import '../../data/zentro_code/zentro_code_service.dart';
import '../../design/tokens.dart';
import 'transfer_files.dart';
import 'transfer_widgets.dart';

/// Moves a profile between devices in an encrypted file.
class ZentroCodeScreen extends StatefulWidget {
  const ZentroCodeScreen({super.key});

  @override
  State<ZentroCodeScreen> createState() => _ZentroCodeScreenState();
}

class _ZentroCodeScreenState extends State<ZentroCodeScreen> {
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    return TransferPage(
      title: 'Zentro Code',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TransferText(strings.codeSubtitle),
          const SizedBox(height: ZSpace.sm),
          SegmentedButton<bool>(
            segments: <ButtonSegment<bool>>[
              ButtonSegment<bool>(value: false, label: Text(strings.codeCreate)),
              ButtonSegment<bool>(value: true, label: Text(strings.codeOpen)),
            ],
            selected: <bool>{_opening},
            showSelectedIcon: false,
            onSelectionChanged: (Set<bool> s) => setState(() => _opening = s.first),
          ),
          const SizedBox(height: ZSpace.lg),
          // Both stay alive, so a half-filled form survives a look at the other.
          Offstage(offstage: _opening, child: const _CreatePane()),
          Offstage(offstage: !_opening, child: const _OpenPane()),
        ],
      ),
    );
  }
}

String _codeError(AppStrings strings, Object error) {
  if (error is! ZentroCodeException) return strings.importFailed;
  return switch (error.error) {
    ZentroCodeError.notZentroCode => strings.codeErrNot,
    ZentroCodeError.tooNew => strings.codeErrNew,
    ZentroCodeError.damaged => strings.codeErrDamaged,
    ZentroCodeError.wrongPassword => strings.codeErrPassword,
    ZentroCodeError.invalidContent => strings.codeErrContent,
    ZentroCodeError.unreadable => strings.importErrUnreadable,
  };
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final VoidCallback? onChanged;
  final VoidCallback? onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      onChanged: (_) => widget.onChanged?.call(),
      onSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.error,
        errorMaxLines: 3,
        suffixIcon: IconButton(
          tooltip: context.strings.showPassword,
          isSelected: _visible,
          onPressed: () => setState(() => _visible = !_visible),
          icon: const Icon(Icons.visibility_outlined, size: 19),
          selectedIcon: const Icon(Icons.visibility_off_outlined, size: 19),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Create
// -----------------------------------------------------------------------------

class _CreatePane extends ConsumerStatefulWidget {
  const _CreatePane();

  @override
  ConsumerState<_CreatePane> createState() => _CreatePaneState();
}

class _CreatePaneState extends ConsumerState<_CreatePane> {
  ZentroCodeOptions _options = const ZentroCodeOptions();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  bool _busy = false;
  bool _saved = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  bool get _longEnough => _password.text.length >= ZentroCodeContainer.minPasswordLength;
  bool get _ready => _longEnough && _password.text == _repeat.text;

  Future<void> _copyPassword() async {
    final AppStrings strings = context.strings;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _password.text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(strings.passwordCopied)));
  }

  Future<void> _create() async {
    final AppStrings strings = context.strings;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ZentroProfile profile = await ZentroCodeService(
        ref.read(databaseProvider),
      ).collect(_options);
      final Uint8List bytes = await ZentroCodeService.seal(profile, _password.text);
      if (!mounted) return;
      final bool saved = await ref
          .read(transferFilesProvider)
          .save(
            title: strings.codeCreate,
            name: ZentroCodeService.suggestedFileName(DateTime.now()),
            bytes: bytes,
          );
      if (mounted) setState(() => _saved = saved);
    } catch (_) {
      if (mounted) setState(() => _error = strings.saveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    if (_busy) return TransferProgress(label: strings.codeEncrypting);
    if (_saved) {
      return TransferDone(
        title: strings.codeSaved,
        children: <Widget>[
          TransferText(strings.codeSavedHint),
          const SizedBox(height: ZSpace.sm),
          Wrap(
            spacing: ZSpace.sm,
            runSpacing: ZSpace.sm,
            children: <Widget>[
              FilledButton(
                onPressed: () => context.canPop() ? context.pop() : context.go('/settings'),
                child: Text(strings.done),
              ),
              OutlinedButton(onPressed: _copyPassword, child: Text(strings.copyPassword)),
            ],
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_error != null) TransferNotice(text: _error!, danger: true),
        TransferCard(
          title: strings.codeIncluded,
          children: <Widget>[TransferText(strings.codeIncludedText)],
        ),
        TransferCard(
          title: strings.codeOptional,
          children: <Widget>[
            TransferSwitch(
              title: strings.history,
              subtitle: strings.codeHistoryHint,
              value: _options.history,
              onChanged: (bool v) => setState(() => _options = _options.copyWith(history: v)),
            ),
            TransferSwitch(
              title: strings.searchHistory,
              value: _options.searches,
              onChanged: (bool v) => setState(() => _options = _options.copyWith(searches: v)),
            ),
            TransferSwitch(
              title: strings.appSettings,
              value: _options.settings,
              onChanged: (bool v) => setState(() => _options = _options.copyWith(settings: v)),
            ),
            const SizedBox(height: ZSpace.xs),
            TransferText(strings.codeNever),
          ],
        ),
        TransferCard(
          title: strings.password,
          children: <Widget>[
            _PasswordField(
              key: const ValueKey<String>('code-password'),
              controller: _password,
              label: strings.password,
              error: _password.text.isNotEmpty && !_longEnough
                  ? strings.passwordShort(ZentroCodeContainer.minPasswordLength)
                  : null,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: ZSpace.sm),
            _PasswordField(
              key: const ValueKey<String>('code-password-repeat'),
              controller: _repeat,
              label: strings.passwordRepeat,
              error: _repeat.text.isNotEmpty && _repeat.text != _password.text
                  ? strings.passwordMismatch
                  : null,
              onChanged: () => setState(() {}),
              onSubmitted: _ready ? _create : null,
            ),
            const SizedBox(height: ZSpace.sm),
            Wrap(
              spacing: ZSpace.sm,
              runSpacing: ZSpace.xs,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    _password.text = ZentroCodeContainer.generatePassword();
                    _repeat.text = _password.text;
                  }),
                  icon: const Icon(Icons.casino_outlined, size: 17),
                  label: Text(strings.passwordGenerate),
                ),
                TextButton.icon(
                  onPressed: _longEnough ? _copyPassword : null,
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: Text(strings.copyPassword),
                ),
              ],
            ),
          ],
        ),
        TransferNotice(text: strings.passwordWarning),
        Wrap(
          children: <Widget>[
            FilledButton.icon(
              onPressed: _ready ? _create : null,
              icon: const Icon(Icons.lock_outline_rounded, size: 17),
              label: Text(strings.codeCreate),
            ),
          ],
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Open
// -----------------------------------------------------------------------------

enum _OpenStep { choose, password, decrypting, contents, writing, done }

class _OpenPane extends ConsumerStatefulWidget {
  const _OpenPane();

  @override
  ConsumerState<_OpenPane> createState() => _OpenPaneState();
}

class _OpenPaneState extends ConsumerState<_OpenPane> {
  _OpenStep _step = _OpenStep.choose;
  final TextEditingController _password = TextEditingController();
  Uint8List? _file;
  ZentroProfile? _profile;
  ZentroCodeMode _mode = ZentroCodeMode.merge;
  bool _applySettings = true;
  ImportCancelToken? _cancel;
  double _written = 0;
  String? _error;

  @override
  void dispose() {
    _cancel?.cancel();
    _password.dispose();
    super.dispose();
  }

  void _show(_OpenStep step, {String? error}) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _error = error;
    });
  }

  Future<void> _choose() async {
    final AppStrings strings = context.strings;
    ChosenFile? chosen;
    try {
      chosen = await ref
          .read(transferFilesProvider)
          .pick(title: strings.codeOpen, extension: ZentroCodeContainer.extension);
      if (chosen == null) return;
      final File file = File(chosen.path);
      if (await file.length() > ZentroCodeContainer.maxFileBytes) {
        throw const ZentroCodeException(ZentroCodeError.notZentroCode);
      }
      final Uint8List bytes = await file.readAsBytes();
      // Says at once that a file is wrong or broken, before any password.
      ZentroCodeContainer.inspect(bytes);
      _file = bytes;
      _profile = null;
      _password.clear();
      _show(_OpenStep.password);
    } on ZentroCodeException catch (error) {
      _show(_OpenStep.choose, error: _codeError(strings, error));
    } catch (_) {
      _show(_OpenStep.choose, error: strings.importErrUnreadable);
    } finally {
      unawaited(chosen?.cleanUp());
    }
  }

  Future<void> _decrypt() async {
    final AppStrings strings = context.strings;
    if (_password.text.isEmpty) return;
    _show(_OpenStep.decrypting);
    try {
      final ZentroProfile profile = await ZentroCodeService.open(_file!, _password.text);
      _profile = profile;
      _applySettings = profile.settings != null;
      _mode = ZentroCodeMode.merge;
      _show(_OpenStep.contents);
    } catch (error) {
      _show(_OpenStep.password, error: _codeError(strings, error));
    }
  }

  Future<bool> _confirmReplace(ZentroProfile profile) async {
    final AppStrings strings = context.strings;
    final String sections = <String>[
      strings.interests,
      strings.hiddenTopics,
      strings.subscriptions,
      strings.likes,
      strings.playlists,
      if (profile.history != null) strings.history,
      if (profile.searches != null) strings.searchHistory,
    ].join(', ').toLowerCase();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(strings.codeReplaceTitle),
        content: Text(strings.codeReplaceText(sections)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ZScheme.of(dialogContext).danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.replace),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _import() async {
    final AppStrings strings = context.strings;
    final ZentroProfile profile = _profile!;
    if (_mode == ZentroCodeMode.replace && !await _confirmReplace(profile)) return;
    if (!mounted) return;
    final ImportCancelToken cancel = ImportCancelToken();
    _cancel = cancel;
    _written = 0;
    _show(_OpenStep.writing);
    try {
      await ZentroCodeService(ref.read(databaseProvider)).apply(
        profile,
        mode: _mode,
        cancel: cancel,
        applySettings: _applySettings,
        onProgress: (double fraction) {
          if (mounted && fraction - _written >= 0.01) setState(() => _written = fraction);
        },
      );
      if (!mounted) return;
      _show(_OpenStep.done);
      await refreshAfterImport(ref);
    } on ImportCancelled {
      _show(_OpenStep.contents, error: strings.importCancelled);
    } catch (_) {
      _show(_OpenStep.contents, error: strings.importFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_error != null) TransferNotice(text: _error!, danger: _error != strings.importCancelled),
        ...switch (_step) {
          _OpenStep.choose => <Widget>[_chooseButton(strings)],
          _OpenStep.password => <Widget>[
            TransferCard(
              title: strings.codeEnterPassword,
              children: <Widget>[
                _PasswordField(
                  key: const ValueKey<String>('open-password'),
                  controller: _password,
                  label: strings.password,
                  onChanged: () => setState(() {}),
                  onSubmitted: _decrypt,
                ),
                const SizedBox(height: ZSpace.md),
                Wrap(
                  spacing: ZSpace.sm,
                  runSpacing: ZSpace.sm,
                  children: <Widget>[
                    FilledButton(
                      onPressed: _password.text.isEmpty ? null : _decrypt,
                      child: Text(strings.codeOpen),
                    ),
                    OutlinedButton(onPressed: _choose, child: Text(strings.chooseAnother)),
                  ],
                ),
              ],
            ),
          ],
          _OpenStep.decrypting => <Widget>[TransferProgress(label: strings.codeDecrypting)],
          _OpenStep.contents => _contents(context, _profile!),
          _OpenStep.writing => <Widget>[
            TransferProgress(
              label: strings.savingData,
              value: _written,
              onCancel: () => _cancel?.cancel(),
            ),
          ],
          _OpenStep.done => <Widget>[
            TransferDone(
              title: strings.codeDone,
              children: <Widget>[
                Wrap(
                  children: <Widget>[
                    FilledButton(onPressed: () => context.go('/home'), child: Text(strings.goHome)),
                  ],
                ),
              ],
            ),
          ],
        },
      ],
    );
  }

  Widget _chooseButton(AppStrings strings) => Wrap(
    children: <Widget>[
      FilledButton.icon(
        onPressed: _choose,
        icon: const Icon(Icons.folder_open_rounded, size: 18),
        label: Text(strings.codeOpen),
      ),
    ],
  );

  List<Widget> _contents(BuildContext context, ZentroProfile p) {
    final AppStrings strings = context.strings;
    Widget count(String label, int value) => TransferCount(label: label, value: strings.number(value));
    return <Widget>[
      TransferCard(
        title: strings.codeContents,
        children: <Widget>[
          TransferText(
            strings.codeMade(
              MaterialLocalizations.of(context).formatShortDate(p.createdAt),
              p.appVersion,
            ),
          ),
          count(strings.interests, p.seeds.length),
          count(strings.subscriptions, p.subscriptions.length),
          count(strings.likes, p.likes.length),
          count(strings.playlists, p.playlists.length),
          if (p.history != null) count(strings.history, p.history!.length),
          if (p.searches != null) count(strings.searchHistory, p.searches!.length),
        ],
      ),
      TransferCard(
        children: <Widget>[
          RadioGroup<ZentroCodeMode>(
            groupValue: _mode,
            onChanged: (ZentroCodeMode? mode) => setState(() => _mode = mode ?? _mode),
            child: Column(
              children: <Widget>[
                RadioListTile<ZentroCodeMode>(
                  contentPadding: EdgeInsets.zero,
                  value: ZentroCodeMode.merge,
                  title: Text(strings.codeMerge),
                  subtitle: Text(strings.codeMergeHint),
                ),
                RadioListTile<ZentroCodeMode>(
                  contentPadding: EdgeInsets.zero,
                  value: ZentroCodeMode.replace,
                  title: Text(strings.codeReplace),
                  subtitle: Text(strings.codeReplaceHint),
                ),
              ],
            ),
          ),
          if (p.settings != null)
            TransferSwitch(
              title: strings.applySettings,
              value: _applySettings,
              onChanged: (bool v) => setState(() => _applySettings = v),
            ),
        ],
      ),
      Wrap(
        spacing: ZSpace.sm,
        runSpacing: ZSpace.sm,
        children: <Widget>[
          FilledButton(onPressed: _import, child: Text(strings.importAction)),
          OutlinedButton(onPressed: _choose, child: Text(strings.chooseAnother)),
        ],
      ),
    ];
  }
}
