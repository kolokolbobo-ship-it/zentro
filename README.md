<p align="center">
  <img src="assets/branding/zentro-appicon-256.png" width="112" alt="Zentro icon">
</p>

<h1 align="center">ZENTRO</h1>

<p align="center"><b>Смотри видео. Ничего лишнего.</b></p>

<p align="center">
  Локальный клиент для видео на Windows, Android и Arch Linux — без аккаунта, без API-ключа и квоты,
  с оффлайн-загрузками, мини-плеером и рекомендациями только на вашем устройстве.
</p>

<p align="center">
  <a href="https://kolokolbobo-ship-it.github.io/zentro/"><img src="https://img.shields.io/badge/🌐_Сайт-kolokolbobo--ship--it.github.io-8b7cff?style=for-the-badge" alt="Официальный сайт"></a>
  <a href="https://github.com/kolokolbobo-ship-it/zentro/releases/latest"><img src="https://img.shields.io/github/v/release/kolokolbobo-ship-it/zentro?style=for-the-badge&color=8b7cff" alt="Последняя версия"></a>
  <a href="https://github.com/kolokolbobo-ship-it/zentro/releases/latest"><img src="https://img.shields.io/github/downloads/kolokolbobo-ship-it/zentro/total?style=for-the-badge&color=8b7cff" alt="Загрузки"></a>
  <img src="https://img.shields.io/badge/Windows-10%2F11_x64-3a3f52?style=for-the-badge" alt="Windows 10/11 x64">
  <img src="https://img.shields.io/badge/Android-10%2B-3a3f52?style=for-the-badge" alt="Android 10+">
  <img src="https://img.shields.io/badge/Arch_Linux-x64-3a3f52?style=for-the-badge" alt="Arch Linux x64">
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
  <img src="docs/screenshots/windows-home.png" width="74%" alt="Главная страница Zentro на Windows">
  <img src="docs/screenshots/android-home.png" width="21%" alt="Главная страница Zentro на Android">
</p>
<p align="center">
  <img src="docs/screenshots/windows-watch.png" width="96%" alt="Просмотр видео в Zentro на Windows">
</p>
<p align="center"><sub>На снимках открытые фильмы <a href="https://studio.blender.org/films/">Blender Studio</a>, <a href="https://creativecommons.org/licenses/by/4.0/deed.ru">CC BY 4.0</a>.</sub></p>

---

# Zentro

A quiet, local-first client for YouTube and PeerTube on **Windows 10/11 x64**, **Android 10+** and
**Arch Linux x64** (and systems built on it, such as EndeavourOS).

Zentro uses a custom **MediaKit/libmpv** player for playback. Metadata and
search come from Zentro's own source engine, written in Rust: it asks YouTube
the way YouTube's apps do, searches PeerTube, and can use public Invidious
servers. There is **no API key and no quota**. When one source of a video
fails, the next one takes over (engine → Invidious → direct extraction in Dart
→ Piped, which is off unless you turn it on). There is no telemetry. Everything you save lives in a local SQLite
database on your device. There is no account: a nickname and a picture, if you
want them, stay on the device too.

> Zentro is an independent client. It is not affiliated with or endorsed by
> YouTube or Google.

## ⬇ Download

