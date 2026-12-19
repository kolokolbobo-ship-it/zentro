import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'strings_de.dart';
import 'strings_en.dart';
import 'strings_es.dart';
import 'strings_fr.dart';
import 'strings_hi.dart';
import 'strings_it.dart';
import 'strings_ja.dart';
import 'strings_ko.dart';
import 'strings_pl.dart';
import 'strings_pt.dart';
import 'strings_ru.dart';
import 'strings_tr.dart';
import 'strings_uk.dart';

/// Interface texts in every language offered in Settings.
///
/// Texts live in one map per language (`strings_xx.dart`). A key missing from
/// a language falls back to English, and `test/l10n_test.dart` fails when a
/// language loses a key, a placeholder or a plural form.
class AppStrings {
  const AppStrings(this.languageCode, this.values);

  final String languageCode;
  final Map<String, String> values;

  String _text(String key) => values[key] ?? stringsEn[key]!;

  List<String> _list(String key) => _text(key).split('|');

  String _fill(String key, Map<String, Object> arguments) {
    return _text(key).replaceAllMapped(
      RegExp(r'\{(\w+)\}'),
      (Match match) => '${arguments[match[1]] ?? match[0]}',
    );
  }

  /// Plural forms are separated by `|`: one|other, one|few|many for Slavic
  /// languages, a single form for Japanese and Korean. [shown] replaces the
  /// digits, for example with "1.5K"; such a number is worded like a thousand.
  String _plural(String key, int n, String? shown) {
    final List<String> forms = _list(key);
    final String form = switch (forms.length) {
      1 => forms[0],
      2 => Intl.pluralLogic<String>(
        shown != null && n >= 1000 ? 1000 : n,
        one: forms[0],
        other: forms[1],
        locale: languageCode,
      ),
      _ => Intl.pluralLogic<String>(
        shown != null && n >= 1000 ? 1000 : n,
        one: forms[0],
        few: forms[1],
        many: forms[2],
        other: forms[2],
        locale: languageCode,
      ),
    };
    return form.replaceAll('{n}', shown ?? number(n));
  }

  /// A whole number with the separators of the language.
  String number(int value) => NumberFormat.decimalPattern(languageCode).format(value);

