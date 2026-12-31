// Zentro site: resolve the latest GitHub Release and wire download buttons
// to its assets. No version is hardcoded — if a needed asset is missing the
// button stays disabled with an explanatory note.
(function () {
  'use strict';

  var config = window.ZENTRO_SITE || {};
  var repo = config.repo || '';
  var configured = repo && repo.indexOf('YOUR_USERNAME') === -1;
  var matchers = config.assets || {};

  function $(id) { return document.getElementById(id); }
  function formatMb(bytes) {
    return bytes ? ' · ' + Math.max(1, Math.round(bytes / 1048576)) + t(' МБ') : '';
  }
  function formatDate(iso) {
    try {
      return new Date(iso).toLocaleDateString(window.zentroLang === 'en' ? 'en-US' : 'ru-RU', { day: 'numeric', month: 'long', year: 'numeric' });
    } catch (e) { return ''; }
  }
  function findAsset(assets, re) {
    if (!re) return null;
    for (var i = 0; i < assets.length; i++) {
      if (re.test(assets[i].name)) return assets[i];
    }
    return null;
  }
  function wireButton(id, asset, label) {
    var btn = $(id);
    if (!btn) return;
    if (!asset) {
      btn.setAttribute('aria-disabled', 'true');
      btn.addEventListener('click', function (e) { e.preventDefault(); });
      return;
    }
    btn.href = asset.browser_download_url;
    btn.removeAttribute('aria-disabled');
    if (label) (btn.querySelector('.btn-label') || btn).textContent = label + formatMb(asset.size);
  }
  function showMissingNotes(found) {
    document.querySelectorAll('[data-note]').forEach(function (el) {
      var platform = el.getAttribute('data-note');
      el.hidden = !!found[platform];
    });
  }

  // GitHub links (repo page).
  if (configured) {
    var repoUrl = 'https://github.com/' + repo;
    ['nav-github', 'footer-github'].forEach(function (id) {
      var a = $(id);
      if (a) a.href = repoUrl;
    });
  }

  // Device suggestion: highlight the platform that matches this visitor.
  (function suggestPlatform() {
    var ua = navigator.userAgent || '';
    var isAndroid = /Android/i.test(ua);
    var isLinux = !isAndroid && /Linux/i.test(ua);
    var name = isAndroid ? 'android' : isLinux ? 'linux' : null;
    if (name) $('card-' + name).classList.add('is-suggested');
    // The button for this device leads; elsewhere Arch Linux does.
    var main = $('btn-hero-' + (name || 'linux'));
    main.classList.replace('btn-ghost', 'btn-primary');
    main.parentNode.prepend(main);
  })();

  // The same greeting the app shows, by the visitor's clock.
  (function greet() {
    var h = new Date().getHours();
    var text = h >= 5 && h < 12 ? t('Доброе утро.') : h >= 12 && h < 18 ? t('Добрый день.') : t('Добрый вечер.');
    document.querySelectorAll('[data-greeting]').forEach(function (el) { el.textContent = text; });
  })();

  // Install QR: encodes this page's URL (download page). Scanning it opens
  // the site, which highlights the right platform for the device.
  // The QR library is fetched only when the download section is near.
  (function renderInstallQr() {
    var box = $('install-qr');
    if (!box || !box.offsetParent) return;
    var url = window.location.href.split('#')[0];
    function plain() {
      box.textContent = url;
      box.style.cssText = 'line-height:1.4;word-break:break-all;font-size:13px;color:#111;padding:12px';
    }
    function draw() {
      var lib = document.createElement('script');
      lib.src = 'https://cdnjs.cloudflare.com/ajax/libs/qrcodejs/1.0.0/qrcode.min.js';
      lib.onerror = plain;
      lib.onload = function () {
        try { new QRCode(box, { text: url, width: 296, height: 296, correctLevel: QRCode.CorrectLevel.M }); box.removeAttribute('title'); } catch (e) { plain(); }
      };
      document.head.append(lib);
    }
    var near = new IntersectionObserver(function (entries) {
      if (entries[0].isIntersecting) { near.disconnect(); draw(); }
    }, { rootMargin: '900px' });
    near.observe(box);
  })();

  function setReleaseTexts(tag, date) {
    var line = $('release-line');
    var chip = $('version-chip');
    var dl = $('download-version');
    var text = tag ? (t('Последняя версия ') + tag + (date ? ' · ' + date : '')) : '';
    if (line) line.textContent = text || t('Релиз ещё не опубликован на GitHub.');
    if (dl) dl.textContent = text ? (t('Версия ') + tag + (date ? t(' от ') + date : '') + (date && /\.$/.test(date) ? ' ' : '. ') + t('Файлы лежат в GitHub Releases.')) : t('GitHub Releases пока недоступны — сборка ещё не опубликована.');
    if (chip && tag) { chip.hidden = false; chip.textContent = tag; }
  }

  // pacman refuses an unsigned package from an address, but takes a local file.
  function showInstallCommand(asset) {
    var command = 'curl -LO ' + asset.browser_download_url + ' && sudo pacman -U ./' + asset.name;
    var button = $('install-copy'), code = $('install-command');
    code.textContent = command;
    $('install-line').hidden = false;
    button.addEventListener('click', function () {
      function done() {
        button.textContent = t('Скопировано');
        setTimeout(function () { button.textContent = t('Скопировать'); }, 2000);
      }
      function select() { window.getSelection().selectAllChildren(code); }
      if (navigator.clipboard) navigator.clipboard.writeText(command).then(done, select); else select();
    });
  }

  if (!configured) {
    setReleaseTexts(null, null);
    showMissingNotes({ linux: false, android: false });
    ['btn-linux-package', 'btn-linux-archive', 'btn-android-apk'].forEach(function (id) {
      wireButton(id, null, null);
    });
    return;
  }

  fetch('https://api.github.com/repos/' + repo + '/releases/latest', {
    headers: { 'Accept': 'application/vnd.github+json' },
  })
    .then(function (res) {
      if (!res.ok) throw new Error('GitHub API ' + res.status);
      return res.json();
    })
    .then(function (release) {
      var assets = release.assets || [];
      var pack = findAsset(assets, matchers.linuxPackage);
      var archive = findAsset(assets, matchers.linuxArchive);
      var apk = findAsset(assets, matchers.android);
      // A tag may carry a name (zetti-3d-v1.1.0); visitors only need the number.
      var number = /v?\d+(\.\d+)+/.exec(release.tag_name);
      setReleaseTexts(number ? number[0] : release.tag_name, formatDate(release.published_at));
      wireButton('btn-linux-package', pack, t('Пакет (.pkg.tar.zst)'));
      wireButton('btn-linux-archive', archive, t('Архив (.tar.gz)'));
      wireButton('btn-android-apk', apk, t('Скачать APK'));
      wireButton('btn-hero-android', apk, t('Скачать для Android'));
      wireButton('btn-hero-linux', pack, t('Установить на Arch'));
      if (pack) showInstallCommand(pack);
      showMissingNotes({ linux: !!(pack || archive), android: !!apk });
    })
    .catch(function () {
      // Offline or over GitHub's hourly limit: the releases page still has the files.
      var text = t('Не удалось узнать версию. Кнопки ведут на страницу релизов GitHub.');
      $('release-line').textContent = text;
      $('download-version').textContent = text;
      document.querySelectorAll('a[data-asset]').forEach(function (a) { a.href = repoUrl + '/releases/latest'; });
    });
})();

