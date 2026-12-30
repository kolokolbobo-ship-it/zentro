//! Reads the lists of YouTube's pages. After `YoutubeSearchExtractor`,
//! `YoutubeStreamInfoItemExtractor`, `YoutubeStreamInfoItemLockupExtractor`,
//! `YoutubeChannelInfoItemExtractor`, `YoutubeMixOrPlaylistLockupInfoItemExtractor`
//! and `YoutubePlaylistInfoItemExtractor` of NewPipe Extractor.

use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::Value;

use crate::text::{ago, clock, count, number, text};
use crate::model::{ChannelItem, CommentItem, Comments, Page, PlaylistItem, VideoItem};

/// Every item inside [`value`], in the order of the page. YouTube wraps the same
/// items in ever new boxes, so they are looked for instead of expected.
pub fn page(value: &Value) -> Page {
    let mut found = Page::default();
    walk(value, &mut found, &mut 0, 0);
    found
}

fn total(page: &Page) -> usize {
    page.videos.len() + page.vertical.len() + page.channels.len() + page.playlists.len()
}

/// [`marked`] is how many items there were when the mark was found. A playlist
/// has a second mark right after the first, which leads to suggestions.
fn walk(value: &Value, found: &mut Page, marked: &mut usize, depth: usize) {
    if depth > 60 {
        return;
    }
    match value {
        Value::Array(list) => {
            let before = total(found);
            for entry in list {
                // Belongs to the list it closes, not to another one on the page.
                match continuation(entry) {
                    Some(token) if total(found) > before => {
                        if total(found) > *marked {
                            *marked = total(found);
                            found.next = Some(token);
                        }
                    }
                    _ => walk(entry, found, marked, depth + 1),
                }
            }
        }
        Value::Object(fields) => {
            for (name, inner) in fields {
                match name.as_str() {
                    "videoRenderer" | "gridVideoRenderer" | "compactVideoRenderer" | "playlistVideoRenderer" => found.videos.extend(video(inner)),
                    "channelRenderer" | "gridChannelRenderer" => found.channels.extend(channel(inner)),
                    "playlistRenderer" | "gridPlaylistRenderer" => found.playlists.extend(playlist(inner)),
                    "lockupViewModel" => lockup(inner, found),
                    "shortsLockupViewModel" => found.vertical.extend(vertical(inner)),
                    _ => walk(inner, found, marked, depth + 1),
                }
            }
        }
        _ => {}
    }
}

fn continuation(entry: &Value) -> Option<String> {
    let new = &entry["continuationItemViewModel"]["continuationCommand"]["innertubeCommand"]["continuationCommand"]["token"];
    let endpoint = &entry["continuationItemRenderer"]["continuationEndpoint"];
    let nested = endpoint["commandExecutorCommand"]["commands"].as_array().into_iter().flatten().find_map(|c| c["continuationCommand"]["token"].as_str());
    new.as_str().or_else(|| endpoint["continuationCommand"]["token"].as_str()).or(nested).map(str::to_owned)
}

/// The largest picture; YouTube leaves `https:` out of some addresses.
pub fn picture(list: &Value) -> String {
    let best = list.as_array().into_iter().flatten().max_by_key(|image| image["width"].as_u64().unwrap_or(0));
    let url = best.and_then(|image| image["url"].as_str()).unwrap_or("");
    if url.starts_with("//") { format!("https:{url}") } else { url.to_owned() }
}

pub fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64)
}

/// The name and the id of the channel that a line of text leads to.
fn owner(value: &Value) -> Option<(String, String)> {
    let run = value["runs"].as_array()?.first()?;
    let id = run["navigationEndpoint"]["browseEndpoint"]["browseId"].as_str()?;
    Some((id.to_owned(), run["text"].as_str().unwrap_or_default().to_owned()))
}

