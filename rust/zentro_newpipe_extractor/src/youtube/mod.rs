//! YouTube, asked the way its own apps ask it.

pub mod clients;
mod items;
mod pages;
mod player;

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::error::{Error, Result, Unavailable};
use crate::http::HttpClient;
use crate::model::{ChannelItem, Comments, Page, PlaylistItem, Search, StreamInfo, VideoItem};
use crate::provider::{BoxFuture, Capabilities, Provider};
use clients::{ClientInfo, FOR_STREAMS, VISIONOS, WEB};

const PATIENCE: Duration = Duration::from_secs(8);
/// YouTube's mark of a visitor is good for months; a new one is taken more
/// often, so that what is watched does not add up under one mark.
const VISITOR_LIFE: Duration = Duration::from_secs(60 * 60);
/// About every fourth mark gets files that end after the first megabyte or
/// two (measured in December 2026: 17 of 64). It stays so for that mark, and a
/// new one is a new draw.
const MARKS: usize = 5;
/// For all tries together: each request has a limit of its own, but on a dead
/// network they would add up to more than a minute.
const ALL_TRIES: Duration = Duration::from_secs(20);
/// A video that is always there, to try a mark before it is needed.
const SAMPLE: &str = "aqz-KE-bpKQ";

pub struct YouTube {
    http: HttpClient,
    base: String,
    /// The `visitorData` of each client.
    visitors: Mutex<HashMap<&'static str, (String, Instant)>>,
    region: Mutex<String>,
}

impl YouTube {
    pub fn new(http: HttpClient) -> Self {
        Self::at(http, "https://www.youtube.com/youtubei/v1")
    }

    /// Another place for the interface, for tests.
    pub fn at(http: HttpClient, base: &str) -> Self {
        Self { http, base: base.to_owned(), visitors: Mutex::default(), region: Mutex::new("US".into()) }
    }

    /// Two letters of the country whose catalogue to show.
    pub fn set_region(&self, region: &str) {
        if region.len() == 2 && region.bytes().all(|b| b.is_ascii_alphabetic()) {
            *self.region.lock().unwrap() = region.to_ascii_uppercase();
        }
    }

    fn region(&self) -> String {
        self.region.lock().unwrap().clone()
    }

    /// Opens the connections and finds a good mark before the first video.
    pub async fn warm(&self) -> Result<()> {
        let known = self.visitors.lock().unwrap().get(VISIONOS.name).is_some_and(|(_, since)| since.elapsed() < VISITOR_LIFE);
        if known { Ok(()) } else { self.streams(SAMPLE).await.map(drop) }
    }

    /// From `YoutubeParsingHelper.getVisitorDataFromInnertube`. Without this
    /// mark YouTube takes the request for a robot's sooner.
    #[doc(hidden)]
    pub async fn visitor(&self, client: &'static ClientInfo) -> Result<String> {
        if let Some((mark, since)) = self.visitors.lock().unwrap().get(client.name) {
            if since.elapsed() < VISITOR_LIFE {
                return Ok(mark.clone());
            }
        }
        let answer = self.post(client, "visitor_id", None, json!({})).await?;
        let mark = answer["responseContext"]["visitorData"].as_str().ok_or_else(|| Error::Parse("no visitorData".into()))?.to_owned();
        self.visitors.lock().unwrap().insert(client.name, (mark.clone(), Instant::now()));
        Ok(mark)
    }

    /// Drops [`mark`], but not a newer one that another request has found since.
    fn forget_visitor(&self, client: &ClientInfo, mark: &str) {
        let mut visitors = self.visitors.lock().unwrap();
        if visitors.get(client.name).is_some_and(|(known, _)| known == mark) {
            visitors.remove(client.name);
        }
    }

