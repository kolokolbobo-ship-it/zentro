//! The hand-over of bytes, against a server on this computer that counts what
//! it sends and breaks off when told to. What real servers do is in `live.rs`.

use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use zentro_engine::media::{FileInfo, Media, Reader};
use zentro_newpipe_extractor::HttpClient;

const SIZE: usize = 20 * 1024 * 1024;

fn byte(at: usize) -> u8 {
    if at < 8 {
        return b"\0\0\0\x18ftyp"[at];
    }
    (at.wrapping_mul(2_654_435_761) >> 13) as u8
}

#[derive(Default)]
struct Server {
    asked: Mutex<Vec<(usize, usize)>>,
    /// So many answers stop after 100 kB.
    broken: AtomicU32,
    status: AtomicU32,
    /// Milliseconds before every 64 kB.
    slow: AtomicU64,
    /// Sent instead of the beginning of a video.
    other: Mutex<Option<&'static [u8]>>,
}

async fn start(server: Arc<Server>) -> String {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/file", listener.local_addr().unwrap());
    tokio::spawn(async move {
        loop {
            let (mut socket, _) = listener.accept().await.unwrap();
            let server = server.clone();
            tokio::spawn(async move {
                let mut head = Vec::new();
                loop {
                    let mut part = [0; 1024];
                    let n = socket.read(&mut part).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    head.extend_from_slice(&part[..n]);
                    if !head.ends_with(b"\r\n\r\n") {
                        continue;
                    }
                    let text = String::from_utf8(std::mem::take(&mut head)).unwrap();
                    let range = text.lines().find_map(|l| l.strip_prefix("range: bytes=")).unwrap();
                    let (from, to) = range.split_once('-').unwrap();
                    let (from, to): (usize, usize) = (from.parse().unwrap(), to.parse().unwrap());
                    server.asked.lock().unwrap().push((from, to));
                    let status = server.status.load(Ordering::SeqCst);
                    if status != 0 {
                        let _ = socket.write_all(format!("HTTP/1.1 {status} No\r\ncontent-length: 0\r\n\r\n").as_bytes()).await;
                        continue;
                    }
                    let breaks = server.broken.try_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_sub(1)).is_ok();
                    let head = format!("HTTP/1.1 206 Partial\r\ncontent-length: {}\r\ncontent-range: bytes {from}-{to}/{SIZE}\r\n\r\n", to + 1 - from);
                    if socket.write_all(head.as_bytes()).await.is_err() {
                        return;
                    }
                    let mut body: Vec<u8> = (from..=to).map(byte).collect();
                    if let (0, Some(other)) = (from, *server.other.lock().unwrap()) {
                        body[..other.len()].copy_from_slice(other);
                    }
                    let slow = server.slow.load(Ordering::SeqCst);
                    for (i, chunk) in body.chunks(65_536).enumerate() {
                        if slow > 0 {
                            tokio::time::sleep(Duration::from_millis(slow)).await;
                        }
                        if breaks && i == 1 || socket.write_all(chunk).await.is_err() {
                            return;
                        }
                    }
                }
            });
        }
    });
    url
}

async fn setup() -> (Arc<Server>, Arc<Media>, FileInfo) {
    let server = Arc::new(Server::default());
    let url = start(server.clone()).await;
    let media = Arc::new(Media::new(HttpClient::unguarded(None).unwrap()));
    // One megabit a second: two seconds are 250 kB.
    (server, media, FileInfo { url, size: SIZE as u64, index_end: Some(999), bitrate: 1_000_000 })
}

fn open(media: &Arc<Media>, info: &FileInfo) -> Reader {
    media.open(&media.address(info.clone()).unwrap()).unwrap()
}

async fn expect(reader: &mut Reader, from: usize, length: usize) {
    let mut buffer = vec![0; 100_000];
    let mut at = from;
    while at < from + length {
        let room = buffer.len().min(from + length - at);
        let n = reader.read(&mut buffer[..room]).await.unwrap();
        assert!(n > 0, "ended at {at}");
        assert!(buffer[..n].iter().enumerate().all(|(i, b)| *b == byte(at + i)), "wrong bytes near {at}");
        at += n;
    }
}

/// Every byte that the server was asked for more than once.
fn asked_twice(server: &Server) -> usize {
    let mut ranges = server.asked.lock().unwrap().clone();
    ranges.sort();
    let (mut twice, mut end) = (0, 0);
    for (from, to) in ranges {
        twice += end.min(to + 1).saturating_sub(from);
        end = end.max(to + 1);
    }
    twice
}

#[tokio::test]
async fn the_whole_file_comes_through_and_the_beginning_only_once() {
    let (server, media, info) = setup().await;
    let have = media.preload(info.clone(), 2000).await.unwrap();
    assert_eq!(have, 1000 + 250_000);
    let mut reader = open(&media, &info);
    expect(&mut reader, 0, SIZE).await;
    assert_eq!(reader.read(&mut [0; 10]).await.unwrap(), 0);
    assert_eq!(asked_twice(&server), 0);
    let asked = server.asked.lock().unwrap().clone();
    assert!(asked.iter().all(|(from, to)| to - from < 10_000_000), "{asked:?}");
    let stats = media.stats();
    assert_eq!((stats[0]["servedFromHead"].as_u64(), stats[0]["loadedTwice"].as_u64()), (Some(have), Some(0)));
    assert_eq!(stats[0]["loadedAhead"].as_u64().unwrap() + stats[0]["loadedPlaying"].as_u64().unwrap(), SIZE as u64);
}

