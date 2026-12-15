import 'package:flutter/widgets.dart';

/// UI strings for Zentro, localized on-device.
///
/// English is the source language; Russian is fully translated. Other
/// languages offered in Settings localize catalog metadata through the API
/// (`hl` parameter) and fall back to English for the interface itself —
/// inventing unverified translations for a dozen languages would be worse
/// than an honest fallback.
class AppStrings {
  const AppStrings({
    required this.appName,
    required this.tagline,
    required this.home,
    required this.search,
    required this.library,
    required this.settings,
    required this.subscriptions,
    required this.history,
    required this.continueWatching,
    required this.trending,
    required this.categories,
    required this.all,
    required this.play,
    required this.pause,
    required this.replay,
    required this.next,
    required this.previous,
    required this.retry,
    required this.cancel,
    required this.save,
    required this.close,
    required this.back,
    required this.more,
    required this.copyLink,
    required this.linkCopied,
    required this.subscribe,
    required this.subscribed,
    required this.unsubscribe,
    required this.share,
    required this.searchHint,
    required this.recentSearches,
    required this.clearHistory,
    required this.noResults,
    required this.noResultsHint,
    required this.searchFilters,
    required this.emptyHistory,
    required this.emptyHistoryHint,
    required this.emptySubscriptions,
    required this.emptySubscriptionsHint,
    required this.apiKeyRequired,
    required this.apiKeyMissing,
    required this.somethingWentWrong,
    required this.offline,
    required this.offlineHint,
    required this.settingsAppearance,
    required this.settingsPlayback,
    required this.settingsRegion,
    required this.settingsQuota,
    required this.settingsPrivacy,
    required this.settingsApiKey,
    required this.settingsData,
    required this.settingsAbout,
    required this.theme,
    required this.themeSystem,
    required this.themeDark,
    required this.themeLight,
    required this.region,
    required this.language,
    required this.dailyLimit,
    required this.quotaUsed,
    required this.recordHistory,
    required this.recordHistoryHint,
    required this.autoplay,
    required this.autoplayHint,
    required this.resume,
    required this.resumeHint,
    required this.zettiSounds,
    required this.zettiSoundsHint,
    required this.replaceKey,
    required this.removeKey,
    required this.keyStored,
    required this.testAndSave,
    required this.exportBackup,
    required this.importBackup,
    required this.clearApiCache,
    required this.clearSearchHistory,
    required this.clearAllHistory,
    required this.storageUsage,
    required this.apiKeyHelp,
    required this.greetingNight,
    required this.greetingMorning,
    required this.greetingAfternoon,
    required this.greetingEvening,
    required this.worthWatchingToday,
    required this.forYou,
    required this.forYouSubtitle,
    required this.tuneSubtitle,
    required this.darkDefaultSubtitle,
    required this.regionSubtitle,
    required this.languageHint,
    required this.playbackSubtitle,
  });

  final String appName;
  final String tagline;
  final String home;
  final String search;
  final String library;
  final String settings;
  final String subscriptions;
  final String history;
  final String continueWatching;
  final String trending;
  final String categories;
  final String all;
  final String play;
  final String pause;
  final String replay;
  final String next;
  final String previous;
  final String retry;
  final String cancel;
  final String save;
  final String close;
  final String back;
  final String more;
  final String copyLink;
  final String linkCopied;
  final String subscribe;
  final String subscribed;
  final String unsubscribe;
  final String share;
  final String searchHint;
  final String recentSearches;
  final String clearHistory;
  final String noResults;
  final String noResultsHint;
  final String searchFilters;
  final String emptyHistory;
  final String emptyHistoryHint;
  final String emptySubscriptions;
  final String emptySubscriptionsHint;
  final String apiKeyRequired;
  final String apiKeyMissing;
  final String somethingWentWrong;
  final String offline;
  final String offlineHint;
  final String settingsAppearance;
  final String settingsPlayback;
  final String settingsRegion;
  final String settingsQuota;
  final String settingsPrivacy;
  final String settingsApiKey;
  final String settingsData;
  final String settingsAbout;
  final String theme;
  final String themeSystem;
  final String themeDark;
  final String themeLight;
  final String region;
  final String language;
  final String dailyLimit;
  final String quotaUsed;
  final String recordHistory;
  final String recordHistoryHint;
  final String autoplay;
  final String autoplayHint;
  final String resume;
  final String resumeHint;
  final String zettiSounds;
  final String zettiSoundsHint;
  final String replaceKey;
  final String removeKey;
  final String keyStored;
  final String testAndSave;
  final String exportBackup;
  final String importBackup;
  final String clearApiCache;
  final String clearSearchHistory;
  final String clearAllHistory;
  final String storageUsage;
  final String apiKeyHelp;
  final String greetingNight;
  final String greetingMorning;
  final String greetingAfternoon;
  final String greetingEvening;
  final String worthWatchingToday;
  final String forYou;
  final String forYouSubtitle;
  final String tuneSubtitle;
  final String darkDefaultSubtitle;
  final String regionSubtitle;
  final String languageHint;
  final String playbackSubtitle;
}