**[Официальный сайт](https://kolokolbobo-ship-it.github.io/zentro/)** — кнопки загрузки сами подтягивают актуальную версию из GitHub Releases и подсвечивают вашу платформу.

Прямые ссылки на последний релиз:

- 🪟 **Windows:** [установщик `Zentro-*-windows-setup.exe`](https://github.com/kolokolbobo-ship-it/zentro/releases/latest) · [портативный ZIP](https://github.com/kolokolbobo-ship-it/zentro/releases/latest)
- 📱 **Android:** [APK](https://github.com/kolokolbobo-ship-it/zentro/releases/latest)
- 🐧 **Arch Linux:** [пакет `zentro-bin-*.pkg.tar.zst`](https://github.com/kolokolbobo-ship-it/zentro/releases/latest) (`sudo pacman -U`) · архив `Zentro-*-linux-x64.tar.gz`

## What the app does

- Home with trending/topic catalog, Continue Watching and a local
  "For you" recommendation feed derived only from on-device activity
  (history, likes, subscriptions, searches and an optional YouTube import),
  with interest management and reset in Settings
- Search for videos, channels and playlists
- **Overview**: topics and channels you do not watch yet, each with the reason why it
  is shown
- **Zentro Vertical**: a feed of upright videos of up to three minutes, turned by a
  swipe, the wheel or the arrow keys. Nothing counts your time; it can remind you to
  take a break, and it can be turned off completely
- **For the road**: say how long you travel, and get videos for that time to the
  minute, at the speed you watch
- **Tunnel** (off by default): downloads the next videos of the queue ahead, over Wi-Fi
  only unless you allow more, and deletes them once watched. Without a connection the
  queue goes on with what is on the device
- **Search by phrase**: finds the second at which words are said, in the open video or
  in everything you watched and saved. The subtitles stay on the device
- Play queue, speed for each channel, sleep timer, collections with sorting and
  downloading all at once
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

There are no "open on YouTube" actions.

## Using a release build

No Google Cloud project or API key is needed.

- **Windows:** run `zentro.exe` from the release folder.
- **Android:** install `app-release.apk`. Android 10 (API 29) or newer.
- **Arch Linux:** `sudo pacman -U zentro-bin-*.pkg.tar.zst`, or unpack the archive and run
  `zentro/zentro`; that needs `gtk3`, `mpv` and `gst-plugins-base-libs`.

## Building from source

### Prerequisites

- Flutter **3.50.x** with Dart 3.14+
- Windows: Visual Studio 2022/2026 with the Desktop development with C++
  workload, Windows 10/11 SDK, CMake, NuGet
- Android: JDK 21, Android SDK 35+, build-tools
- Arch Linux: `sudo pacman -S --needed base-devel clang cmake ninja gtk3 mpv gst-plugins-base-libs`
- Rust through [rustup](https://rustup.rs), for the source engine. Flutter
  builds it by itself; add what you build for once:
  `rustup toolchain install stable-x86_64-pc-windows-msvc` on Windows, and for Android
  `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`

No API key is required anymore. Optional defines:

| Define | Default | Purpose |
| --- | --- | --- |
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
flutter build linux --release   # then ./tool/package_linux.sh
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
                engine_data_source (Rust), fallback_data_source,
                piped_invidious_data_source (Piped/Invidious/innertube browse)
    local/      SQLite schema (v7), DAOs (videos, channels, library, cache,
                settings, downloads, likes, interests)
    recommendations/  on-device interest profile + ranking engine, Overview
    vertical/   the feed of upright videos
    trip/       videos for a given time
    phrases/    subtitles in a database of their own, full-text search
    downloads/  offline download queue (pause/resume, storage accounting), Tunnel
    repositories/  catalog and library use cases
    backup/     JSON export/import
    profile/    nickname and picture; brings libraries of former accounts together
    library_import/  writes a YouTube library into Zentro, works out interests
    youtube_account/  the YouTube sign-in window and what it reads
  engine/       the bridge to the Rust engine
  playback/     player controller (MediaKit), source manager, sources,
                audio_service MediaSession bridge, mini-player
  features/     profile (welcome, editor), home, search, video, channel, library, settings, interests,
                transfer (YouTube)
  design/       tokens, themes, components, logo
rust/
  zentro_newpipe_extractor/  YouTube: a Rust port of parts of NewPipe Extractor
  zentro_engine/    Invidious, PeerTube, beginnings of files, C interface
third_party/
  audio_service/    vendored audio_service with Flutter 3.50 patches
tool/
  build.ps1         build helper (no key needed)
```

- **Metadata/search** sit behind `YouTubeDataSource`. The order is:
  Rust engine → InnerTube pages, Piped and Invidious from Dart. Empty or
  failed answers fall through to the next one.
- **Playback** is a custom Flutter player on top of `media_kit`/libmpv.
  Sources resolve a normalized result (qualities, audio, subtitles, live
  flag); default order Rust engine → Invidious → direct extraction
  (`youtube_explode_dart`) → Piped (off by default), each with short timeouts and cooldown
  deprioritisation (never a permanent ban).
- **The source engine** is described in
  [`docs/next/SOURCE_ENGINE.md`](docs/next/SOURCE_ENGINE.md).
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
- Network traffic: `youtube.com` (search, details, streams), `ytimg.com` /
  `ggpht.com` thumbnails, `googlevideo.com` media; `sepiasearch.org` and the
  PeerTube server of a video when you use PeerTube; public Invidious servers
  (and Piped, if you turn it on), which receive the id of the video. Google Fonts is not used (fonts bundled).

## Testing

```powershell
flutter analyze
flutter test

# the source engine; the second line asks the real servers
cd rust
cargo test
cargo test -- --ignored
cd ..

# the real app: window, network, player. Always pass an empty folder
flutter test integration_test -d windows --dart-define=ZENTRO_DATA_DIR=C:\temp\zentro-check
```

Manual smoke matrix is documented in [`docs/TESTING.md`](docs/TESTING.md).

## Known limitations

- Stream extraction is unofficial and may break when YouTube changes something;
  public Invidious and Piped servers come and go. Zentro tries every source in
  order before giving up.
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
subsystem was ported from **GasTube** (GPL-3.0), and the YouTube part of the
source engine from **NewPipe Extractor** (GPL-3.0-or-later). [`NOTICE.md`](NOTICE.md)
records that provenance and the licenses of added dependencies. Vendored
components keep their own licenses: **audio_service** (`third_party/audio_service`,
MIT, with local Flutter 3.50 patches described inline). If you
distribute a modified build you must follow GPL-3.0, including providing the
corresponding source.

YouTube is a trademark of Google LLC.
