# Zentro manual test matrix

This file records what was actually exercised. An unchecked box means it was
not verified on that platform — it is not a claim that the flow works.

## Automated

| Check | Command | Result |
| --- | --- | --- |
| Static analysis | `flutter analyze` | 0 errors, 0 warnings (2026-12-22) |
| Unit and widget tests | `flutter test` | 199 tests pass (2026-12-24) |
| Every screen in 13 languages: phone 360×740, phone with 1.4× text, window 1000×700; fails on any overflow, exception, or English text left in Russian, Ukrainian, Hindi, Japanese or Korean | `flutter test test/screens_*_test.dart` | Pass (2026-12-20) |
| The real Windows app: home, search, playback, pause, seek, mini player, backup and restore | `flutter test integration_test/app_test.dart -d windows --dart-define=ZENTRO_DATA_DIR=<empty folder>` | Pass (2026-12-24), as a profile build through `flutter drive` with `test_driver/integration_test.dart` |
| The same run on Android (emulator `zentro_api35`, debug build) | `flutter test integration_test/app_test.dart -d <device> --dart-define=ZENTRO_DATA_DIR=/data/user/0/app.zentro/files/check` | Pass (2026-12-20) |
| Voice-over languages in the real Windows app | `flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/voice_over_test.dart -d windows --dart-define=ZENTRO_DATA_DIR=<empty folder>` | Pass (2026-12-24) |
| Player: dead stream at the start, stream that breaks off, resume position, autoplay off | `flutter test integration_test/recovery_test.dart -d windows --dart-define=ZENTRO_DATA_DIR=<empty folder>` | Pass (2026-12-22) |
| What libmpv opens and whom it trusts | `tool/make_engine_samples.ps1`, then `flutter test test/engine_limits_test.dart`; skipped without a Windows build | Pass (2026-12-22) |

**`flutter test -d <device>` removes the installed Zentro and its data from the
device when it ends.** Never run it on a phone whose library matters.

Set `ZENTRO_SHOTS=<folder>` to keep a picture of every screen. Without
Developer Mode, Windows builds need the plugin links in
`windows/flutter/ephemeral/.plugin_symlinks` to exist as junctions.

## Import and updates (2026-12-24)

| Check | Status |
| --- | --- |
| A YouTube library arrives whole, once, and can be stopped half-way without a trace | Pass in unit tests |
| Databases of schema 3 and 5 become schema 6 with every library kept | Pass in unit tests |
| Copies of three real databases become schema 6 with the same number of rows | Pass (2026-12-24) |

## Playback stack

