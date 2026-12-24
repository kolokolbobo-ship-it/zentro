<p align="center">
  <img src="assets/branding/zentro-appicon-256.png" width="112" alt="Zentro icon">
</p>

<h1 align="center">ZENTRO</h1>

<p align="center"><b>Смотри видео. Ничего лишнего.</b></p>

<p align="center">
  Локальный клиент для видео на Windows и Android — без аккаунта, без API-ключа и квоты,
  с оффлайн-загрузками, мини-плеером и рекомендациями только на вашем устройстве.
</p>

<p align="center">
  <a href="https://kolokolbobo-ship-it.github.io/zentro/"><img src="https://img.shields.io/badge/🌐_Сайт-kolokolbobo--ship--it.github.io-8b7cff?style=for-the-badge" alt="Официальный сайт"></a>
  <a href="https://github.com/kolokolbobo-ship-it/zentro/releases/latest"><img src="https://img.shields.io/github/v/release/kolokolbobo-ship-it/zentro?style=for-the-badge&color=8b7cff" alt="Последняя версия"></a>
  <a href="https://github.com/kolokolbobo-ship-it/zentro/releases/latest"><img src="https://img.shields.io/github/downloads/kolokolbobo-ship-it/zentro/total?style=for-the-badge&color=8b7cff" alt="Загрузки"></a>
  <img src="https://img.shields.io/badge/Windows-10%2F11_x64-3a3f52?style=for-the-badge" alt="Windows 10/11 x64">
  <img src="https://img.shields.io/badge/Android-10%2B-3a3f52?style=for-the-badge" alt="Android 10+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-3a3f52?style=for-the-badge" alt="GPL-3.0"></a>
</p>

<p align="center">
  <b><a href="https://kolokolbobo-ship-it.github.io/zentro/#download">⬇ Скачать Zentro</a></b>
  &nbsp;·&nbsp;
  <a href="https://github.com/kolokolbobo-ship-it/zentro/releases/latest">GitHub Releases</a>
  &nbsp;·&nbsp;
  <a href="#возможности">Возможности</a>
</p>

<p align="center">
  <img src="docs/screenshots/windows-home.png" width="74%" alt="Главная страница Zentro 1.4.0 на Windows">
  <img src="docs/screenshots/android-home.png" width="21%" alt="Главная страница Zentro 1.4.0 на Android">
</p>
<p align="center">
  <img src="docs/screenshots/windows-watch.png" width="96%" alt="Просмотр видео в Zentro 1.4.0 на Windows">
</p>
<p align="center"><sub>На снимках открытые фильмы <a href="https://studio.blender.org/films/">Blender Studio</a>, <a href="https://creativecommons.org/licenses/by/4.0/deed.ru">CC BY 4.0</a>.</sub></p>

---

# Zentro

A quiet, local-first YouTube client for **Windows 10/11 x64** and **Android 10+**.

Zentro uses a custom **MediaKit/libmpv** player for playback. Metadata and
search come from a keyless chain — a local YouTube.js (InnerTube) sidecar
first, then public Piped/Invidious instances, then direct InnerTube browse —
so there is **no API key and no quota**. Playback streams are resolved by a
modular source layer (Invidious → Piped → direct extraction) with ordered
fallback. There is no telemetry. Everything you save lives in a local SQLite
database on your device. There is no account: a nickname and a picture, if you
want them, stay on the device too.

> Zentro is an independent client. It is not affiliated with or endorsed by
> YouTube or Google.

## ⬇ Download

