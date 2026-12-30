//! Against YouTube itself, so they need the network and are not run by
//! default: `cargo test --test live -- --ignored`.

use std::time::{Duration, Instant};

use http_body_util::BodyExt;
use zentro_newpipe_extractor::model::*;
use zentro_newpipe_extractor::youtube::{clients::FOR_STREAMS, YouTube};
use zentro_newpipe_extractor::{Error, HttpClient, Provider, Unavailable};

const BUNNY: &str = "aqz-KE-bpKQ";
/// Has 25 voice-overs.
const DUBBED: &str = "0e3GPea1Tyg";
const BEAST: &str = "UCX6OQ3DkcsbYNE6H8uQQuVA";
const BLENDER: &str = "UCSMOQeBJ2RAnuFungnQOxLg";
const MUSIC: &str = "PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI";

fn youtube() -> (HttpClient, YouTube) {
    let http = HttpClient::new().unwrap();
    (http.clone(), YouTube::new(http))
}

async fn loads(http: &HttpClient, url: &str, from: u64, to: u64) {
    let opened = http.open(url, &[], Some((from, to)), Duration::from_secs(8)).await.unwrap();
    assert_eq!(opened.status, 206, "{from}-{to} {:?}\n{url}", opened.headers);
    assert_eq!(opened.body.collect().await.unwrap().to_bytes().len() as u64, to - from + 1);
}

#[tokio::test]
#[ignore = "network"]
async fn every_client_gives_streams() {
    let (http, youtube) = youtube();
    for client in FOR_STREAMS {
        // Only the first client gets whole files, see `check_whole`.
        let info = match youtube.streams_as(client, "jNQXAC9IVRw").await {
            Err(Error::Unavailable(Unavailable::BotCheck, _)) => continue,
            other => other.unwrap_or_else(|e| panic!("{}: {e}", client.name)),
        };
        println!("{}: {} pictures, {} sounds", client.name, info.video.len(), info.audio.len());
        loads(&http, &info.video[0].url, 0, 1023).await;
        loads(&http, &info.audio[0].url, 1000, 1999).await;
    }
}

/// Each round is a new visitor: about every fourth would get cut files.
#[tokio::test]
#[ignore = "network"]
async fn every_part_of_a_file_loads() {
    for id in [BUNNY, "dQw4w9WgXcQ", DUBBED, BUNNY, "dQw4w9WgXcQ", DUBBED, BUNNY, "dQw4w9WgXcQ"] {
        let (http, youtube) = youtube();
        let start = Instant::now();
        let info = youtube.resolve(id).await.unwrap();
        println!("{id}: {} in {:?}", info.client, start.elapsed());
        let full = info.video.iter().find(|v| v.height == 1080 && v.codec.starts_with("avc1")).expect("1080p");
        assert!(full.file.index_end.is_some() && !full.has_audio);
        let size = full.file.size.unwrap();
        for from in [0, size / 2, size - 1024] {
            loads(&http, &full.url, from, from + 1023).await;
        }
        let size = info.audio[0].file.size.unwrap();
        loads(&http, &info.audio[0].url, size - 1024, size - 1).await;
    }
}

#[tokio::test]
#[ignore = "network"]
async fn voice_overs_have_languages_and_one_original() {
    let info = youtube().1.resolve(DUBBED).await.unwrap();
    let mut languages: Vec<_> = info.audio.iter().filter_map(|a| a.language.clone()).collect();
    languages.sort();
    languages.dedup();
    println!("{languages:?}");
    assert!(languages.len() > 10 && languages.iter().any(|l| l.starts_with("ru")));
    let originals: Vec<_> = info.audio.iter().filter(|a| a.kind == AudioKind::Original).filter_map(|a| a.track_id.clone()).collect();
    assert!(!originals.is_empty() && originals.iter().all(|t| *t == originals[0]));
    assert!(!info.subtitles.is_empty());
}

