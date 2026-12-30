//! PeerTube: many small servers with videos of their own. They are not those of
//! YouTube, so nothing here ever stands in for a video of YouTube. Written for
//! Zentro after the open API: <https://docs.joinpeertube.org/api-rest-reference.html>.
//!
//! The address of the server is part of an id: `pt-<video>-<host>`,
//! `pc-<name@host>`, `pp-<playlist>-<host>`, the last part in base64.

use std::time::Duration;

use serde_json::Value;
use zentro_newpipe_extractor::model::*;
use zentro_newpipe_extractor::text::{date, number};
use zentro_newpipe_extractor::{base64, guard, BoxFuture, Capabilities, Error, HttpClient, Provider, Result, Unavailable};

const PATIENCE: Duration = Duration::from_secs(10);
const HEADERS: [(&str, &str); 2] = [("accept", "application/json"), ("user-agent", "Zentro")];
/// The search engine of the makers of PeerTube, over some 1000 servers.
const INDEX: &str = "https://sepiasearch.org";
const COUNT: u64 = 20;

pub struct PeerTube {
    http: HttpClient,
}

fn bad_id() -> Error {
    Error::BadRequest("not an id of PeerTube".into())
}

fn is_host(host: &str) -> bool {
    // A port or a path would let an id ask for more than a server.
    host.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'.') && guard::check(&format!("https://{host}/")).is_ok()
}

fn make_id(kind: &str, id: &str, host: &str) -> String {
    format!("{kind}-{id}-{}", base64::encode(host.as_bytes()))
}

/// The id on the server and the server's name.
fn read_id(kind: &str, id: &str) -> Result<(String, String)> {
    let (own, host) = id.strip_prefix(kind).and_then(|rest| rest.strip_prefix('-')?.split_once('-')).ok_or_else(bad_id)?;
    let host = base64::decode(host).and_then(|h| String::from_utf8(h).ok()).filter(|h| is_host(h)).ok_or_else(bad_id)?;
    if own.is_empty() || own.len() > 40 || !own.bytes().all(|b| b.is_ascii_alphanumeric()) {
        return Err(bad_id());
    }
    Ok((own.to_owned(), host))
}

fn channel_id(name: &str, host: &str) -> String {
    format!("pc-{}", base64::encode(format!("{name}@{host}").as_bytes()))
}

fn read_channel(id: &str) -> Result<(String, String)> {
    let text = id.strip_prefix("pc-").and_then(base64::decode).and_then(|h| String::from_utf8(h).ok()).ok_or_else(bad_id)?;
    let (name, host) = text.split_once('@').ok_or_else(bad_id)?;
    let plain = !name.is_empty() && name.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b':')) && !name.starts_with('.');
    if !plain || !is_host(host) {
        return Err(bad_id());
    }
    Ok((name.to_owned(), host.to_owned()))
}

fn encoded(text: &str) -> String {
    text.bytes().map(|b| if b.is_ascii_alphanumeric() { (b as char).to_string() } else { format!("%{b:02X}") }).collect()
}

fn list(value: &Value) -> impl Iterator<Item = &Value> {
    value.as_array().into_iter().flatten()
}

fn string(value: &Value) -> String {
    value.as_str().unwrap_or_default().to_owned()
}

/// A picture, from the full address of new servers or the path of old ones.
fn picture(value: &Value, full: &str, path: &str, host: &str) -> String {
    let url = value[full].as_str().map(str::to_owned).or_else(|| Some(format!("https://{host}{}", value[path].as_str()?)));
    url.filter(|u| guard::check(u).is_ok()).unwrap_or_default()
}

fn largest(images: &Value, host: &str) -> String {
    let best = list(images).max_by_key(|i| i["width"].as_u64().unwrap_or(0));
    best.map(|i| if i["url"].is_string() { picture(i, "url", "path", host) } else { picture(i, "fileUrl", "path", host) }).unwrap_or_default()
}