fn video(item: &Value) -> Option<VideoItem> {
    let id = item["videoId"].as_str()?;
    if item["isPlayable"].as_bool() == Some(false) {
        return None;
    }
    let (channel_id, channel_title) = [&item["ownerText"], &item["longBylineText"], &item["shortBylineText"]].into_iter().find_map(owner).unwrap_or_default();
    let overlays = || item["thumbnailOverlays"].as_array().into_iter().flatten().map(|o| &o["thumbnailOverlayTimeStatusRenderer"]);
    let is_live = overlays().any(|o| o["style"].as_str() == Some("LIVE"))
        || item["badges"].as_array().into_iter().flatten().any(|b| b["metadataBadgeRenderer"]["style"].as_str() == Some("BADGE_STYLE_TYPE_LIVE_NOW"));
    let length = number(&item["lengthSeconds"])
        .or_else(|| clock(&text(&item["lengthText"])))
        .or_else(|| overlays().find_map(|o| clock(&text(&o["text"]))));
    let mut info = item["videoInfo"]["runs"].as_array().into_iter().flatten().filter_map(|run| run["text"].as_str());
    Some(VideoItem {
        id: id.to_owned(),
        title: text(&item["title"]),
        description: item["detailedMetadataSnippets"][0].get("snippetText").map(text).unwrap_or_default(),
        channel_id,
        channel_title,
        channel_avatar_url: picture(&item["channelThumbnailSupportedRenderers"]["channelThumbnailWithLinkRenderer"]["thumbnail"]["thumbnails"]),
        thumbnail_url: picture(&item["thumbnail"]["thumbnails"]),
        duration_seconds: length.unwrap_or(0),
        view_count: count(&text(&item["viewCountText"])).or_else(|| info.clone().find(|t| t.contains("view")).and_then(count)),
        published_at: ago(&text(&item["publishedTimeText"])).or_else(|| info.find_map(ago)).map(|s| now() - s),
        is_live,
        ..VideoItem::default()
    })
}

/// YouTube says neither whose it is nor how long.
fn vertical(item: &Value) -> Option<VideoItem> {
    let watch = &item["onTap"]["innertubeCommand"]["reelWatchEndpoint"];
    let id = watch["videoId"].as_str()?;
    let lines = &item["overlayMetadata"];
    let second = parts_of(&lines["secondRow"]).map(|part| text(&part["text"])).chain([text(&lines["secondaryText"])]).collect::<Vec<_>>().join(" · ");
    let title = text(&lines["primaryText"]);
    let mut thumbnail_url = picture(&watch["thumbnail"]["thumbnails"]);
    if thumbnail_url.is_empty() {
        thumbnail_url = format!("https://i.ytimg.com/vi/{id}/oar2.jpg");
    }
    (!title.is_empty()).then(|| VideoItem {
        id: id.to_owned(),
        title,
        thumbnail_url,
        view_count: second.split('·').find(|t| t.contains("view")).and_then(count),
        published_at: second.split('·').find_map(ago).map(|s| now() - s),
        ..VideoItem::default()
    })
}

fn parts_of(row: &Value) -> impl Iterator<Item = &Value> {
    row["metadataParts"].as_array().into_iter().flatten()
}

/// The mark that asks for the comments on the page of a video. Absent where
/// they are turned off.
pub fn comments_token(page: &Value) -> Option<String> {
    let blocks = page["contents"]["twoColumnWatchNextResults"]["results"]["results"]["contents"].as_array()?;
    let block = blocks.iter().map(|b| &b["itemSectionRenderer"]).find(|b| b["sectionIdentifier"].as_str() == Some("comment-item-section"))?;
    block["contents"].as_array()?.iter().find_map(continuation)
}

/// The texts come apart from the list, in the order of the list.
pub fn comments(answer: &Value) -> Comments {
    let changes = answer["frameworkUpdates"]["entityBatchUpdate"]["mutations"].as_array();
    let comments = changes.into_iter().flatten().filter_map(|change| {
        let one = &change["payload"]["commentEntityPayload"];
        let properties = &one["properties"];
        // One can be nothing but a picture.
        let content = properties["content"]["content"].as_str().filter(|s| !s.trim().is_empty())?;
        Some(CommentItem {
            id: properties["commentId"].as_str()?.to_owned(),
            text: content.to_owned(),
            author: one["author"]["displayName"].as_str().unwrap_or_default().to_owned(),
            author_avatar_url: one["author"]["avatarThumbnailUrl"].as_str().unwrap_or_default().to_owned(),
            likes: one["toolbar"]["likeCountNotliked"].as_str().and_then(count),
            published_at: properties["publishedTime"].as_str().and_then(ago).map(|s| now() - s),
        })
    });
    let received = answer["onResponseReceivedEndpoints"].as_array().into_iter().flatten();
    // The last entry of the list itself; the replies have marks of their own.
    let next = received
        .flat_map(|r| [&r["reloadContinuationItemsCommand"], &r["appendContinuationItemsAction"]])
        .filter_map(|r| r["continuationItems"].as_array()?.last().and_then(continuation))
        .last();
    Comments { comments: comments.collect(), next }
}

