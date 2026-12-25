# Third-party notices

Zentro is distributed under the GNU General Public License v3.0; see
[`LICENSE`](LICENSE). This file records the provenance of the playback
subsystem and the licenses of the third-party components it uses.

## GasTube / FluxTube (GPL-3.0)

The playback architecture in `lib/playback/` was ported from **GasTube**
(package name `fluxtube`, version 0.9.5), a GPL-3.0 YouTube client.

- Upstream source archive: `GasTube-main.zip`
- SHA-256 of the archive: `8684E580876CC9B08A77FCCCC74B2EF00D343F6040629D083DECD5A4CCB73043`
- Upstream license: GNU General Public License v3.0 (`LICENSE` in the archive)
- GasTube is itself based on FluxTube; the `fluxtube` package name is retained
  in GasTube's source.

What was ported (adapted to Zentro's Riverpod architecture and design system,
not copied as a wholesale module):

- The MediaKit (`media_kit` / `media_kit_video`) playback model: one `Player`
  and one `VideoController`, custom control layer instead of the built-in
  controls.
- The idea of a source abstraction with ordered fallback between YouTube
  extraction strategies (direct extractor, Piped, Invidious), including stream
  quality/audio/subtitle normalization and HLS handling for live streams.
- Stream selection heuristics from GasTube's `NewPipePlaybackResolver`
  (prefer muxed for live, prefer adaptive/high quality otherwise, prefer H.264).

What was not ported: GasTube's BLoC/`injectable`/`freezed`/`drift` structure,
its UI, navigation, branding, settings, downloads, PiP, sponsor-block and
account features.

Because GasTube is GPL-3.0 and Zentro is now distributed under GPL-3.0, the
derivative work is license-compatible. The GasTube copyright notices and
license remain in effect for the ported portions.

## NewPipe Extractor (GPL-3.0-or-later)

`rust/zentro_newpipe_extractor` is a derivative work of **NewPipe Extractor**,
© Christian Schabesberger and the NewPipe contributors, rewritten in Rust from
commit `def45736808393c2fd9bef01377c9fd6749ead47`. Which classes were ported,
what is new and what was left out:
[`NEWPIPE.md`](rust/zentro_newpipe_extractor/NEWPIPE.md). It is not an official
NewPipe project.

The Rust packages inside the engine are under MIT, Apache-2.0, ISC,
BSD-3-Clause and Unicode-3.0. Their texts are in
[`licenses/rust-crates.txt`](licenses/rust-crates.txt) and on the license page
of the app.

## Packages added for the playback subsystem

| Package | Version | License |
| --- | --- | --- |
| `media_kit` | 1.2.6 | MIT (Hitesh Kumar Saini) |
| `media_kit_video` | 1.3.1 | MIT (Hitesh Kumar Saini) |
| `media_kit_libs_video` | 1.0.7 | MIT (Hitesh Kumar Saini) |
| `youtube_explode_dart` | 3.1.0 | BSD-3-Clause (Mattia) |
| `screen_brightness` | 2.1.12 | MIT (Jack Liu) |
| `dio` | 5.11.1 | MIT (Wen Du, CFUG Team) |

`media_kit_libs_video` provides the prebuilt native playback libraries for
Windows and Android. Those binaries (libmpv and its FFmpeg dependencies) are
distributed under their own upstream licenses. The build configuration inside
the shipped files says `-Dgpl=false` for mpv and `--disable-gpl
--disable-nonfree --enable-version3` for FFmpeg n6.0, so they are
LGPL-3.0-or-later, which GPL-3.0 distribution of Zentro is compatible with. They
stay separate, replaceable files. Their terms and sources are on the license
page of the app; [`docs/FFMPEG_AUDIT.md`](docs/FFMPEG_AUDIT.md) has the details.

## Transfer of YouTube recommendations

| Component | Version | License |
| --- | --- | --- |
| Microsoft WebView2 SDK (Windows) | 1.0.4402.50 | BSD-3-Clause (Microsoft) |

Its loader is linked into `zentro.exe`; the browser itself is part of Windows.
Android uses its own WebView. The official Grayjay YouTube plugin (AGPL-3.0),
the Grayjay app (Source First License 1.1) and YouTube.js (MIT) were studied for
how YouTube's pages are built. None of their code was copied; see
[`docs/YOUTUBE_TRANSFER.md`](docs/YOUTUBE_TRANSFER.md).

All other pre-existing Zentro dependencies (Flutter, Riverpod, go_router,
sqflite, and so on) remain under their own licenses as recorded in their
packages and in `pubspec.lock`.

## Root certificates

`assets/certs/roots.pem` is the list of certificate authorities of the Mozilla
CA programme (MPL-2.0), unchanged but for its first two lines. The player checks
video servers against it.

## Playback engine note

Zentro's playback uses direct stream resolution and libmpv. It does not
authenticate to YouTube (the session for transferring recommendations stays in
its own browser view and is never used for playback), does not decrypt DRM-protected media, and does not
remove or bypass advertising. Stream extraction is unofficial and can stop
working when YouTube changes its player; the source manager reports failures
rather than retrying forever.