// Interface examples in the features section.
(function initExamples() {
  'use strict';

  function $(id) { return document.getElementById(id); }
  function tell(name, detail) { document.dispatchEvent(new CustomEvent('zentro:' + name, { detail: detail })); }

  var FEED = [
    ['music', 'vinyl', t('Вечер с винилом: джаз без рекламы'), t('Полка пластинок')],
    ['travel', 'sea', t('Маяки северного берега'), t('Тихий маршрут')],
    ['science', 'rocket', t('Как проходит запуск: 10 минут до старта'), t('Орбита рядом')],
    ['food', 'ramen', t('Рамен дома, без спешки'), t('Кухня на двоих')],
    ['sport', 'pitch', t('Разбор атаки за три минуты'), t('Поле с высоты')],
    ['travel', 'train', t('Ночной поезд через горы'), t('Окно вагона')],
  ];
  var topics = $('topics'), feed = $('feed');
  function row(item) {
    var li = document.createElement('li'), img = new Image(640, 360), box = document.createElement('div');
    var title = document.createElement('p'), channel = document.createElement('small');
    img.src = 'assets/scenes/' + item[1] + '.svg'; img.alt = ''; img.loading = 'lazy';
    title.textContent = item[2]; channel.textContent = item[3];
    box.append(title, channel); li.append(img, box); li.dataset.id = item[1];
    return li;
  }
  function renderFeed() {
    var on = Array.from(topics.querySelectorAll('input:checked'), function (i) { return i.value; });
    var items = FEED.filter(function (f) { return on.indexOf(f[0]) >= 0; }).slice(0, 3);
    var old = Array.from(feed.children);
    // Rows that stay are kept, so only the new ones animate in.
    feed.replaceChildren.apply(feed, items.map(function (f) {
      return old.find(function (li) { return li.dataset.id === f[1]; }) || row(f);
    }));
    if (!items.length) {
      var li = document.createElement('li');
      li.className = 'empty';
      li.textContent = t('Все темы скрыты. Включите хотя бы одну.');
      feed.append(li);
    }
  }
  topics.addEventListener('change', function (e) { renderFeed(); tell('topic', { on: e.target.checked }); });
  renderFeed();

  var active = $('dl-active'), toggle = $('dl-toggle'), state = $('dl-state');
  toggle.addEventListener('click', function () {
    var run = !active.classList.contains('is-running');
    active.classList.toggle('is-running', run);
    active.classList.toggle('is-paused', !run);
    state.textContent = run ? t('Загружается') : t('Пауза');
    toggle.setAttribute('aria-label', run ? t('Приостановить загрузку') : t('Продолжить загрузку'));
  });
  $('dl-fill').addEventListener('animationend', function () {
    active.className = 'dl is-done';
    active.querySelector('small').textContent = t('Готово, доступно без сети');
    toggle.disabled = true;
    toggle.setAttribute('aria-label', t('Загрузка завершена'));
  });
  new IntersectionObserver(function (entries) {
    $('queue').classList.toggle('in-view', entries[0].isIntersecting);
  }, { threshold: 0.4 }).observe($('queue'));

  $('mini-toggle').addEventListener('click', function () {
    var mini = $('player').classList.toggle('is-mini');
    this.setAttribute('aria-pressed', mini);
    this.textContent = mini ? t('Развернуть плеер') : t('Свернуть плеер');
  });
})();

