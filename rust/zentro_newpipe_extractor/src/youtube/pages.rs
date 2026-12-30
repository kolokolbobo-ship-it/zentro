//! The heads of YouTube's pages and the marks that ask for them. After
//! `YoutubeSearchQueryHandlerFactory`, `YoutubeChannelHelper`,
//! `YoutubeChannelExtractor`, `YoutubePlaylistExtractor` and
//! `YoutubeStreamExtractor` of NewPipe Extractor.

use serde_json::Value;

use super::items::{part_owner, parts, picture};
use crate::text::{count, date, number, text};
use crate::error::{Error, Result};
use crate::model::{ChannelItem, PlaylistItem, Search, SearchDate, SearchDuration, SearchKind, SearchSort, VideoItem};

pub const VIDEOS_TAB: &str = "EgZ2aWRlb3PyBgQKAjoA";
pub const PLAYLISTS_TAB: &str = "EglwbGF5bGlzdHPyBgQKAkIA";
pub const VERTICAL_TAB: &str = "EgZzaG9ydHPyBgUKA5oBAA%3D%3D";

/// The `params` of a search: a protobuf message with the order in field 1 and
/// the filters (date, kind, duration) in field 2, in URL-safe base64.
pub fn search_filter(query: &Search) -> String {
    let mut filters = Vec::new();
    let mut put = |field: u8, value: u8| {
        if value != 0 {
            filters.extend([field << 3, value]);
        }
    };
    let videos = query.kind == SearchKind::Videos;
    put(1, if videos { query.date as u8 } else { 0 });
    put(2, match query.kind {
        SearchKind::Videos => 1,
        SearchKind::Channels => 2,
        SearchKind::Playlists => 3,
        SearchKind::Vertical => 9,
    });
    put(3, match query.duration {
        SearchDuration::Short if videos => 1,
        SearchDuration::Long if videos => 2,
        SearchDuration::Medium if videos => 3,
        _ => 0,
    });
    let mut message = Vec::new();
    let sort = match query.sort {
        SearchSort::Relevance => 0,
        SearchSort::Rating => 1,
        SearchSort::Date => 2,
        SearchSort::Views => 3,
    };
    if sort != 0 {
        message.extend([1 << 3, sort]);
    }
    message.extend([2 << 3 | 2, filters.len() as u8]);
    message.extend(filters);
    // `=` has a meaning in an address, so it is written as `%3D`.
    let padding = "%3D".repeat((3 - message.len() % 3) % 3);
    crate::base64::encode(&message) + &padding
}

const _: () = assert!(SearchDate::Hour as u8 == 1 && SearchDate::Year as u8 == 5);

fn tabs(page: &Value) -> impl Iterator<Item = &Value> {
    page["contents"]["twoColumnBrowseResultsRenderer"]["tabs"].as_array().into_iter().flatten().map(|tab| &tab["tabRenderer"])
}

pub fn shows_tab(page: &Value, title: &str) -> bool {
    tabs(page).any(|tab| tab["selected"].as_bool() == Some(true) && tab["title"].as_str() == Some(title))
}

/// The button above a channel's videos that puts the most watched first.
pub fn popular_token(page: &Value) -> Option<String> {
    let tab = tabs(page).find(|tab| tab["selected"].as_bool() == Some(true))?;
    let chips = &tab["content"]["richGridRenderer"]["header"]["chipBarViewModel"]["chips"];
    let chip = chips.as_array()?.iter().map(|c| &c["chipViewModel"]).find(|c| c["text"].as_str() == Some("Popular"))?;
    chip["tapCommand"]["innertubeCommand"]["continuationCommand"]["token"].as_str().map(str::to_owned)
}

/// What YouTube says instead of the page.
fn alert(page: &Value) -> Error {
    let said = page["alerts"][0]["alertRenderer"].get("text").map(text).unwrap_or_default();
    Error::Parse(if said.is_empty() { "the page is empty".into() } else { said })
}

pub fn channel(id: &str, page: &Value) -> Result<ChannelItem> {
    let data = &page["metadata"]["channelMetadataRenderer"];
    let head = &page["header"]["pageHeaderRenderer"]["content"]["pageHeaderViewModel"];
    let title = data["title"].as_str().or_else(|| page["header"]["pageHeaderRenderer"]["pageTitle"].as_str()).unwrap_or("");
    if title.is_empty() {
        return Err(alert(page));
    }
    let lines: Vec<String> = parts(&head["metadata"]).map(|part| text(&part["text"])).collect();
    let find = |word: &str| lines.iter().find(|line| line.contains(word)).and_then(|line| count(line));
    let mut avatar_url = picture(&data["avatar"]["thumbnails"]);
    if avatar_url.is_empty() {
        avatar_url = picture(&head["image"]["decoratedAvatarViewModel"]["avatar"]["avatarViewModel"]["image"]["sources"]);
    }
    Ok(ChannelItem {
        id: data["externalId"].as_str().unwrap_or(id).to_owned(),
        title: title.to_owned(),
        description: data["description"].as_str().unwrap_or_default().to_owned(),
        avatar_url,
        banner_url: picture(&head["banner"]["imageBannerViewModel"]["image"]["sources"]),
        subscriber_count: find("subscriber"),
        video_count: find("video"),
        custom_url: lines.iter().find(|line| line.starts_with('@')).cloned(),
    })
}