  String get home => _text('home');
  String get search => _text('search');
  String get library => _text('library');
  String get settings => _text('settings');
  String get all => _text('all');
  String get play => _text('play');
  String get pause => _text('pause');
  String get replay => _text('replay');
  String get retry => _text('retry');
  String get cancel => _text('cancel');
  String get close => _text('close');
  String get back => _text('back');
  String get more => _text('more');
  String get refresh => _text('refresh');
  String get clear => _text('clear');
  String get delete => _text('delete');
  String get save => _text('save');
  String get undo => _text('undo');
  String get viewAll => _text('viewAll');
  String get loadMore => _text('loadMore');
  String get copyLink => _text('copyLink');
  String get linkCopied => _text('linkCopied');
  String get share => _text('share');
  String get loading => _text('loading');
  String get done => _text('done');
  List<String> get byteUnits => _list('byteUnits');
  String views(int n, {String? shown}) => _plural('views', n, shown);
  String subscribersCount(int n, {String? shown}) => _plural('subscribersCount', n, shown);
  String get subscribersHidden => _text('subscribersHidden');
  String videosCount(int n, {String? shown}) => _plural('videosCount', n, shown);
  String get justNow => _text('justNow');
  String minutesAgo(int n, {String? shown}) => _plural('minutesAgo', n, shown);
  String hoursAgo(int n, {String? shown}) => _plural('hoursAgo', n, shown);
  String daysAgo(int n, {String? shown}) => _plural('daysAgo', n, shown);
  String weeksAgo(int n, {String? shown}) => _plural('weeksAgo', n, shown);
  String monthsAgo(int n, {String? shown}) => _plural('monthsAgo', n, shown);
  String yearsAgo(int n, {String? shown}) => _plural('yearsAgo', n, shown);
  String get live => _text('live');
  String get liveNow => _text('liveNow');
  String get offlineBadge => _text('offlineBadge');
  String get errorTitle => _text('errorTitle');
  String get errorGeneric => _text('errorGeneric');
  String get errorNetwork => _text('errorNetwork');
  String get errorTimeout => _text('errorTimeout');
  String get errorCatalog => _text('errorCatalog');
  String get errorNotFound => _text('errorNotFound');
  String get errorStorage => _text('errorStorage');
  String get pageNotFound => _text('pageNotFound');
  String get goHome => _text('goHome');
  String get greetingNight => _text('greetingNight');
  String get greetingMorning => _text('greetingMorning');
  String get greetingAfternoon => _text('greetingAfternoon');
  String get greetingEvening => _text('greetingEvening');
  String get worthWatchingToday => _text('worthWatchingToday');
  String get continueWatching => _text('continueWatching');
  String get trending => _text('trending');
  String get trendingInCategory => _text('trendingInCategory');
  String regionLabel(Object region) => _fill('regionLabel', <String, Object>{'region': region});
  String get forYou => _text('forYou');
  String get forYouSubtitle => _text('forYouSubtitle');
  String get emptyFeed => _text('emptyFeed');
  String get emptyFeedHint => _text('emptyFeedHint');
  List<String> get topicNames => _list('topicNames');
  List<String> get regionNames => _list('regionNames');
  String get searchHint => _text('searchHint');
  String get recentSearches => _text('recentSearches');
  String get searchEmptyTitle => _text('searchEmptyTitle');
  String get searchEmptyHint => _text('searchEmptyHint');
  String get noResults => _text('noResults');
  String get noResultsHint => _text('noResultsHint');
  String get videos => _text('videos');
  String get channels => _text('channels');
  String get playlists => _text('playlists');
  String get sortBy => _text('sortBy');
  List<String> get sortOptions => _list('sortOptions');
  String get uploadDate => _text('uploadDate');
  List<String> get dateOptions => _list('dateOptions');
  String get duration => _text('duration');
  List<String> get durationOptions => _list('durationOptions');
  String get popular => _text('popular');
  String get noChannelPlaylists => _text('noChannelPlaylists');
  String get noChannelVideos => _text('noChannelVideos');
  String get subscribe => _text('subscribe');
  String get subscribed => _text('subscribed');
  String get unsubscribe => _text('unsubscribe');
  String get unsubscribedToast => _text('unsubscribedToast');
  String subscribedToast(Object channel) => _fill('subscribedToast', <String, Object>{'channel': channel});
  String get video => _text('video');
  String moreFrom(Object channel) => _fill('moreFrom', <String, Object>{'channel': channel});
  String get openChannel => _text('openChannel');
  String get miniWindow => _text('miniWindow');
  String get restoreWindow => _text('restoreWindow');
  String get like => _text('like');
  String get liked => _text('liked');
  String get likeRemoved => _text('likeRemoved');
  String get download => _text('download');
  String get downloaded => _text('downloaded');
  String get showMore => _text('showMore');
  String get showLess => _text('showLess');
  String get unknownChannel => _text('unknownChannel');
  String get shareVideo => _text('shareVideo');
  String get shareVideoHint => _text('shareVideoHint');
  String get notInterested => _text('notInterested');
  String get notInterestedToast => _text('notInterestedToast');
  String get saveToPlaylist => _text('saveToPlaylist');
  String get keySpace => _text('keySpace');
  String get back10 => _text('back10');
  String get forward10 => _text('forward10');
  String get mute => _text('mute');
  String get unmute => _text('unmute');
  String get fullscreen => _text('fullscreen');
  String get exitFullscreen => _text('exitFullscreen');
  String get subtitles => _text('subtitles');
  String get playerSettings => _text('playerSettings');
  String get quality => _text('quality');
  String get qualityAuto => _text('qualityAuto');
  String get audio => _text('audio');
  String get audioAuto => _text('audioAuto');
  String get audioAutoHint => _text('audioAutoHint');
  String get audioOff => _text('audioOff');
  String get audioDefault => _text('audioDefault');
  String get audioOriginal => _text('audioOriginal');
  String get audioDescriptive => _text('audioDescriptive');
  String get off => _text('off');
  String get autoGenerated => _text('autoGenerated');
  String get playbackSpeed => _text('playbackSpeed');
  String get speedNormal => _text('speedNormal');
  String get videoFit => _text('videoFit');
  List<String> get fitOptions => _list('fitOptions');
  String brightness(Object value) => _fill('brightness', <String, Object>{'value': value});
  String volume(Object value) => _fill('volume', <String, Object>{'value': value});
  String seconds(Object value) => _fill('seconds', <String, Object>{'value': value});
  String get closeMiniPlayer => _text('closeMiniPlayer');
  String get playbackError => _text('playbackError');
  String get playbackFailed => _text('playbackFailed');
  String get playbackNoStream => _text('playbackNoStream');
  String get playbackRejected => _text('playbackRejected');
  String get playbackTimeout => _text('playbackTimeout');
  String get downloadTitle => _text('downloadTitle');
  String get downloadLiveError => _text('downloadLiveError');
  String get downloadUnavailable => _text('downloadUnavailable');
  String get sizeUnknown => _text('sizeUnknown');
  String get downloadStarted => _text('downloadStarted');
  String downloadsCount(int n, {String? shown}) => _plural('downloadsCount', n, shown);
  String get deleteAll => _text('deleteAll');
  String get deleteAllTitle => _text('deleteAllTitle');
  String get deleteAllText => _text('deleteAllText');
  String get queued => _text('queued');
  String pausedAt(Object percent) => _fill('pausedAt', <String, Object>{'percent': percent});
  String progressOf(Object percent, Object size) => _fill('progressOf', <String, Object>{'percent': percent, 'size': size});
  String get downloadFailed => _text('downloadFailed');
  String get resumeDownload => _text('resumeDownload');
  String get noDownloads => _text('noDownloads');
  String get noDownloadsHint => _text('noDownloadsHint');
  String get history => _text('history');
  String get subscriptions => _text('subscriptions');
  String get libraryHint => _text('libraryHint');
  String get noLikes => _text('noLikes');
  String get noLikesHint => _text('noLikesHint');
  String get emptyHistory => _text('emptyHistory');
  String get emptyHistoryHint => _text('emptyHistoryHint');
  String get emptySubscriptions => _text('emptySubscriptions');
  String get emptySubscriptionsHint => _text('emptySubscriptionsHint');
  String watchedCount(int n, {String? shown}) => _plural('watchedCount', n, shown);
  String get clearHistory => _text('clearHistory');
  String get clearHistoryText => _text('clearHistoryText');
  String get removeFromHistory => _text('removeFromHistory');
  String get playlist => _text('playlist');
  String get newPlaylist => _text('newPlaylist');
  String get playlistName => _text('playlistName');
  String get noPlaylists => _text('noPlaylists');
  String get noPlaylistsHint => _text('noPlaylistsHint');
  String get playlistEmpty => _text('playlistEmpty');
  String get rename => _text('rename');
  String get deletePlaylistTitle => _text('deletePlaylistTitle');
  String get deletePlaylistText => _text('deletePlaylistText');
  String get removeFromPlaylist => _text('removeFromPlaylist');
  String get watchLater => _text('watchLater');
  String get settingsSubtitle => _text('settingsSubtitle');
  String get appearance => _text('appearance');
  String get theme => _text('theme');
  String get themeSystem => _text('themeSystem');
  String get themeDark => _text('themeDark');
  String get themeLight => _text('themeLight');
  String get regionAndLanguage => _text('regionAndLanguage');
  String get region => _text('region');
  String get regionHint => _text('regionHint');
  String get language => _text('language');
  String get languageHint => _text('languageHint');
  String get playback => _text('playback');
  String get autoplay => _text('autoplay');
  String get autoplayHint => _text('autoplayHint');
  String get resume => _text('resume');
  String get resumeHint => _text('resumeHint');
  String get backgroundPlayback => _text('backgroundPlayback');
  String get backgroundPlaybackHint => _text('backgroundPlaybackHint');
  String get zettiSounds => _text('zettiSounds');
  String get zettiSoundsHint => _text('zettiSoundsHint');
  String get privacy => _text('privacy');
  String get privacySubtitle => _text('privacySubtitle');
  String get recordHistory => _text('recordHistory');
  String get recordHistoryHint => _text('recordHistoryHint');
  String get personalFeed => _text('personalFeed');
  String get personalFeedHint => _text('personalFeedHint');
  String get interests => _text('interests');
  String get interestsHint => _text('interestsHint');
  String get manage => _text('manage');
  String get resetProfile => _text('resetProfile');
  String get resetProfileHint => _text('resetProfileHint');
  String get resetProfileTitle => _text('resetProfileTitle');
  String get reset => _text('reset');
  String get profileReset => _text('profileReset');
  String get clearSearches => _text('clearSearches');
  String get clearSearchesText => _text('clearSearchesText');
  String get historyCleared => _text('historyCleared');
  String get searchesCleared => _text('searchesCleared');
  String get transfer => _text('transfer');
  String get transferSubtitle => _text('transferSubtitle');
  String get data => _text('data');
  String get dataSubtitle => _text('dataSubtitle');
  String get statDatabase => _text('statDatabase');
  String get statCached => _text('statCached');
  String get exportBackup => _text('exportBackup');
  String get importBackup => _text('importBackup');
  String get clearCache => _text('clearCache');
  String get cacheCleared => _text('cacheCleared');
  String get backupHint => _text('backupHint');
  String get backupSaved => _text('backupSaved');
  String get backupRestored => _text('backupRestored');
  String get restoreTitle => _text('restoreTitle');
  String get restoreText => _text('restoreText');
  String get restore => _text('restore');
  String get backupErrNot => _text('backupErrNot');
  String get backupErrNew => _text('backupErrNew');
  String get backupErrInvalid => _text('backupErrInvalid');
  String get saveFailed => _text('saveFailed');
  String get changeNotSaved => _text('changeNotSaved');
  String get shareZentro => _text('shareZentro');
  String get shareZentroHint => _text('shareZentroHint');
  String get about => _text('about');
  String version(Object version) => _fill('version', <String, Object>{'version': version});
  String get aboutText => _text('aboutText');
  String get licenses => _text('licenses');
  String get interestsIntro => _text('interestsIntro');
  String get interestTopics => _text('interestTopics');
  String get noInterests => _text('noInterests');
  String get noInterestsHint => _text('noInterestsHint');
  String get hide => _text('hide');
  String get showAgain => _text('showAgain');
  String get hiddenTopics => _text('hiddenTopics');
  String get nothingHidden => _text('nothingHidden');
  String get dismissedVideos => _text('dismissedVideos');
  String dismissedCount(int n, {String? shown}) => _plural('dismissedCount', n, shown);
  String importedOn(Object date) => _fill('importedOn', <String, Object>{'date': date});
  String get removeImported => _text('removeImported');
  String get importTitle => _text('importTitle');
  String get importSubtitle => _text('importSubtitle');
  String get importIntro => _text('importIntro');
  String get importHow => _text('importHow');
  String get importStep1 => _text('importStep1');
  String get importStep2 => _text('importStep2');
  String get importStep3 => _text('importStep3');
  String get importStep4 => _text('importStep4');
  String get openTakeout => _text('openTakeout');
  String get chooseArchive => _text('chooseArchive');
  String get phaseOpening => _text('phaseOpening');
  String phaseReading(Object done, Object total) => _fill('phaseReading', <String, Object>{'done': done, 'total': total});
  String get phaseAnalyzing => _text('phaseAnalyzing');
  String recordsRead(int n, {String? shown}) => _plural('recordsRead', n, shown);
  String get foundInArchive => _text('foundInArchive');
  String get notInArchive => _text('notInArchive');
  String get watchedVideos => _text('watchedVideos');
  String get searches => _text('searches');
  String get likes => _text('likes');
  String historyMix(Object regular, Object shorts, Object music) => _fill('historyMix', <String, Object>{'regular': regular, 'shorts': shorts, 'music': music});
  List<String> get confidenceOptions => _list('confidenceOptions');
  String topicsNote(Object done, Object total) => _fill('topicsNote', <String, Object>{'done': done, 'total': total});
  String damagedFiles(Object files) => _fill('damagedFiles', <String, Object>{'files': files});
  String get htmlNote => _text('htmlNote');
  String skippedNote(Object ads, Object removed) => _fill('skippedNote', <String, Object>{'ads': ads, 'removed': removed});
  String undatedNote(Object count) => _fill('undatedNote', <String, Object>{'count': count});
  String get whatToImport => _text('whatToImport');
  String get historyOffNote => _text('historyOffNote');
  String get interestsForFeed => _text('interestsForFeed');
  String get interestsForFeedHint => _text('interestsForFeedHint');
  String get importAction => _text('importAction');
  String get savingData => _text('savingData');
  String get importDone => _text('importDone');
  String get importNothingNew => _text('importNothingNew');
  String get importErrFormat => _text('importErrFormat');
  String get importErrTgz => _text('importErrTgz');
  String get importErrDamaged => _text('importErrDamaged');
  String get importErrEncrypted => _text('importErrEncrypted');
  String get importErrNoData => _text('importErrNoData');
  String get importErrUnreadable => _text('importErrUnreadable');
  String get importFailed => _text('importFailed');
  String get importCancelled => _text('importCancelled');
  String get chooseAnother => _text('chooseAnother');
  String get codeSubtitle => _text('codeSubtitle');
  String get codeCreate => _text('codeCreate');
  String get codeOpen => _text('codeOpen');
  String get codeIncluded => _text('codeIncluded');
  String get codeIncludedText => _text('codeIncludedText');
  String get codeOptional => _text('codeOptional');
  String get codeHistoryHint => _text('codeHistoryHint');
  String get searchHistory => _text('searchHistory');
  String get appSettings => _text('appSettings');
  String get codeNever => _text('codeNever');
  String get password => _text('password');
  String get passwordRepeat => _text('passwordRepeat');
  String passwordShort(int n, {String? shown}) => _plural('passwordShort', n, shown);
  String get passwordMismatch => _text('passwordMismatch');
  String get passwordGenerate => _text('passwordGenerate');
  String get passwordCopied => _text('passwordCopied');
  String get copyPassword => _text('copyPassword');
  String get showPassword => _text('showPassword');
  String get passwordWarning => _text('passwordWarning');
  String get codeEncrypting => _text('codeEncrypting');
  String get codeSaved => _text('codeSaved');
  String get codeSavedHint => _text('codeSavedHint');
  String get codeEnterPassword => _text('codeEnterPassword');
  String get codeDecrypting => _text('codeDecrypting');
  String get codeContents => _text('codeContents');
  String codeMade(Object date, Object version) => _fill('codeMade', <String, Object>{'date': date, 'version': version});
  String get codeMerge => _text('codeMerge');
  String get codeMergeHint => _text('codeMergeHint');
  String get codeReplace => _text('codeReplace');
  String get codeReplaceHint => _text('codeReplaceHint');
  String get codeReplaceTitle => _text('codeReplaceTitle');
  String codeReplaceText(Object sections) => _fill('codeReplaceText', <String, Object>{'sections': sections});
  String get replace => _text('replace');
  String get applySettings => _text('applySettings');
  String get codeDone => _text('codeDone');
  String get codeErrNot => _text('codeErrNot');
  String get codeErrNew => _text('codeErrNew');
  String get codeErrDamaged => _text('codeErrDamaged');
  String get codeErrPassword => _text('codeErrPassword');
  String get codeErrContent => _text('codeErrContent');
  String get startupFailed => _text('startupFailed');
  String get startupFailedText => _text('startupFailedText');
}