**[Официальный сайт](https://kolokolbobo-ship-it.github.io/zentro/)** — кнопки загрузки сами подтягивают актуальную версию из GitHub Releases и подсвечивают вашу платформу.

Прямые ссылки на последний релиз:

- 🪟 **Windows:** [установщик `Zentro-*-windows-setup.exe`](https://github.com/kolokolbobo-ship-it/zentro/releases/latest) · [портативный ZIP](https://github.com/kolokolbobo-ship-it/zentro/releases/latest)
- 📱 **Android:** [APK](https://github.com/kolokolbobo-ship-it/zentro/releases/latest)

## What the app does

- Home with trending/topic catalog, Continue Watching and a local
  "For you" recommendation feed derived only from on-device activity
  (history, likes, subscriptions, searches and an optional YouTube import),
  with interest management and reset in Settings
- Search for videos, channels and playlists
- Channel pages (uploads, popular, playlists), subscriptions
- Watch page with animated persistent Like, share via Zentro links
  (`<site>/share/<id>` / `zentro://watch/<id>`) with QR, copy link, and
  offline download queue (quality choice, pause/resume, local playback)
- Internal mini-player on Windows and Android, system Picture-in-Picture
  and a MediaSession media notification with background playback on Android,
  floating mini-window on Windows
- Local library: history, liked videos, playlists, subscriptions, downloads
- **Transfer of recommendations**: sign in to YouTube in a separate window and
  bring your home page, subscriptions, history, likes and playlists to Zentro.
  It is not a copy of YouTube's algorithm. Unofficial, so it can break; see
  [`docs/YOUTUBE_TRANSFER.md`](docs/YOUTUBE_TRANSFER.md)
- **Local profile**: a nickname and a picture, chosen in the welcome window or in
  Settings. No email, no server
- **Voice-over**: for videos that their authors dubbed, choose the language in the
  player, or once in Settings (original, the interface language, or any other)
- Backup and restore as plain, unencrypted JSON, also to move to another device
- Interface in 13 languages, switched without a restart
- Adaptive UI: desktop sidebar, tablet rail, phone bottom navigation

There is no Shorts tab/feed, no favorites/watch-later UI, and no
"open on YouTube" actions.

## Using a release build

No Google Cloud project or API key is needed.

- **Windows:** run `zentro.exe` from the release folder.
- **Android:** install `app-release.apk`. Android 10 (API 29) or newer.

Optional but recommended on Windows: run the YouTube.js sidecar (below) so
search/details/channels/playlists use InnerTube directly. Without it, the
app falls back to Piped/Invidious/innertube-browse automatically.

## YouTube.js sidecar (optional, recommended)

The sidecar is a small Node server wrapping **youtubei.js** (YouTube.js,
MIT) from `third_party/YouTube.js`. It exposes search, video details,
channels, playlists and a trending approximation over local HTTP.

```powershell
# one-time: build YouTube.js ESM dist (needs Node 18+)
cd third_party\YouTube.js
npm.cmd install --ignore-scripts
npm.cmd run build:esm
cd ..\..\

# run the sidecar (listens on 127.0.0.1:8911, PORT/HOST env overridable)
node tool\innertube_server\server.mjs
```

Endpoints: `GET /health`, `/trending`, `/search?q=&type=video|channel|playlist`,
`/video/:id`, `/channel/:id`, `/channel/:id/videos|playlists`,
`/playlist/:id`, `/playlist/:id/videos`.

The app talks to `ZENTRO_INNERTUBE_URL` (default `http://127.0.0.1:8911`):

- Windows: default works as-is (sidecar on the same machine).
- Android emulator: build/run with
  `--dart-define=ZENTRO_INNERTUBE_URL=http://10.0.2.2:8911`.
- Real Android device: run the sidecar on a PC on the same network with
  `HOST=0.0.0.0` for that run only, and use
  its LAN address, e.g. `--dart-define=ZENTRO_INNERTUBE_URL=http://192.168.1.50:8911`.

The sidecar is a dev/local tool: anyone who can reach the port can use it.
Do not expose it to the internet.

## Building from source

### Prerequisites

- Flutter **3.50.x** with Dart 3.14+
- Windows: Visual Studio 2022/2026 with the Desktop development with C++
  workload, Windows 10/11 SDK, CMake, NuGet
- Android: JDK 21, Android SDK 35+, build-tools
- Node 18+ (only for building/running the optional sidecar)

No API key is required anymore. Optional defines:

| Define | Default | Purpose |
| --- | --- | --- |
| `ZENTRO_INNERTUBE_URL` | `http://127.0.0.1:8911` | YouTube.js sidecar base URL |
| `ZENTRO_SHARE_BASE` | `https://kolokolbobo-ship-it.github.io/zentro` | Site base for share links (`/share/<id>`) |
| `ZENTRO_DATA_DIR` | empty | Test builds only: keeps the database and downloads in this folder |
| `ZENTRO_DOWNLOAD_URL` | `https://kolokolbobo-ship-it.github.io/zentro/` | Install page shown via QR in Settings |

```powershell
.\tool\build.ps1 windows      # release runner
.\tool\build.ps1 apk          # release APK
.\tool\build.ps1 aab          # release app bundle
```

Equivalent Flutter commands:

```powershell
flutter build windows --release
flutter build apk --release
```

### Android signing

Release builds use `android/key.properties` when it exists. Create it outside
version control:

```properties
storeFile=C:\\path\\outside\\the\\repo\\zentro-release.jks
storePassword=...
keyAlias=zentro
keyPassword=...
```

Without that file the release build is signed with the debug key so it can be
installed for testing. **Never publish a debug-signed build.**

## Architecture

```
lib/
  app/          bootstrap, router (deep-link redirect), adaptive shell, providers
  core/         failures, formatters, strings in 13 languages, cancellation
  data/
    youtube/    models, YouTubeDataSource interface,
                youtubejs_data_source (sidecar + fallback composite),
                piped_invidious_data_source (Piped/Invidious/innertube browse)
    local/      SQLite schema (v6), DAOs (videos, channels, library, cache,
                settings, downloads, likes, interests)
    recommendations/  on-device interest profile + ranking engine
    downloads/  offline download queue (pause/resume, storage accounting)
    repositories/  catalog and library use cases
    backup/     JSON export/import
    profile/    nickname and picture; brings libraries of former accounts together
    library_import/  writes a YouTube library into Zentro, works out interests
    youtube_account/  the YouTube sign-in window and what it reads
  playback/     player controller (MediaKit), source manager, sources,
                audio_service MediaSession bridge, mini-player
  features/     profile (welcome, editor), home, search, video, channel, library, settings, interests,
                transfer (YouTube)
  design/       tokens, themes, components, logo
third_party/
  YouTube.js/       youtubei.js sources (MIT), sidecar dependency
  audio_service/    vendored audio_service with Flutter 3.50 patches
tool/
  innertube_server/ Node sidecar (server.mjs)
  build.ps1         build helper (no key needed)
```

- **Metadata/search** sit behind `YouTubeDataSource`. The composite order is:
  sidecar (YouTube.js) → Piped/Invidious/innertube-browse, except real
  trending which prefers Piped/Invidious (anonymous InnerTube home feed is
  empty). Empty/error results fall through to the next source.
- **Playback** is a custom Flutter player on top of `media_kit`/libmpv.
  Sources resolve a normalized result (qualities, audio, subtitles, live
  flag); default order Invidious → Piped → direct extraction
  (`youtube_explode_dart`), each with short timeouts and cooldown
  deprioritisation (never a permanent ban).
- **Recommendations** are computed locally from history, likes, subscriptions,
  searches and imported interests with decay,
  watched/dismissed/blocked exclusions, exploration mixing and per-channel
  diversity caps. No external tracking.
- **Failures:** typed `AppFailure` values map network/timeout/not-found/
  storage problems to human messages.

## Privacy

- There is no account and no server of Zentro's own. The profile, history,
  playlists and settings stay on the device.
- No analytics, crash reporting, or telemetry.
- No ad blocking, DRM circumvention, authentication bypass or paid-content
  access. Playback resolves the public streams that YouTube serves to its
  web player; that extraction is unofficial and may break.
- Local SQLite stores library, history, subscriptions, downloads, search
  history, settings and cached metadata.
- Android auto-backup is disabled so app data is not uploaded to Google Drive.
- Network traffic: the optional local sidecar (`127.0.0.1:8911` by default),
  `youtube.com` (InnerTube browse fallback + thumbnails), `ytimg.com` /
  `ggpht.com` thumbnails, and — when playback/metadata fallbacks are used —
  public Piped/Invidious instances that receive the video id. Stream media
  is fetched from YouTube's CDN. Google Fonts is not used (fonts bundled).

## Testing

```powershell
flutter analyze
flutter test

# the real app: window, network, player. Always pass an empty folder
flutter test integration_test -d windows --dart-define=ZENTRO_DATA_DIR=C:\temp\zentro-check
```

Manual smoke matrix is documented in [`docs/TESTING.md`](docs/TESTING.md).

## Known limitations

- Stream extraction is unofficial and may break (e.g. direct extraction
  currently hits YouTube's JS challenge; Piped/Invidious instances come and
  go). Zentro tries every source in order before giving up.
- The YouTube.js sidecar needs Node at runtime. On Android it must be
  reachable over the network (emulator `10.0.2.2` or a LAN address); without
  it the Piped/Invidious/innertube fallback chain is used, whose
  channel/playlist endpoints depend on innertube-browse parsing.
- The official site is hosted on GitHub Pages from the `gh-pages` branch
  (`website/`). HTTPS App Links additionally need `assetlinks.json`
  verification with the release signing fingerprint (`zentro://` links
  always resolve). See `website/README.md`.
- Live playback depends on a source returning streams for the live video.
- Quality/audio/subtitle availability varies by video and source.
- The release keystore is not included; supply your own before publishing.
- No comments or casting. YouTube is connected read-only, and Google does not
  share watch history, Watch later or the home page.
- Translations other than Russian and English were not proofread by native
  speakers.

## Brand and licenses

The Zentro name, logo and icon assets in `assets/branding/` are original work
for this project. Font: Wix Madefor (SIL Open Font License).

Zentro is distributed under the **GNU General Public License v3.0**; the full
text is in [`LICENSE`](LICENSE). This is required because the playback
subsystem was ported from **GasTube** (GPL-3.0). [`NOTICE.md`](NOTICE.md)
records that provenance and the licenses of added dependencies. Vendored
components keep their own licenses: **youtubei.js** (`third_party/YouTube.js`,
MIT — see its `LICENSE`) and **audio_service** (`third_party/audio_service`,
MIT, with local Flutter 3.50 patches described inline). If you
distribute a modified build you must follow GPL-3.0, including providing the
corresponding source.

YouTube is a trademark of Google LLC.