fn channel(item: &Value) -> Option<ChannelItem> {
    let id = item["channelId"].as_str()?;
    // YouTube has the subscribers in the field for videos, and the handle in
    // the field for subscribers.
    let lines = [text(&item["subscriberCountText"]), text(&item["videoCountText"])];
    let find = |part: &str| lines.iter().find(|line| line.contains(part)).and_then(|line| count(line));
    Some(ChannelItem {
        id: id.to_owned(),
        title: text(&item["title"]),
        description: text(&item["descriptionSnippet"]),
        avatar_url: picture(&item["thumbnail"]["thumbnails"]),
        subscriber_count: find("subscriber"),
        video_count: find("video"),
        custom_url: lines.iter().find(|line| line.starts_with('@')).cloned(),
        ..ChannelItem::default()
    })
}

fn playlist(item: &Value) -> Option<PlaylistItem> {
    let id = item["playlistId"].as_str()?;
    let (channel_id, channel_title) = [&item["longBylineText"], &item["shortBylineText"]].into_iter().find_map(owner).unwrap_or_default();
    let mut thumbnail_url = picture(&item["thumbnails"][0]["thumbnails"]);
    if thumbnail_url.is_empty() {
        thumbnail_url = picture(&item["thumbnail"]["thumbnails"]);
    }
    Some(PlaylistItem {
        id: id.to_owned(),
        title: text(&item["title"]),
        channel_id,
        channel_title,
        thumbnail_url,
        item_count: number(&item["videoCount"]).or_else(|| count(&text(&item["videoCountText"]))),
        ..PlaylistItem::default()
    })
}

/// The parts of the lines under a lockup, or under the head of a page.
pub fn parts(metadata: &Value) -> impl Iterator<Item = &Value> {
    let rows = metadata["contentMetadataViewModel"]["metadataRows"].as_array().into_iter().flatten();
    rows.flat_map(|row| row["metadataParts"].as_array().into_iter().flatten())
}

/// The channel that a part leads to, whether it is a link or a stack of faces.
pub fn part_owner(part: &Value) -> Option<(String, String)> {
    let text = if part["text"].is_object() { &part["text"] } else { &part["avatarStack"]["avatarStackViewModel"]["text"] };
    let id = text["commandRuns"][0]["onTap"]["innertubeCommand"]["browseEndpoint"]["browseId"].as_str()?;
    let name = text["content"].as_str().unwrap_or("").trim();
    id.starts_with("UC").then(|| (id.to_owned(), name.strip_prefix("by ").unwrap_or(name).to_owned()))
}

/// The short texts on the picture, such as `23:06`, `LIVE` or `198 videos`.
fn badges(value: &Value, found: &mut Vec<String>) {
    match value {
        Value::Array(list) => list.iter().for_each(|entry| badges(entry, found)),
        Value::Object(fields) => {
            for (name, inner) in fields {
                match name.as_str() {
                    "thumbnailBadgeViewModel" => found.extend(inner["text"].as_str().map(str::to_owned)),
                    "thumbnailHoverOverlayToggleActionsViewModel" => {}
                    _ => badges(inner, found),
                }
            }
        }
        _ => {}
    }
}

