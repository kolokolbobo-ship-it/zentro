//! What happens when YouTube likes none of the visitor marks. That cannot be
//! ordered from YouTube, so a server on this computer refuses here.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use zentro_newpipe_extractor::youtube::YouTube;
use zentro_newpipe_extractor::{HttpClient, Provider};

#[derive(Default)]
struct Asked {
    marks: AtomicUsize,
    players: AtomicUsize,
}

/// Answers `player` with [`status`], or never when there is none.
async fn server(status: Option<&'static str>) -> (String, Arc<Asked>) {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    let asked = Arc::new(Asked::default());
    let counts = asked.clone();
    tokio::spawn(async move {
        loop {
            let (mut socket, _) = listener.accept().await.unwrap();
            let counts = counts.clone();
            tokio::spawn(async move {
                let mut text = Vec::new();
                loop {
                    let mut part = [0; 4096];
                    let n = socket.read(&mut part).await.unwrap_or(0);
                    if n == 0 {
                        return;
                    }
                    text.extend_from_slice(&part[..n]);
                    let all = String::from_utf8_lossy(&text).to_ascii_lowercase();
                    let Some((head, body)) = all.split_once("\r\n\r\n") else { continue };
                    let length: usize = head.lines().find_map(|l| l.strip_prefix("content-length: ")).unwrap().parse().unwrap();
                    if body.len() < length {
                        continue;
                    }
                    let answer = if head.starts_with("post /visitor_id") {
                        format!(r#"{{"responseContext":{{"visitorData":"mark{}"}}}}"#, counts.marks.fetch_add(1, Ordering::SeqCst))
                    } else {
                        counts.players.fetch_add(1, Ordering::SeqCst);
                        let Some(status) = status else { return std::future::pending().await };
                        format!(r#"{{"playabilityStatus":{status}}}"#)
                    };
                    text.clear();
                    let reply = format!("HTTP/1.1 200 OK\r\ncontent-length: {}\r\n\r\n{answer}", answer.len());
                    socket.write_all(reply.as_bytes()).await.unwrap();
                }
            });
        }
    });
    (base, asked)
}

fn count(n: &AtomicUsize) -> usize {
    n.load(Ordering::SeqCst)
}

const ROBOT: &str = r#"{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm you’re not a bot"}"#;
const AGE: &str = r#"{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm your age"}"#;

#[tokio::test]
async fn when_every_mark_is_bad_the_search_for_a_good_one_ends() {
    let (base, asked) = server(Some(ROBOT)).await;
    let youtube = YouTube::at(HttpClient::unguarded(None).unwrap(), &base);
    for round in 1..=50 {
        assert_eq!(youtube.resolve("abcdefghijk").await.unwrap_err().code(), "bot_check");
        // Five of the first client and one of each of the other three.
        assert_eq!((count(&asked.marks), count(&asked.players)), (8 * round, 8 * round));
    }
}

#[tokio::test]
async fn a_video_that_nobody_may_see_costs_no_mark() {
    let (base, asked) = server(Some(AGE)).await;
    let youtube = YouTube::at(HttpClient::unguarded(None).unwrap(), &base);
    for round in 1..=50 {
        assert_eq!(youtube.resolve("abcdefghijk").await.unwrap_err().code(), "age_restricted");
        // One mark for each client, once and for all.
        assert_eq!((count(&asked.marks), count(&asked.players)), (4, 4 * round));
    }
}

#[tokio::test]
async fn a_server_that_never_answers_is_given_up() {
    let (base, _) = server(None).await;
    let youtube = YouTube::at(HttpClient::unguarded(None).unwrap(), &base);
    let start = Instant::now();
    assert_eq!(youtube.resolve("abcdefghijk").await.unwrap_err().code(), "timeout");
    assert!(start.elapsed() < Duration::from_secs(22), "{:?}", start.elapsed());
}