#[tokio::test]
#[ignore = "network"]
async fn refusals_have_their_reason() {
    let (_, youtube) = youtube();
    assert_eq!(youtube.resolve("HtVdAasjOgU").await.unwrap_err().code(), "age_restricted");
    assert_eq!(youtube.resolve("xxxxxxxxxxx").await.unwrap_err().code(), "unavailable");
    assert_eq!(youtube.resolve("../../x").await.unwrap_err().code(), "bad_request");
}

#[tokio::test]
#[ignore = "network"]
async fn a_broadcast_has_a_playlist() {
    let (http, youtube) = youtube();
    let query = Search { text: "news live 24/7".into(), region: "US".into(), ..Search::default() };
    let page = youtube.search(&query).await.unwrap();
    let live = page.videos.iter().find(|v| v.is_live).expect("a broadcast in the search");
    let info = youtube.resolve(&live.id).await.unwrap();
    assert!(info.is_live && !info.sound_apart, "{} from {}", live.id, info.client);
    let answer = http.get(info.hls_url.as_deref().unwrap(), &[], Duration::from_secs(8)).await.unwrap();
    assert!(answer.body.starts_with(b"#EXTM3U"));
}

#[tokio::test]
#[ignore = "network"]
async fn search_finds_every_kind_and_goes_on() {
    let (_, youtube) = youtube();
    let mut query = Search { text: "blender animation".into(), region: "US".into(), ..Search::default() };
    let first = youtube.search(&query).await.unwrap();
    println!("{:#?}", first.videos[0]);
    assert!(first.videos.len() >= 10);
    assert!(first.videos.iter().all(|v| v.id.len() == 11 && !v.title.is_empty() && v.thumbnail_url.starts_with("https://")));
    assert!(first.videos.iter().filter(|v| v.channel_id.starts_with("UC") && v.view_count.is_some() && v.duration_seconds > 0 && v.published_at.is_some()).count() >= 8);
    query.page = first.next.clone();
    let second = youtube.search(&query).await.unwrap();
    assert!(second.videos.len() >= 10 && second.videos[0].id != first.videos[0].id);

    let query = Search { text: "mrbeast".into(), kind: SearchKind::Channels, region: "US".into(), ..Search::default() };
    let channel = youtube.search(&query).await.unwrap().channels.remove(0);
    println!("{channel:#?}");
    assert!(channel.id == BEAST && channel.subscriber_count > Some(100_000_000) && channel.avatar_url.starts_with("https://"));

    let query = Search { text: "lofi".into(), kind: SearchKind::Playlists, region: "US".into(), ..Search::default() };
    let page = youtube.search(&query).await.unwrap();
    println!("{:#?}", page.playlists[0]);
    assert!(page.playlists.len() >= 10 && page.playlists.iter().any(|p| p.item_count > Some(1) && !p.channel_id.is_empty()));
}

#[tokio::test]
#[ignore = "network"]
async fn a_channel_shows_its_pages() {
    let (_, youtube) = youtube();
    let channel = youtube.channel(BEAST).await.unwrap();
    println!("{channel:?}");
    assert!(channel.title == "MrBeast" && channel.subscriber_count > Some(100_000_000) && !channel.avatar_url.is_empty());
    assert!(youtube.channel(BLENDER).await.unwrap().banner_url.starts_with("https://"));
    assert_eq!(youtube.channel("@MrBeast").await.unwrap().id, BEAST);
    let newest = youtube.channel_videos(BEAST, false, None).await.unwrap();
    assert!(newest.videos.len() >= 20 && newest.videos.iter().all(|v| v.channel_id == BEAST && v.channel_title == "MrBeast"));
    assert!(newest.videos.iter().filter(|v| v.published_at.is_some() && v.duration_seconds > 0 && v.view_count.is_some()).count() >= 15);
    let more = youtube.channel_videos(BEAST, false, newest.next.as_deref()).await.unwrap();
    assert!(more.videos.len() >= 20 && more.videos[0].id != newest.videos[0].id);
    let popular = youtube.channel_videos(BEAST, true, None).await.unwrap();
    assert!(popular.videos[0].view_count > newest.videos[0].view_count, "{:?}", popular.videos[0]);
    let lists = youtube.channel_playlists(BLENDER, None).await.unwrap();
    println!("{:?}", lists.playlists.first());
    assert!(lists.playlists.len() >= 5);
    // This channel has no such tab, and YouTube shows its home page instead.
    assert!(youtube.channel_playlists(BEAST, None).await.unwrap().playlists.is_empty());
}