fn video(item: &Value) -> Option<VideoItem> {
    let channel = &item["channel"];
    // The server that has the video, wherever it was found.
    let host = item["account"]["host"].as_str().or_else(|| channel["host"].as_str()).filter(|h| is_host(h))?;
    let own = item["shortUUID"].as_str()?;
    let mut thumbnail_url = largest(&item["thumbnails"], host);
    if thumbnail_url.is_empty() {
        thumbnail_url = picture(item, "previewUrl", "previewPath", host);
    }
    let id = make_id("pt", own, host);
    read_id("pt", &id).ok()?;
    Some(VideoItem {
        id,
        title: string(&item["name"]),
        description: item["description"].as_str().or_else(|| item["truncatedDescription"].as_str()).unwrap_or_default().to_owned(),
        channel_id: channel["name"].as_str().map(|n| channel_id(n, channel["host"].as_str().unwrap_or(host))).unwrap_or_default(),
        channel_title: string(&channel["displayName"]),
        channel_avatar_url: largest(&channel["avatars"], host),
        thumbnail_url,
        duration_seconds: number(&item["duration"]).unwrap_or(0),
        view_count: number(&item["views"]),
        like_count: number(&item["likes"]),
        published_at: item["originallyPublishedAt"].as_str().or_else(|| item["publishedAt"].as_str()).and_then(date),
        category: item["category"]["label"].as_str().filter(|_| !item["category"]["id"].is_null()).map(str::to_owned),
        tags: list(&item["tags"]).map(string).collect(),
        is_live: item["isLive"].as_bool() == Some(true),
    })
}

fn channel(item: &Value) -> Option<ChannelItem> {
    let (name, host) = (item["name"].as_str()?, item["host"].as_str().filter(|h| is_host(h))?);
    Some(ChannelItem {
        id: channel_id(name, host),
        title: string(&item["displayName"]),
        description: string(&item["description"]),
        avatar_url: largest(&item["avatars"], host),
        banner_url: largest(&item["banners"], host),
        subscriber_count: number(&item["followersCount"]),
        video_count: number(&item["videosCount"]),
        custom_url: Some(format!("@{name}@{host}")),
    })
}

fn playlist(item: &Value) -> Option<PlaylistItem> {
    let owner = &item["videoChannel"];
    let host = item["ownerAccount"]["host"].as_str().or_else(|| owner["host"].as_str()).filter(|h| is_host(h))?;
    let id = make_id("pp", item["shortUUID"].as_str()?, host);
    read_id("pp", &id).ok()?;
    let mut thumbnail_url = largest(&item["thumbnails"], host);
    if thumbnail_url.is_empty() {
        thumbnail_url = picture(item, "thumbnailUrl", "thumbnailPath", host);
    }
    Some(PlaylistItem {
        id,
        title: string(&item["displayName"]),
        description: string(&item["description"]),
        channel_id: owner["name"].as_str().map(|n| channel_id(n, owner["host"].as_str().unwrap_or(host))).unwrap_or_default(),
        channel_title: string(&owner["displayName"]),
        thumbnail_url,
        item_count: number(&item["videosLength"]),
    })
}

/// The next page starts after what was read, as long as there is more.
fn next(answer: &Value, start: u64) -> Option<String> {
    let read = start + answer["data"].as_array().map_or(0, Vec::len) as u64;
    (read > start && read < number(&answer["total"]).unwrap_or(0)).then(|| read.to_string())
}

fn start(page: Option<&str>) -> Result<u64> {
    page.map_or(Ok(0), |p| p.parse().map_err(|_| Error::BadRequest("page".into())))
}

fn streams(answer: &Value, id: &str, host: &str) -> Result<StreamInfo> {
    let mut info = StreamInfo {
        source: "peertube",
        video_id: id.to_owned(),
        title: string(&answer["name"]),
        duration_ms: number(&answer["duration"]).unwrap_or(0) * 1000,
        is_live: answer["isLive"].as_bool() == Some(true),
        client: host.to_owned(),
        ..StreamInfo::default()
    };
    if info.is_live {
        let url = answer["streamingPlaylists"][0]["playlistUrl"].as_str().filter(|u| guard::check(u).is_ok());
        info.hls_url = Some(url.ok_or_else(|| Error::Unavailable(Unavailable::NotLiveYet, "The broadcast has not started".into()))?.to_owned());
        return Ok(info);
    }
    // The same pictures twice: as whole files, and as the files of a playlist.
    let whole = list(&answer["files"]);
    let split = list(&answer["streamingPlaylists"]).flat_map(|p| list(&p["files"]));
    for file in whole.chain(split) {
        let Some(url) = file["fileUrl"].as_str().filter(|u| guard::check(u).is_ok()) else { continue };
        let size = number(&file["size"]).filter(|s| *s > 0);
        let bitrate = size.unwrap_or(0) * 8000 / info.duration_ms.max(1000);
        let layout = FileLayout { size, index_end: None };
        let container = url.split('?').next().unwrap_or("").rsplit('.').next().filter(|e| e.len() <= 4).unwrap_or("mp4").to_owned();
        // Servers older than version 6.3 do not say, and have both in one.
        if file["hasVideo"].as_bool() == Some(false) {
            info.audio.push(AudioStream { url: url.to_owned(), container, bitrate, is_default: true, file: layout, ..AudioStream::default() });
            continue;
        }
        let height = number(&file["height"]).or_else(|| number(&file["resolution"]["id"])).unwrap_or(0) as u32;
        if height == 0 || info.video.iter().any(|v| v.height == height) {
            continue;
        }
        info.video.push(VideoStream {
            url: url.to_owned(),
            container,
            width: number(&file["width"]).unwrap_or(0) as u32,
            height,
            fps: number(&file["fps"]).filter(|f| *f > 0 && *f < 1000).unwrap_or(30) as u32,
            bitrate,
            has_audio: file["hasAudio"].as_bool() != Some(false),
            file: layout,
            ..VideoStream::default()
        });
    }
    if info.video.is_empty() {
        return Err(Error::Parse("no files".into()));
    }
    Ok(info)
}