#[tokio::test]
async fn a_player_that_opens_during_the_preload_waits_for_it() {
    let (server, media, info) = setup().await;
    server.slow.store(60, Ordering::SeqCst);
    let load = tokio::spawn({
        let (media, info) = (media.clone(), info.clone());
        async move { media.preload(info, 2000).await }
    });
    tokio::time::sleep(Duration::from_millis(150)).await;
    let mut reader = open(&media, &info);
    expect(&mut reader, 0, 400_000).await;
    load.await.unwrap().unwrap();
    assert_eq!(asked_twice(&server), 0, "{:?}", server.asked.lock().unwrap());
}

#[tokio::test]
async fn a_cancelled_preload_stops_and_the_player_goes_on_from_there() {
    let (server, media, info) = setup().await;
    server.slow.store(100, Ordering::SeqCst);
    let cancelled = tokio::time::timeout(Duration::from_millis(350), media.preload(info.clone(), 10_000)).await;
    assert!(cancelled.is_err());
    let kept = media.stats()[0]["head"].as_u64().unwrap();
    assert!(kept > 1000 && kept < 1_000_000);
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(media.stats()[0]["head"].as_u64(), Some(kept), "loads on after the cancel");
    server.slow.store(0, Ordering::SeqCst);
    let mut reader = open(&media, &info);
    expect(&mut reader, 0, 2_000_000).await;
    assert_eq!(server.asked.lock().unwrap().last().unwrap().0 as u64, kept);
}

#[tokio::test]
async fn seeking_loads_from_the_new_place() {
    let (server, media, info) = setup().await;
    media.preload(info.clone(), 2000).await.unwrap();
    let mut reader = open(&media, &info);
    expect(&mut reader, 0, 1000).await;
    assert_eq!(reader.seek(15_000_000), Some(15_000_000));
    expect(&mut reader, 15_000_000, 300_000).await;
    assert_eq!(reader.seek(500), Some(500));
    expect(&mut reader, 500, 200_000).await;
    assert_eq!(reader.seek(SIZE as u64), Some(SIZE as u64));
    assert_eq!(reader.read(&mut [0; 10]).await.unwrap(), 0);
    assert_eq!(reader.seek(SIZE as u64 + 1), None);
    let starts: Vec<usize> = server.asked.lock().unwrap().iter().map(|r| r.0).collect();
    assert_eq!(starts, [0, 1000, 15_000_000]);
}

#[tokio::test]
async fn a_connection_that_breaks_off_is_taken_up_again() {
    let (server, media, info) = setup().await;
    server.broken.store(3, Ordering::SeqCst);
    let mut reader = open(&media, &info);
    expect(&mut reader, 0, 3_000_000).await;
    let starts: Vec<usize> = server.asked.lock().unwrap().iter().map(|r| r.0).collect();
    assert_eq!(starts, [0, 65_536, 131_072, 196_608]);
}

#[tokio::test]
async fn a_refusal_is_told_at_once() {
    let (server, media, info) = setup().await;
    server.status.store(403, Ordering::SeqCst);
    assert_eq!(media.preload(info.clone(), 0).await.unwrap_err().code(), "http");
    assert!(open(&media, &info).read(&mut [0; 10]).await.is_err());
    assert_eq!(server.asked.lock().unwrap().len(), 2);
}

#[tokio::test]
async fn a_list_of_addresses_never_reaches_the_player() {
    for ahead in [false, true] {
        let (server, media, info) = setup().await;
        *server.other.lock().unwrap() = Some(b"#EXTM3U\nfile:///c:/secret\n");
        if ahead {
            media.preload(info.clone(), 0).await.unwrap();
        }
        let mut buffer = [7; 4096];
        assert_eq!(open(&media, &info).read(&mut buffer).await.unwrap_err().code(), "parse");
        assert_eq!(buffer, [7; 4096]);
    }
}

#[tokio::test]
async fn beginnings_do_not_fill_the_memory() {
    let (_, media, info) = setup().await;
    let playing = FileInfo { url: format!("{}?playing", info.url), ..info.clone() };
    media.preload(playing.clone(), 0).await.unwrap();
    let mut reader = open(&media, &playing);
    for i in 0..100 {
        let info = FileInfo { url: format!("{}?{i}", info.url), bitrate: 8_000_000, ..info.clone() };
        media.preload(info, 1000).await.unwrap();
    }
    let stats = media.stats();
    let total: u64 = stats.as_array().unwrap().iter().map(|f| f["head"].as_u64().unwrap()).sum();
    assert!(total <= 32 * 1024 * 1024 && stats.as_array().unwrap().len() <= 64, "{total}");
    expect(&mut reader, 0, 100_000).await;
}

#[tokio::test]
async fn an_address_is_known_only_to_this_process() {
    let (_, media, info) = setup().await;
    let address = media.address(info).unwrap();
    assert!(address.starts_with("zentro-media://") && address.len() > 35 && !address.contains("127.0.0.1"));
    assert!(media.open("zentro-media://guess").is_none() && media.open("https://a.org/").is_none());
}

#[tokio::test]
async fn the_app_cannot_be_sent_into_the_network_at_home() {
    let media = Media::new(HttpClient::new().unwrap());
    // The second is a public name with a private address behind it.
    for url in ["https://192.168.0.1/x", "https://localtest.me/x", "http://example.com/x"] {
        let info = FileInfo { url: url.into(), size: 10, ..FileInfo::default() };
        assert_eq!(media.preload(info, 0).await.unwrap_err().code(), "blocked", "{url}");
    }
}