    async fn post(&self, client: &ClientInfo, endpoint: &str, visitor: Option<&str>, mut body: Value) -> Result<Value> {
        body["context"] = client.context(&self.region(), visitor);
        let mut headers = vec![("user-agent", client.user_agent), ("accept", "application/json")];
        if client.name == WEB.name {
            headers.extend([
                ("origin", "https://www.youtube.com"),
                ("referer", "https://www.youtube.com"),
                ("x-youtube-client-name", client.number),
                ("x-youtube-client-version", client.version),
            ]);
        } else {
            headers.push(("x-goog-api-format-version", "2"));
        }
        self.http.post_json(&format!("{}/{endpoint}?prettyPrint=false", self.base), &headers, &body, PATIENCE).await
    }

    async fn web(&self, endpoint: &str, body: Value) -> Result<Value> {
        self.post(&WEB, endpoint, None, body).await
    }

    /// Asks one app of YouTube after the other until one gives streams.
    async fn streams(&self, id: &str) -> Result<StreamInfo> {
        check_id(id)?;
        tokio::time::timeout(ALL_TRIES, self.every_try(id)).await.unwrap_or(Err(Error::Timeout))
    }

    async fn every_try(&self, id: &str) -> Result<StreamInfo> {
        let mut first = None;
        // The others get whole files only of short videos, so the first one
        // has several tries.
        let tries = std::iter::repeat_n(FOR_STREAMS[0], MARKS).chain(FOR_STREAMS[1..].iter().copied());
        let mut given_up = "";
        let mut apart = None;
        for client in tries {
            if client.name == given_up {
                continue;
            }
            match self.streams_as(client, id).await {
                // libmpv waits for good for the subtitles of such a broadcast.
                // Another app may give picture and sound in one.
                Ok(info) if info.sound_apart => {
                    given_up = client.name;
                    apart.get_or_insert(info);
                }
                Ok(info) => return Ok(info),
                Err(_) if apart.is_some() => {}
                Err(error) if error.is_final() => return Err(error),
                Err(error) => {
                    if !matches!(error, Error::Unavailable(Unavailable::BotCheck, _)) {
                        given_up = client.name;
                    }
                    // The first failure tells most: the others are second best.
                    first.get_or_insert(error);
                }
            }
        }
        apart.ok_or_else(|| first.unwrap_or(Error::Unsupported))
    }

    /// One app alone. From `YoutubeStreamHelper.getVisionOsPlayerResponse`.
    pub async fn streams_as(&self, client: &'static ClientInfo, id: &str) -> Result<StreamInfo> {
        let mark = self.visitor(client).await?;
        let result = self.streams_with(client, &mark, id).await;
        // Any other failure is about the video, and the mark stays good.
        if let Err(Error::Unavailable(Unavailable::BotCheck, _)) = &result {
            self.forget_visitor(client, &mark);
        }
        result
    }

    /// With a mark of the caller's choice, to measure how marks behave.
    #[doc(hidden)]
    pub async fn streams_with(&self, client: &'static ClientInfo, mark: &str, id: &str) -> Result<StreamInfo> {
        let cpn = self.http.random_id(16);
        let answer = self
            .post(client, "player", Some(mark), json!({ "videoId": id, "cpn": cpn, "contentCheckOk": true, "racyCheckOk": true }))
            .await?;
        let mut info = player::parse(&answer, id, &cpn)?;
        info.client = client.name.to_owned();
        if let Some(playlist) = &info.hls_url {
            match self.best_variant(playlist).await {
                Some(best) => info.hls_url = Some(best),
                None => info.sound_apart = true,
            }
        }
        self.check_whole(&info).await?;
        Ok(info)
    }

    /// Asks for the last byte of one stream. The beginning always loads, so
    /// without this the video would stop in the middle or refuse to jump.
    async fn check_whole(&self, info: &StreamInfo) -> Result<()> {
        let Some((url, size)) = info.video.iter().find_map(|v| Some((&v.url, v.file.size.filter(|s| *s > 0)?))) else {
            return Ok(());
        };
        match self.http.open(url, &[], Some((size - 1, size - 1)), PATIENCE).await?.status {
            206 => Ok(()),
            403 => Err(Error::Unavailable(Unavailable::BotCheck, "YouTube gives only the beginning of this video".into())),
            status => Err(Error::Http(status)),
        }
    }

