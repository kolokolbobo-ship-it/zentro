import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/library_import/import_control.dart';
import '../data/library_import/library_importer.dart';
import '../data/library_import/imported_library.dart';
import '../data/youtube_account/browser_session.dart';
import '../data/youtube_account/youtube_session.dart';
import '../data/youtube_account/youtube_transfer.dart';
import 'providers.dart';

@immutable
class YouTubeTransferState {
  const YouTubeTransferState({
    this.connected = false,
    this.asked = false,
    this.feedAt,
    this.importedAt,
    this.working = false,
    this.part,
    this.expired = false,
  });

  /// The person signed in to YouTube here.
  final bool connected;

  /// Whether the offer after the welcome has been shown.
  final bool asked;
  final DateTime? feedAt;
  final DateTime? importedAt;

  /// Reading or writing, and what at the moment.
  final bool working;
  final YouTubePart? part;

  /// Google ended the session. The feed stays until somebody reconnects.
  final bool expired;

  YouTubeTransferState copyWith({
    bool? connected,
    bool? asked,
    DateTime? feedAt,
    DateTime? importedAt,
    bool? working,
    YouTubePart? Function()? part,
    bool? expired,
  }) => YouTubeTransferState(
    connected: connected ?? this.connected,
    asked: asked ?? this.asked,
    feedAt: feedAt ?? this.feedAt,
    importedAt: importedAt ?? this.importedAt,
    working: working ?? this.working,
    part: part == null ? this.part : part(),
    expired: expired ?? this.expired,
  );
}

/// What one transfer brought. [feed] is the number of recommendations.
typedef YouTubeTransferResult = ({int feed, ImportResult library, bool partial});

/// Connects the person's YouTube, brings what it knows into Zentro, and keeps
/// the recommendations up to date. All of it happens on this device.
class YouTubeTransferController extends StateNotifier<YouTubeTransferState> {
  YouTubeTransferController(this._ref, this._session) : super(const YouTubeTransferState()) {
    ready = _load();
  }

  static const String _key = 'youtube.transfer';
  static const Duration _feedAge = Duration(hours: 6);

  final Ref _ref;
  final YouTubeSession _session;

  /// Whether a connection exists is known once this is done.
  late final Future<void> ready;
  ImportCancelToken? _cancel;
  Future<void>? _refreshing;

  YouTubeTransfer get _transfer => YouTubeTransfer(_ref.read(databaseProvider), _session);
  String get _language => _ref.read(settingsControllerProvider).languageCode;

  /// For the offer after the welcome: once, and where it can work.
  bool get offer => _session.available && !state.connected && !state.asked;

  Future<void> _load() async {
    try {
      final String? saved = await _ref.read(databaseProvider).settings.get(_key);
      if (saved == null || !mounted) return;
      final Map<String, dynamic> json = jsonDecode(saved) as Map<String, dynamic>;
      DateTime? time(String key) => json[key] is int ? DateTime.fromMillisecondsSinceEpoch(json[key] as int) : null;
      state = YouTubeTransferState(
        connected: json['connected'] == true,
        asked: json['asked'] == true,
        expired: json['expired'] == true,
        feedAt: time('feedAt'),
        importedAt: time('importedAt'),
      );
    } catch (_) {
      // Unreadable: the person connects again.
    }
  }

  Future<void> _save() => _ref.read(databaseProvider).settings.set(
    _key,
    jsonEncode(<String, Object?>{
      'connected': state.connected,
      'asked': state.asked,
      'expired': state.expired,
      'feedAt': ?state.feedAt?.millisecondsSinceEpoch,
      'importedAt': ?state.importedAt?.millisecondsSinceEpoch,
    }),
  );

  Future<void> markAsked() async {
    await ready;
    state = state.copyWith(asked: true);
    await _save();
  }

  /// Installed browsers to choose from, if this system needs one.
  List<SystemBrowser> get browsers => _session.browsers;

