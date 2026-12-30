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
  String get heroTitle => _text('heroTitle');
  String get heroText => _text('heroText');
  String get heroInfo => _text('heroInfo');
  String get goodViewing => _text('goodViewing');
  String continueFrom(Object time) => _fill('continueFrom', <String, Object>{'time': time});
  String get recommendations => _text('recommendations');
  String get details => _text('details');
  String get previousSlide => _text('previousSlide');
  String get nextSlide => _text('nextSlide');
  String get profile => _text('profile');
  String get nickname => _text('nickname');
  String get profileEdit => _text('profileEdit');
  String get profileHint => _text('profileHint');
  String get profileNoName => _text('profileNoName');
  String get welcomeStart => _text('welcomeStart');
  String get audioLanguage => _text('audioLanguage');
  String get audioLanguageHint => _text('audioLanguageHint');
  String get startQuality => _text('startQuality');
  String get startQualityHint => _text('startQualityHint');
  String get startQualityBest => _text('startQualityBest');
  String get preload => _text('preload');
  String get preloadHint => _text('preloadHint');
  String get sources => _text('sources');
  String get sourcesHint => _text('sourcesHint');
  String get invidiousServers => _text('invidiousServers');
  String get invidiousServersUsual => _text('invidiousServersUsual');
  String get invidiousServersHint => _text('invidiousServersHint');
  String get usePiped => _text('usePiped');
  String get usePipedHint => _text('usePipedHint');
  String get searchSite => _text('searchSite');
  String invidiousServersWrong(String address) => _text('invidiousServersWrong').replaceAll('{address}', address);
  String get audioAsInterface => _text('audioAsInterface');
  String get profilePicture => _text('profilePicture');
  String get profilePhoto => _text('profilePhoto');
  String get profileLetter => _text('profileLetter');
  String get profileErrPhoto => _text('profileErrPhoto');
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
  String timeLeft(Object time) => _fill('timeLeft', <String, Object>{'time': time});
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
  String get searches => _text('searches');
  String get likes => _text('likes');
  List<String> get confidenceOptions => _list('confidenceOptions');
  String get searchHistory => _text('searchHistory');
  String get password => _text('password');
  String get replace => _text('replace');
  String get welcomeLine => _text('welcomeLine');
  String get welcomeChoiceLine => _text('welcomeChoiceLine');
  String get welcomeTitle => _text('welcomeTitle');
  String get welcomeText => _text('welcomeText');
  String get welcomeLater => _text('welcomeLater');
  String get accDisconnect => _text('accDisconnect');
  String get ytrTitle => _text('ytrTitle');
  String get ytrExpired => _text('ytrExpired');
  String get ytrSubtitle => _text('ytrSubtitle');
  String get ytrOffer => _text('ytrOffer');
  String get ytrWhat => _text('ytrWhat');
  String get ytrHow => _text('ytrHow');
  String get ytrUnofficial => _text('ytrUnofficial');
  String get ytrConnect => _text('ytrConnect');
  String get ytrSkip => _text('ytrSkip');
  String get ytrWindow => _text('ytrWindow');
  String get ytrWaiting => _text('ytrWaiting');
  String get ytrDone => _text('ytrDone');
  String get ytrFeed => _text('ytrFeed');
  String get ytrNoFeed => _text('ytrNoFeed');
  String get ytrPartial => _text('ytrPartial');
  String get ytrConnected => _text('ytrConnected');
  String ytrUpdated(Object time) => _fill('ytrUpdated', <String, Object>{'time': time});
  String get ytrAgain => _text('ytrAgain');
  String get ytrDisconnectText => _text('ytrDisconnectText');
  String get ytrErrBrowser => _text('ytrErrBrowser');
  String get ytrErrNet => _text('ytrErrNet');
  String get ytrErrSignIn => _text('ytrErrSignIn');
  String get ytImporting => _text('ytImporting');
  String get ytDisconnectTitle => _text('ytDisconnectTitle');
  String get signOut => _text('signOut');
  String get startupFailed => _text('startupFailed');
  String get startupFailedText => _text('startupFailedText');
  String get trip => _text('trip');
  String get tripHint => _text('tripHint');
  String get tripTime => _text('tripTime');
  String get tripMake => _text('tripMake');
  String get tripAgain => _text('tripAgain');
  String get tripReplace => _text('tripReplace');
  String get tripNoOther => _text('tripNoOther');
  String tripTotal(Object time) => _fill('tripTotal', <String, Object>{'time': time});
  String get tripShort => _text('tripShort');
  String get tripEmpty => _text('tripEmpty');
  String get fromCollections => _text('fromCollections');
  String get fromSubscriptions => _text('fromSubscriptions');
  String get fromRecommended => _text('fromRecommended');
  String get tunnel => _text('tunnel');
  String get tunnelHint => _text('tunnelHint');
  String get tunnelMobile => _text('tunnelMobile');
  String get tunnelMobileHint => _text('tunnelMobileHint');
  String get tunnelLimit => _text('tunnelLimit');
  String get savedAhead => _text('savedAhead');
  String get notHere => _text('notHere');
  String get phraseSearch => _text('phraseSearch');
  String get phraseHint => _text('phraseHint');
  String get phraseAbout => _text('phraseAbout');
  String get phraseNothing => _text('phraseNothing');
  String get phraseNoSubtitles => _text('phraseNoSubtitles');
  String get phraseInVideo => _text('phraseInVideo');
  String get phraseCollect => _text('phraseCollect');
  String phraseCollected(Object have, Object all) => _fill('phraseCollected', <String, Object>{'have': have, 'all': all});
  String get keepCaptions => _text('keepCaptions');
  String get keepCaptionsHint => _text('keepCaptionsHint');
  String get captionsSize => _text('captionsSize');
  String get captionsClear => _text('captionsClear');
  String get verticalHint => _text('verticalHint');
  String get verticalSettingHint => _text('verticalSettingHint');
  String get verticalMobile => _text('verticalMobile');
  String get verticalMobileHint => _text('verticalMobileHint');
  String get verticalReminder => _text('verticalReminder');
  String get verticalReminderHint => _text('verticalReminderHint');
  String get never => _text('never');
  String get breakTitle => _text('breakTitle');
  String get breakText => _text('breakText');
  String get breakLeave => _text('breakLeave');
  String get breakStay => _text('breakStay');
  String get comments => _text('comments');
  String get verticalEnd => _text('verticalEnd');
  String get browserChoice => _text('browserChoice');
  String get browserChoiceHint => _text('browserChoiceHint');
  String get overview => _text('overview');
  String get overviewHint => _text('overviewHint');
  String whyNewTopic(Object topic) => _fill('whyNewTopic', <String, Object>{'topic': topic});
  String whyNewChannel(Object topic) => _fill('whyNewChannel', <String, Object>{'topic': topic});
  String whyAsked(Object topic) => _fill('whyAsked', <String, Object>{'topic': topic});
  String whyStart(Object topic) => _fill('whyStart', <String, Object>{'topic': topic});
  String get whyPopular => _text('whyPopular');
  String get moreLikeThis => _text('moreLikeThis');
  String get moreLikeThisToast => _text('moreLikeThisToast');
  String get collections => _text('collections');
  String get sortOffer => _text('sortOffer');
  String get sortOfferHint => _text('sortOfferHint');
  String get sortNothingMoves => _text('sortNothingMoves');
  String sortUnknown(Object count) => _fill('sortUnknown', <String, Object>{'count': count});
  String get sortDone => _text('sortDone');
  String get playAll => _text('playAll');
  String get downloadAll => _text('downloadAll');
  String get downloadAllHint => _text('downloadAllHint');
  String get downloadAllDone => _text('downloadAllDone');
  String get queue => _text('queue');
  String get queueUpNext => _text('queueUpNext');
  String get queuePlayNext => _text('queuePlayNext');
  String get queueAdd => _text('queueAdd');
  String get queueAdded => _text('queueAdded');
  String get queueCleared => _text('queueCleared');
  String get queueRemove => _text('queueRemove');
  String get queueMove => _text('queueMove');
  String get queueNext => _text('queueNext');
  String queueSkipped(Object title) => _fill('queueSkipped', <String, Object>{'title': title});
  String get queueEmpty => _text('queueEmpty');
  String get queueEmptyHint => _text('queueEmptyHint');
  String get speedRemembered => _text('speedRemembered');
  String get speedDefault => _text('speedDefault');
  String get speedDefaultHint => _text('speedDefaultHint');
  String get speedLive => _text('speedLive');
  String get sleepTimer => _text('sleepTimer');
  String get sleepHint => _text('sleepHint');
  String get sleepUntilEnd => _text('sleepUntilEnd');
  String minutesShort(int n, {String? shown}) => _plural('minutesShort', n, shown);
  String sleepMore(int n, {String? shown}) => _plural('sleepMore', n, shown);
  String get turnOff => _text('turnOff');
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
