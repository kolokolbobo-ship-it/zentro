//! Streams of YouTube's videos through servers that volunteers run. Written for
//! Zentro after the open API: <https://docs.invidious.io/api/>.

use std::sync::RwLock;
use std::time::Duration;

use serde_json::Value;
use tokio::task::JoinSet;
use zentro_newpipe_extractor::model::{AudioKind, AudioStream, FileLayout, StreamInfo, Subtitle, VideoStream};
use zentro_newpipe_extractor::text::{decode, number, query};
use zentro_newpipe_extractor::{guard, BoxFuture, Capabilities, Error, HttpClient, Provider, Result};

const PATIENCE: Duration = Duration::from_secs(6);
/// The operators ask programs to say who they are.
const HEADERS: [(&str, &str); 2] = [("accept", "application/json"), ("user-agent", "Zentro")];
const DEFAULT: [&str; 4] = ["https://yt.chocolatemoo53.com", "https://inv.nadeko.net", "https://invidious.nerdvpn.de", "https://yewtu.be"];

pub struct Invidious {
    http: HttpClient,
    servers: RwLock<Vec<String>>,
}

impl Invidious {
    pub fn new(http: HttpClient) -> Self {
        Self { http, servers: RwLock::new(DEFAULT.map(str::to_owned).to_vec()) }
    }

    /// An empty list brings the usual servers back.
    pub fn set_servers(&self, servers: Vec<String>) {
        let list = if servers.is_empty() { DEFAULT.map(str::to_owned).to_vec() } else { servers };
        *self.servers.write().unwrap() = list.into_iter().take(12).map(|s| s.trim_end_matches('/').to_owned()).collect();
    }

    /// Asks every server at once; the first good answer counts and ends the rest.
    async fn first(&self, id: &str) -> Result<StreamInfo> {
        if id.is_empty() || id.len() > 64 || !id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_') {
            return Err(Error::BadRequest("not an id of YouTube".into()));
        }
        let servers = self.servers.read().unwrap().clone();
        let mut asked = JoinSet::new();
        for server in servers {
            let (http, id) = (self.http.clone(), id.to_owned());
            asked.spawn(async move {
                let result = ask(&http, &server, &id).await;
                (guard::host_of(&server), result)
            });
        }
        let mut failures = Vec::new();
        while let Some(answer) = asked.join_next().await {
            match answer {
                Ok((_, Ok(info))) => return Ok(info),
                Ok((host, Err(error))) => failures.push(format!("{host}: {error}")),
                Err(_) => {}
            }
        }
        failures.sort();
        Err(Error::Network(failures.join("; ")))
    }
}

async fn ask(http: &HttpClient, server: &str, id: &str) -> Result<StreamInfo> {
    let answer = http.get_json(&format!("{server}/api/v1/videos/{id}"), &HEADERS, PATIENCE).await?;
    let info = parse(&answer, server, id)?;
    // Some servers give addresses that work only from where they stand.
    if let Some((url, size)) = info.video.iter().find_map(|v| Some((&v.url, v.file.size?))) {
        let status = http.open(url, &[], Some((size - 1, size - 1)), PATIENCE).await?.status;
        if status != 206 {
            return Err(Error::Http(status));
        }
    }
    Ok(info)
}

fn list(value: &Value) -> impl Iterator<Item = &Value> {
    value.as_array().into_iter().flatten()
}

/// The address in full; servers leave their own name out of some.
fn address(value: &Value, server: &str) -> Option<String> {
    let url = value.as_str().filter(|u| !u.is_empty())?;
    let url = if url.starts_with('/') && !url.starts_with("//") { format!("{server}{url}") } else { url.to_owned() };
    guard::check(&url).ok()?;
    Some(url)
}