pub fn playlist(id: &str, page: &Value) -> Result<PlaylistItem> {
    let data = &page["metadata"]["playlistMetadataRenderer"];
    let head = &page["header"]["pageHeaderRenderer"]["content"]["pageHeaderViewModel"];
    let side = &page["sidebar"]["playlistSidebarRenderer"]["items"];
    let first = &side[0]["playlistSidebarPrimaryInfoRenderer"];
    let title = data["title"].as_str().or_else(|| page["header"]["pageHeaderRenderer"]["pageTitle"].as_str()).unwrap_or("");
    if title.is_empty() {
        return Err(alert(page));
    }
    let (channel_id, channel_title) = parts(&head["metadata"]).find_map(part_owner).unwrap_or_default();
    let stats = first["stats"].as_array().into_iter().flatten().map(text);
    let lines = parts(&head["metadata"]).map(|part| text(&part["text"]));
    Ok(PlaylistItem {
        id: id.to_owned(),
        title: title.to_owned(),
        description: data["description"].as_str().unwrap_or_default().to_owned(),
        channel_id,
        channel_title,
        thumbnail_url: picture(&first["thumbnailRenderer"]["playlistVideoThumbnailRenderer"]["thumbnail"]["thumbnails"]),
        item_count: stats.chain(lines).find(|line| line.contains("video") || line.contains("episode")).and_then(|line| count(&line)),
    })
}

/// Brings together the two answers about a video. Either may be missing: the
/// one of the player also fails for videos that can be watched.
pub fn details(id: &str, player: Result<Value>, next: Result<Value>) -> Result<VideoItem> {
    let (player, trouble) = match player {
        Ok(value) => (value, None),
        Err(error) => (Value::Null, Some(error)),
    };
    let next = next.unwrap_or(Value::Null);
    let facts = &player["videoDetails"];
    let more = &player["microformat"]["playerMicroformatRenderer"];
    let blocks = next["contents"]["twoColumnWatchNextResults"]["results"]["results"]["contents"].as_array();
    let block = |name: &str| blocks.into_iter().flatten().map(|b| &b[name]).find(|b| b.is_object()).unwrap_or(&Value::Null);
    let primary = block("videoPrimaryInfoRenderer");
    let secondary = block("videoSecondaryInfoRenderer");
    let person = &secondary["owner"]["videoOwnerRenderer"];

    let title = facts["title"].as_str().map(str::to_owned).unwrap_or_else(|| text(&primary["title"]));
    if title.is_empty() {
        let reason = &player["playabilityStatus"]["reason"];
        return Err(trouble.unwrap_or_else(|| Error::Unavailable(crate::Unavailable::Other, reason.as_str().unwrap_or("This video is unavailable").to_owned())));
    }
    let owner_id = &person["navigationEndpoint"]["browseEndpoint"]["browseId"];
    let or = |a: &Value, b: String| a.as_str().filter(|s| !s.is_empty()).map_or(b, str::to_owned);
    let mut thumbnail_url = picture(&facts["thumbnail"]["thumbnails"]);
    if thumbnail_url.is_empty() {
        thumbnail_url = format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg");
    }
    Ok(VideoItem {
        id: id.to_owned(),
        title,
        description: or(&facts["shortDescription"], text(&secondary["attributedDescription"])),
        channel_id: or(&facts["channelId"], or(owner_id, String::new())),
        channel_title: or(&facts["author"], text(&person["title"])),
        channel_avatar_url: picture(&person["thumbnail"]["thumbnails"]),
        thumbnail_url,
        duration_seconds: number(&facts["lengthSeconds"]).unwrap_or(0),
        view_count: number(&facts["viewCount"]).or_else(|| count(&text(&primary["viewCount"]["videoViewCountRenderer"]["viewCount"]))),
        like_count: number(&more["likeCount"]).or_else(|| likes(primary)),
        published_at: more["publishDate"].as_str().and_then(date),
        category: more["category"].as_str().map(str::to_owned),
        tags: facts["keywords"].as_array().into_iter().flatten().filter_map(|t| t.as_str().map(str::to_owned)).collect(),
        is_live: facts["isLive"].as_bool() == Some(true),
    })
}

/// From the words for screen readers: `like this video along with 1,234 other people`.
fn likes(value: &Value) -> Option<u64> {
    match value {
        Value::Array(list) => list.iter().find_map(likes),
        Value::Object(fields) => fields.iter().find_map(|(name, inner)| match inner.as_str() {
            Some(said) if name == "accessibilityText" => said.split_once("along with ").and_then(|(_, rest)| count(rest)),
            _ => likes(inner),
        }),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filters_are_written_like_youtube_does() {
        let with = |kind, sort, date, duration| search_filter(&Search { kind, sort, date, duration, ..Search::default() });
        assert_eq!(with(SearchKind::Videos, SearchSort::Relevance, SearchDate::Any, SearchDuration::Any), "EgIQAQ%3D%3D");
        assert_eq!(with(SearchKind::Channels, SearchSort::Relevance, SearchDate::Year, SearchDuration::Long), "EgIQAg%3D%3D");
        assert_eq!(with(SearchKind::Playlists, SearchSort::Relevance, SearchDate::Any, SearchDuration::Any), "EgIQAw%3D%3D");
        assert_eq!(with(SearchKind::Vertical, SearchSort::Relevance, SearchDate::Any, SearchDuration::Any), "EgIQCQ%3D%3D");
        // Sorted by date, this week, longer than 20 minutes.
        assert_eq!(with(SearchKind::Videos, SearchSort::Date, SearchDate::Week, SearchDuration::Long), "CAISBggDEAEYAg%3D%3D");
    }
}
