# Zentro playback integration — final report

Date: 2026-12-15. Scope: integrate GasTube's technical playback stack
(MediaKit/libmpv, video sources, source manager, playback controller, custom
player UI) into Zentro, adapted to Zentro's Riverpod architecture and visual
identity, keeping the YouTube Data API v3 metadata/search layer unchanged.
This report also records the follow-up fix for "videos do not load".

## Root cause of "videos do not load" (found and fixed)

Live probes on 2026-12-14/15 showed every playback source failing:

- **Explode (direct extraction)** — YouTube now demands a JavaScript
  signature/n challenge. `youtube_explode_dart` without a JS solver returns
  empty stream URLs (`No host specified in URI`) for web clients and `403`
  for ios/android/androidSdkless clients. A solver requires a JS runtime
  (Deno) that is not viable in the shipped app.
- **Piped** — all tested public API instances are dead (502/500/410 or DNS
  failure): kavin.rocks, adminforge (410), private.coffee, ducks.party,
  reallyaweso.me, drgns.space, leptons.xyz, astartes.nl, orangenet.cc,
  nosebs.ru, yeethaw.dev, void.re.
- **Invidious** — of all registered instances, only
  `https://yt.chocolatemoo53.com` exposes the `/api/v1` JSON API with streams
  (`api.invidious.io/instances.json` reports exactly one `api: true` entry).
  `inv.nadeko.net` answers 200 with no streams; nerdvpn/yewtu.be return 403.

In the shipped order (Explode → Piped → Invidious) the player sat on the
loading spinner through every dead source. Fix applied:

- `yt.chocolatemoo53.com` is now the first Invidious instance
  (`lib/playback/sources/invidious_source.dart`), instance timeout 5 s.
- Default source order is now **Invidious → Piped → Explode**
  (`lib/playback/source_manager.dart`), per-source cap 25 s.
- A source in failure cooldown is deprioritised, not banned: if every healthy
  source fails, the full list is still attempted once (unit-tested).
- Piped instance timeout reduced to 4 s (`piped_source.dart`) so a dead
  Piped does not stall fallback.

Verified after the fix: default `SourceManager` resolves in ~2.4 s via
Invidious; video and audio Range requests return HTTP 206.

## Ported components (from GasTube, adapted — not copied wholesale)

GasTube playback ideas ported into a new Zentro subsystem `lib/playback/`:

- `playback_models.dart` — normalized result/quality/audio/subtitle models
  and `PlaybackSnapshot` for the UI.
- `sources/video_source.dart` — source abstraction (UI never depends on a
  concrete source).
- `sources/explode_source.dart` — direct extraction via `youtube_explode_dart`.
- `sources/piped_source.dart` — Piped API (muxed/adaptive/audio/captions, HLS live).
- `sources/invidious_source.dart` — Invidious API (formatStreams/adaptiveFormats/captions, HLS live).
- `sources/source_utils.dart` — tolerant parsing helpers shared by sources.
- `source_manager.dart` — ordered fallback, per-source timeout, 10-minute
  result cache, failure cooldowns, aggregated errors, no infinite retries.
- `player_controller.dart` — one `media_kit` `Player` + `VideoController`
  reused across loads; quality/audio/subtitle/fit/volume/rate control;
  one-shot engine-error recovery that marks the source unhealthy and retries
  with the next source once.
- `player_view.dart` — Zentro-styled overlay controls (play/pause, seek bar,
  ±10 s, volume, quality, audio tracks, subtitles, speed, fit, fullscreen,
  double-tap seek, drag gestures, loading/buffering/error/live states).
  No media_kit stock controls, no YouTube iframe/WebView.

GasTube's BLoC/injectable/freezed/drift structure was **not** ported; the
integration follows Zentro's Riverpod architecture. GasTube's local
`third_party/media_kit_video` was audited and found to be unmodified upstream
1.3.1, so published packages are used instead of a fork. No GasTube local
native patches were ported.

## Created / modified / removed files

Created:

- `lib/playback/playback_models.dart`
- `lib/playback/player_controller.dart`
- `lib/playback/player_view.dart`
- `lib/playback/source_manager.dart`
- `lib/playback/sources/video_source.dart`
- `lib/playback/sources/source_utils.dart`
- `lib/playback/sources/explode_source.dart`
- `lib/playback/sources/piped_source.dart`
- `lib/playback/sources/invidious_source.dart`
- `test/source_manager_test.dart`
- `LICENSE` (GPL-3.0), `NOTICE.md`

