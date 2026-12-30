//! The questions the app may ask, as JSON in and JSON out.

use std::sync::Arc;
use std::time::Duration;

use serde_json::{json, Value};
use zentro_newpipe_extractor::model::{Search, SearchDate, SearchDuration, SearchKind, SearchSort};
use zentro_newpipe_extractor::youtube::YouTube;
use zentro_newpipe_extractor::{guard, Error, HttpClient, Provider, Result};

use crate::invidious::Invidious;
use crate::media::{FileInfo, Media};
use crate::peertube::PeerTube;

const LIVE: Duration = Duration::from_secs(6);

pub struct Engine {
    http: HttpClient,
    youtube: Arc<YouTube>,
    invidious: Arc<Invidious>,
    providers: Vec<Arc<dyn Provider>>,
    pub media: Arc<Media>,
}

fn text<'a>(question: &'a Value, name: &str) -> &'a str {
    question[name].as_str().unwrap_or("")
}

fn answer(value: impl serde::Serialize) -> Result<Value> {
    serde_json::to_value(value).map_err(|e| Error::Parse(e.to_string()))
}

fn file(question: &Value) -> FileInfo {
    FileInfo {
        url: text(question, "url").to_owned(),
        size: question["size"].as_u64().unwrap_or(0),
        index_end: question["indexEnd"].as_u64(),
        bitrate: question["bitrate"].as_u64().unwrap_or(0),
    }
}

fn search(question: &Value) -> Search {
    Search {
        text: text(question, "text").chars().take(500).collect(),
        kind: match text(question, "kind") {
            "channels" => SearchKind::Channels,
            "playlists" => SearchKind::Playlists,
            "vertical" => SearchKind::Vertical,
            _ => SearchKind::Videos,
        },
        sort: match text(question, "sort") {
            "date" => SearchSort::Date,
            "views" => SearchSort::Views,
            _ => SearchSort::Relevance,
        },
        date: match text(question, "date") {
            "hour" => SearchDate::Hour,
            "today" => SearchDate::Today,
            "week" => SearchDate::Week,
            "month" => SearchDate::Month,
            "year" => SearchDate::Year,
            _ => SearchDate::Any,
        },
        duration: match text(question, "duration") {
            "short" => SearchDuration::Short,
            "medium" => SearchDuration::Medium,
            "long" => SearchDuration::Long,
            _ => SearchDuration::Any,
        },
        region: text(question, "region").to_owned(),
        page: question["page"].as_str().map(str::to_owned),
    }
}

impl Engine {
    pub fn new(http: HttpClient) -> Self {
        let youtube = Arc::new(YouTube::new(http.clone()));
        let invidious = Arc::new(Invidious::new(http.clone()));
        let peertube = Arc::new(PeerTube::new(http.clone()));
        Self { providers: vec![youtube.clone(), invidious.clone(), peertube], youtube, invidious, media: Arc::new(Media::new(http.clone())), http }
    }

    pub async fn ask(&self, question: &Value) -> Result<Value> {
        let page = question["page"].as_str();
        let id = text(question, "id");
        match text(question, "do") {
            "warm" => self.youtube.warm().await.map(|()| Value::Null),
            "configure" => {
                self.youtube.set_region(text(question, "region"));
                if let Some(servers) = question["invidious"].as_array() {
                    let servers: Vec<String> = servers.iter().filter_map(|s| s.as_str().map(str::to_owned)).collect();
                    for server in &servers {
                        guard::check(server)?;
                    }
                    self.invidious.set_servers(servers);
                }
                Ok(Value::Null)
            }
            "providers" => Ok(self.providers.iter().map(|p| json!({ "id": p.id(), "capabilities": p.capabilities() })).collect()),
            "preload" => {
                let have = self.media.preload(file(question), question["millis"].as_u64().unwrap_or(0).min(10_000)).await?;
                Ok(json!({ "bytes": have }))
            }
            "address" => Ok(json!({ "address": self.media.address(file(question))? })),
            "stats" => Ok(self.media.stats()),
            what => {
                let name = text(question, "provider");
                let provider = self.providers.iter().find(|p| p.id() == name).ok_or_else(|| Error::BadRequest("no such provider".into()))?;
                match what {
                    "resolve" => {
                        let info = provider.resolve(id).await?;
                        // libmpv loads this one by itself, so its server is looked at here:
                        // the client refuses names that lead into the network at home.
                        if let Some(url) = info.hls_url.as_deref().filter(|u| !guard::is_trusted(&guard::host_of(u))) {
                            let status = self.http.open(url, &[], None, LIVE).await?.status;
                            if status >= 400 {
                                return Err(Error::Http(status));
                            }
                        }
                        answer(info)
                    }
                    "search" => answer(provider.search(&search(question)).await?),
                    "video" => answer(provider.video(id).await?),
                    "channel" => answer(provider.channel(id).await?),
                    "channelVideos" => answer(provider.channel_videos(id, question["popular"].as_bool() == Some(true), page).await?),
                    "channelVertical" => answer(provider.channel_vertical(id, page).await?),
                    "comments" => answer(provider.comments(id, page).await?),
                    "channelPlaylists" => answer(provider.channel_playlists(id, page).await?),
                    "playlist" => answer(provider.playlist(id).await?),
                    "playlistVideos" => answer(provider.playlist_videos(id, page).await?),
                    _ => Err(Error::BadRequest("no such question".into())),
                }
            }
        }
    }
}
