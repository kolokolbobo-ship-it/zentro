# What comes from NewPipe Extractor

`zentro_newpipe_extractor` is a **derivative work** of
[NewPipe Extractor](https://github.com/TeamNewPipe/NewPipeExtractor), © Christian Schabesberger and the
NewPipe contributors, licensed under the GNU General Public License, version 3 or later. It was written in
Rust from the Java sources at commit `def45736808393c2fd9bef01377c9fd6749ead47`, and is under the same licence.
It is not an official NewPipe project, and its mistakes are its own.

No Java, JNI or Android code is inside or needed.

## Ported

| Here | From NewPipe Extractor |
|---|---|
| `youtube/clients.rs`: the apps to ask as, the body of a request | `ClientsConstants`, `InnertubeClientRequestInfo`, `YoutubeParsingHelper.prepareJsonBuilder` |
| `youtube/mod.rs`: order of requests, `visitorData`, `cpn`, headers | `YoutubeStreamHelper`, `YoutubeParsingHelper.getVisitorDataFromInnertube` |
| `youtube/player.rs`: playability, formats, sound tracks, subtitles, broadcasts | `YoutubeStreamExtractor`, `YoutubeParsingHelper` |
| `youtube/items.rs`: videos, channels and playlists in lists | `YoutubeStreamInfoItemExtractor`, `YoutubeStreamInfoItemLockupExtractor`, `YoutubeChannelInfoItemExtractor`, `YoutubePlaylistInfoItemExtractor`, `YoutubeMixOrPlaylistLockupInfoItemExtractor` |
| `youtube/pages.rs`: search with its filters, channel, playlist, going on | `YoutubeSearchExtractor`, `YoutubeSearchQueryHandlerFactory`, `YoutubeChannelExtractor`, `YoutubeChannelHelper`, `YoutubeChannelTabExtractor`, `YoutubePlaylistExtractor` |
| `text.rs`: numbers, lengths and dates in words | `Utils.mixedNumberWordToLong`, `YoutubeParsingHelper.parseDurationString`, `TimeAgoParser` |
| `error.rs`: why there is no video | the exceptions of `org.schabi.newpipe.extractor.exceptions` |
| `provider.rs`: one interface for every platform | the idea of `StreamingService` |

## Not in NewPipe Extractor

Written for Zentro: the HTTP client, the guard against addresses of private networks, the check that a file
is whole before it is given out, the new draw of a visitor mark when it is not, limits of size and time, the
choice of a broadcast whose sound is inside, and three further clients that NewPipe has dropped.

## Left out, and why

| Part | Reason |
|---|---|
| Running YouTube's script (`YoutubeJavaScriptPlayerManager`, Rhino) | The clients in use give plain addresses. If YouTube ends that, these videos stop working here until it is added |
| PoToken | Needs a browser or Android's attestation |
| Makers of DASH manifests, OTF streams | The libmpv in Zentro ends the process on an ordinary DASH manifest |
| Comments, chapters, storyboards, related videos | Zentro does not show them |
| SoundCloud, Bandcamp, media.ccc.de, PeerTube | PeerTube is written separately in `zentro_engine`; the others are not planned |

NewPipe Extractor's own dependencies (nanojson, jsoup, Rhino, protobuf, jsr305) are not used.
