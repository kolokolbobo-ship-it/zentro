import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/constants.dart';
import '../../core/share_links.dart';
import '../../playback/audio_handler.dart';
import '../../core/failures.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../data/backup/backup_service.dart';
import '../../data/local/app_database.dart';
import '../../data/local/daos/library_dao.dart';
import '../../data/settings/app_settings.dart';
import '../../design/components.dart';
import '../../design/logo.dart';
import '../../design/tokens.dart';

class _StorageInfo {
  const _StorageInfo({
    required this.databaseBytes,
    required this.cacheEntries,
    required this.stats,
  });

  final int databaseBytes;
  final int cacheEntries;
  final LibraryStats stats;
}

final _storageInfoProvider = FutureProvider.autoDispose<_StorageInfo>((Ref ref) async {
  final AppDatabase database = ref.watch(databaseProvider);
  final int bytes = await database.fileSizeBytes();
  final int entries = await database.cache.entryCount();
  final LibraryStats stats = await ref.watch(libraryRepositoryProvider).stats();
  return _StorageInfo(databaseBytes: bytes, cacheEntries: entries, stats: stats);
});

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _backupBusy = false;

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
      _toast('The change could not be saved. Try again.');
    }
  }

  Future<void> _exportBackup() async {
    setState(() => _backupBusy = true);
    try {
      final String json = await ref.read(backupServiceProvider).exportJson();
      final Uint8List bytes = Uint8List.fromList(utf8.encode(json));
      final Uri? uri = await FilePicker.saveFile(
        dialogTitle: 'Export Zentro backup',
        fileName: BackupService.suggestedFileName(),
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (uri == null) return;
      _toast('Backup exported. It does not include your API key.');
    } on AppFailure catch (failure) {
      _toast(failure.message);
    } catch (error) {
      _toast('The backup could not be exported: $error');
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Restore a backup?'),
        content: const Text(
          'Restoring replaces the videos, channels, history, likes, subscriptions, '
          'recommendation controls, search history and settings stored on this device. The API key is never part of a backup.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.strings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Restore')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _backupBusy = true);
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        dialogTitle: 'Choose a Zentro backup',
        type: FileType.custom,
        allowedExtensions: <String>['json'],
      );
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      final String source = utf8.decode(bytes);
      await ref.read(backupServiceProvider).importJson(source);
      await ref.read(settingsControllerProvider.notifier).reload();
      ref.invalidate(_storageInfoProvider);
      _toast('Backup restored.');
    } on AppFailure catch (failure) {
      _toast(failure.message);
    } on FormatException {
      _toast('That file is not UTF-8 JSON, so it was not restored.');
    } catch (error) {
      _toast('The backup could not be restored: $error');
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _clearCache() async {
    final AppDatabase database = ref.read(databaseProvider);
    await database.clearApiCache();
    ref.invalidate(_storageInfoProvider);
    _toast('Metadata cache cleared.');
  }

  Future<void> _clearHistory() async {
    final bool confirmed = await _confirm(
      title: 'Clear watch history?',
      message: 'This removes every saved position and history entry. Likes, hidden categories and subscriptions stay.',
      action: 'Clear history',
    );
    if (!confirmed) return;
    await ref.read(libraryRepositoryProvider).clearHistory();
    ref.read(recommendationsRevisionProvider.notifier).state++;
    ref.invalidate(_storageInfoProvider);
    _toast('Watch history cleared.');
  }

  Future<void> _resetProfile() async {
    final bool confirmed = await _confirm(
      title: 'Reset recommendation profile?',
      message:
          'Zentro will forget learned interests from now on, and clear hidden categories and dismissed videos. '
          'Watch history and likes themselves are kept.',
      action: 'Reset profile',
    );
    if (!confirmed) return;
    await ref.read(settingsControllerProvider.notifier).resetRecommendationProfile();
    await ref.read(libraryRepositoryProvider).clearRecommendationControls();
    ref.read(recommendationsRevisionProvider.notifier).state++;
    ref.invalidate(_storageInfoProvider);
    _toast('Recommendation profile reset.');
  }

  Future<void> _clearSearchHistory() async {
    final bool confirmed = await _confirm(
      title: 'Clear search history?',
      message: 'Recent searches will be removed from this device.',
      action: 'Clear searches',
    );
    if (!confirmed) return;
    await ref.read(libraryRepositoryProvider).clearSearchHistory();
    ref.invalidate(_storageInfoProvider);
    _toast('Search history cleared.');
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
            subtitle: context.strings.tuneSubtitle,
            trailing: IconButton(
              tooltip: 'Refresh storage',
              onPressed: () {
                ref.invalidate(_storageInfoProvider);
              },
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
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
                    _SettingsSection(
                      title: context.strings.settingsAppearance,
                      subtitle: context.strings.darkDefaultSubtitle,
                      icon: Icons.palette_outlined,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.theme,
                          description: 'Choose how surfaces and text are rendered.',
                          control: SegmentedButton<ThemePreference>(
                            segments: <ButtonSegment<ThemePreference>>[
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.system,
                                label: Text(context.strings.themeSystem),
                                icon: Icon(Icons.brightness_auto_rounded, size: 17),
                              ),
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.dark,
                                label: Text(context.strings.themeDark),
                                icon: Icon(Icons.dark_mode_outlined, size: 17),
                              ),
                              ButtonSegment<ThemePreference>(
                                value: ThemePreference.light,
                                label: Text(context.strings.themeLight),
                                icon: Icon(Icons.light_mode_outlined, size: 17),
                              ),
                            ],
                            selected: <ThemePreference>{settings.theme},
                            showSelectedIcon: false,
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
                      title: context.strings.settingsRegion,
                      subtitle: context.strings.regionSubtitle,
                      icon: Icons.public_rounded,
                      children: <Widget>[
                        _SettingRow(
                          title: context.strings.region,
                          description: 'Used for the home feed and trending categories.',
                          control: _CodePicker(
                            value: settings.regionCode,
                            entries: supportedRegions,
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
                      title: context.strings.settingsPlayback,
                      subtitle: context.strings.playbackSubtitle,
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
                        if (isAndroid) ...<Widget>[
                          Divider(height: ZSpace.lg, color: c.border),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: settings.backgroundPlayback,
                            onChanged: (bool value) async {
                              await _apply(
                                () => ref
                                    .read(settingsControllerProvider.notifier)
                                    .setBackgroundPlayback(value),
                              );
                              activeAudioHandler?.setEnabled(value);
                            },
                            title: const Text('Background playback'),
                            subtitle: const Text(
                              'Keep playing with the screen off, with lock-screen and notification controls.',
                            ),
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
                      title: context.strings.settingsPrivacy,
                      subtitle: 'Recommendations are computed on this device from your watching here. Nothing is tracked outside Zentro.',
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
                          value: settings.personalization,
                          onChanged: (bool value) async {
                            await _apply(
                              () => ref
                                  .read(settingsControllerProvider.notifier)
                                  .setPersonalization(value),
                            );
                            ref.read(recommendationsRevisionProvider.notifier).state++;
                          },
                          title: const Text('Personalized home feed'),
                          subtitle: const Text(
                            'Uses only this device\'s watch history and likes to rank Home. Off means plain trending.',
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: 'Your interests',
                          description: 'See what the feed learned, hide categories, or undo a hide.',
                          control: OutlinedButton(
                            onPressed: () => context.push('/interests'),
                            child: const Text('Manage'),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: 'Reset recommendation profile',
                          description: 'Forget learned interests, hidden categories and dismissed videos. Watch history and likes are kept.',
                          control: OutlinedButton(
                            onPressed: _resetProfile,
                            child: const Text('Reset profile'),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.clearAllHistory,
                          description: 'Remove saved positions and every watch history entry.',
                          control: OutlinedButton(
                            onPressed: _clearHistory,
                            child: Text(context.strings.clearAllHistory),
                          ),
                        ),
                        Divider(height: ZSpace.lg, color: c.border),
                        _SettingRow(
                          title: context.strings.clearSearchHistory,
                          description: 'Forget the queries used in search suggestions.',
                          control: OutlinedButton(
                            onPressed: _clearSearchHistory,
                            child: Text(context.strings.clearSearchHistory),
                          ),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: context.strings.settingsData,
                      subtitle: 'Everything Zentro knows lives in a local SQLite database.',
                      icon: Icons.inventory_2_outlined,
                      children: <Widget>[
                        storage.when(
                          data: (_StorageInfo value) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Wrap(
                                spacing: ZSpace.lg,
                                runSpacing: ZSpace.sm,
                                children: <Widget>[
                                  _Stat(label: 'Database', value: formatBytes(value.databaseBytes)),
                                  _Stat(label: 'Cached pages', value: '${value.cacheEntries}'),
                                  _Stat(label: 'Likes', value: '${value.stats.likes}'),
                                  _Stat(label: 'History', value: '${value.stats.history}'),
                                  _Stat(label: 'Subscriptions', value: '${value.stats.subscriptions}'),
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
                            userFailureMessage(error),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.danger),
                          ),
                        ),
                        Wrap(
                          spacing: ZSpace.sm,
                          runSpacing: ZSpace.sm,
                          children: <Widget>[
                            FilledButton.icon(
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
                              label: Text(context.strings.clearApiCache),
                            ),
                          ],
                        ),
                        const SizedBox(height: ZSpace.sm),
                        Text(
                          'Backups are plain JSON and include your library plus settings, but never the API key.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ),
                    _SettingsSection(
                      title: 'Share Zentro',
                      subtitle: 'Scan to open the official download page, or send the link to a friend.',
                      icon: Icons.share_outlined,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                              ),
                            ),
                            const SizedBox(width: ZSpace.md),
                            Expanded(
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
                                          _toast('Link copied.');
                                        },
                                        icon: const Icon(Icons.link_rounded, size: 16),
                                        label: const Text('Copy link'),
                                      ),
                                      FilledButton.tonalIcon(
                                        onPressed: () => SharePlus.instance.share(
                                          ShareParams(text: kZentroDownloadUrl, subject: 'Zentro'),
                                        ),
                                        icon: const Icon(Icons.share_outlined, size: 16),
                                        label: const Text('Share'),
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
                      title: context.strings.settingsAbout,
                      subtitle: 'A local-first video app for Windows and Android.',
                      icon: Icons.info_outline_rounded,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const ZAppTile(size: 64, showGlow: false),
                            const SizedBox(width: ZSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text('Zentro', style: Theme.of(context).textTheme.headlineSmall),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Version $appVersion  ·  ${getPlatformLabel()}',
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: ZSpace.md),
                        Text(
                          'Metadata and search come from keyless sources (YouTube.js sidecar, Piped/Invidious fallbacks) — no API key, no quota. Playback uses Zentro\'s own '
                          'MediaKit player with direct or fallback stream sources. Zentro does not bypass ads, '
                          'DRM, or collect telemetry. It is not affiliated with Google or YouTube.',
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
                                applicationLegalese: 'Local-first. No accounts. No telemetry.',
                              ),
                              icon: const Icon(Icons.description_outlined, size: 16),
                              label: const Text('Third-party licenses'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: ZSpace.sm),
                    Center(
                      child: Text(
                        'Made for watching, without the noise.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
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

String getPlatformLabel() {
  if (isWindows) return 'Windows';
  if (isAndroid) return 'Android';
  if (isDesktop) return 'Desktop';
  return 'Unknown platform';
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.children,
  });

  final String title;
  final String subtitle;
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
              crossAxisAlignment: CrossAxisAlignment.start,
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
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: ZSpace.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.title, required this.description, required this.control});

  final String title;
  final String description;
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
            const SizedBox(height: 3),
            Text(
              description,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: ZScheme.of(context).textMuted,
                height: 1.4,
              ),
            ),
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
  const _CodePicker({required this.value, required this.entries, required this.onChanged});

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
            DropdownMenuItem<String>(value: entry.key, child: Text('${entry.value} (${entry.key})')),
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