impl PeerTube {
    pub fn new(http: HttpClient) -> Self {
        Self { http }
    }

    async fn ask(&self, host: &str, path: &str) -> Result<Value> {
        self.http.get_json(&format!("https://{host}/api/v1/{path}"), &HEADERS, PATIENCE).await.map_err(|error| match error {
            Error::Http(401 | 403) => Error::Unavailable(Unavailable::Private, "This video is private".into()),
            Error::Http(404) => Error::Unavailable(Unavailable::Other, "This video is unavailable".into()),
            other => other,
        })
    }

    async fn find(&self, query: &Search) -> Result<Page> {
        let start = start(query.page.as_deref())?;
        let (place, sort) = match (query.kind, query.sort) {
            (SearchKind::Channels, _) => ("video-channels", "-match"),
            (SearchKind::Playlists, _) => ("video-playlists", "-match"),
            (_, SearchSort::Date) => ("videos", "-publishedAt"),
            (_, SearchSort::Views) => ("videos", "-views"),
            _ => ("videos", "-match"),
        };
        let mut url = format!("{INDEX}/api/v1/search/{place}?search={}&start={start}&count={COUNT}&sort={sort}", encoded(&query.text));
        if query.kind == SearchKind::Videos {
            url.push_str("&nsfw=false");
            url.push_str(match query.duration {
                SearchDuration::Any => "",
                SearchDuration::Short => "&durationMax=240",
                SearchDuration::Medium => "&durationMin=240&durationMax=1200",
                SearchDuration::Long => "&durationMin=1200",
            });
            let days = match query.date {
                SearchDate::Any => 0,
                SearchDate::Hour | SearchDate::Today => 1,
                SearchDate::Week => 7,
                SearchDate::Month => 31,
                SearchDate::Year => 366,
            };
            if days > 0 {
                url.push_str(&format!("&startDate={}", day(days)));
            }
        }
        let answer = self.http.get_json(&url, &HEADERS, PATIENCE).await?;
        let mut page = Page { next: next(&answer, start), ..Page::default() };
        for item in list(&answer["data"]) {
            match query.kind {
                SearchKind::Videos => page.videos.extend(video(item)),
                SearchKind::Channels => page.channels.extend(channel(item)),
                SearchKind::Playlists => page.playlists.extend(playlist(item)),
                // It does not say which way up its videos are.
                SearchKind::Vertical => {}
            }
        }
        Ok(page)
    }

    async fn streams(&self, id: &str) -> Result<StreamInfo> {
        let (own, host) = read_id("pt", id)?;
        let path = format!("videos/{own}");
        let captions = format!("videos/{own}/captions");
        // Without its subtitles a video still plays.
        let (answer, captions) = tokio::join!(self.ask(&host, &path), self.ask(&host, &captions));
        let mut info = streams(&answer?, id, &host)?;
        for track in list(&captions.unwrap_or_default()["data"]) {
            let url = picture(track, "fileUrl", "captionPath", &host);
            if let (false, Some(language)) = (url.is_empty(), track["language"]["id"].as_str()) {
                let is_auto_generated = track["automaticallyGenerated"].as_bool() == Some(true);
                info.subtitles.push(Subtitle { url, language: language.to_owned(), label: string(&track["language"]["label"]), is_auto_generated });
            }
        }
        Ok(info)
    }
}

/// The date [`days`] ago as `2026-12-25`.
fn day(days: i64) -> String {
    let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
    let z = now / 86_400 - days + 719_468;
    let era = z / 146_097;
    let of_era = z % 146_097;
    let year = (of_era - of_era / 1460 + of_era / 36_524 - of_era / 146_096) / 365;
    let of_year = of_era - (365 * year + year / 4 - year / 100);
    let m = (5 * of_year + 2) / 153;
    let month = if m < 10 { m + 3 } else { m - 9 };
    format!("{:04}-{:02}-{:02}", year + era * 400 + i64::from(month <= 2), month, of_year - (153 * m + 2) / 5 + 1)
}

