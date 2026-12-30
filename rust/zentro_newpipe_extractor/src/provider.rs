use std::future::Future;
use std::pin::Pin;

use serde::Serialize;

use crate::error::{Error, Result};
use crate::model::{ChannelItem, Comments, Page, PlaylistItem, Search, StreamInfo, VideoItem};

pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = Result<T>> + Send + 'a>>;

/// What a provider can do; the rest answers [`Error::Unsupported`].
#[derive(Debug, Clone, Copy, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Capabilities {
    pub streams: bool,
    pub live: bool,
    pub search: bool,
    pub channels: bool,
    pub playlists: bool,
    /// Whether it shows the videos of YouTube, under YouTube's own ids. Only
    /// providers with this may stand in for each other.
    pub youtube_content: bool,
}

fn unsupported<'a, T: Send + 'a>() -> BoxFuture<'a, T> {
    Box::pin(std::future::ready(Err(Error::Unsupported)))
}

/// One video platform, or one way to it. Another platform joins Zentro by
/// implementing this. Dropping a future cancels its requests.
pub trait Provider: Send + Sync {
    fn id(&self) -> &'static str;
    fn capabilities(&self) -> Capabilities;

    fn resolve<'a>(&'a self, _id: &'a str) -> BoxFuture<'a, StreamInfo> {
        unsupported()
    }
    fn search<'a>(&'a self, _query: &'a Search) -> BoxFuture<'a, Page> {
        unsupported()
    }
    fn video<'a>(&'a self, _id: &'a str) -> BoxFuture<'a, VideoItem> {
        unsupported()
    }
    fn channel<'a>(&'a self, _id: &'a str) -> BoxFuture<'a, ChannelItem> {
        unsupported()
    }
    fn channel_videos<'a>(&'a self, _id: &'a str, _popular: bool, _page: Option<&'a str>) -> BoxFuture<'a, Page> {
        unsupported()
    }
    fn channel_vertical<'a>(&'a self, _id: &'a str, _page: Option<&'a str>) -> BoxFuture<'a, Page> {
        unsupported()
    }
    /// [`Error::Unsupported`] where a video has none.
    fn comments<'a>(&'a self, _id: &'a str, _page: Option<&'a str>) -> BoxFuture<'a, Comments> {
        unsupported()
    }
    fn channel_playlists<'a>(&'a self, _id: &'a str, _page: Option<&'a str>) -> BoxFuture<'a, Page> {
        unsupported()
    }
    fn playlist<'a>(&'a self, _id: &'a str) -> BoxFuture<'a, PlaylistItem> {
        unsupported()
    }
    fn playlist_videos<'a>(&'a self, _id: &'a str, _page: Option<&'a str>) -> BoxFuture<'a, Page> {
        unsupported()
    }
}
