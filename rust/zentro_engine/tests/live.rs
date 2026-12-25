//! Against the real servers: `cargo test --test live -- --ignored`.

use std::sync::Arc;
use std::time::Instant;

use serde_json::{json, Value};
use zentro_engine::calls::Engine;
use zentro_newpipe_extractor::HttpClient;

fn engine() -> Arc<Engine> {
    Arc::new(Engine::new(HttpClient::new().unwrap()))
}

async fn ask(engine: &Engine, question: Value) -> Value {
    engine.ask(&question).await.unwrap_or_else(|e| panic!("{question}: {} {e}", e.code()))
}

fn question(what: &str, stream: &Value, millis: u64) -> Value {
    json!({ "do": what, "url": stream["url"], "size": stream["size"], "indexEnd": stream["indexEnd"], "bitrate": stream["bitrate"], "millis": millis })
}

/// Loads two seconds ahead, then reads on as libmpv would and jumps once.
async fn plays(engine: &Engine, stream: &Value) {
    let start = Instant::now();
    let have = ask(engine, question("preload", stream, 2000)).await["bytes"].as_u64().unwrap();
    println!("   ahead: {have} bytes in {:?}", start.elapsed());
    let address = ask(engine, question("address", stream, 0)).await["address"].as_str().unwrap().to_owned();
    let mut reader = engine.media.open(&address).unwrap();
    let size = reader.size();
    let mut buffer = vec![0; 256 * 1024];
    let start = Instant::now();
    let mut read = 0;
    while read < size.min(30_000_000) {
        let n = reader.read(&mut buffer).await.unwrap();
        assert!(n > 0);
        read += n as u64;
    }
    println!("   {read} bytes at {:.1} MB/s", read as f64 / 1e6 / start.elapsed().as_secs_f64());
    reader.seek(size / 10 * 9).unwrap();
    assert!(reader.read(&mut buffer).await.unwrap() > 0);
    let stats = ask(engine, json!({ "do": "stats" })).await;
    let mine = stats.as_array().unwrap().iter().find(|f| f["url"] == stream["url"]).unwrap();
    assert_eq!((mine["servedFromHead"].as_u64(), mine["loadedTwice"].as_u64()), (Some(have), Some(0)));
}

#[tokio::test(flavor = "multi_thread")]
#[ignore = "network"]
async fn youtube_plays_from_the_preloaded_beginning() {
    let engine = engine();
    ask(&engine, json!({ "do": "warm" })).await;
    let info = ask(&engine, json!({ "do": "resolve", "provider": "youtube", "id": "0e3GPea1Tyg" })).await;
    let find = |list: &str, test: &dyn Fn(&Value) -> bool| info[list].as_array().unwrap().iter().find(|s| test(s)).unwrap().clone();
    println!("1080p");
    plays(&engine, &find("video", &|v| v["height"] == 1080 && v["container"] == "mp4")).await;
    println!("sound in Russian");
    plays(&engine, &find("audio", &|a| a["language"] == "ru" && a["container"] == "mp4")).await;
    println!("webm");
    plays(&engine, &find("audio", &|a| a["container"] == "webm")).await;
}

#[tokio::test(flavor = "multi_thread")]
#[ignore = "network"]
async fn invidious_plays() {
    let engine = engine();
    let start = Instant::now();
    let info = ask(&engine, json!({ "do": "resolve", "provider": "invidious", "id": "aqz-KE-bpKQ" })).await;
    println!("{} in {:?}: {} pictures, {} sounds, {} subtitles", info["client"], start.elapsed(), info["video"].as_array().unwrap().len(), info["audio"].as_array().unwrap().len(), info["subtitles"].as_array().unwrap().len());
    let video = info["video"].as_array().unwrap().iter().find(|v| v["height"] == 1080).unwrap();
    plays(&engine, video).await;
}

#[tokio::test(flavor = "multi_thread")]
#[ignore = "network"]
async fn peertube_has_a_catalogue_and_plays() {
    let engine = engine();
    let with = |what: &str, more: Value| {
        let mut question = more;
        question["do"] = json!(what);
        question["provider"] = json!("peertube");
        question
    };
    let page = ask(&engine, with("search", json!({ "text": "blender open movie" }))).await;
    let videos = page["videos"].as_array().unwrap();
    println!("{} videos, first {:#}", videos.len(), videos[0]);
    assert!(videos.len() >= 10 && page["next"].is_string());
    let second = ask(&engine, with("search", json!({ "text": "blender open movie", "page": page["next"] }))).await;
    assert_ne!(second["videos"][0]["id"], videos[0]["id"]);
    let (mut played, mut failed) = (0, Vec::new());
    for video in videos.iter().filter(|v| v["isLive"] == false).take(8) {
        match engine.ask(&with("resolve", json!({ "id": video["id"] }))).await {
            Ok(info) => {
                println!("{} from {}: {}", video["title"], info["client"], info["video"].as_array().unwrap().iter().map(|v| v["height"].to_string()).collect::<Vec<_>>().join(" "));
                let stream = info["video"].as_array().unwrap().iter().max_by_key(|v| v["height"].as_u64()).unwrap();
                plays(&engine, stream).await;
                played += 1;
            }
            Err(error) => failed.push(format!("{}: {error}", video["title"])),
        }
    }
    println!("played {played}, failed {failed:?}");
    assert!(played >= 5);
    let studio = "pc-YmxlbmRlcl9zdHVkaW9AdmlkZW8uYmxlbmRlci5vcmc";
    let channel = ask(&engine, with("channel", json!({ "id": studio }))).await;
    println!("{channel}");
    let list = ask(&engine, with("channelVideos", json!({ "id": studio }))).await;
    assert!(list["videos"].as_array().unwrap().len() >= 10 && list["videos"][0]["channelId"] == studio);
    let details = ask(&engine, with("video", json!({ "id": list["videos"][0]["id"] }))).await;
    assert_eq!(details["title"], list["videos"][0]["title"]);
    for kind in ["channels", "playlists"] {
        let page = ask(&engine, with("search", json!({ "text": "blender", "kind": kind }))).await;
        println!("{kind}: {}", page[kind][0]);
        assert!(!page[kind].as_array().unwrap().is_empty());
    }
}