    /// The best stream of a broadcast alone, see `player::best_variant`.
    async fn best_variant(&self, playlist: &str) -> Option<String> {
        let answer = self.http.get(playlist, &[], PATIENCE).await.ok()?;
        player::best_variant(std::str::from_utf8(&answer.body).ok()?)
    }

    async fn browse(&self, id: &str, params: Option<&str>) -> Result<Value> {
        let mut body = json!({ "browseId": id });
        if let Some(params) = params {
            body["params"] = json!(params);
        }
        self.web("browse", body).await
    }

    async fn next_page(&self, endpoint: &str, token: &str) -> Result<Page> {
        Ok(items::page(&self.web(endpoint, json!({ "continuation": token })).await?))
    }

    async fn find(&self, query: &Search) -> Result<Page> {
        if let Some(token) = &query.page {
            return self.next_page("search", token).await;
        }
        self.set_region(&query.region);
        let answer = self.web("search", json!({ "query": query.text, "params": pages::search_filter(query) })).await?;
        Ok(items::page(&answer))
    }

    async fn details(&self, id: &str) -> Result<VideoItem> {
        check_id(id)?;
        let body = json!({ "videoId": id, "contentCheckOk": true, "racyCheckOk": true });
        let (player, next) = both(self.web("player", body.clone()), self.web("next", body)).await;
        pages::details(id, player, next)
    }

    /// From `YoutubeChannelTabExtractor`: a channel without the tab asked for
    /// answers with its home page.
    async fn tab(&self, id: &str, params: &str, title: &str) -> Result<Option<Value>> {
        check_id(id)?;
        let page = self.browse(id, Some(params)).await?;
        Ok(pages::shows_tab(&page, title).then_some(page))
    }

    async fn uploads(&self, id: &str, popular: bool, token: Option<&str>) -> Result<Page> {
        if let Some(token) = token {
            return self.next_page("browse", token).await;
        }
        let Some(page) = self.tab(id, pages::VIDEOS_TAB, "Videos").await? else {
            // A channel that YouTube made itself has only this playlist.
            return match id.strip_prefix("UC") {
                Some(rest) if !popular => self.list(&format!("UU{rest}"), None).await.or_else(|e| match e {
                    Error::Parse(_) | Error::Http(400 | 404) => Ok(Page::default()),
                    other => Err(other),
                }),
                _ => Ok(Page::default()),
            };
        };
        let mut list = match pages::popular_token(&page) {
            Some(token) if popular => self.next_page("browse", &token).await?,
            _ => items::page(&page["contents"]),
        };
        let owner = pages::channel(id, &page)?;
        for video in &mut list.videos {
            if video.channel_id.is_empty() {
                video.channel_id.clone_from(&owner.id);
                video.channel_title.clone_from(&owner.title);
                video.channel_avatar_url.clone_from(&owner.avatar_url);
            }
        }
        Ok(list)
    }

    /// The upright videos of one channel, newest first.
    async fn upright(&self, id: &str, token: Option<&str>) -> Result<Page> {
        if let Some(token) = token {
            return self.next_page("browse", token).await;
        }
        let Some(page) = self.tab(id, pages::VERTICAL_TAB, "Shorts").await? else { return Ok(Page::default()) };
        let mut list = items::page(&page["contents"]);
        let owner = pages::channel(id, &page)?;
        for video in &mut list.vertical {
            video.channel_id.clone_from(&owner.id);
            video.channel_title.clone_from(&owner.title);
            video.channel_avatar_url.clone_from(&owner.avatar_url);
        }
        Ok(list)
    }

    async fn talk(&self, id: &str, token: Option<&str>) -> Result<Comments> {
        if let Some(token) = token {
            return Ok(items::comments(&self.web("next", json!({ "continuation": token })).await?));
        }
        check_id(id)?;
        match items::comments_token(&self.web("next", json!({ "videoId": id })).await?) {
            Some(token) => Ok(items::comments(&self.web("next", json!({ "continuation": token })).await?)),
            None => Err(Error::Unsupported),
        }
    }

