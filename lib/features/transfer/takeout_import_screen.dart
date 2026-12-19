import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/import_control.dart';
import '../../data/takeout/takeout_importer.dart';
import '../../data/takeout/takeout_models.dart';
import '../../design/tokens.dart';
import '../common/labels.dart';
import '../settings/interests_screen.dart';
import 'transfer_files.dart';
import 'transfer_widgets.dart';

final Uri _takeoutUrl = Uri.parse('https://takeout.google.com/settings/takeout/custom/youtube');

enum _Step { intro, reading, preview, writing, done }

/// Imports a Google Takeout archive: choose, read, look through, import.
class TakeoutImportScreen extends ConsumerStatefulWidget {
  const TakeoutImportScreen({super.key});

  @override
  ConsumerState<TakeoutImportScreen> createState() => _TakeoutImportScreenState();
}

class _TakeoutImportScreenState extends ConsumerState<TakeoutImportScreen> {
  _Step _step = _Step.intro;
  ImportCancelToken? _cancel;
  TakeoutProgress? _progress;
  double _written = 0;
  TakeoutData? _data;
  TakeoutSelection _selection = const TakeoutSelection();
  TakeoutImportResult? _result;
  String? _error;

  @override
  void dispose() {
    // Leaving the page stops the work; nothing half-imported stays behind.
    _cancel?.cancel();
    super.dispose();
  }

  String _errorText(AppStrings strings, TakeoutError error) => switch (error) {
    TakeoutError.unsupportedFormat => strings.importErrFormat,
    TakeoutError.tgzArchive => strings.importErrTgz,
    TakeoutError.damaged => strings.importErrDamaged,
    TakeoutError.encrypted => strings.importErrEncrypted,
    TakeoutError.noYouTubeData => strings.importErrNoData,
    TakeoutError.unreadable => strings.importErrUnreadable,
  };

  Future<void> _choose() async {
    final AppStrings strings = context.strings;
    ChosenFile? file;
    try {
      file = await ref
          .read(transferFilesProvider)
          .pick(title: strings.chooseArchive, extension: 'zip');
    } catch (_) {
      if (mounted) setState(() => _error = strings.importErrUnreadable);
      return;
    }
    if (file == null) return;
    if (!mounted) return unawaited(file.cleanUp());

    final ImportCancelToken cancel = ImportCancelToken();
    setState(() {
      _step = _Step.reading;
      _cancel = cancel;
      _progress = null;
      _data = null;
      _error = null;
    });
    try {
      final TakeoutData data = await TakeoutImporter.read(
        file.path,
        cancel: cancel,
        onProgress: (TakeoutProgress progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _step = _Step.preview;
        _selection = TakeoutSelection(
          // Someone who switched history off should not get one by surprise.
          history: _datedVideos(data) > 0 && ref.read(settingsControllerProvider).recordHistory,
          subscriptions: data.subscriptions.isNotEmpty,
          playlists: data.playlists.isNotEmpty,
          searches: data.searches.isNotEmpty,
          interests: data.analysis.confidence != TakeoutConfidence.none,
        );
      });
    } on ImportCancelled {
      if (mounted) setState(() => _step = _Step.intro);
    } on TakeoutException catch (error) {
      if (mounted) {
        setState(() {
          _step = _Step.intro;
          _error = _errorText(strings, error.error);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _step = _Step.intro;
          _error = strings.importErrUnreadable;
        });
      }
    } finally {
      unawaited(file.cleanUp());
    }
  }

  Future<void> _import() async {
    final AppStrings strings = context.strings;
    final ImportCancelToken cancel = ImportCancelToken();
    setState(() {
      _step = _Step.writing;
      _cancel = cancel;
      _written = 0;
      _error = null;
    });
    try {
      final TakeoutImportResult result = await TakeoutImporter(ref.read(databaseProvider)).apply(
        _data!,
        _selection,
        cancel: cancel,
        onProgress: (double fraction) {
          if (mounted && fraction - _written >= 0.01) setState(() => _written = fraction);
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _step = _Step.done;
      });
      await refreshAfterImport(ref);
    } on ImportCancelled {
      if (mounted) {
        setState(() {
          _step = _Step.preview;
          _error = strings.importCancelled;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _step = _Step.preview;
          _error = strings.importFailed;
        });
      }
    }
  }