const Map<String, AppStrings> _languages = <String, AppStrings>{
  'en': AppStrings('en', stringsEn),
  'ru': AppStrings('ru', stringsRu),
  'de': AppStrings('de', stringsDe),
  'fr': AppStrings('fr', stringsFr),
  'es': AppStrings('es', stringsEs),
  'it': AppStrings('it', stringsIt),
  'pl': AppStrings('pl', stringsPl),
  'uk': AppStrings('uk', stringsUk),
  'tr': AppStrings('tr', stringsTr),
  'pt': AppStrings('pt', stringsPt),
  'hi': AppStrings('hi', stringsHi),
  'ja': AppStrings('ja', stringsJa),
  'ko': AppStrings('ko', stringsKo),
};

/// Accepts `de`, `de_DE` or `de-DE`. Unknown languages get English.
AppStrings stringsForLocale(String languageCode) {
  final String code = languageCode.toLowerCase().split(RegExp('[-_]')).first;
  return _languages[code] ?? _languages['en']!;
}

class AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppStrings> load(Locale locale) =>
      SynchronousFuture<AppStrings>(stringsForLocale(locale.languageCode));

  @override
  bool shouldReload(AppStringsDelegate old) => false;
}

extension AppStringsContext on BuildContext {
  AppStrings get strings =>
      Localizations.of<AppStrings>(this, AppStrings) ?? stringsForLocale('en');
}