| Check | Status |
| --- | --- |
| Source manager fallback, cache, cooldown (unit tests) | Pass |
| Invidious API parsing returns qualities, audio and subtitles (live probe) | Pass |
| Default `SourceManager` resolves via Invidious in ~2.4 s; video/audio Range requests return 206 (live probe, 2026-12-15) | Pass |
| Player loads and plays inside the Windows app | Pass (2026-12-15: two videos played, time advanced 0:12→0:25, seek to 1:12:14, pause/resume verified; second video frames changed between screenshots 5 s apart) |
| Shorts play inside the Windows app | Pass (2026-12-15: frames changed between screenshots 4 s apart, progress bar advancing) |
| Player loads and plays inside the Android app | Pass on emulator (2026-12-15, `zentro_api35` x86_64): black-screen fix via emulator detection + `mediacodec_embed`/`hwdec=mediacodec` (media-kit#1343); frames verified on two videos (Christmas film + LOTR trailer, frames differ 5 s apart), controls/time advancing, quality switching works; logcat 0× `EGL_BAD_ATTRIBUTE`, MediaCodec goldfish decoder active. Real ARM device not tested (defaults to gpu/auto-safe path). Low FPS on emulator is environmental (no AVX to guest, SwiftShader CPU GL, SW decode, 2160p default) — see report |

## Windows 10/11 x64

| Flow | Notes | Status |
| --- | --- | --- |
| First launch without setup | Key injected at build time; opens Home | Pass (2026-12-15) |
| Home catalog | Popular videos / categories load | Pass (2026-12-15) |
| Search videos, channels, playlists | Filters and pagination | Pass (2026-12-15: videos via sidecar, channels via sidecar; pagination via page tokens) |
| Watch page | Custom player: play/pause, seek, volume, quality, subtitles | Pass for play/pause/seek (2026-12-15); quality/subtitle switching not yet exercised in UI |
| Source fallback | Invidious fails, Piped/direct extractor are attempted | Pass in unit tests; live fallback not needed once Invidious was made primary |
| Shorts | Vertical feed, navigation | Removed from the app (2026-12-15 redesign) |
| Channel page | Header, uploads, subscribe | Pass (2026-12-15 via sidecar on Windows; via innertube-browse fallback on Android emulator) |
| Library | Watch later, favorites, history, playlists | Pass (history/likes/downloads in scope of redesign; favorites/watch-later UI removed) |
| Settings | Theme, region, language, playback toggles | Pass (2026-12-15: EN↔RU picker dark, no white overlay; no quota/key sections) |
| Backup export/import | JSON excludes API key; restore round trip | Pending |
| Clear cache/history | Counts and lists update | Pending |
| Keyboard shortcuts | Ctrl+1–5, Ctrl+F, Ctrl+, | Pending |
| Fullscreen player | Escape exits, window restores | Pending |
| Missing-key build | Shows build configuration page, no key field | Removed (no key gate; builds need no define) |
| Installer / portable ZIP | Launch from both | Pending |

## Android 10+ (emulator `zentro_api35` or device)

| Flow | Notes | Status |
| --- | --- | --- |
| First launch without setup | No key entry | Pass (2026-12-15, emulator) |
| Bottom navigation | Home / Search / Library / Settings | Partial: Home verified; back from watch returns Home; Shorts tab removed |
| Search and watch | Custom player, fullscreen, back handling | Pass on emulator (2026-12-15): watch frames verified, landscape fullscreen verified (frame + controls at 0:04, Back exits fullscreen and portrait playback continues), back from watch returns Home |
| Orientation | Portrait app shell; landscape video fullscreen | Pass on emulator: portrait shell, landscape fullscreen on tap, Back restores portrait |
| Shorts | Snap feed, back exits | Removed from the app |
| Library and history | Local persistence across restart | Partial: Continue Watching position recorded after watch |
| Backup export/import | System file picker | Pending |
| Secure storage | Android Keystore write/read/delete | Pending |
| APK install | `adb install` release APK | Pass (2026-12-15, `adb install -r`) |

## Metadata sources: YouTube.js sidecar + fallbacks (2026-12-15; the sidecar was removed on 2026-12-25)

| Check | Status |
| --- | --- |
| No API key / no quota anywhere (Data API client, quota guard, key store removed) | Pass: `flutter analyze` clean; settings has no quota/key sections |
| Sidecar `/health`, `/video` (Big Buck Bunny), `/search` videos/channels/playlists, `/channel`, `/channel/:id/videos`, `/channel/:id/playlists`, `/playlist` via curl | Pass (live probes against `127.0.0.1:8911`) |
| Windows search via sidecar (dates/views sane, LIVE badges, no `-1 views`/`56 years ago`) | Pass (`fin5_search.png`) |
| Windows channel search + channel page via sidecar (Lofi Girl uploads grid) | Pass (`fin5_channels3.png`, `fin5_channelpage.png`) |
| Legacy cached rows sanitized on read (negative views, epoch dates dropped) | Pass (home clean after rebuild, `fin6_home.png`) |
| Channel avatar fallback `Video.channelAvatarUrl` (Piped/Invidious/sidecar) | Pass on Android fallback path (Lucky Chamu avatar + 708K subs, `and11_warm.png`) |
| New-format channel header (`pageHeaderRenderer`) parsing in innertube-browse fallback | Pass (same screenshot; subs/handle from view-model tree) |
| Protocol-relative avatar URLs normalized to `https:` | Pass (sidecar probe, Lucky Chamu avatar URL) |
| Mixed channel node in video search results filtered out | Pass (sidecar probe: first item is a real video) |

## Android media session / deep links (2026-12-15, emulator)

| Check | Status |
| --- | --- |
| Cold-start deep link `zentro://watch/<id>` opens watch page | Pass (`and3_watch.png`) |
| Warm-start deep link (app already running) via `onNewIntent` channel | Pass (`and11_warm.png`) |
| Both again on 2026-12-22, now through `app_links` alone; also a cold start on Windows (debug build) | Pass, the page opens once |
| Media notification with artwork/title/artist/controls/seek | Pass (`and14_shade.png`, after manifest `<service>`, icon `keep.xml` and `mipmap/launcher_icon` fixes) |
| MediaSession `dumpsys` shows PLAYING + metadata while playing | Pass |

## Официальный сайт / QR / Zentro Share (2026-12-15)

| Check | Status |
| --- | --- |
| Site served locally (index, share.html, /share/<id> via 404.html, assetlinks.json, styles/app) | Pass (HTTP 200/404-as-designed via local static server + browser screenshots) |
| Latest-release resolution from GitHub API (assets, missing-asset state) | Implemented; not exercised against a real repo yet (placeholder `YOUR_USERNAME` shows the honest empty state) |
| Install QR in Settings (site URL) | Pass on emulator (`and24_settings2.png`) |
| Per-video Share dialog (QR, copy link, system share; link = `<site>/share/<id>`) | Pass on emulator (`and21_share.png`) |
| Link parser: site `/share/<id>`, legacy `/watch?v=`, `/v/<id>`, `zentro://`, untrusted host rejected | Pass in unit test (37 tests) |
| Cold/warm deep links into watch page | Pass (`and3_watch.png`, `and11_warm.png`) |
| Channel-name overflow bug (title under Subscribe button) fixed via Expanded/Flexible + ellipsis | Pass on emulator (`and18_bugfix.png`: «ХОЗЯЕВА - СТРИ…») |
| gh-pages publish script dry run (local branch, nothing pushed) | Pass |

## API key / quota (removed)

The YouTube Data API v3 client, quota guard and key handling were removed
2026-12-15 in favour of the keyless sources above. Rows below are historical.

| Check | Status |
| --- | --- |
| Key injected via `--dart-define` is used without onboarding | Superseded (no key) |
| Build without the define shows configuration page | Superseded (no gate) |
| Key absent from SQLite, settings, backup JSON, logs | N/A (no key exists) |
| Quota guard blocks over-budget requests with a clear message | Removed |
| Pacific quota day rolls over correctly (unit test) | Removed |

## Environment used

- Flutter 3.50.3 / Dart 3.14.3
- JDK 21, Android SDK 35/36
- Windows 11 x64
- Emulator: Pixel 6, Android 35 Google APIs x86_64