  static int _datedVideos(TakeoutData data) =>
      data.videos.values.where((TakeoutVideo v) => v.lastWatched != null).length;

  @override
  Widget build(BuildContext context) {
    return TransferPage(
      title: context.strings.importTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_error != null) TransferNotice(text: _error!, danger: _error != context.strings.importCancelled),
          ...switch (_step) {
            _Step.intro => _intro(context),
            _Step.reading => <Widget>[_reading(context)],
            _Step.preview => _preview(context, _data!),
            _Step.writing => <Widget>[
              TransferProgress(
                label: context.strings.savingData,
                value: _written,
                onCancel: () => _cancel?.cancel(),
              ),
            ],
            _Step.done => <Widget>[_done(context, _result!)],
          },
        ],
      ),
    );
  }

  List<Widget> _intro(BuildContext context) {
    final AppStrings strings = context.strings;
    final ZScheme c = ZScheme.of(context);
    final List<String> steps = <String>[
      strings.importStep1,
      strings.importStep2,
      strings.importStep3,
      strings.importStep4,
    ];
    return <Widget>[
      TransferText(strings.importIntro),
      const SizedBox(height: ZSpace.sm),
      Wrap(
        children: <Widget>[
          FilledButton.icon(
            onPressed: _choose,
            icon: const Icon(Icons.folder_zip_outlined, size: 18),
            label: Text(strings.chooseArchive),
          ),
        ],
      ),
      const SizedBox(height: ZSpace.lg),
      TransferCard(
        title: strings.importHow,
        children: <Widget>[
          for (int i = 0; i < steps.length; i++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 24,
                  child: Text(
                    '${i + 1}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: c.textMuted, height: 1.6),
                  ),
                ),
                Expanded(child: TransferText(steps[i])),
              ],
            ),
          const SizedBox(height: ZSpace.xs),
          Wrap(
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: () => launchUrl(_takeoutUrl, mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(strings.openTakeout),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  Widget _reading(BuildContext context) {
    final AppStrings strings = context.strings;
    final TakeoutProgress? p = _progress;
    final bool reading = p != null && p.phase == TakeoutPhase.reading && p.filesTotal > 0;
    return TransferProgress(
      label: switch (p?.phase) {
        TakeoutPhase.analyzing => strings.phaseAnalyzing,
        TakeoutPhase.reading => strings.phaseReading(p!.filesDone, p.filesTotal),
        _ => strings.phaseOpening,
      },
      value: reading ? p.filesDone / p.filesTotal : null,
      detail: p == null ? null : strings.recordsRead(p.records, shown: strings.number(p.records)),
      onCancel: () => _cancel?.cancel(),
    );
  }

  List<Widget> _preview(BuildContext context, TakeoutData data) {
    final AppStrings strings = context.strings;
    final TakeoutAnalysis analysis = data.analysis;
    String count(int value, {bool present = true}) =>
        present ? strings.number(value) : strings.notInArchive;
    final int dated = _datedVideos(data);
    void select(TakeoutSelection next) => setState(() => _selection = next);

    return <Widget>[
      TransferCard(
        title: strings.foundInArchive,
        children: <Widget>[
          TransferCount(
            label: strings.watchedVideos,
            value: count(data.videos.length, present: data.hasWatchHistory),
          ),
          TransferCount(label: strings.searches, value: count(data.searches.length, present: data.hasSearchHistory)),
          TransferCount(
            label: strings.subscriptions,
            value: count(data.subscriptions.length, present: data.hasSubscriptions),
          ),
          TransferCount(label: strings.likes, value: count(data.liked.length)),
          TransferCount(label: strings.playlists, value: count(data.regularPlaylists.length)),
          const SizedBox(height: ZSpace.xs),
          TransferText(strings.recordsRead(data.records, shown: strings.number(data.records))),
          if (data.videos.isNotEmpty)
            TransferText(
              strings.historyMix(
                strings.number(analysis.regularVideos),
                strings.number(analysis.shorts),
                strings.number(analysis.music),
              ),
            ),
          if (data.adsSkipped + data.unavailableSkipped > 0)
            TransferText(
              strings.skippedNote(strings.number(data.adsSkipped), strings.number(data.unavailableSkipped)),
            ),
          if (data.undated > 0) TransferText(strings.undatedNote(strings.number(data.undated))),
          if (data.usedHtmlHistory) TransferText(strings.htmlNote),
        ],
      ),
      if (data.damagedFiles.isNotEmpty)
        TransferNotice(
          text: strings.damagedFiles(
            data.damagedFiles.map((String f) => f.split('/').last).take(5).join(', '),
          ),
          danger: true,
        ),
      TransferCard(
        title: strings.interests,
        children: <Widget>[
          TransferText(strings.confidenceOptions[analysis.confidence.index]),
          if (analysis.topics.isNotEmpty) ...<Widget>[
            const SizedBox(height: ZSpace.xs),
            for (final TakeoutInterest i in analysis.topics.take(5))
              InterestBar(
                title: topicTitle(strings, i.key, i.title),
                fraction: i.weight / analysis.topics.first.weight,
              ),
            TransferText(
              strings.topicsNote(
                strings.number(analysis.classifiedVideos),
                strings.number(data.videos.length),
              ),
            ),
          ],
          if (analysis.channels.isNotEmpty) ...<Widget>[
            const SizedBox(height: ZSpace.sm),
            Text(strings.channels, style: Theme.of(context).textTheme.titleSmall),
            for (final TakeoutInterest i in analysis.channels.take(5))
              InterestBar(title: i.title, fraction: i.weight / analysis.channels.first.weight),
          ],
        ],
      ),
      TransferCard(
        title: strings.whatToImport,
        children: <Widget>[
          TransferSwitch(
            title: strings.interestsForFeed,
            subtitle: strings.interestsForFeedHint,
            value: _selection.interests,
            onChanged: analysis.confidence == TakeoutConfidence.none
                ? null
                : (bool v) => select(_selection.copyWith(interests: v)),
          ),
          TransferSwitch(
            title: strings.history,
            subtitle: ref.watch(settingsControllerProvider).recordHistory ? null : strings.historyOffNote,
            value: _selection.history,
            onChanged: dated == 0 ? null : (bool v) => select(_selection.copyWith(history: v)),
          ),
          TransferSwitch(
            title: strings.subscriptions,
            value: _selection.subscriptions,
            onChanged: data.subscriptions.isEmpty
                ? null
                : (bool v) => select(_selection.copyWith(subscriptions: v)),
          ),
          TransferSwitch(
            title: '${strings.playlists}, ${strings.likes.toLowerCase()}',
            value: _selection.playlists,
            onChanged: data.playlists.isEmpty
                ? null
                : (bool v) => select(_selection.copyWith(playlists: v)),
          ),
          TransferSwitch(
            title: strings.searchHistory,
            value: _selection.searches,
            onChanged: data.searches.isEmpty
                ? null
                : (bool v) => select(_selection.copyWith(searches: v)),
          ),
        ],
      ),
      Wrap(
        spacing: ZSpace.sm,
        runSpacing: ZSpace.sm,
        children: <Widget>[
          FilledButton(
            onPressed: _selection.isEmpty ? null : _import,
            child: Text(strings.importAction),
          ),
          OutlinedButton(onPressed: _choose, child: Text(strings.chooseAnother)),
        ],
      ),
    ];
  }

  Widget _done(BuildContext context, TakeoutImportResult r) {
    final AppStrings strings = context.strings;
    final List<(String, int)> added = <(String, int)>[
      (strings.history, r.history),
      (strings.subscriptions, r.subscriptions),
      (strings.likes, r.likes),
      (strings.playlists, r.playlists),
      (strings.searches, r.searches),
      (strings.interests, r.interests),
    ].where(((String, int) row) => row.$2 > 0).toList();
    return TransferDone(
      title: strings.importDone,
      children: <Widget>[
        if (added.isEmpty) TransferText(strings.importNothingNew),
        for (final (String label, int value) in added)
          TransferCount(label: label, value: '+${strings.number(value)}'),
        const SizedBox(height: ZSpace.md),
        Wrap(
          spacing: ZSpace.sm,
          runSpacing: ZSpace.sm,
          children: <Widget>[
            FilledButton(onPressed: () => context.go('/home'), child: Text(strings.goHome)),
            if (r.interests > 0)
              OutlinedButton(
                onPressed: () => context.push('/interests'),
                child: Text(strings.interests),
              ),
          ],
        ),
      ],
    );
  }
}
