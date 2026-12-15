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
    return bytes ? ' · ' + Math.max(1, Math.round(bytes / 1048576)) + ' МБ' : '';
  }
  function formatDate(iso) {
    try {
      return new Date(iso).toLocaleDateString('ru-RU', { day: 'numeric', month: 'long', year: 'numeric' });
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
    if (label) btn.textContent = label + formatMb(asset.size);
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
    var isWindows = /Windows/i.test(ua);
    var card = null;
    if (isAndroid) card = $('card-android');
    else if (isWindows) card = $('card-windows');
    if (card) card.classList.add('is-suggested');
  })();

  // Reveal-on-scroll.
  var revealEls = document.querySelectorAll('.reveal');
  if ('IntersectionObserver' in window && revealEls.length) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          io.unobserve(entry.target);
        }
      });
    }, { threshold: 0.12 });
    revealEls.forEach(function (el) { io.observe(el); });
  } else {
    revealEls.forEach(function (el) { el.classList.add('is-visible'); });
  }

  // Install QR: encodes this page's URL (download page). Scanning it opens
  // the site, which highlights the right platform for the device.
  (function renderInstallQr() {
    var box = $('install-qr');
    if (!box) return;
    var url = window.location.href.split('#')[0];
    if (typeof QRCode !== 'undefined') {
      try {
        new QRCode(box, { text: url, width: 148, height: 148, correctLevel: QRCode.CorrectLevel.M });
        return;
      } catch (e) { /* fall through */ }
    }
    box.textContent = url;
    box.style.lineHeight = '1.4';
    box.style.wordBreak = 'break-all';
    box.style.maxWidth = '220px';
    box.style.fontSize = '12px';
    box.style.color = '#111';
  })();

  function setReleaseTexts(tag, date) {
    var line = $('release-line');
    var chip = $('version-chip');
    var dl = $('download-version');
    var text = tag ? ('Последняя версия ' + tag + (date ? ' · ' + date : '')) : '';
    if (line) line.textContent = text || 'Релиз ещё не опубликован на GitHub.';
    if (dl) dl.textContent = text ? ('Актуальная версия: ' + tag + (date ? ' от ' + date : '') + '. Файлы подгружаются из GitHub Releases.') : 'GitHub Releases пока недоступны — сборка ещё не опубликована.';
    if (chip && tag) { chip.hidden = false; chip.textContent = tag; }
  }

  if (!configured) {
    setReleaseTexts(null, null);
    showMissingNotes({ windows: false, android: false });
    ['btn-windows-setup', 'btn-windows-portable', 'btn-android-apk'].forEach(function (id) {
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
      var setup = findAsset(assets, matchers.windowsSetup);
      var portable = findAsset(assets, matchers.windowsPortable);
      var apk = findAsset(assets, matchers.android);
      setReleaseTexts(release.tag_name, formatDate(release.published_at));
      wireButton('btn-windows-setup', setup, 'Установщик (.exe)');
      wireButton('btn-windows-portable', portable, 'Портативная (.zip)');
      wireButton('btn-android-apk', apk, 'Скачать APK');
      wireButton('btn-hero-android', apk, 'Скачать для Android');
      wireButton('btn-hero-windows', setup, 'Скачать для Windows');
      showMissingNotes({ windows: !!(setup || portable), android: !!apk });
    })
    .catch(function () {
      setReleaseTexts(null, null);
      showMissingNotes({ windows: false, android: false });
    });
})();