  /// Opens Google's page. False when the person closed it.
  Future<bool> connect({required String title, SystemBrowser? browser}) async {
    await ready;
    if (!await _session.signIn(title: title, browser: browser)) return false;
    // Cookies alone prove nothing: YouTube has to say it knows the person.
    if (!await _session.check()) throw const YouTubeSessionException(YouTubeSessionError.signedOut);
    state = state.copyWith(connected: true, asked: true, expired: false);
    await _save();
    return true;
  }

  void cancel() => _cancel?.cancel();

  /// The recommendations and the library. Run again, it adds only what is new.
  Future<YouTubeTransferResult> bring() async {
    if (state.working) throw const ImportCancelled();
    final ImportCancelToken cancel = _cancel = ImportCancelToken();
    void part(YouTubePart part) {
      if (mounted) state = state.copyWith(part: () => part);
    }

    state = state.copyWith(working: true);
    try {
      await _refreshing;
      part(YouTubePart.feed);
      final int feed = await _transfer.refreshFeed(language: _language, stillWanted: () => !cancel.isCancelled);
      cancel.throwIfCancelled();
      final ImportedLibrary data = await _transfer.library(language: _language, cancel: cancel, onPart: part);
      final ImportResult result = await LibraryImporter(_ref.read(databaseProvider)).apply(
        data,
        // Someone who switched history off should not get one by surprise.
        history: _ref.read(settingsControllerProvider).recordHistory,
        cancel: cancel,
      );
      final DateTime now = DateTime.now();
      if (mounted) {
        state = state.copyWith(feedAt: now, importedAt: now, expired: false);
        await _save();
        _ref.read(libraryRevisionProvider.notifier).state++;
        _ref.read(recommendationsRevisionProvider.notifier).state++;
      }
      return (feed: feed, library: result, partial: data.partial);
    } on YouTubeSessionException catch (error) {
      await _failed(error);
      rethrow;
    } finally {
      if (mounted) state = state.copyWith(working: false, part: () => null);
      if (identical(_cancel, cancel)) _cancel = null;
      unawaited(_session.rest());
    }
  }

  /// Asks YouTube for new recommendations if the last ones are older than
  /// [age]. Quiet: without a connection the old ones simply stay.
  Future<void> refreshFeed({Duration age = _feedAge}) => _refreshing ??= _refreshFeed(age).whenComplete(() {
    _refreshing = null;
  });

  Future<void> _refreshFeed(Duration age) async {
    await ready;
    if (!mounted || !state.connected || state.expired || state.working) return;
    if (!_ref.read(settingsControllerProvider).personalization) return;
    final DateTime? last = state.feedAt;
    if (last != null && DateTime.now().difference(last).abs() < age) return;
    try {
      final int count = await _transfer.refreshFeed(
        language: _language,
        stillWanted: () => mounted && state.connected,
      );
      if (!mounted || !state.connected) return;
      state = state.copyWith(feedAt: DateTime.now());
      await _save();
      if (count > 0) _ref.read(recommendationsRevisionProvider.notifier).state++;
    } on YouTubeSessionException catch (error) {
      await _failed(error);
    } catch (_) {
      // The feed is a bonus and must never break the home page.
    } finally {
      if (!state.working) unawaited(_session.rest());
    }
  }

  Future<void> _failed(YouTubeSessionException error) async {
    if (!mounted || error.error != YouTubeSessionError.signedOut || !state.connected) return;
    state = state.copyWith(expired: true);
    await _save();
  }

  /// Forgets the YouTube session and the feed. The library stays.
  Future<void> disconnect() async {
    await ready;
    if (!state.connected) return;
    cancel();
    state = const YouTubeTransferState(asked: true);
    await _save();
    await _transfer.forgetFeed();
    if (mounted) _ref.read(recommendationsRevisionProvider.notifier).state++;
    await _session.signOut();
  }
}

final Provider<YouTubeSession> youTubeSessionProvider = Provider<YouTubeSession>((Ref ref) => YouTubeSession());

final StateNotifierProvider<YouTubeTransferController, YouTubeTransferState> youTubeTransferProvider =
    StateNotifierProvider<YouTubeTransferController, YouTubeTransferState>(
      (Ref ref) => YouTubeTransferController(ref, ref.watch(youTubeSessionProvider)),
    );