const AppStrings stringsEn = AppStrings(
  appName: 'Zentro',
  tagline: 'A quieter way to watch.',
  home: 'Home',
  search: 'Search',
  library: 'Library',
  settings: 'Settings',
  subscriptions: 'Subscriptions',
  history: 'History',
  continueWatching: 'Continue watching',
  trending: 'Trending now',
  categories: 'Categories',
  all: 'All',
  play: 'Play',
  pause: 'Pause',
  replay: 'Replay',
  next: 'Next',
  previous: 'Previous',
  retry: 'Try again',
  cancel: 'Cancel',
  save: 'Save',
  close: 'Close',
  back: 'Back',
  more: 'More',
  copyLink: 'Copy link',
  linkCopied: 'Link copied',
  subscribe: 'Subscribe',
  subscribed: 'Subscribed',
  unsubscribe: 'Unsubscribe',
  share: 'Share',
  searchHint: 'Search videos, channels and playlists',
  recentSearches: 'Recent searches',
  clearHistory: 'Clear history',
  noResults: 'Nothing matched that search',
  noResultsHint: 'Try fewer words or a different spelling.',
  searchFilters: 'Filters',
  emptyHistory: 'Your watch history is empty',
  emptyHistoryHint: 'Videos you watch will appear here when history is on.',
  emptySubscriptions: 'No subscriptions yet',
  emptySubscriptionsHint: 'Follow channels to see them here.',
  apiKeyRequired: 'Setup required',
  apiKeyMissing: 'This build is missing its catalog key.',
  somethingWentWrong: 'Something went wrong.',
  offline: 'You are offline',
  offlineHint: 'Zentro will show cached catalog pages and your local library.',
  settingsAppearance: 'Appearance',
  settingsPlayback: 'Playback',
  settingsRegion: 'Region and language',
  settingsQuota: 'API quota guard',
  settingsPrivacy: 'Privacy and history',
  settingsApiKey: 'Catalog service',
  settingsData: 'Data and backup',
  settingsAbout: 'About Zentro',
  theme: 'Theme',
  themeSystem: 'Follow system',
  themeDark: 'Dark',
  themeLight: 'Light',
  region: 'Region',
  language: 'Language',
  dailyLimit: 'Daily quota limit',
  quotaUsed: 'Estimated usage today',
  recordHistory: 'Record watch history',
  recordHistoryHint: 'When off, new videos are not added to history or resume points.',
  autoplay: 'Autoplay on open',
  autoplayHint: 'Start playing as soon as a video opens.',
  resume: 'Resume where you stopped',
  resumeHint: 'Use saved positions from history.',
  zettiSounds: 'Zetti sounds',
  zettiSoundsHint: 'Play Zetti\'s music and effects while a video loads.',
  replaceKey: 'Replace key',
  removeKey: 'Remove key',
  keyStored: 'The key is stored in the platform secure store.',
  testAndSave: 'Verify and save',
  exportBackup: 'Export backup',
  importBackup: 'Restore backup',
  clearApiCache: 'Clear metadata cache',
  clearSearchHistory: 'Clear search history',
  clearAllHistory: 'Clear watch history',
  storageUsage: 'Local storage',
  apiKeyHelp:
      'Zentro uses a metadata service for catalog data. Usage is counted locally so you can see how much of the daily quota is being used.',
  greetingNight: 'Late night',
  greetingMorning: 'Good morning',
  greetingAfternoon: 'Good afternoon',
  greetingEvening: 'Good evening',
  worthWatchingToday: 'What is worth watching today?',
  forYou: 'For you',
  forYouSubtitle: 'Based on what you watch — only on this device',
  tuneSubtitle: 'Tune Zentro. Every choice is stored only on this device.',
  darkDefaultSubtitle: 'Dark is the default. Zentro respects a light workspace too.',
  regionSubtitle: 'Region shapes trending, categories and search suggestions.',
  languageHint: 'Interface language (English/Russian) and catalog metadata language. Other languages keep the English interface.',
  playbackSubtitle: 'Playback uses Zentro\'s own MediaKit player. Streams are resolved directly or through a fallback source.',
);