impl Provider for PeerTube {
    fn id(&self) -> &'static str {
        "peertube"
    }
    fn capabilities(&self) -> Capabilities {
        Capabilities { streams: true, live: true, search: true, channels: true, playlists: true, youtube_content: false }
    }
    fn resolve<'a>(&'a self, id: &'a str) -> BoxFuture<'a, StreamInfo> {
        Box::pin(self.streams(id))
    }
    fn search<'a>(&'a self, query: &'a Search) -> BoxFuture<'a, Page> {
        Box::pin(self.find(query))
    }
    fn video<'a>(&'a self, id: &'a str) -> BoxFuture<'a, VideoItem> {
        Box::pin(async move {
            let (own, host) = read_id("pt", id)?;
            let item = video(&self.ask(&host, &format!("videos/{own}")).await?).ok_or_else(|| Error::Parse("no video".into()))?;
            Ok(VideoItem { id: id.to_owned(), ..item })
        })
    }
    fn channel<'a>(&'a self, id: &'a str) -> BoxFuture<'a, ChannelItem> {
        Box::pin(async move {
            let (name, host) = read_channel(id)?;
            channel(&self.ask(&host, &format!("video-channels/{name}")).await?).ok_or_else(|| Error::Parse("no channel".into()))
        })
    }
    fn channel_videos<'a>(&'a self, id: &'a str, popular: bool, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(async move {
            let ((name, host), start) = (read_channel(id)?, start(page)?);
            let sort = if popular { "-views" } else { "-publishedAt" };
            let answer = self.ask(&host, &format!("video-channels/{name}/videos?start={start}&count={COUNT}&sort={sort}&nsfw=false")).await?;
            Ok(Page { videos: list(&answer["data"]).filter_map(video).collect(), next: next(&answer, start), ..Page::default() })
        })
    }
    fn channel_playlists<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(async move {
            let ((name, host), start) = (read_channel(id)?, start(page)?);
            let answer = self.ask(&host, &format!("video-channels/{name}/video-playlists?start={start}&count={COUNT}")).await?;
            Ok(Page { playlists: list(&answer["data"]).filter_map(playlist).collect(), next: next(&answer, start), ..Page::default() })
        })
    }
    fn playlist<'a>(&'a self, id: &'a str) -> BoxFuture<'a, PlaylistItem> {
        Box::pin(async move {
            let (own, host) = read_id("pp", id)?;
            playlist(&self.ask(&host, &format!("video-playlists/{own}")).await?).ok_or_else(|| Error::Parse("no playlist".into()))
        })
    }
    fn playlist_videos<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(async move {
            let ((own, host), start) = (read_id("pp", id)?, start(page)?);
            let answer = self.ask(&host, &format!("video-playlists/{own}/videos?start={start}&count={COUNT}")).await?;
            // Entries whose video was deleted stay in the list.
            Ok(Page { videos: list(&answer["data"]).filter_map(|e| video(&e["video"])).collect(), next: next(&answer, start), ..Page::default() })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_carry_their_server() {
        let id = make_id("pt", "o3XdtSYTnv2LYxRsf8Mndz", "video.blender.org");
        assert_eq!(read_id("pt", &id).unwrap(), ("o3XdtSYTnv2LYxRsf8Mndz".into(), "video.blender.org".into()));
        let id = channel_id("blender_studio", "video.blender.org");
        assert_eq!(read_channel(&id).unwrap(), ("blender_studio".into(), "video.blender.org".into()));
    }

    #[test]
    fn an_id_from_a_link_leads_only_to_a_server_in_the_internet() {
        for host in ["127.0.0.1", "localhost", "192.168.1.1", "a.org:8911", "a.org/x", "u@a.org", "[::1]", "router.local", ""] {
            assert!(read_id("pt", &make_id("pt", "abc", host)).is_err(), "{host}");
            assert!(read_channel(&channel_id("a", host)).is_err(), "{host}");
        }
        for id in ["pt-abc", "pt--YS5vcmc", "pt-../x-YS5vcmc", "aqz-KE-bpKQ", "pt-abc-%%%", ""] {
            assert!(read_id("pt", id).is_err(), "{id}");
        }
        assert!(read_channel(&channel_id("../admin", "a.org")).is_err() && read_channel(&channel_id("a?b", "a.org")).is_err());
    }

    #[test]
    fn a_day_is_written_as_a_date() {
        assert_eq!(date(&day(0)).unwrap() / 86_400, std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_secs() as i64 / 86_400);
        assert_eq!(date(&day(0)).unwrap() - date(&day(366)).unwrap(), 366 * 86_400);
    }
}
