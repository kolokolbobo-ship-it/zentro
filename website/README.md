# Сайт Zentro (GitHub Pages)

Статический сайт: главная с загрузкой, страница `/share/<VIDEO_ID>` для
Zentro Share, QR для установки. Бэкенд не нужен и невозможен на Pages —
версия и файлы подтягиваются из GitHub Releases через API.

## Что внутри

| Файл | Назначение |
| --- | --- |
| `index.html`, `styles.css`, `app.js` | Главная: hero, возможности, секция загрузки |
| `config.js` | **`repo: 'OWNER/REPO'` — указать свой репозиторий здесь** |
| `share.html`, `share.js` | Страница одного видео: попытка открыть приложение (`zentro://watch/<id>`), метаданные через oEmbed (best-effort), кнопки «Скачать» и «Скопировать ссылку» |
| `404.html` | Редирект `/share/<id>` → `share.html?id=<id>` (SPA-fallback для Pages) |
| `.well-known/assetlinks.json` | Android App Links verification. **Заменить fingerprint на релизный ключ** перед публикацией (сейчас стоит debug) |
| `.nojekyll` | Отключает Jekyll — `.well-known` и прочие файлы отдаются как есть |
| `assets/` | Логотип и иконка приложения |

## Публикация (без изменения удалённого репозитория из этого проекта)

Вариант A — отдельная ветка `gh-pages` в репозитории проекта:

```powershell
# 1) указать свой репозиторий в website/config.js
# 2) подготовить ветку gh-pages из содержимого website/ (локально, без push):
.\tool\publish_site.ps1
# 3) опубликовать (только когда скажешь):
.\tool\publish_site.ps1 -RemoteUrl https://github.com/YOUR_USERNAME/zentro.git -Push
```

Затем в настройках репозитория: **Settings → Pages → Build and deployment →
Deploy from a branch → `gh-pages` / `(root)`**.

Вариант B — отдельный репозиторий сайта: содержимое `website/` в корень
репозитория и Pages из ветки по умолчанию.

## После публикации — собрать приложение с настоящим адресом

```powershell
flutter build apk --release --dart-define=ZENTRO_SHARE_BASE=https://YOUR_USERNAME.github.io/zentro --dart-define=ZENTRO_DOWNLOAD_URL=https://YOUR_USERNAME.github.io/zentro/
```

Заменить также хост в Android App Links фильтре
(`android/app/src/main/AndroidManifest.xml`, `example.github.io`) и
fingerprint в `assetlinks.json` на релизный.

## Как работает загрузка

`app.js` запрашивает `GET /repos/{repo}/releases/latest`, находит ассеты
(`*.apk`, `*windows-setup.exe`, `*windows-portable.zip`), показывает версию
и дату, а кнопки ведут на `browser_download_url`. Если ассета нет —
кнопка неактивна и сайт честно пишет, что сборка не опубликована.
Пока в `config.js` стоит `YOUR_USERNAME`, сайт показывает это же состояние
(фиктивных ссылок нет).

## Как работает Zentro Share

1. В приложении: кнопка «Поделиться» у видео → диалог с QR, копированием
   ссылки и системным шарингом. Ссылка вида
   `https://YOUR_USERNAME.github.io/zentro/share/<VIDEO_ID>` — только ID,
   без временных URL потоков.
2. Открытие ссылки без приложения → `share.html` (через `404.html`
   для чистого пути `/share/<id>`): кнопка «Открыть в Zentro»
   (`zentro://watch/<id>`), автопопытка через ~1 с, копирование ссылки,
   переход к загрузке.
3. С установленным приложением: `zentro://watch/<id>` (Android + Windows
   протокол), либо Android App Link по https после верификации
   `assetlinks.json`. На Windows протокол регистрируется
   `tool/register_zentro_protocol.ps1`.
