import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/youtube_transfer_controller.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/formatters.dart';
import '../../data/library_import/import_control.dart';
import '../../data/library_import/library_importer.dart';
import '../../data/youtube_account/browser_session.dart';
import '../../data/youtube_account/youtube_session.dart';
import '../../data/youtube_account/youtube_transfer.dart';
import '../../design/tokens.dart';
import 'transfer_widgets.dart';

/// Connects YouTube and brings its recommendations and library into Zentro.
class YouTubeTransferScreen extends ConsumerStatefulWidget {
  const YouTubeTransferScreen({super.key});

  @override
  ConsumerState<YouTubeTransferScreen> createState() => _YouTubeTransferScreenState();
}

class _YouTubeTransferScreenState extends ConsumerState<YouTubeTransferScreen> {
  late final YouTubeTransferController _transfer;

  /// The sign-in window is open, or the session is being removed.
  bool _busy = false;
  bool _signingIn = false;
  YouTubeTransferResult? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _transfer = ref.read(youTubeTransferProvider.notifier);
    // Whoever has seen this page does not need the offer any more.
    unawaited(Future<void>(_transfer.markAsked));
  }

  @override
  void dispose() {
    _transfer.cancel();
    super.dispose();
  }

  String _errorText(AppStrings strings, Object error) => switch (error) {
    YouTubeSessionException(error: YouTubeSessionError.noBrowser) => strings.ytrErrBrowser,
    YouTubeSessionException(error: YouTubeSessionError.signedOut) => strings.ytrErrSignIn,
    _ => strings.ytrErrNet,
  };

  Future<void> _run(Future<void> Function() work) async {
    final AppStrings strings = context.strings;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on ImportCancelled {
      // The person stopped it; the library was not changed.
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(strings, error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _signingIn = false;
        });
      }
    }
  }

  Future<void> _connect() async {
    final List<SystemBrowser> browsers = _transfer.browsers;
    SystemBrowser? browser = browsers.firstOrNull;
    if (browsers.length > 1) {
      browser = await _choose(browsers);
      if (browser == null || !mounted) return;
    }
    await _signIn(browser);
  }

  Future<SystemBrowser?> _choose(List<SystemBrowser> browsers) => showDialog<SystemBrowser>(
    context: context,
    builder: (BuildContext context) => SimpleDialog(
      title: Text(context.strings.browserChoice),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, ZSpace.sm),
          child: Text(context.strings.browserChoiceHint, style: Theme.of(context).textTheme.bodySmall),
        ),
        for (final SystemBrowser b in browsers)
          ListTile(
            key: ValueKey<String>('browser-${b.id}'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const Icon(Icons.public_rounded),
            title: Text(b.name),
            onTap: () => Navigator.pop(context, b),
          ),
      ],
    ),
  );

  Future<void> _signIn(SystemBrowser? browser) => _run(() async {
    setState(() => _signingIn = true);
    if (!await _transfer.connect(title: context.strings.ytrWindow, browser: browser) || !mounted) return;
    setState(() => _signingIn = false);
    await _bring();
  });

  Future<void> _bring() async {
    setState(() => _result = null);
    final YouTubeTransferResult result = await _transfer.bring();
    if (mounted) setState(() => _result = result);
  }

  Future<void> _disconnect() async {
    final AppStrings strings = context.strings;
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(strings.ytDisconnectTitle),
        content: Text(strings.ytrDisconnectText),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.accDisconnect)),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _result = null);
    await _run(_transfer.disconnect);
  }

  String _part(AppStrings strings, YouTubePart? part) => switch (part) {
    null || YouTubePart.feed => strings.ytrFeed,
    YouTubePart.subscriptions => strings.subscriptions,
    YouTubePart.history => strings.history,
    YouTubePart.likes => strings.likes,
    YouTubePart.watchLater => strings.watchLater,
    YouTubePart.playlists => strings.playlists,
  };

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = context.strings;
    final YouTubeTransferState state = ref.watch(youTubeTransferProvider);
    return TransferPage(
      title: strings.ytrTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_error != null) TransferNotice(text: _error!, danger: true),
          if (state.connected && state.expired && _error == null && !state.working)
            TransferNotice(text: strings.ytrExpired, danger: true),
          if (state.working)
            TransferProgress(
              label: strings.ytImporting,
              detail: _part(strings, state.part),
              onCancel: _transfer.cancel,
            )
          else if (_signingIn)
            TransferProgress(label: strings.ytrWaiting)
          else ...<Widget>[
            if (_result case final YouTubeTransferResult r) _done(strings, r),
            if (state.connected) _connected(strings, state) else ..._intro(strings),
          ],
        ],
      ),
    );
  }

  List<Widget> _intro(AppStrings strings) => <Widget>[
    TransferCard(
      title: strings.ytrOffer,
      children: <Widget>[
        TransferText(strings.ytrWhat),
        const SizedBox(height: ZSpace.sm),
        TransferText(strings.ytrHow),
        const SizedBox(height: ZSpace.md),
        Wrap(
          spacing: ZSpace.sm,
          runSpacing: ZSpace.sm,
          children: <Widget>[
            FilledButton(
              key: const ValueKey<String>('transfer-connect'),
              onPressed: _busy ? null : _connect,
              child: Text(strings.ytrConnect),
            ),
            OutlinedButton(
              key: const ValueKey<String>('transfer-skip'),
              onPressed: _busy ? null : () => context.canPop() ? context.pop() : context.go('/home'),
              child: Text(strings.ytrSkip),
            ),
          ],
        ),
      ],
    ),
    TransferNotice(text: strings.ytrUnofficial),
  ];

  Widget _connected(AppStrings strings, YouTubeTransferState state) => TransferCard(
    title: 'YouTube',
    children: <Widget>[
      if (!state.expired) TransferText(strings.ytrConnected),
      if (state.feedAt != null) TransferText(strings.ytrUpdated(relativeTime(strings, state.feedAt))),
      const SizedBox(height: ZSpace.sm),
      Wrap(
        spacing: ZSpace.sm,
        runSpacing: ZSpace.sm,
        children: <Widget>[
          if (state.expired)
            FilledButton(
              key: const ValueKey<String>('transfer-connect'),
              onPressed: _busy ? null : _connect,
              child: Text(strings.ytrConnect),
            )
          else
            OutlinedButton(
              key: const ValueKey<String>('transfer-again'),
              onPressed: _busy ? null : () => _run(_bring),
              child: Text(strings.ytrAgain),
            ),
          OutlinedButton(
            key: const ValueKey<String>('transfer-disconnect'),
            onPressed: _busy ? null : _disconnect,
            child: Text(strings.accDisconnect),
          ),
        ],
      ),
    ],
  );

  Widget _done(AppStrings strings, YouTubeTransferResult result) {
    final ImportResult r = result.library;
    return TransferDone(
      title: strings.ytrDone,
      children: <Widget>[
        TransferCount(label: strings.ytrFeed, value: strings.number(result.feed)),
        for (final (String label, int value) in <(String, int)>[
          (strings.subscriptions, r.subscriptions),
          (strings.history, r.history),
          (strings.likes, r.likes),
          (strings.playlists, r.playlists),
          (strings.interests, r.interests),
        ])
          if (value > 0) TransferCount(label: label, value: '+${strings.number(value)}'),
        if (result.feed == 0) TransferText(strings.ytrNoFeed),
        if (result.partial) TransferText(strings.ytrPartial),
        const SizedBox(height: ZSpace.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(onPressed: () => context.go('/home'), child: Text(strings.goHome)),
        ),
      ],
    );
  }
}
