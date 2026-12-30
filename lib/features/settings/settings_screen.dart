import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/profile_controller.dart';
import '../../app/providers.dart';
import '../../core/constants.dart';
import '../../core/share_links.dart';
import '../../core/failures.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/backup/backup_service.dart';
import '../../data/local/app_database.dart';
import '../../data/local/daos/library_dao.dart';
import '../../data/settings/app_settings.dart';
import '../../data/profile/local_profiles.dart';
import '../../data/library_import/library_importer.dart';
import '../../design/components.dart';
import '../../design/logo.dart';
import '../../design/tokens.dart';
import '../common/labels.dart';
import '../library/library_screen.dart';
import '../profile/person_avatar.dart';
import '../profile/profile_editor.dart';
import 'servers_dialog.dart';
import '../../playback/sources/source_utils.dart';

class _StorageInfo {
  const _StorageInfo({
    required this.databaseBytes,
    required this.cacheEntries,
    required this.captionBytes,
    required this.stats,
  });

  final int databaseBytes;
  final int cacheEntries;
  final int captionBytes;
  final LibraryStats stats;
}

final _storageInfoProvider = FutureProvider.autoDispose<_StorageInfo>((Ref ref) async {
  ref.watch(libraryRevisionProvider);
  final AppDatabase database = ref.watch(databaseProvider);
  final int bytes = await database.fileSizeBytes();
  final int entries = await database.cache.entryCount();
  final LibraryStats stats = await ref.watch(libraryRepositoryProvider).stats();
  final int captions = await (await ref.watch(phraseLibraryProvider).store).sizeBytes();
  return _StorageInfo(databaseBytes: bytes, cacheEntries: entries, captionBytes: captions, stats: stats);
});