fn parse(answer: &Value, server: &str, id: &str) -> Result<StreamInfo> {
    if answer["videoId"].as_str() != Some(id) {
        let said = answer["error"].as_str().unwrap_or("the answer is about another video");
        return Err(Error::Parse(said.chars().take(120).collect()));
    }
    let mut info = StreamInfo {
        source: "invidious",
        video_id: id.to_owned(),
        title: answer["title"].as_str().unwrap_or_default().to_owned(),
        duration_ms: number(&answer["lengthSeconds"]).unwrap_or(0) * 1000,
        is_live: answer["liveNow"].as_bool() == Some(true),
        client: guard::host_of(server),
        ..StreamInfo::default()
    };
    if info.is_live {
        info.hls_url = Some(address(&answer["hlsUrl"], server).ok_or_else(|| Error::Parse("the broadcast has no playlist".into()))?);
        return Ok(info);
    }
    for (stream, muxed) in list(&answer["formatStreams"]).map(|s| (s, true)).chain(list(&answer["adaptiveFormats"]).map(|s| (s, false))) {
        let Some(url) = address(&stream["url"], server) else { continue };
        let kind = stream["type"].as_str().unwrap_or("");
        let container = kind.split(['/', ';']).nth(1).unwrap_or("").to_owned();
        let codec = kind.split('"').nth(1).unwrap_or("").split(',').next().unwrap_or("").to_owned();
        let bitrate = number(&stream["bitrate"]).unwrap_or(0);
        let size = number(&stream["clen"]).or_else(|| query(&url, "clen")?.parse().ok()).filter(|s| *s > 0);
        let index_end = stream["index"].as_str().and_then(|i| i.rsplit('-').next()?.parse().ok());
        let file = FileLayout { size, index_end };
        if muxed || kind.starts_with("video/") {
            let (width, height) = dimensions(stream);
            if height == 0 || stream["colorInfo"]["transferCharacteristics"].as_str().is_some_and(|t| t.contains("2084") || t.contains("ARIB")) {
                continue;
            }
            let fps = number(&stream["fps"]).unwrap_or(30) as u32;
            info.video.push(VideoStream { url, container, codec, width, height, fps, bitrate, has_audio: muxed, file });
        } else if kind.starts_with("audio/") {
            let tags = query(&url, "xtags").map(decode).unwrap_or_default();
            let tag = |name: &str| tags.split(':').find_map(|t| t.strip_prefix(name)?.strip_prefix('=')).map(str::to_owned);
            if tag("drc").is_some() {
                continue;
            }
            let (language, sort) = (tag("lang"), tag("acont"));
            let kind = match sort.as_deref() {
                Some("original") => AudioKind::Original,
                Some("dubbed" | "dubbed-auto") => AudioKind::Dubbed,
                Some("descriptive") => AudioKind::Descriptive,
                Some("secondary") => AudioKind::Secondary,
                _ => AudioKind::Unknown,
            };
            info.audio.push(AudioStream {
                url,
                container,
                codec,
                bitrate,
                track_id: language.as_ref().map(|l| format!("{l}.{}", sort.as_deref().unwrap_or(""))),
                is_default: language.is_none() || kind == AudioKind::Original,
                language,
                label: String::new(),
                kind,
                file,
            });
        }
    }
    if info.video.is_empty() {
        return Err(Error::Parse("no streams".into()));
    }
    for track in list(&answer["captions"]) {
        if let (Some(url), Some(language)) = (address(&track["url"], server), track["language_code"].as_str().or_else(|| track["languageCode"].as_str())) {
            let label = track["label"].as_str().unwrap_or_default().to_owned();
            let is_auto_generated = label.contains("auto-generated");
            info.subtitles.push(Subtitle { url, language: language.to_owned(), label, is_auto_generated });
        }
    }
    Ok(info)
}

fn dimensions(stream: &Value) -> (u32, u32) {
    let size = [&stream["size"], &stream["resolution"]].into_iter().find_map(|s| {
        let (width, height) = s.as_str()?.split_once('x')?;
        Some((width.parse().ok()?, height.parse().ok()?))
    });
    size.unwrap_or_else(|| {
        let label = stream["qualityLabel"].as_str().or_else(|| stream["resolution"].as_str()).unwrap_or("");
        (0, label.split('p').next().and_then(|h| h.parse().ok()).unwrap_or(0))
    })
}

impl Provider for Invidious {
    fn id(&self) -> &'static str {
        "invidious"
    }
    fn capabilities(&self) -> Capabilities {
        Capabilities { streams: true, live: true, youtube_content: true, ..Capabilities::default() }
    }
    fn resolve<'a>(&'a self, id: &'a str) -> BoxFuture<'a, StreamInfo> {
        Box::pin(self.first(id))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_server_cannot_send_the_player_into_the_network_at_home() {
        for url in ["https://192.168.0.1/v?clen=5", "http://a.org/v?clen=5", "https://127.0.0.1:8911/v?clen=5", "file:///c:/x"] {
            let answer = json!({ "videoId": "x", "formatStreams": [{ "url": url, "type": "video/mp4", "size": "640x360" }] });
            assert_eq!(parse(&answer, "https://i.org", "x").unwrap_err().code(), "parse", "{url}");
        }
    }

    #[test]
    fn a_voice_over_keeps_its_language_and_kind() {
        let audio = |tags: &str| json!({ "type": "audio/mp4; codecs=\"mp4a.40.2\"", "bitrate": "128000", "url": format!("https://m.example/v?xtags={tags}") });
        let answer = json!({ "videoId": "x", "adaptiveFormats": [
            { "url": "https://m.example/v", "type": "video/mp4", "size": "1280x720" },
            audio("acont%3Doriginal%3Alang%3Den-US"), audio("acont%3Ddubbed%3Alang%3Dru"), audio("acont%3Ddescriptive%3Alang%3Den-US"),
            audio("drc%3D1%3Alang%3Den-US"),
        ] });
        let info = parse(&answer, "https://i.org", "x").unwrap();
        let found: Vec<_> = info.audio.iter().map(|a| (a.language.as_deref().unwrap(), a.kind, a.is_default)).collect();
        assert_eq!(found, [("en-US", AudioKind::Original, true), ("ru", AudioKind::Dubbed, false), ("en-US", AudioKind::Descriptive, false)]);
    }

    #[test]
    fn an_address_without_a_server_belongs_to_the_one_asked() {
        let answer = json!({ "videoId": "x", "formatStreams": [{ "url": "/videoplayback?clen=5", "type": "video/mp4; codecs=\"avc1.1, mp4a\"", "qualityLabel": "360p" }] });
        let info = parse(&answer, "https://i.org", "x").unwrap();
        let video = &info.video[0];
        assert_eq!((video.url.as_str(), video.height, video.file.size, video.codec.as_str()), ("https://i.org/videoplayback?clen=5", 360, Some(5), "avc1.1"));
    }
}
