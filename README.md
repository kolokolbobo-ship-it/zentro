# Сайт Zentro (GitHub Pages)

Статический сайт: главная с загрузкой, страница `/share/<VIDEO_ID>` для
Zentro Share, QR для установки. Бэкенд не нужен и невозможен на Pages —
версия и файлы подтягиваются из GitHub Releases через API.

## Что внутри

| Файл | Назначение |
| --- | --- |
| `index.html`, `styles.css`, `app.js` | Главная: hero, примеры интерфейса, секция загрузки |
| `zetti-site.js` | Поведение Зетти: место на странице, касания, реакции, звук. Слушает события `zentro:*` из `app.js` |
| `assets/zetti/` | 3D-модель (`zetti.glb.gz`, запасная `zetti.glb`), `zetti-audio.js`, голос C и эффекты, `zetti-audio.json` (реплики, подписи, паузы) |
| `assets/3d/` | Сборка three.js (MIT): Зетти (`zetti-stage.js`) и сцены страницы (`scenes.js`: знак, кольцо озвучки, движок источников, гонка первого кадра, полка). Исходники в `tool/site3d` |
| `assets/screens/` | Снимки приложения и запасная картинка сцены движка |
| `assets/fonts/` | Wix Madefor (OFL), лежит на самом сайте |
| `assets/scenes/` | Нарисованные обложки для примеров интерфейса |
| `config.js` | **`repo: 'OWNER/REPO'` — указать свой репозиторий здесь** |
| `share.html`, `share.js` | Страница одного видео: попытка открыть приложение (`zentro://watch/<id>`), метаданные через oEmbed (best-effort), кнопки «Скачать» и «Скопировать ссылку» |
| `404.html` | Редирект `/share/<id>` → `share.html?id=<id>` (SPA-fallback для Pages) |
| `.well-known/assetlinks.json` | Android App Links verification. **Заменить fingerprint на релизный ключ** перед публикацией (сейчас стоит debug) |
| `.nojekyll` | Отключает Jekyll — `.well-known` и прочие файлы отдаются как есть |
| `assets/` | Логотип и иконка приложения |

## Языки

Страницы написаны по-русски, английский текст лежит в `i18n.js` (русская
строка → перевод). Язык: `?lang=en|ru` в адресе, затем выбор посетителя
переключателем RU / EN, затем язык браузера, иначе английский. Новую строку
нужно добавить и в `i18n.js`, в скриптах её оборачивают в `t('…')`.

После изменения скриптов или стилей поднимите номер `?v=` в `index.html`,
`share.html` и `zetti-site.js`, иначе браузеры до 10 минут держат старые файлы.

## Зетти

- Реплики: `assets/zetti/voice/` (английские) и `assets/zetti/voice/ru/`
  (русские), один и тот же голос C. Записываются скриптами из `ZettiVoice/source`.

- 3D загружается после страницы. Картинка остаётся, если нет WebGL, включены
  экономия трафика или уменьшение движения, а также с марта по август (сезон
  кепки: 3D-модели с кепкой нет).
- Звук включается только нажатием на Зетти или переключателем в шапке.
- Всё в `assets/3d/` собирается в `tool/site3d` (`npm ci`, затем `npm run build`),
  править его вручную не нужно.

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