// Hero demo: the phone shows a feed the visitor can switch by topic. Once
// every 5 minutes, while it is on screen, Zetti types "jingle bells" and the
// first card plays a real winter video (muted, Pexels). Optional sound is the
// page's own synthesized Jingle Bells, enabled only by clicking the speaker.
// zetti-site.js animates Zetti from the "zentro:*" events sent here.
// Under prefers-reduced-motion the show never starts; topics still work.
(function initZettiHeroDemo() {
  'use strict';

  var root = document.documentElement;
  var search = document.getElementById('mock-search');
  var queryEl = document.getElementById('mock-query');
  var sectionEl = document.getElementById('mock-section');
  var card = document.getElementById('mock-card-featured');
  var titleEl = document.getElementById('mock-card-title');
  var metaEl = document.getElementById('mock-card-meta');
  var video = document.getElementById('mock-video');
  var soundBtn = document.getElementById('mock-sound');
  var audio = document.getElementById('mock-audio');
  var chips = document.getElementById('mock-chips');
  var second = document.getElementById('mock-card-second');
  if (!search || !queryEl || !sectionEl || !card || !titleEl || !metaEl || !video || !chips) return;

  function tell(name, detail) { document.dispatchEvent(new CustomEvent('zentro:' + name, { detail: detail })); }

  var VINYL = ['vinyl', t('Вечер с винилом: джаз без рекламы'), t('Полка пластинок'), '42:17'];
  var TRAIN = ['train', t('Ночной поезд через горы'), t('Окно вагона'), '1:05:48'];
  var PITCH = ['pitch', t('Разбор атаки за три минуты'), t('Поле с высоты'), '3:05'];
  var ROCKET = ['rocket', t('Как проходит запуск: 10 минут до старта'), t('Орбита рядом'), '12:48'];
  var SEA = ['sea', t('Маяки северного берега'), t('Тихий маршрут'), '24:10'];
  var RAMEN = ['ramen', t('Рамен дома, без спешки'), t('Кухня на двоих'), '18:02'];
  var FEEDS = { all: [t('Для вас'), VINYL, TRAIN], music: [t('Музыка'), VINYL, SEA], sport: [t('Спорт'), PITCH, RAMEN], science: [t('Наука'), ROCKET, TRAIN] };
  var topic = 'all';

  function fill(el, item) {
    el.querySelector('.thumb > img').src = 'assets/scenes/' + item[0] + '.svg';
    el.querySelector('.mock-title').textContent = item[1];
    el.querySelector('.mock-meta').textContent = item[2];
    el.querySelector('.mock-dur').textContent = item[3];
  }
  function showFeed() {
    sectionEl.textContent = FEEDS[topic][0];
    fill(card, FEEDS[topic][1]);
    fill(second, FEEDS[topic][2]);
  }
  chips.addEventListener('click', function (e) {
    var chip = e.target.closest('button');
    if (!chip) return;
    topic = chip.dataset.topic;
    chips.querySelectorAll('button').forEach(function (b) { b.setAttribute('aria-pressed', b === chip); });
    if (running) abortShow();
    if (seen && !reduced) { nextAt = Math.max(nextAt, Date.now() + 20000); schedule(nextAt - Date.now()); }
    showFeed();
    [card, second].forEach(function (el) {
      el.classList.remove('is-new');
      void el.offsetWidth;
      el.classList.add('is-new');
    });
    tell('category', { topic: topic });
  });

  var QUERY = 'jingle bells';
  // Pexels #6503974 "Snowfall during winter" (Pexels license, free to use).
  var VIDEO_URL = 'https://videos.pexels.com/video-files/6503974/6503974-sd_640_360_25fps.mp4';
  var VIDEO_TITLE = t('Jingle Bells — зимний снегопад');
  var VIDEO_META = t('Jingle Bells · видео');

  var reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var saveData = navigator.connection && navigator.connection.saveData;
  var PLACEHOLDER = queryEl.textContent;

  // Five minutes between show starts. ?zettiEvery=<seconds> (>= 25) is a local
  // debugging hook for previewing repeated cycles; the UI never links to it.
  var every = /[?&]zettiEvery=(\d+)/.exec(window.location.search);
  var CYCLE_MS = every ? Math.max(25, parseInt(every[1], 10)) * 1000 : 5 * 60 * 1000;
  var FIRST_MS = 5000; // after Zetti has arrived and waved
  var FLY_MS = 1000;
  var TYPE_MS = 100;
  var SPACE_MS = 200;
  var ENTER_MS = 450;
  var PLAY_MS = 16000;
  var LEAVE_MS = 750;

  var nextAt = 0;
  var timer = null;
  var runId = 0;
  var running = false;
  var deferred = false;
  var waits = [];
  var seen = false;

  function setPhase(phase) { root.dataset.zettiPhase = phase; tell('show', { phase: phase }); }

  function wait(fn, ms) {
    var id = window.setTimeout(function () { fn(); }, ms);
    waits.push(id);
    return id;
  }
  function clearWaits() {
    waits.forEach(function (id) { window.clearTimeout(id); });
    waits = [];
  }
  function clearTimer() {
    if (timer) { window.clearTimeout(timer); timer = null; }
  }

  function setSoundUi(on) {
    if (!soundBtn) return;
    soundBtn.classList.toggle('is-on', on);
    soundBtn.setAttribute('aria-pressed', on ? 'true' : 'false');
    soundBtn.setAttribute('aria-label', on ? t('Выключить Jingle Bells') : t('Включить Jingle Bells'));
  }
  function stopSound() {
    if (audio) { try { audio.pause(); audio.currentTime = 0; } catch (e) { /* ignore */ } }
    setSoundUi(false);
  }
  function stopVideo() {
    try { video.pause(); } catch (e) { /* ignore */ }
    card.classList.remove('is-video', 'is-ready', 'is-running');
    if (video.getAttribute('src')) {
      video.removeAttribute('src');
      try { video.load(); } catch (e) { /* ignore */ }
    }
  }
  function resetPhone() {
    stopVideo();
    stopSound();
    search.classList.remove('is-typing');
    queryEl.textContent = PLACEHOLDER;
    showFeed();
  }

  // The clip loops while the card is in the video state; the progress bar
  // follows its real duration once the metadata is known.
  video.addEventListener('loadedmetadata', function () {
    if (video.duration && isFinite(video.duration)) {
      card.style.setProperty('--video-dur', video.duration + 's');
    }
  });
  video.addEventListener('playing', function () {
    if (card.classList.contains('is-video')) card.classList.add('is-ready');
  });
  // A blocked or unavailable video simply keeps the winter SVG fallback.

  if (soundBtn && audio) {
    soundBtn.addEventListener('click', function () {
      if (audio.paused) {
        audio.loop = true;
        var p = audio.play();
        if (p && p.then) {
          p.then(function () { setSoundUi(true); }).catch(function () { setSoundUi(false); });
        } else {
          setSoundUi(true);
        }
      } else {
        stopSound();
      }
    });
  }

  function typeQuery(my, index) {
    if (my !== runId) return;
    queryEl.textContent = QUERY.slice(0, index);
    if (index >= QUERY.length) {
      wait(function () { startVideo(my); }, ENTER_MS);
      return;
    }
    var ms = QUERY.charAt(index) === ' ' ? SPACE_MS : TYPE_MS;
    wait(function () { typeQuery(my, index + 1); }, ms);
  }

  function startVideo(my) {
    if (my !== runId) return;
    setPhase('playing');
    sectionEl.textContent = t('Сейчас играет');
    titleEl.textContent = VIDEO_TITLE;
    metaEl.textContent = VIDEO_META;
    card.classList.add('is-video', 'is-running');
    card.classList.remove('is-ready');
    if (!saveData) {
      video.src = VIDEO_URL;
      var p = video.play();
      if (p && p.catch) p.catch(function () { /* keep fallback scene */ });
    }
    wait(function () { endShow(my); }, PLAY_MS);
  }

  function endShow(my) {
    if (my !== runId) return;
    setPhase('leaving');
    resetPhone();
    wait(function () {
      if (my !== runId) return;
      running = false;
      setPhase('idle');
      schedule(nextAt - Date.now());
    }, LEAVE_MS);
  }

  function startShow() {
    if (running || document.hidden || reduced) return;
    running = true;
    deferred = false;
    runId += 1;
    var my = runId;
    nextAt = Date.now() + CYCLE_MS;
    resetPhone();
    setPhase('flying');
    wait(function () {
      if (my !== runId) return;
      setPhase('typing');
      search.classList.add('is-typing');
      typeQuery(my, 0);
    }, FLY_MS);
  }

  function onTimer() {
    timer = null;
    if (document.hidden || !seen) { deferred = true; return; }
    startShow();
  }
  function schedule(delay) {
    clearTimer();
    timer = window.setTimeout(onTimer, Math.max(0, delay));
  }
  function abortShow() {
    runId += 1;
    clearWaits();
    running = false;
    resetPhone();
    setPhase('idle');
  }

  // The show runs only while the phone can be seen, and picks up later if it was due.
  function sync() {
    if (document.hidden || !seen) {
      if (running) abortShow();
      clearTimer();
      return;
    }
    if (running) return;
    if (deferred || nextAt <= Date.now()) nextAt = Date.now() + 900;
    deferred = false;
    schedule(nextAt - Date.now());
  }

  if (reduced) return;
  nextAt = Date.now() + FIRST_MS;
  document.addEventListener('visibilitychange', sync);
  new IntersectionObserver(function (entries) {
    seen = entries[0].isIntersecting;
    sync();
  }, { threshold: 0.5 }).observe(card);
})();
