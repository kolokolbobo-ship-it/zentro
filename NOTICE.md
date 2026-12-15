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
distributed under their own upstream licenses, typically LGPL-2.1-or-later or
GPL-2.0-or-later depending on the build; the licenses shipped with those
libraries apply in addition to this notice. GPL-3.0 distribution of Zentro is
compatible with GPL-2.0-or-later components and with LGPL components when the
LGPL relinking/notice requirements are met.

All other pre-existing Zentro dependencies (Flutter, Riverpod, go_router,
sqflite, and so on) remain under their own licenses as recorded in their
packages and in `pubspec.lock`.

## Playback engine note

Zentro's playback uses direct stream resolution and libmpv. It does not
authenticate to YouTube, does not decrypt DRM-protected media, and does not
remove or bypass advertising. Stream extraction is unofficial and can stop
working when YouTube changes its player; the source manager reports failures
rather than retrying forever.