/// Set by the menu to show what is known about the app.
final StateProvider<bool> aboutRequestProvider = StateProvider<bool>((Ref ref) => false);

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _backupBusy = false;
  final GlobalKey _about = GlobalKey();

  @override
  void initState() {
    super.initState();
    ref.listenManual<bool>(aboutRequestProvider, (bool? _, bool asked) {
      if (!asked) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(aboutRequestProvider.notifier).state = false;
        final BuildContext? place = _about.currentContext;
        if (place != null) unawaited(Scrollable.ensureVisible(place, duration: ZMotion.slow, curve: ZMotion.emphasized));
      });
    }, fireImmediately: true);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _apply(Future<bool> Function() action, {String? success}) async {
    final bool ok = await action();
    if (!mounted) return;
    if (ok) {
      if (success != null) _toast(success);
    } else {
      _toast(context.strings.changeNotSaved);
    }
  }

  Future<void> _exportBackup() async {
    final AppStrings strings = context.strings;
    setState(() => _backupBusy = true);
    try {
      final String json = await ref.read(backupServiceProvider).exportJson();
      final Uint8List bytes = Uint8List.fromList(utf8.encode(json));
      final Uri? uri = await FilePicker.saveFile(
        dialogTitle: strings.exportBackup,
        fileName: BackupService.suggestedFileName(),
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (uri == null) return;
      _toast(strings.backupSaved);
    } catch (_) {
      _toast(strings.saveFailed);
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    final AppStrings strings = context.strings;
    final bool confirmed = await _confirm(
      title: strings.restoreTitle,
      message: strings.restoreText,
      action: strings.restore,
    );
    if (!confirmed || !mounted) return;

    setState(() => _backupBusy = true);
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        dialogTitle: strings.importBackup,
        type: FileType.custom,
        allowedExtensions: <String>['json'],
      );
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      final String source = utf8.decode(bytes);
      await ref.read(backupServiceProvider).importJson(source);
      await refreshAfterImport(ref);
      if (mounted) _toast(context.strings.backupRestored);
    } on FormatException {
      _toast(strings.backupErrNot);
    } catch (error) {
      _toast(failureText(strings, error));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _clearCache() async {
    final AppDatabase database = ref.read(databaseProvider);
    await database.clearApiCache();
    if (!mounted) return;
    ref.invalidate(_storageInfoProvider);
    _toast(context.strings.cacheCleared);
  }

  Future<void> _clearHistory() async {
    if (!await confirmClearHistory(context)) return;
    await ref.read(libraryRepositoryProvider).clearHistory();
    if (!mounted) return;
    ref.read(recommendationsRevisionProvider.notifier).state++;
    _toast(context.strings.historyCleared);
  }

  Future<void> _resetProfile() async {
    final bool confirmed = await _confirm(
      title: context.strings.resetProfileTitle,
      message: context.strings.resetProfileHint,
      action: context.strings.reset,
    );
    if (!confirmed) return;
    await ref.read(settingsControllerProvider.notifier).resetRecommendationProfile();
    await ref.read(libraryRepositoryProvider).clearRecommendationControls();
    await ref.read(libraryRepositoryProvider).clearInterestSeeds();
    await ref.read(databaseProvider).settings.remove(LibraryImporter.summaryKey);
    if (!mounted) return;
    ref.read(recommendationsRevisionProvider.notifier).state++;
    _toast(context.strings.profileReset);
  }

  Future<void> _clearSearchHistory() async {
    final bool confirmed = await _confirm(
      title: '${context.strings.clearSearches}?',
      message: context.strings.clearSearchesText,
      action: context.strings.clear,
    );
    if (!confirmed) return;
    await ref.read(libraryRepositoryProvider).clearSearchHistory();
    if (mounted) _toast(context.strings.searchesCleared);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.strings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(action)),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final AppSettings settings = ref.watch(settingsControllerProvider);
    final AsyncValue<_StorageInfo> storage = ref.watch(_storageInfoProvider);

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: ZPageTitle(
            title: context.strings.settings,
            subtitle: context.strings.settingsSubtitle,
          ),
        ),
        SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(ZSpace.lg, 0, ZSpace.lg, ZSpace.xxl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _ProfileSection(),
                    _SettingsSection(
                      title: context.strings.appearance,
                      icon: Icons.palette_outlined,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.theme,
                          // Three words do not fit side by side on a phone.
                          control: MediaQuery.sizeOf(context).width < 600
                              ? _CodePicker(
                                  value: settings.theme.name,
                                  entries: <String, String>{
                                    ThemePreference.system.name: context.strings.themeSystem,
                                    ThemePreference.dark.name: context.strings.themeDark,
                                    ThemePreference.light.name: context.strings.themeLight,
                                  },
                                  onChanged: (String name) => _apply(
                                    () => ref
                                        .read(settingsControllerProvider.notifier)
                                        .setTheme(ThemePreference.values.byName(name)),
                                  ),
                                )
                              : SegmentedButton<ThemePreference>(
                            segments: <ButtonSegment<ThemePreference>>[
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.system,
                                label: Text(context.strings.themeSystem),
                              ),
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.dark,
                                label: Text(context.strings.themeDark),
                              ),
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.light,
                                label: Text(context.strings.themeLight),
                              ),
                            ],
                            selected: <ThemePreference>{settings.theme},
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              padding: WidgetStatePropertyAll<EdgeInsets>(
                                EdgeInsets.symmetric(horizontal: ZSpace.sm),
                              ),
                            ),
                            onSelectionChanged: (Set<ThemePreference> selection) {
                              _apply(
                                () => ref
                                    .read(settingsControllerProvider.notifier)
                                    .setTheme(selection.first),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.regionAndLanguage,
                      icon: Icons.public_rounded,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.region,
                          description: context.strings.regionHint,
                          control: _CodePicker(
                            value: settings.regionCode,
                            entries: <String, String>{
                              for (final String code in supportedRegions)
                                code: regionTitle(context.strings, code),
                            },
                            onChanged: (String code) => _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setRegion(code),
                            ),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.language,
                          description: context.strings.languageHint,
                          control: _CodePicker(
                            value: settings.languageCode,
                            entries: supportedLanguages,
                            onChanged: (String code) => _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setLanguage(code),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.playback,
                      icon: Icons.play_circle_outline_rounded,
                      children: <Widget>[
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.autoplay,
                          onChanged: (bool value) => _apply(
                            () => ref
                                .read(settingsControllerProvider.notifier)
                                .setAutoplay(value),
                          ),
                          title: Text(context.strings.autoplay),
                          subtitle: Text(context.strings.autoplayHint),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.resumePlayback,
                          onChanged: (bool value) => _apply(
                            () => ref
                                .read(settingsControllerProvider.notifier)
                                .setResumePlayback(value),
                          ),
                          title: Text(context.strings.resume),
                          subtitle: Text(context.strings.resumeHint),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.audioLanguage,
                          description: context.strings.audioLanguageHint,
                          control: _CodePicker(
                            key: const ValueKey<String>('audio-language'),
                            value: settings.audioLanguage,
                            entries: <String, String>{
                              'original': context.strings.audioOriginal,
                              'interface': context.strings.audioAsInterface,
                              for (final String code in audioLanguages) code: languageName(code),
                            },
                            onChanged: (String code) => _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setAudioLanguage(code),
                            ),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.startQuality,
                          description: context.strings.startQualityHint,
                          control: _CodePicker(
                            key: const ValueKey<String>('start-quality'),
                            value: settings.bestQualityAtStart ? 'best' : 'fullHd',
                            entries: <String, String>{
                              'fullHd': 'Full HD (1080p)',
                              'best': context.strings.startQualityBest,
                            },
                            onChanged: (String code) => _apply(
                              () => ref.read(settingsControllerProvider.notifier).setBestQualityAtStart(code == 'best'),
                            ),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.speedDefault,
                          description: context.strings.speedDefaultHint,
                          control: _CodePicker(
                            key: const ValueKey<String>('default-speed'),
                            value: '${settings.defaultSpeed}',
                            entries: <String, String>{
                              for (final double v in <double>{0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, settings.defaultSpeed})
                                '$v': formatSpeed(v, settings.languageCode),
                            },
                            onChanged: (String v) => _apply(
                              () => ref.read(settingsControllerProvider.notifier).setDefaultSpeed(double.parse(v)),
                            ),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.preload,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setPreload(value),
                          ),
                          title: Text(context.strings.preload),
                          subtitle: Text(context.strings.preloadHint),
                        ),
                        if (isAndroid) ...<Widget>[
                          Divider(height: ZSpace.lg, color: c.border),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: settings.backgroundPlayback,
                            onChanged: (bool value) => _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setBackgroundPlayback(value),
                            ),
                            title: Text(context.strings.backgroundPlayback),
                            subtitle: Text(context.strings.backgroundPlaybackHint),
                          ),
                        ],
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.zettiSound,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setZettiSound(value),
                          ),
                          title: Text(context.strings.zettiSounds),
                          subtitle: Text(context.strings.zettiSoundsHint),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.tunnel,
                      icon: Icons.download_for_offline_outlined,
                      children: <Widget>[
                        SwitchListTile.adaptive(
                          key: const ValueKey<String>('tunnel-on'),
                          contentPadding: EdgeInsets.zero,
                          value: settings.tunnel,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setTunnel(value),
                          ),
                          title: Text(context.strings.tunnel),
                          subtitle: Text(context.strings.tunnelHint),
                        ),
                        if (settings.tunnel) ...<Widget>[
                          if (isAndroid) ...<Widget>[
                            Divider(height: ZSpace.lg, color: c.border),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              value: settings.tunnelOnMobile,
                              onChanged: (bool value) => _apply(
                                () => ref.read(settingsControllerProvider.notifier).setTunnelOnMobile(value),
                              ),
                              title: Text(context.strings.tunnelMobile),
                              subtitle: Text(context.strings.tunnelMobileHint),
                            ),
                          ],
                          Divider(height: ZSpace.lg, color: c.border),
                          _SettingRow(
                            title: context.strings.tunnelLimit,
                            control: _CodePicker(
                              value: '${settings.tunnelLimitMb}',
                              entries: <String, String>{
                                for (final int mb in const <int>[500, 1000, 2000, 5000, 10000])
                                  '$mb': formatBytes(context.strings, mb * 1024 * 1024),
                              },
                              onChanged: (String mb) => _apply(
                                () => ref.read(settingsControllerProvider.notifier).setTunnelLimit(int.parse(mb)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    _SettingsSection(
                      title: 'Vertical',
                      subtitle: context.strings.verticalHint,
                      icon: Icons.smartphone_outlined,
                      children: <Widget>[
                        SwitchListTile.adaptive(
                          key: const ValueKey<String>('vertical-on'),
                          contentPadding: EdgeInsets.zero,
                          value: settings.vertical,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setVertical(value),
                          ),
                          title: const Text('Vertical'),
                          subtitle: Text(context.strings.verticalSettingHint),
                        ),
                        if (settings.vertical) ...<Widget>[
                          if (isAndroid) ...<Widget>[
                            Divider(height: ZSpace.lg, color: c.border),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              value: settings.verticalAheadOnMobile,
                              onChanged: (bool value) => _apply(
                                () => ref.read(settingsControllerProvider.notifier).setVerticalAheadOnMobile(value),
                              ),
                              title: Text(context.strings.verticalMobile),
                              subtitle: Text(context.strings.verticalMobileHint),
                            ),
                          ],
                          Divider(height: ZSpace.lg, color: c.border),
                          _SettingRow(
                            title: context.strings.verticalReminder,
                            description: context.strings.verticalReminderHint,
                            control: _CodePicker(
                              value: '${settings.verticalReminderMinutes}',
                              entries: <String, String>{
                                '0': context.strings.never,
                                for (final int m in const <int>[10, 20, 30, 45, 60]) '$m': context.strings.minutesShort(m),
                              },
                              onChanged: (String m) => _apply(
                                () => ref.read(settingsControllerProvider.notifier).setVerticalReminder(int.parse(m)),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.sources,
                      subtitle: context.strings.sourcesHint,
                      icon: Icons.hub_outlined,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.invidiousServers,
                          description: settings.invidiousServers.isEmpty
                              ? context.strings.invidiousServersUsual
                              : settings.invidiousServers.map((String s) => Uri.parse(s).host).join(', '),
                          control: OutlinedButton(
                            onPressed: () async {
                              final List<String>? servers = await showDialog<List<String>>(
                                context: context,
                                builder: (_) => ServersDialog(servers: settings.invidiousServers),
                              );
                              if (servers == null) return;
                              await _apply(() => ref.read(settingsControllerProvider.notifier).setInvidiousServers(servers));
                            },
                            child: Text(context.strings.manage),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.usePiped,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setUsePiped(value),
                          ),
                          title: Text(context.strings.usePiped),
                          subtitle: Text(context.strings.usePipedHint),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.privacy,
                      subtitle: context.strings.privacySubtitle,
                      icon: Icons.shield_outlined,
                      children: <Widget>[
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.recordHistory,
                          onChanged: (bool value) => _apply(
                            () => ref
                                .read(settingsControllerProvider.notifier)
                                .setRecordHistory(value),
                          ),
                          title: Text(context.strings.recordHistory),
                          subtitle: Text(context.strings.recordHistoryHint),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.keepCaptions,
                          onChanged: (bool value) => _apply(
                            () => ref.read(settingsControllerProvider.notifier).setKeepCaptions(value),
                          ),
                          title: Text(context.strings.keepCaptions),
                          subtitle: Text(context.strings.keepCaptionsHint),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: settings.personalization,
                          onChanged: (bool value) async {
                            await _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setPersonalization(value),
                            );
                            ref.read(recommendationsRevisionProvider.notifier).state++;
                          },
                          title: Text(context.strings.personalFeed),
                          subtitle: Text(context.strings.personalFeedHint),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.interests,
                          description: context.strings.interestsHint,
                          control: OutlinedButton(
                            onPressed: () => context.push('/interests'),
                            child: Text(context.strings.manage),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.resetProfile,
                          description: context.strings.resetProfileHint,
                          control: OutlinedButton(
                            onPressed: _resetProfile,
                            child: Text(context.strings.reset),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.clearHistory,
                          description: context.strings.clearHistoryText,
                          control: OutlinedButton(
                            onPressed: _clearHistory,
                            child: Text(context.strings.clear),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.clearSearches,
                          description: context.strings.clearSearchesText,
                          control: OutlinedButton(
                            onPressed: _clearSearchHistory,
                            child: Text(context.strings.clear),
                          ),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.transfer,
                      subtitle: context.strings.transferSubtitle,
                      icon: Icons.swap_horiz_rounded,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.ytrTitle,
                          description: context.strings.ytrSubtitle,
                          control: FilledButton.tonal(
                            onPressed: () => context.push('/youtube-transfer'),
                            child: Text(context.strings.manage),
                          ),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.data,
                      subtitle: context.strings.dataSubtitle,
                      icon: Icons.inventory_2_outlined,
                      children: <Widget>[
                        storage.when(
                          skipLoadingOnReload: true,
                          data: (_StorageInfo value) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                spacing: ZSpace.lg,
                                runSpacing: ZSpace.sm,
                                children: <Widget>[
                                  _Stat(
                                    label: context.strings.statDatabase,
                                    value: formatBytes(context.strings, value.databaseBytes),
                                  ),
                                  _Stat(
                                    label: context.strings.captionsSize,
                                    value: formatBytes(context.strings, value.captionBytes),
                                  ),
                                  _Stat(label: context.strings.statCached, value: context.strings.number(value.cacheEntries)),
                                  _Stat(label: context.strings.likes, value: context.strings.number(value.stats.likes)),
                                  _Stat(label: context.strings.history, value: context.strings.number(value.stats.history)),
                                  _Stat(label: context.strings.subscriptions, value: context.strings.number(value.stats.subscriptions)),
                                ],
                              ),
                              const SizedBox(height: ZSpace.md),
                            ],
                          ),
                          loading: () => const Padding(
                            padding: EdgeInsets.symmetric(vertical: ZSpace.md),
                            child: LinearProgressIndicator(),
                          ),
                          error: (Object error, StackTrace stack) => Text(
                            failureText(context.strings, error),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.danger),
                          ),
                        ),
                        Wrap(
                          spacing: ZSpace.sm,
                          runSpacing: ZSpace.sm,
                          children: <Widget>[
                            OutlinedButton.icon(
                              onPressed: _backupBusy ? null : _exportBackup,
                              icon: const Icon(Icons.ios_share_rounded, size: 17),
                              label: Text(context.strings.exportBackup),
                            ),
                            OutlinedButton.icon(
                              onPressed: _backupBusy ? null : _importBackup,
                              icon: const Icon(Icons.settings_backup_restore_rounded, size: 17),
                              label: Text(context.strings.importBackup),
                            ),
                            OutlinedButton.icon(
                              onPressed: _clearCache,
                              icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                              label: Text(context.strings.clearCache),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey<String>('captions-clear'),
                              onPressed: () async {
                                await ref.read(phraseLibraryProvider).clear();
                                ref.invalidate(_storageInfoProvider);
                              },
                              icon: const Icon(Icons.subtitles_off_outlined, size: 17),
                              label: Text(context.strings.captionsClear),
                            ),
                          ],
                        ),
                        const SizedBox(height: ZSpace.sm),
                        Text(
                          context.strings.backupHint,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.shareZentro,
                      subtitle: context.strings.shareZentroHint,
                      icon: Icons.share_outlined,
                      children: <Widget>[
                        Wrap(
                          spacing: ZSpace.md,
                          runSpacing: ZSpace.md,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(ZSpace.sm),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(ZRadius.md),
                              ),
                              child: QrImageView(
                                data: kZentroDownloadUrl,
                                version: QrVersions.auto,
                                size: 132,
                                semanticsLabel: context.strings.shareZentro,
                              ),
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  SelectableText(
                                    kZentroDownloadUrl,
                                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.textSecondary),
                                  ),
                                  const SizedBox(height: ZSpace.sm),
                                  Wrap(
                                    spacing: ZSpace.xs,
                                    runSpacing: ZSpace.xs,
                                    children: <Widget>[
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          await Clipboard.setData(
                                            const ClipboardData(text: kZentroDownloadUrl),
                                          );
                                          if (mounted) _toast(this.context.strings.linkCopied);
                                        },
                                        icon: const Icon(Icons.link_rounded, size: 16),
                                        label: Text(context.strings.copyLink),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: () => SharePlus.instance.share(
                                          ShareParams(text: kZentroDownloadUrl, subject: 'Zentro'),
                                        ),
                                        icon: const Icon(Icons.share_outlined, size: 16),
                                        label: Text(context.strings.share),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    _SettingsSection(
                      key: _about,
                      title: context.strings.about,
                      icon: Icons.info_outline_rounded,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const ZAppTile(size: 64),
                            const SizedBox(width: ZSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text('Zentro', style: Theme.of(context).textTheme.headlineSmall),
                                  const SizedBox(height: 2),
                                  Text(
                                    context.strings.version(appVersion),
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: ZSpace.md),
                        Text(
                          context.strings.aboutText,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.textSecondary, height: 1.55),
                        ),
                        const SizedBox(height: ZSpace.md),
                        Wrap(
                          spacing: ZSpace.xs,
                          runSpacing: ZSpace.xs,
                          children: <Widget>[
                            TextButton.icon(
                              onPressed: () => showLicensePage(
                                context: context,
                                applicationName: appName,
                                applicationVersion: appVersion,
                              ),
                              icon: const Icon(Icons.description_outlined, size: 16),
                              label: Text(context.strings.licenses),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

}

class _ProfileSection extends ConsumerWidget {
  const _ProfileSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppStrings strings = context.strings;
    final LocalProfile profile = ref.watch(profileProvider).profile;
    return _SettingsSection(
      title: strings.profile,
      icon: Icons.person_outline_rounded,
      children: <Widget>[
        Row(
          children: <Widget>[
            PersonAvatar(name: profile.name, avatar: profile.avatar, photo: profile.photo, size: 48),
            const SizedBox(width: ZSpace.md),
            Expanded(
              child: _SettingRow(
                title: profile.name.isEmpty ? strings.profileNoName : profile.name,
                description: strings.profileHint,
                control: OutlinedButton(
                  key: const ValueKey<String>('edit-profile'),
                  onPressed: () => showDialog<void>(context: context, builder: (_) => const ProfileEditor()),
                  child: Text(strings.profileEdit),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: ZSpace.lg),
      child: Container(
        padding: const EdgeInsets.all(ZSpace.lg),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZRadius.lg),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(ZRadius.sm),
                  ),
                  child: Icon(icon, size: 18, color: c.accentStrong),
                ),
                const SizedBox(width: ZSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title, style: Theme.of(context).textTheme.titleMedium),
                      if (subtitle != null) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: ZSpace.md),
            // Rows draw their hover and tap effects on this layer.
            Material(
              type: MaterialType.transparency,
              child: ListTileTheme.merge(
                titleTextStyle: Theme.of(context).textTheme.titleSmall,
                subtitleTextStyle: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: c.textMuted, height: 1.4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.title, this.description, required this.control});

  final String title;
  final String? description;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool narrow = constraints.maxWidth < 620;
        final Widget text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (description != null) ...<Widget>[
              const SizedBox(height: 3),
              Text(
                description!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: ZScheme.of(context).textMuted,
                  height: 1.4,
                ),
              ),
            ],
          ],
        );
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              text,
              const SizedBox(height: ZSpace.sm),
              Align(alignment: Alignment.centerLeft, child: control),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(child: text),
            const SizedBox(width: ZSpace.lg),
            Flexible(child: Align(alignment: Alignment.centerRight, child: control)),
          ],
        );
      },
    );
  }
}

class _CodePicker extends StatelessWidget {
  const _CodePicker({super.key, required this.value, required this.entries, required this.onChanged});

  final String value;
  final Map<String, String> entries;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return SizedBox(
      width: 240,
      child: DropdownButtonFormField<String>(
        // DropdownMenu's overlay orphans a blank box when the locale changes
        // mid-close; the classic dropdown route dismisses cleanly.
        initialValue: entries.containsKey(value) ? value : entries.keys.first,
        isDense: true,
        isExpanded: true,
        dropdownColor: c.surfaceRaised,
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          filled: true,
          fillColor: c.surfaceAlt,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZRadius.md),
            borderSide: BorderSide(color: c.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZRadius.md),
            borderSide: BorderSide(color: c.border),
          ),
        ),
        items: <DropdownMenuItem<String>>[
          for (final MapEntry<String, String> entry in entries.entries)
            DropdownMenuItem<String>(value: entry.key, child: Text(entry.value, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (String? selection) {
          if (selection != null && selection != value) onChanged(selection);
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(value, style: Theme.of(context).textTheme.titleMedium),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.textMuted),
        ),
      ],
    );
  }
}