    async fn list(&self, id: &str, token: Option<&str>) -> Result<Page> {
        if let Some(token) = token {
            return self.next_page("browse", token).await;
        }
        check_id(id)?;
        let page = self.browse(&format!("VL{id}"), None).await?;
        pages::playlist(id, &page)?;
        Ok(items::page(&page["contents"]))
    }
}

/// An id becomes part of requests and folder names, as in `share_links.dart`.
fn check_id(id: &str) -> Result<()> {
    let plain = !id.is_empty() && id.len() <= 64 && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_');
    plain.then_some(()).ok_or_else(|| Error::BadRequest("not an id of YouTube".into()))
}

/// Waits for both at once.
async fn both<A, B>(a: impl std::future::Future<Output = A>, b: impl std::future::Future<Output = B>) -> (A, B) {
    let (mut a, mut b) = (std::pin::pin!(a), std::pin::pin!(b));
    let (mut x, mut y) = (None, None);
    std::future::poll_fn(|cx| {
        use std::task::Poll::{Pending, Ready};
        if x.is_none() {
            if let Ready(value) = a.as_mut().poll(cx) {
                x = Some(value);
            }
        }
        if y.is_none() {
            if let Ready(value) = b.as_mut().poll(cx) {
                y = Some(value);
            }
        }
        if x.is_some() && y.is_some() { Ready(()) } else { Pending }
    })
    .await;
    (x.unwrap(), y.unwrap())
}

impl Provider for YouTube {
    fn id(&self) -> &'static str {
        "youtube"
    }

    fn capabilities(&self) -> Capabilities {
        Capabilities { streams: true, live: true, search: true, channels: true, playlists: true, youtube_content: true }
    }

    fn resolve<'a>(&'a self, id: &'a str) -> BoxFuture<'a, StreamInfo> {
        Box::pin(self.streams(id))
    }
    fn search<'a>(&'a self, query: &'a Search) -> BoxFuture<'a, Page> {
        Box::pin(self.find(query))
    }
    fn video<'a>(&'a self, id: &'a str) -> BoxFuture<'a, VideoItem> {
        Box::pin(self.details(id))
    }
    fn channel<'a>(&'a self, id: &'a str) -> BoxFuture<'a, ChannelItem> {
        Box::pin(async move {
            // A handle such as `@MrBeast` leads to the channel's own id.
            if let Some(handle) = id.strip_prefix('@') {
                check_id(&handle.replace('.', "_"))?;
                let answer = self.web("navigation/resolve_url", json!({ "url": format!("https://www.youtube.com/@{handle}") })).await?;
                let found = answer["endpoint"]["browseEndpoint"]["browseId"].as_str().ok_or_else(|| Error::Parse("no such channel".into()))?;
                return pages::channel(found, &self.browse(found, None).await?);
            }
            check_id(id)?;
            pages::channel(id, &self.browse(id, None).await?)
        })
    }
    fn channel_videos<'a>(&'a self, id: &'a str, popular: bool, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(self.uploads(id, popular, page))
    }
    fn channel_vertical<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(self.upright(id, page))
    }
    fn comments<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Comments> {
        Box::pin(self.talk(id, page))
    }
    fn channel_playlists<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(async move {
            if let Some(token) = page {
                return self.next_page("browse", token).await;
            }
            Ok(self.tab(id, pages::PLAYLISTS_TAB, "Playlists").await?.map_or_else(Page::default, |page| items::page(&page["contents"])))
        })
    }
    fn playlist<'a>(&'a self, id: &'a str) -> BoxFuture<'a, PlaylistItem> {
        Box::pin(async move {
            check_id(id)?;
            pages::playlist(id, &self.browse(&format!("VL{id}"), None).await?)
        })
    }
    fn playlist_videos<'a>(&'a self, id: &'a str, page: Option<&'a str>) -> BoxFuture<'a, Page> {
        Box::pin(self.list(id, page))
    }
}
