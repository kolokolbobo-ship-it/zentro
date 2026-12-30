//! What every platform is brought to. The names are those of Zentro's own
//! models in `lib/playback/playback_models.dart` and `lib/data/youtube/models.dart`.

use serde::Serialize;

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamInfo {
    pub source: &'static str,
    pub video_id: String,
    pub title: String,
    pub duration_ms: u64,
    pub is_live: bool,
    /// The playlist of a broadcast.
    pub hls_url: Option<String>,
    /// The broadcast has its sound, and maybe subtitles, in playlists of their own.
    #[serde(skip)]
    pub sound_apart: bool,
    pub video: Vec<VideoStream>,
    pub audio: Vec<AudioStream>,
    pub subtitles: Vec<Subtitle>,
    /// Which of the platform's own apps, or which server, gave the answer.
    pub client: String,
    pub expires_in_seconds: Option<u64>,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VideoStream {
    pub url: String,
    pub container: String,
    pub codec: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub bitrate: u64,
    pub has_audio: bool,
    #[serde(flatten)]
    pub file: FileLayout,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioStream {
    pub url: String,
    pub container: String,
    pub codec: String,
    pub bitrate: u64,
    /// As the platform names it, such as `en-US.4`. Absent where there is one.
    pub track_id: Option<String>,
    pub language: Option<String>,
    pub label: String,
    pub kind: AudioKind,
    pub is_default: bool,
    #[serde(flatten)]
    pub file: FileLayout,
}

/// Where things are in a file, so that its beginning can be loaded exactly.
#[derive(Debug, Clone, Copy, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileLayout {
    pub size: Option<u64>,
    /// The last byte of the header with the list of segments.
    pub index_end: Option<u64>,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum AudioKind {
    #[default]
    Unknown,
    Original,
    Dubbed,
    Descriptive,
    Secondary,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Subtitle {
    pub url: String,
    pub language: String,
    pub label: String,
    pub is_auto_generated: bool,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct VideoItem {
    pub id: String,
    pub title: String,
    pub description: String,
    pub channel_id: String,
    pub channel_title: String,
    pub channel_avatar_url: String,
    pub thumbnail_url: String,
    pub duration_seconds: u64,
    pub view_count: Option<u64>,
    pub like_count: Option<u64>,
    /// Seconds since 1970.
    pub published_at: Option<i64>,
    pub category: Option<String>,
    pub tags: Vec<String>,
    pub is_live: bool,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ChannelItem {
    pub id: String,
    pub title: String,
    pub description: String,
    pub avatar_url: String,
    pub banner_url: String,
    pub subscriber_count: Option<u64>,
    pub video_count: Option<u64>,
    pub custom_url: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaylistItem {
    pub id: String,
    pub title: String,
    pub description: String,
    pub channel_id: String,
    pub channel_title: String,
    pub thumbnail_url: String,
    pub item_count: Option<u64>,
}

#[derive(Debug, Clone, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CommentItem {
    pub id: String,
    pub text: String,
    pub author: String,
    pub author_avatar_url: String,
    /// As the platform writes it, such as `2.8K`.
    pub likes: Option<u64>,
    pub published_at: Option<i64>,
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct Comments {
    pub comments: Vec<CommentItem>,
    pub next: Option<String>,
}

/// One page of a list; [`next`] asks for the one after it.
#[derive(Debug, Clone, Default, Serialize)]
pub struct Page {
    pub videos: Vec<VideoItem>,
    /// Upright videos of up to three minutes. Never among the others.
    pub vertical: Vec<VideoItem>,
    pub channels: Vec<ChannelItem>,
    pub playlists: Vec<PlaylistItem>,
    pub next: Option<String>,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchKind {
    #[default]
    Videos,
    Channels,
    Playlists,
    /// Upright videos of up to three minutes.
    Vertical,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchSort {
    #[default]
    Relevance,
    Date,
    Views,
    Rating,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchDate {
    #[default]
    Any,
    Hour,
    Today,
    Week,
    Month,
    Year,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SearchDuration {
    #[default]
    Any,
    Short,
    Medium,
    Long,
}

#[derive(Debug, Clone, Default)]
pub struct Search {
    pub text: String,
    pub kind: SearchKind,
    pub sort: SearchSort,
    pub date: SearchDate,
    pub duration: SearchDuration,
    /// Two letters, such as `US`.
    pub region: String,
    pub page: Option<String>,
}