Modified:

- `lib/app/providers.dart` — `sourceManagerProvider`.
- `lib/features/video/video_screen.dart` — `PlaybackController`/`PlayerView`,
  resume/progress/fullscreen/keyboard shortcuts preserved.
- `lib/features/shorts/shorts_screen.dart` — one shared controller, `load()`
  per short, drag gestures disabled in shorts mode.
- `lib/main.dart` — `MediaKit.ensureInitialized()`, old PlayerHost removed.
- `windows/` runner CMake + `main.cpp` — WebView2 block and autoplay
  workaround removed.
- `pubspec.yaml` / `pubspec.lock` — dependencies (below).
- `README.md`, `docs/TESTING.md`, `docs/KEY_SECURITY.md`, settings-screen
  playback text — architecture, privacy, limitations, test matrix updated
  to match reality.

Removed:

- `lib/player/player_host.dart`, `lib/player/youtube_player.dart`
  (loopback-host/iframe player), `lib/features/video/player_surface.dart`,
  `test/player_host_test.dart`, stale WebView2 build artifacts,
  `flutter_inappwebview` dependency.

Pre-change backup (rollback): `zentro_backup_pre_gastube_20261214-121924.zip`
in `%LOCALAPPDATA%\Temp\opencode`, 221 files, 70,486,812 bytes,
SHA-256 `6F903800F1330313F2B3BB572B3E86A1635AF3849C1D0C5DC25A758127D13C33`.

## New architecture

```
Zentro UI → PlayerView → PlaybackController → SourceManager → VideoSource
                                              ↘ media_kit Player/VideoController
YouTube Data API v3 (metadata/search only, unchanged, independent of playback)
```

- Metadata/search/catalog/quota remain behind `YouTubeDataSource` and do not
  touch playback.
- Playback resolves a normalized `PlaybackSourceResult`; the UI only sees
  `PlaybackSnapshot`.
- Failure handling: each source attempted at most once per resolve; errors
  aggregate every attempt; engine failure after a successful resolve cools
  that source down and retries once with the next source.

## Dependencies (resolved)

Added: `media_kit ^1.1.10` (1.2.6), `media_kit_video 1.3.1`,
`media_kit_libs_video ^1.0.4` (1.0.7), `youtube_explode_dart ^3.0.5` (3.1.0),
`screen_brightness ^2.1.7` (2.1.12), `dio 5.11.1` (already used by data layer).
Removed: `flutter_inappwebview`.

## Licensing / provenance

- GasTube archive audited: `GasTube-main.zip`, 1318 entries, GPL-3.0,
  SHA-256 `8684E580876CC9B08A77FCCCC74B2EF00D343F6040629D083DECD5A4CCB73043`.
- Zentro is now distributed under **GPL-3.0** (`LICENSE`); provenance and
  third-party notices are recorded in `NOTICE.md`. No copyright notices were
  stripped. Fonts: Sora/Manrope (SIL OFL). No license conflicts were found
  that blocked the port; GPL-3.0 is honoured for derivative distribution.

## Build results

Environment: Flutter 3.50.3 / Dart 3.14.3, JDK 21, Android SDK 35/36,
Windows 11 x64. YouTube API key injected at build time via
`--dart-define=ZENTRO_YOUTUBE_API_KEY` from the environment (never printed
or committed).

- **Windows release: PASS.** `flutter build windows --release` succeeded.
  `build\windows\x64\runner\Release\zentro.exe`
  SHA-256 `1731972EBE5379AD494E820C30605ADD057075D9267B5CF498078ECB7B07CB60`
  (runner stub unchanged across builds — Dart code lives in `data\app.so`),
  `data\app.so` (rebuilt 2026-12-15 after the Android emulator fix)
  SHA-256 `9024E8239810A458DE56B3349CC8CC4C9BE996778ACA52D9188120EEA600F7E2`.
  `libmpv-2.dll` and media_kit native libraries present in Release output.