fn lockup(item: &Value, found: &mut Page) {
    let Some(id) = item["contentId"].as_str() else { return };
    let metadata = &item["metadata"]["lockupMetadataViewModel"];
    let title = text(&metadata["title"]);
    let image = &item["contentImage"];
    let mut marks = Vec::new();
    badges(image, &mut marks);
    let (channel_id, channel_title) = parts(&metadata["metadata"]).find_map(part_owner).unwrap_or_default();
    match item["contentType"].as_str().unwrap_or("") {
        "LOCKUP_CONTENT_TYPE_VIDEO" => {
            let lines: Vec<String> = parts(&metadata["metadata"]).map(|part| text(&part["text"])).collect();
            let is_live = marks.iter().any(|mark| mark.eq_ignore_ascii_case("live"));
            found.videos.push(VideoItem {
                id: id.to_owned(),
                title,
                channel_id,
                channel_title,
                channel_avatar_url: picture(&metadata["image"]["decoratedAvatarViewModel"]["avatar"]["avatarViewModel"]["image"]["sources"]),
                thumbnail_url: picture(&image["thumbnailViewModel"]["image"]["sources"]),
                duration_seconds: marks.iter().find_map(|mark| clock(mark)).unwrap_or(0),
                view_count: lines.iter().find(|l| l.contains(" view") || l.contains(" watching")).and_then(|l| count(l)),
                published_at: lines.iter().find_map(|l| ago(l)).map(|s| now() - s),
                is_live,
                ..VideoItem::default()
            });
        }
        "LOCKUP_CONTENT_TYPE_PLAYLIST" | "LOCKUP_CONTENT_TYPE_PODCAST" => {
            let cover = &image["collectionThumbnailViewModel"]["primaryThumbnail"]["thumbnailViewModel"]["image"]["sources"];
            found.playlists.push(PlaylistItem {
                id: id.to_owned(),
                title,
                channel_id,
                channel_title,
                thumbnail_url: picture(cover),
                item_count: marks.iter().find(|m| m.contains("video") || m.contains("episode")).and_then(|m| count(m)),
                ..PlaylistItem::default()
            });
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn the_mark_of_the_next_page_belongs_to_the_list_with_items() {
        let mark = |token: &str| json!({ "continuationItemRenderer": { "continuationEndpoint": { "continuationCommand": { "token": token } } } });
        let answer = json!({ "header": [mark("comments")], "list": [{ "box": { "contents": [{ "videoRenderer": { "videoId": "a", "title": { "simpleText": "A" } } }] } }, mark("more")] });
        let page = page(&answer);
        assert_eq!((page.videos.len(), page.next.as_deref()), (1, Some("more")));
    }

    #[test]
    fn the_first_of_two_marks_after_a_playlist_counts() {
        let mark = |token: &str| json!({ "continuationItemViewModel": { "continuationCommand": { "innertubeCommand": { "continuationCommand": { "token": token } } } } });
        let answer = json!([{ "contents": [{ "videoRenderer": { "videoId": "a" } }, mark("rest")] }, mark("suggestions")]);
        assert_eq!(page(&answer).next.as_deref(), Some("rest"));
    }

    #[test]
    fn upright_videos_are_kept_apart() {
        let answer = json!([{ "shortsLockupViewModel": {
            "onTap": { "innertubeCommand": { "reelWatchEndpoint": { "videoId": "v", "thumbnail": { "thumbnails": [{ "url": "https://i/v.jpg", "width": 1080 }] } } } },
            "overlayMetadata": { "primaryText": { "content": "Up" }, "secondRow": { "metadataParts": [{ "text": { "content": "147K views · 1d ago" } }] } }
        } }, { "videoRenderer": { "videoId": "a" } }]);
        let page = page(&answer);
        assert_eq!((page.videos.len(), page.vertical.len()), (1, 1));
        let video = &page.vertical[0];
        assert_eq!((video.title.as_str(), video.view_count, video.thumbnail_url.as_str()), ("Up", Some(147_000), "https://i/v.jpg"));
    }

    #[test]
    fn comments_have_their_text_and_the_mark_of_the_list() {
        let mark = |token: &str| json!({ "continuationItemRenderer": { "continuationEndpoint": { "continuationCommand": { "token": token } } } });
        let answer = json!({
            "onResponseReceivedEndpoints": [{ "reloadContinuationItemsCommand": { "continuationItems": [{ "commentThreadRenderer": { "replies": [mark("replies")] } }, mark("more")] } }],
            "frameworkUpdates": { "entityBatchUpdate": { "mutations": [{ "payload": {} }, { "payload": { "commentEntityPayload": {
                "properties": { "commentId": "c", "content": { "content": "Hi" }, "publishedTime": "2 days ago" },
                "author": { "displayName": "@a" }, "toolbar": { "likeCountNotliked": "2.8K" }
            } } }] } }
        });
        let page = comments(&answer);
        assert_eq!((page.comments.len(), page.next.as_deref()), (1, Some("more")));
        assert_eq!((page.comments[0].text.as_str(), page.comments[0].likes), ("Hi", Some(2800)));
        assert!(comments(&json!({})).comments.is_empty());
    }

    #[test]
    fn a_deep_answer_does_not_exhaust_the_stack() {
        let mut value = json!({ "videoRenderer": { "videoId": "deep" } });
        for _ in 0..100 {
            value = json!([value]);
        }
        assert!(page(&value).videos.is_empty());
    }
}