#[tokio::test]
#[ignore = "network"]
async fn a_playlist_goes_on_after_its_first_page() {
    let (_, youtube) = youtube();
    let list = youtube.playlist(MUSIC).await.unwrap();
    println!("{list:?}");
    assert!(list.item_count > Some(100) && !list.channel_title.is_empty());
    let first = youtube.playlist_videos(MUSIC, None).await.unwrap();
    assert!(first.videos.len() >= 90);
    let second = youtube.playlist_videos(MUSIC, first.next.as_deref()).await.unwrap();
    assert!(!second.videos.is_empty() && second.videos[0].id != first.videos[0].id);
    assert!(youtube.playlist("PLxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx").await.is_err());
}

#[tokio::test]
#[ignore = "network"]
async fn a_video_has_its_details() {
    let video = youtube().1.video(BUNNY).await.unwrap();
    println!("{video:?}");
    assert!(video.title.starts_with("Big Buck Bunny") && video.channel_id == BLENDER && video.duration_seconds == 635);
    assert!(video.view_count > Some(23_000_000) && video.like_count > Some(1000) && video.published_at.is_some_and(|t| t / 86_400 == 16_384));
    assert!(!video.channel_avatar_url.is_empty() && video.description.contains("Blender") && !video.tags.is_empty());
}

/// What Zentro calls vertical has to be so: upright and up to three minutes.
#[tokio::test]
#[ignore = "network"]
async fn upright_videos_are_upright_and_short() {
    let (_, youtube) = youtube();
    let mut query = Search { text: "science".into(), kind: SearchKind::Vertical, region: "US".into(), ..Search::default() };
    let first = youtube.search(&query).await.unwrap();
    assert!(first.vertical.len() >= 15, "{}", first.vertical.len());
    query.page = first.next.clone();
    let second = youtube.search(&query).await.unwrap();
    assert!(second.vertical.len() >= 10 && second.vertical[0].id != first.vertical[0].id);
    let channel = youtube.channel_vertical(BEAST, None).await.unwrap();
    assert!(channel.vertical.len() >= 20 && channel.vertical[0].channel_id == BEAST && channel.next.is_some());
    let mut upright = 0;
    let sample: Vec<_> = first.vertical.iter().step_by(3).chain(second.vertical.iter().step_by(5)).chain(channel.vertical.iter().step_by(16)).collect();
    for video in &sample {
        let start = Instant::now();
        let info = youtube.resolve(&video.id).await.unwrap();
        let picture = &info.video[0];
        println!("{} {}x{} {} s, {:?}", video.id, picture.width, picture.height, info.duration_ms / 1000, start.elapsed());
        assert!(info.duration_ms <= 181_000);
        upright += usize::from(picture.height > picture.width);
    }
    println!("{upright} of {} are upright", sample.len());
    assert!(upright * 10 >= sample.len() * 8);
}

#[tokio::test]
#[ignore = "network"]
async fn comments_come_page_by_page() {
    let (_, youtube) = youtube();
    let first = youtube.comments(BUNNY, None).await.unwrap();
    assert!(first.comments.len() >= 10 && first.comments.iter().all(|c| !c.text.is_empty()) && first.comments.iter().any(|c| c.author.starts_with('@')));
    assert!(first.comments.iter().any(|c| c.likes.is_some()) && first.comments.iter().any(|c| c.published_at.is_some()));
    let second = youtube.comments(BUNNY, first.next.as_deref()).await.unwrap();
    assert!(second.comments.len() >= 10 && second.comments[0].id != first.comments[0].id);
}