- **Android release APK: PASS.** `flutter build apk --release` succeeded
  (108.2 MB). `build\app\outputs\flutter-apk\app-release.apk`
  (113,461,761 bytes) SHA-256
  `0B695E705C74FB0BD0FB9B1CB793E22C56C7513E02494F982A64EBA8EE6A3AA5`
  (rebuilt 2026-12-15 with the emulator black-screen fix; the earlier
  same-day build `1FC4280A…AB0E` is superseded).
  Installed on emulator `zentro_api35` with `adb install -r`: Success.
  Release signing keystore was not supplied, so the APK is debug-signed —
  do not publish it as-is.

## Functional tests

Automated:

- `flutter analyze` — 0 errors, 0 warnings, 48 info-level lints
  (mostly pre-existing deprecations/style).
- `flutter test` — **42/42 pass**, including 8 source-manager tests
  (fallback, cache sharing, cooldown skip, cooling-source-still-tried,
  engine-failure invalidation, aggregation, unsupported-platform skip,
  empty-id rejection).

Live probes (2026-12-15):

- Default `SourceManager.resolve('aqz-KE-bpKQ')` → Invidious in ~2.4 s;
  qualities 2160p60…144p, 1 audio track, subtitles present; video/audio
  streams answer Range requests with HTTP 206.
- Explode clients probed individually: all fail (403 or JS-challenge).
- 12 Piped instances probed in parallel: all fail.
- All registered Invidious instances probed: only `yt.chocolatemoo53.com`
  serves streams.

Manual, **Windows app (2026-12-15, real launch + screenshots)**:

- Home catalog loads via Data API; no setup screen.
- Watch page: video 1 played — pause icon shown, position advanced
  0:12 → 0:25; click-seek jumped to 1:12:14; pause/resume verified
  (1:12:20 paused → 1:12:25 playing).
- Watch page: video 2 (trailer) played — frames differ between screenshots
  5 s apart (close-up eyes → hand with ring), proving real decoding, not a
  thumbnail.
- Shorts: played with the shared controller; frames differ 4 s apart,
  progress bar advancing.
- Not yet exercised in UI: quality/audio/subtitle switching on Windows
  (covered by unit tests and the Android settings-sheet check),
  fullscreen, search/channel/library/settings flows.

Manual, **Android emulator `zentro_api35` x86_64 (2026-12-15)**:

- APK installs and launches; Home loads via Data API.
- Watch (non-fullscreen): frames verified on two videos — trailer frames
  differ 5 s apart (ring close-up → hand with ring), position advanced
  0:30/1:29 with pause icon and visible controls; settings sheet lists
  qualities/audio/subtitles; switching 1080p → 360p preserves playback.