const AppStrings stringsRu = AppStrings(
  appName: 'Zentro',
  tagline: 'Смотреть видео — без лишнего шума.',
  home: 'Главная',
  search: 'Поиск',
  library: 'Библиотека',
  settings: 'Настройки',
  subscriptions: 'Подписки',
  history: 'История',
  continueWatching: 'Продолжить просмотр',
  trending: 'Сейчас в тренде',
  categories: 'Категории',
  all: 'Все',
  play: 'Играть',
  pause: 'Пауза',
  replay: 'Повторить',
  next: 'Далее',
  previous: 'Назад',
  retry: 'Попробовать снова',
  cancel: 'Отмена',
  save: 'Сохранить',
  close: 'Закрыть',
  back: 'Назад',
  more: 'Ещё',
  copyLink: 'Копировать ссылку',
  linkCopied: 'Ссылка скопирована',
  subscribe: 'Подписаться',
  subscribed: 'Вы подписаны',
  unsubscribe: 'Отписаться',
  share: 'Поделиться',
  searchHint: 'Поиск видео, каналов и плейлистов',
  recentSearches: 'Недавние запросы',
  clearHistory: 'Очистить историю',
  noResults: 'По этому запросу ничего не нашлось',
  noResultsHint: 'Попробуйте меньше слов или другое написание.',
  searchFilters: 'Фильтры',
  emptyHistory: 'История просмотров пуста',
  emptyHistoryHint: 'Видео, которые вы смотрите, появятся здесь, если история включена.',
  emptySubscriptions: 'Пока нет подписок',
  emptySubscriptionsHint: 'Подписывайтесь на каналы, и они появятся здесь.',
  apiKeyRequired: 'Нужна настройка',
  apiKeyMissing: 'В этой сборке отсутствует ключ каталога.',
  somethingWentWrong: 'Что-то пошло не так.',
  offline: 'Нет подключения',
  offlineHint: 'Zentro покажет сохранённые страницы каталога и вашу локальную библиотеку.',
  settingsAppearance: 'Оформление',
  settingsPlayback: 'Воспроизведение',
  settingsRegion: 'Регион и язык',
  settingsQuota: 'Лимит запросов API',
  settingsPrivacy: 'Приватность и история',
  settingsApiKey: 'Сервис каталога',
  settingsData: 'Данные и резервные копии',
  settingsAbout: 'О приложении',
  theme: 'Тема',
  themeSystem: 'Как в системе',
  themeDark: 'Тёмная',
  themeLight: 'Светлая',
  region: 'Регион',
  language: 'Язык',
  dailyLimit: 'Суточный лимит запросов',
  quotaUsed: 'Примерное использование сегодня',
  recordHistory: 'Записывать историю просмотров',
  recordHistoryHint: 'Если выключено, новые видео не добавляются в историю и точки продолжения.',
  autoplay: 'Автовоспроизведение при открытии',
  autoplayHint: 'Начинать воспроизведение, как только видео откроется.',
  resume: 'Продолжать с места остановки',
  resumeHint: 'Использовать сохранённые позиции из истории.',
  zettiSounds: 'Звуки Зетти',
  zettiSoundsHint: 'Музыка и эффекты Зетти во время загрузки видео.',
  replaceKey: 'Заменить ключ',
  removeKey: 'Удалить ключ',
  keyStored: 'Ключ хранится в защищённом хранилище платформы.',
  testAndSave: 'Проверить и сохранить',
  exportBackup: 'Экспорт резервной копии',
  importBackup: 'Восстановить копию',
  clearApiCache: 'Очистить кэш метаданных',
  clearSearchHistory: 'Очистить историю поиска',
  clearAllHistory: 'Очистить историю просмотров',
  storageUsage: 'Локальное хранилище',
  apiKeyHelp:
      'Zentro использует сервис метаданных для каталога. Использование учитывается локально, чтобы вы видели расход суточной квоты.',
  greetingNight: 'Поздняя ночь',
  greetingMorning: 'Доброе утро',
  greetingAfternoon: 'Добрый день',
  greetingEvening: 'Добрый вечер',
  worthWatchingToday: 'Что посмотреть сегодня?',
  forYou: 'Для вас',
  forYouSubtitle: 'На основе ваших просмотров — только на этом устройстве',
  tuneSubtitle: 'Настройте Zentro. Все изменения хранятся только на этом устройстве.',
  darkDefaultSubtitle: 'По умолчанию тёмная тема. Светлая тема тоже поддерживается.',
  regionSubtitle: 'Регион определяет тренды, категории и подсказки поиска.',
  languageHint: 'Язык интерфейса (английский/русский) и метаданных каталога. Для других языков интерфейс остаётся английским.',
  playbackSubtitle: 'Воспроизведение — собственный плеер Zentro на MediaKit. Потоки подбираются напрямую или через резервный источник.',
);

AppStrings stringsForLocale(String languageCode) {
  return languageCode.toLowerCase().startsWith('ru') ? stringsRu : stringsEn;
}

/// Loads the right [AppStrings] for any locale (English fallback).
class AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppStrings> load(Locale locale) async => stringsForLocale(locale.languageCode);

  @override
  bool shouldReload(AppStringsDelegate old) => false;
}

extension AppStringsContext on BuildContext {
  AppStrings get strings => Localizations.of<AppStrings>(this, AppStrings) ?? stringsEn;
}
