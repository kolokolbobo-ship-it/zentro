// Zentro Share page: forwards a stable video id into the installed app
// (zentro:// scheme, Windows protocol, or Android App Links when the
// browser dispatches the https URL to the app), and offers install options
// when the app is absent. Static hosting only — no backend involved.
//
// Metadata (title/channel/thumbnail) is best-effort via the public oEmbed
// proxy; playback always goes through the app itself.
(function () {
  'use strict';

  var params = new URLSearchParams(window.location.search);
  var id = params.get('id') || '';
  var valid = /^[A-Za-z0-9_-]{6,20}$/.test(id);

  var titleEl = document.getElementById('share-title');
  var channelEl = document.getElementById('share-channel');
  var statusEl = document.getElementById('share-status');
  var thumbEl = document.getElementById('share-thumb');
  var openBtn = document.getElementById('btn-open-app');
  var copyBtn = document.getElementById('btn-copy-link');

  function setStatus(text, isError) {
    if (!statusEl) return;
    statusEl.textContent = text || '';
    statusEl.classList.toggle('share-invalid', !!isError);
  }

  if (!valid) {
    if (titleEl) titleEl.textContent = t('Некорректная ссылка');
    setStatus(t('В ссылке нет идентификатора видео. Откройте ссылку ещё раз или выберите видео в приложении.'), true);
    if (openBtn) openBtn.style.display = 'none';
    if (copyBtn) copyBtn.style.display = 'none';
    return;
  }

  var appUrl = 'zentro://watch/' + id;
  if (titleEl) titleEl.textContent = t('Открываем в Zentro…');
  if (openBtn) openBtn.setAttribute('href', appUrl);

  if (copyBtn) {
    copyBtn.addEventListener('click', function (e) {
      e.preventDefault();
      var link = window.location.href;
      function done() { setStatus(t('Ссылка скопирована.')); }
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(link).then(done, function () { setStatus(link); });
      } else {
        setStatus(link);
      }
    });
  }

  // Best-effort oEmbed metadata for display only.
  fetch('https://noembed.com/embed?url=' + encodeURIComponent('https://www.youtube.com/watch?v=' + id))
    .then(function (res) { return res.ok ? res.json() : null; })
    .then(function (data) {
      if (!data) return;
      if (data.title && titleEl) titleEl.textContent = data.title;
      if (data.author_name && channelEl) channelEl.textContent = data.author_name;
      if (data.thumbnail_url && thumbEl) {
        thumbEl.src = data.thumbnail_url;
        thumbEl.alt = data.title || '';
        thumbEl.hidden = false;
      }
    })
    .catch(function () { /* metadata is decorative; ignore failures */ });

  // Try the installed app once, shortly after load. Browsers without a
  // registered handler simply stay on this page.
  setStatus(t('Если Zentro установлен, видео откроется в приложении автоматически.'));
  window.setTimeout(function () {
    try { window.location.href = appUrl; } catch (e) { /* keep the fallback UI */ }
  }, 900);
})();