- **Black-screen fix:** the `vo=gpu` output renders black on emulators
  (`eglCreateContext` `EGL_BAD_ATTRIBUTE` 0x3004 after `VideoOutput.Resize`;
  media-kit#1343). Zentro now detects Android emulators in `main()` via the
  `app.zentro/device` channel (`MainActivity.isEmulator`, same heuristics as
  media_kit/device_info_plus) and, only on emulators, creates the
  `VideoController` with `vo=mediacodec_embed, hwdec=mediacodec`
  (`lib/playback/player_controller.dart`). Physical devices keep the default
  gpu/auto-safe path. After the fix: logcat shows **0** `EGL_BAD_ATTRIBUTE`
  errors and `MediaCodec [c2.goldfish.h264.decoder]` rendering to surface.
  Trade-off on the emulator path only: mpv cannot burn subtitles/filters
  into the video surface.
- **Fullscreen verified:** entered landscape fullscreen (2400×1080 captures),
  video frame + controls visible (ring frame at 0:04, 2160p, pause icon),
  system immersive hint dismissed, Back exited fullscreen and portrait
  playback continued uninterrupted (0:09). Back from watch also returns
  Home; Continue Watching records position.
- Frame rate on this emulator is low (see Performance) — environment-bound,
  not representative of a real device. A real ARM device was not tested.

## Performance

- Resolve latency (working instance): ~2.4 s; cache serves repeats for
  10 minutes without network.
- Windows: 2160p-capable playback ran realtime during manual checks (also
  after the final rebuild: trailer at 0:07/1:29, pause icon, 2160p); the
  player reuses one decoder across videos/shorts (no per-video native
  player recreation).
- Android emulator frame rate is low because the emulator environment is
  software-bound: the host exposes no AVX/XSAVE to the guest (emulator log:
  `host doesn't support requested feature: CPUID.01H:ECX.avx/xsave`), guest
  GLES runs on SwiftShader (CPU) under `-gpu swiftshader_indirect`, decoding
  is the guest MediaCodec software decoder, and the default selected quality
  for the trailer was 2160p. UI frame times measured ~250 ms in the earlier
  gpu-path logs. On a real ARM device the default path uses hardware
  MediaCodec decode + GPU rendering, so this does not reflect device
  performance. No leak/stability soak test was run beyond short manual
  playback on both platforms.

## Known issues / limits

- **Single working public Invidious API instance.** Playback reliability
  depends on community instances staying alive; if
  `yt.chocolatemoo53.com` dies, playback breaks until a new instance is
  added. Instances are a configurable list in `invidious_source.dart`.
- Direct extraction is currently broken by YouTube's JS challenge and is
  kept only as a last-resort fallback. Stream extraction is unofficial and
  may break or violate YouTube ToS; no DRM/auth/paid/ad bypass is implemented.
- Android visual playback is verified on the x86_64 emulator (incl.
  fullscreen) via the emulator-only `mediacodec_embed` path; a real ARM
  device was not tested and uses the default gpu/auto-safe path. On the
  emulator path, burned-in subtitles/filters are unavailable.
- Low frame rate on the Android emulator is environmental (no AVX exposed
  to guest, SwiftShader CPU rendering, software MediaCodec, 2160p default
  quality for some videos) — see Performance. Windows plays the same
  streams in realtime on GPU hardware decode.
- Built-in `YOUTUBE_API_KEY` is shared across all installs (10,000 units/day
  ≈ ~100 searches/day globally). A backend would fix this; out of scope.
- Release keystore not supplied: the APK is debug-signed.
- No git repository exists locally, so GitHub Actions CI was not executed.
- No downloads, background audio, casting, comments, or account features.

## Hashes

| Artifact | SHA-256 |
| --- | --- |
| Windows `zentro.exe` | `1731972EBE5379AD494E820C30605ADD057075D9267B5CF498078ECB7B07CB60` |
| Windows `data\app.so` | `9024E8239810A458DE56B3349CC8CC4C9BE996778ACA52D9188120EEA600F7E2` |
| Android `app-release.apk` | `0B695E705C74FB0BD0FB9B1CB793E22C56C7513E02494F982A64EBA8EE6A3AA5` |
| Pre-change backup zip | `6F903800F1330313F2B3BB572B3E86A1635AF3849C1D0C5DC25A758127D13C33` |
| GasTube source zip | `8684E580876CC9B08A77FCCCC74B2EF00D343F6040629D083DECD5A4CCB73043` |
| This report | see hash computed after writing (recorded in the delivery message) |

## Update, 2026-12-22 (1.3.1)

What broke since, why, and what changed.

- **403 and "No host specified in URI" from direct extraction.** YouTube gives
  the Android and iOS clients addresses that it then answers with 403 for most
  videos (6 of 8 tried), and the package's fallback client gets streams without
  an address. `explode_source.dart` now asks as the VISIONOS client: 8 of 8
  videos, about 1 s, no JavaScript solver. The first failure is the one reported.
- **A video jumped to its end on Android.** Seen with `dQw4w9WgXcQ`, but it had
  nothing to do with 4K: a Piped proxy won the race with its only stream, 360p.
  That proxy honours `Range: bytes=0-1023`, which the check used, and ignores
  `bytes=N-`, which libmpv sends. On Android libmpv seeks back when the picture
  gets its surface, fails, and reports the end of the file.
  - The check now asks the way libmpv does and wants 206.
  - An "end" more than 10 s before the end of the video counts as a failure of
    the source, and the player goes on with another one from the same place.
- **Low quality.** A source with nothing above 360p could win by being first.
  It now waits up to 3 s for a better one.
- **Live broadcasts.** The package fails on a running broadcast, so the player
  gets the HLS address, the best variant only. Given the whole playlist, libmpv
  did not start one of the two broadcasts tried, which offers subtitles.
- **Cost of the stricter check.** If a proxy without seeking is the only source
  left, the video does not play; before, it could play on Windows.
