// Languages of the site. The pages are written in Russian; the English text
// lives here, keyed by the Russian one. Loaded in <head>, so the language is
// known before anything is drawn.
//   1. ?lang=en or ?lang=ru in the address (for sharing a link);
//   2. the visitor's own choice with the RU / EN switch;
//   3. the first of the browser's languages that is Russian or English;
//   4. English.
// To add a text: write it in Russian in the page or as t('…') in a script and
// add its translation below.
(function () {
  'use strict';

  var EN = {
    // Head
    'Zentro — локальный клиент для видео на Windows и Android': 'Zentro: a local video client for Windows and Android',
    'Zentro — быстрый локальный клиент для видео: без аккаунта, без ключа и квоты, с оффлайн-загрузками, мини-плеером и рекомендациями только на вашем устройстве.': 'Zentro is a fast local video client with no account, key or quota. It has offline downloads, a mini player and recommendations that stay on your device.',
    'Локальный клиент для видео на Windows и Android. Без аккаунта, без ключа, без лишнего шума.': 'A local video client for Windows and Android. No account, no key, no noise.',
    // Header
    'Перейти к загрузке': 'Skip to download',
    'Zentro — на главную': 'Zentro home page',
    'Навигация': 'Navigation', 'Возможности': 'Features', 'Скачать': 'Download',
    'Язык': 'Language',
    'Звук Зетти': "Zetti's sound", 'Голос': 'Voice', 'Эффекты': 'Effects',
    // Hero
    'Смотри видео.': 'Just the video.', 'Ничего лишнего.': 'Nothing else.',
    'Быстрый клиент для Windows и Android. Без аккаунта, API-ключа и телеметрии: история, лайки и рекомендации остаются на вашем устройстве.': 'A fast client for Windows and Android. No account, API key or telemetry: your history, likes and recommendations stay on your device.',
    'Скачать для Windows': 'Download for Windows', 'Скачать для Android': 'Download for Android',
    'Версия уточняется…': 'Checking the latest version…',
    'Последняя версия ': 'Latest version ',
    'Релиз ещё не опубликован на GitHub.': 'No release on GitHub yet.',
    'Не удалось узнать версию. Кнопки ведут на страницу релизов GitHub.': 'Could not check the version. The buttons open the GitHub releases page.',
    ' МБ': ' MB',
    // The app in the pictures
    'Доброе утро.': 'Good morning.', 'Добрый день.': 'Good afternoon.', 'Добрый вечер.': 'Good evening.',
    'Что посмотреть сегодня?': 'What to watch today?',
    'Главная': 'Home', 'Поиск': 'Search', 'Библиотека': 'Library',
    'Для вас': 'For you', 'Похожие': 'Related', 'Загрузки': 'Downloads', 'Интересы': 'Interests',
    'Поиск видео, каналов…': 'Search videos, channels…',
    'Темы в примере ленты': 'Topics in the example feed',
    'Все': 'All', 'Музыка': 'Music', 'Спорт': 'Sport', 'Наука': 'Science', 'Путешествия': 'Travel', 'Кухня': 'Food',
    'Сейчас играет': 'Now playing',
    'Вечер с винилом: джаз без рекламы': 'An evening of vinyl: jazz without ads', 'Вечер с винилом': 'An evening of vinyl', 'Полка пластинок': 'The Record Shelf',
    'Маяки северного берега': 'Lighthouses of the north shore', 'Тихий маршрут': 'Quiet Route',
    'Как проходит запуск: 10 минут до старта': 'How a launch works: 10 minutes to go', 'Как проходит запуск': 'How a launch works', 'Орбита рядом': 'Orbit Nearby',
    'Рамен дома, без спешки': 'Ramen at home, no rush', 'Кухня на двоих': 'Kitchen for Two',
    'Разбор атаки за три минуты': 'One attack explained in three minutes', 'Поле с высоты': 'Pitch From Above',
    'Ночной поезд через горы': 'Night train through the mountains', 'Окно вагона': 'Window Seat',
    'Jingle Bells — зимний снегопад': 'Jingle Bells: winter snowfall', 'Jingle Bells · видео': 'Jingle Bells · video',
    'Включить Jingle Bells': 'Play Jingle Bells', 'Выключить Jingle Bells': 'Stop Jingle Bells',
    // Features
    'Сделан для просмотра,': 'Made for watching,', 'а не для удержания': 'not for keeping you hooked',
    'Лента, которой управляете вы': 'A feed you control',
    '«Для вас» строится из истории и лайков прямо на устройстве. Темы можно скрыть, профиль сбросить, персонализацию выключить совсем.': '“For you” is built from your history and likes, right on your device. Hide topics, reset the profile or turn personalization off completely.',
    'Попробуйте: выключите пару тем.': 'Try it: turn off a couple of topics.',
    'Все темы скрыты. Включите хотя бы одну.': 'All topics are hidden. Turn on at least one.',
    'Смотрите без сети': 'Watch offline',
    'Видео скачиваются в приватное хранилище приложения. Качество и примерный размер видно заранее, загрузку можно остановить и продолжить с того же места.': "Videos are saved to the app's private storage. You see the quality and approximate size first, and can pause a download and pick it up where it stopped.",
    'Загружается': 'Downloading', 'Пауза': 'Paused',
    '· 1080p · 386 МБ': '· 1080p · 386 MB', 'В очереди · 720p · 164 МБ': 'Queued · 720p · 164 MB',
    'Готово, доступно без сети': 'Done, ready to watch offline',
    'Приостановить загрузку': 'Pause download', 'Продолжить загрузку': 'Resume download', 'Загрузка завершена': 'Download finished',
    'Видео не мешает делам': 'Video that stays out of the way',
    'Сверните плеер в угол и листайте дальше. На Windows есть отдельное плавающее окно, на Android «картинка в картинке» и звук в фоне с управлением из уведомления.': 'Shrink the player into a corner and keep browsing. Windows has a separate floating window; Android has picture-in-picture and background audio controlled from a notification.',
    'Свернуть плеер': 'Shrink the player', 'Развернуть плеер': 'Expand the player',
    // Facts
    'Всё остаётся у вас': 'Everything stays with you',
    'Аккаунт': 'Account', 'Не нужен. Подписки, история и лайки работают без входа.': 'Not needed. Subscriptions, history and likes work without signing in.',
    'API-ключ и квота': 'API key and quota', 'Не нужны. Поиск идёт через локальный YouTube.js и резервные источники Piped, Invidious и InnerTube.': 'Not needed. Search runs through a local YouTube.js, with Piped, Invidious and InnerTube as backups.',
    'Телеметрия': 'Telemetry', 'Её нет, как и аналитики.': 'None, and no analytics either.',
    'База SQLite на вашем устройстве.': 'An SQLite database on your device.',
    'Резервная копия': 'Backup', 'Обычный JSON-файл, который вы храните сами.': 'A plain JSON file that you keep yourself.',
    'Исходный код': 'Source code', 'Открыт под лицензией GPL-3.0.': 'Open under the GPL-3.0 license.',
    // Download
    'Скачать Zentro': 'Download Zentro',
    'Загружаем сведения о версии…': 'Loading version details…',
    'Версия ': 'Version ', ' от ': ', ', 'Файлы лежат в GitHub Releases.': 'The files are on GitHub Releases.',
    'GitHub Releases пока недоступны — сборка ещё не опубликована.': 'GitHub Releases cannot be reached, or there is no build yet.',
    'Установщик или портативная версия.': 'Installer or portable version.',
    'Установщик (.exe)': 'Installer (.exe)', 'Портативная (.zip)': 'Portable (.zip)',
    'Android 10 и новее': 'Android 10 or newer', 'APK для телефона или планшета.': 'APK for a phone or tablet.', 'Скачать APK': 'Download APK',
    'Сборка ещё не опубликована в Releases.': 'This build is not in Releases yet.',
    'Установить на телефон': 'Install on your phone', 'Наведите камеру на код, откроется эта страница.': 'Point your camera at the code to open this page.',
    'QR-код страницы загрузки Zentro': 'QR code of the Zentro download page',
    // Footer
    'Независимый локальный клиент. Не связан с Google и YouTube. Распространяется под GPL-3.0.': 'An independent local client. Not affiliated with Google or YouTube. Distributed under GPL-3.0.',
    'Прочее': 'More',
    // Zetti
    'Зетти, маскот Zentro. Нажмите, чтобы он поздоровался': 'Zetti, the Zentro mascot. Press to say hello', 'Zetti — маскот Zentro': 'Zetti, the Zentro mascot',
    'Нажми на меня, я поздороваюсь': "Tap me and I'll say hi",
    // Share page
    'Zentro Share — открыть видео': 'Zentro Share: open a video',
    'Откройте это видео в приложении Zentro или установите Zentro, чтобы смотреть его.': 'Open this video in the Zentro app, or install Zentro to watch it.',
    'Открыть видео в Zentro.': 'Open the video in Zentro.',
    'Открываем видео…': 'Opening the video…', 'Открываем в Zentro…': 'Opening in Zentro…',
    'Открыть в Zentro': 'Open in Zentro', 'Скопировать ссылку': 'Copy link', 'Ссылка скопирована.': 'Link copied.',
    'Если приложения нет, кнопка выше предложит установить его — видео по этой ссылке откроется в Zentro после установки.': "If you don't have the app, download it with the button above. After that, this link will open the video in Zentro.",
    'Некорректная ссылка': 'This link does not work',
    'В ссылке нет идентификатора видео. Откройте ссылку ещё раз или выберите видео в приложении.': 'The link has no video ID. Open the link again or pick a video in the app.',
    'Если Zentro установлен, видео откроется в приложении автоматически.': 'If Zentro is installed, the video opens in the app automatically.',
  };

  var STORE = 'zentro-lang';
  function known(code) { code = String(code || '').slice(0, 2).toLowerCase(); return code === 'ru' || code === 'en' ? code : null; }
  function saved() { try { return localStorage.getItem(STORE); } catch (e) { return null; } }
  function fromBrowser() {
    var list = navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language];
    for (var i = 0; i < list.length; i++) if (known(list[i])) return known(list[i]);
    return 'en';
  }
  var asked = /[?&]lang=(\w+)/.exec(window.location.search);
  var lang = known(asked && asked[1]) || known(saved()) || fromBrowser();

  window.zentroLang = lang;
  window.t = function (text) { return lang === 'en' && EN[text] || text; };
  document.documentElement.lang = lang;

  function translate(root) {
    var walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), node;
    while ((node = walk.nextNode())) {
      var key = node.data.replace(/[\s\u00a0]+/g, ' ').trim();
      if (key && EN[key] && !/^(SCRIPT|STYLE)$/.test(node.parentNode.nodeName)) {
        node.data = (/^\s/.test(node.data) ? ' ' : '') + EN[key] + (/\s$/.test(node.data) ? ' ' : '');
      }
    }
    root.querySelectorAll('[aria-label], [alt], meta[content]').forEach(function (el) {
      ['aria-label', 'alt', 'content'].forEach(function (name) {
        var value = el.getAttribute(name);
        if (value && EN[value]) el.setAttribute(name, EN[value]);
      });
    });
  }

  /** Called at the end of <body>, before the other scripts. */
  window.applyLanguage = function () {
    if (lang === 'en') translate(document);
    document.querySelectorAll('.lang button').forEach(function (button) {
      button.setAttribute('aria-pressed', button.value === lang);
      button.addEventListener('click', function () {
        if (button.value === lang) return;
        try { localStorage.setItem(STORE, button.value); } catch (e) { /* private mode: the address carries it */ }
        var url = new URL(window.location.href);
        if (saved() === button.value) url.searchParams.delete('lang'); else url.searchParams.set('lang', button.value);
        if (url.href === window.location.href) window.location.reload(); else window.location.replace(url.href);
      });
    });
  };
})();
