//! Brings the bytes of a file to libmpv. The beginning may be loaded before
//! the player opens the file; it is kept here and handed over, so no byte of it
//! is loaded a second time.
//!
//! The rest is asked for in pieces. YouTube sends a range of up to 10 MB as fast
//! as the line goes, and everything longer at about 0.9 MB/s, which is less than
//! a 4K picture needs. libmpv on its own always asks for the whole rest.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use bytes::{Buf, Bytes};
use http_body_util::BodyExt;
use serde_json::{json, Value};
use tokio::sync::{mpsc, Notify};
use zentro_newpipe_extractor::{guard, Error, HttpClient, Result};

pub const SCHEME: &str = "zentro-media";

const PIECE: u64 = 8 * 1024 * 1024;
const PATIENCE: Duration = Duration::from_secs(8);
const TRIES: u32 = 4;
/// No beginning is larger, however many bits the picture has.
const LARGEST_HEAD: u64 = 6 * 1024 * 1024;
const ALL_HEADS: usize = 32 * 1024 * 1024;
const MOST_FILES: usize = 64;

/// What is known about a file before it is opened.
#[derive(Debug, Clone, Default)]
pub struct FileInfo {
    pub url: String,
    pub size: u64,
    /// The last byte of the list of segments, if there is one at the start.
    pub index_end: Option<u64>,
    pub bitrate: u64,
}

#[derive(Default)]
struct Head {
    bytes: Vec<u8>,
    /// How far the load that is going on will come.
    goal: u64,
}

struct File {
    info: FileInfo,
    token: String,
    head: Mutex<Head>,
    grown: Notify,
    /// Held by the one load that may go on at a time.
    loading: tokio::sync::Mutex<()>,
    readers: AtomicU64,
    loaded_ahead: AtomicU64,
    loaded_playing: AtomicU64,
    served_from_head: AtomicU64,
    /// Bytes loaded a second time although the head had them. Always 0.
    twice: AtomicU64,
}

#[derive(Default)]
struct Shelf {
    /// The most recently used last.
    files: Vec<Arc<File>>,
    by_token: HashMap<String, Arc<File>>,
}

pub struct Media {
    http: HttpClient,
    shelf: Mutex<Shelf>,
}

impl Media {
    pub fn new(http: HttpClient) -> Self {
        Self { http, shelf: Mutex::default() }
    }

    fn file(&self, info: FileInfo) -> Result<Arc<File>> {
        if info.size == 0 {
            return Err(Error::BadRequest("a file without a size".into()));
        }
        let mut shelf = self.shelf.lock().unwrap();
        if let Some(at) = shelf.files.iter().position(|f| f.info.url == info.url) {
            let file = shelf.files.remove(at);
            shelf.files.push(file.clone());
            return Ok(file);
        }
        let file = Arc::new(File {
            token: self.http.random_id(24),
            info,
            head: Mutex::default(),
            grown: Notify::new(),
            loading: tokio::sync::Mutex::default(),
            readers: AtomicU64::new(0),
            loaded_ahead: AtomicU64::new(0),
            loaded_playing: AtomicU64::new(0),
            served_from_head: AtomicU64::new(0),
            twice: AtomicU64::new(0),
        });
        shelf.by_token.insert(file.token.clone(), file.clone());
        shelf.files.push(file.clone());
        Ok(file)
    }

    /// Forgets the files used longest ago, but none that is playing.
    fn tidy(&self) {
        let mut shelf = self.shelf.lock().unwrap();
        let size = |f: &Arc<File>| f.head.lock().unwrap().bytes.capacity();
        let mut total: usize = shelf.files.iter().map(size).sum();
        let mut at = 0;
        // The last one is what the call is about.
        while at + 1 < shelf.files.len() && (total > ALL_HEADS || shelf.files.len() > MOST_FILES) {
            if shelf.files[at].readers.load(Ordering::Relaxed) > 0 {
                at += 1;
                continue;
            }
            let old = shelf.files.remove(at);
            total -= size(&old);
            shelf.by_token.remove(&old.token);
        }
    }

    /// Loads the beginning: the header, the list of segments and as many whole
    /// segments as [`millis`] of playing take. With 0 only the first two, which
    /// also shows whether the server gives the file at all. Returns how many
    /// bytes are there.
    pub async fn preload(&self, info: FileInfo, millis: u64) -> Result<u64> {
        let file = self.file(info)?;
        let _turn = file.loading.lock().await;
        let guess = |ms: u64| file.info.bitrate.max(64_000) / 8 * ms / 1000;
        let header = file.info.index_end.map_or_else(|| guess(500).max(32 * 1024), |end| end + 1);
        self.load_to(&file, header).await?;
        if millis > 0 {
            let listed = {
                let head = file.head.lock().unwrap();
                segments_end(&head.bytes, millis)
            };
            self.load_to(&file, listed.unwrap_or(header + guess(millis))).await?;
        }
        let have = file.head.lock().unwrap().bytes.len() as u64;
        self.tidy();
        Ok(have)
    }

    async fn load_to(&self, file: &File, end: u64) -> Result<()> {
        let end = end.min(file.info.size).min(LARGEST_HEAD);
        let from = file.head.lock().unwrap().bytes.len() as u64;
        // What plays already has its own connection.
        if from >= end || file.readers.load(Ordering::Relaxed) > 0 {
            return Ok(());
        }
        file.head.lock().unwrap().goal = end;
        // Also when the load is cancelled: a waiting reader goes on by itself.
        struct Done<'a>(&'a File);
        impl Drop for Done<'_> {
            fn drop(&mut self) {
                self.0.head.lock().unwrap().goal = 0;
                self.0.grown.notify_waiters();
            }
        }
        let _done = Done(file);
        let mut pieces = Pieces { http: &self.http, info: &file.info, at: from, end };
        while let Some(mut answer) = pieces.next().await? {
            while let Some(data) = frame(&mut answer).await? {
                file.loaded_ahead.fetch_add(data.len() as u64, Ordering::Relaxed);
                pieces.at += data.len() as u64;
                file.head.lock().unwrap().bytes.extend_from_slice(&data);
                file.grown.notify_waiters();
            }
        }
        Ok(())
    }

    /// An address that only libmpv in this process can open.
    pub fn address(&self, info: FileInfo) -> Result<String> {
        guard_text(&self.http, &info.url)?;
        let file = self.file(info)?;
        self.tidy();
        Ok(format!("{SCHEME}://{}", file.token))
    }

    pub fn open(self: &Arc<Self>, address: &str) -> Option<Reader> {
        let token = address.strip_prefix(SCHEME)?.strip_prefix("://")?.trim_end_matches('/');
        let file = self.shelf.lock().unwrap().by_token.get(token)?.clone();
        file.readers.fetch_add(1, Ordering::Relaxed);
        Some(Reader { http: self.http.clone(), file, at: 0, flow: None, rest: Bytes::new(), failures: 0 })
    }

    pub fn stats(&self) -> Value {
        let shelf = self.shelf.lock().unwrap();
        let count = |n: &AtomicU64| n.load(Ordering::Relaxed);
        json!(shelf
            .files
            .iter()
            .map(|f| json!({
                "host": guard::host_of(&f.info.url), "size": f.info.size, "head": f.head.lock().unwrap().bytes.len(), "url": f.info.url,
                "loadedAhead": count(&f.loaded_ahead), "loadedPlaying": count(&f.loaded_playing),
                "servedFromHead": count(&f.served_from_head), "loadedTwice": count(&f.twice),
            }))
            .collect::<Vec<_>>())
    }
}

/// The client checks again; here it gives the error before libmpv is asked.
fn guard_text(http: &HttpClient, url: &str) -> Result<()> {
    http.check(url).map(drop)
}

/// Asks for one piece of a file after the other.
struct Pieces<'a> {
    http: &'a HttpClient,
    info: &'a FileInfo,
    at: u64,
    end: u64,
}

impl Pieces<'_> {
    async fn next(&mut self) -> Result<Option<hyper_body::Incoming>> {
        if self.at >= self.end {
            return Ok(None);
        }
        let last = self.end.min(self.at + PIECE) - 1;
        let answer = self.http.open(&self.info.url, &[], Some((self.at, last)), PATIENCE).await?;
        match answer.status {
            206 if answer.starts_at() == Some(self.at) => Ok(Some(answer.body)),
            206 => Err(Error::Parse("another part of the file".into())),
            // The server knows no ranges; then only the beginning is right.
            200 if self.at == 0 && last + 1 == self.info.size => Ok(Some(answer.body)),
            200 => Err(Error::Parse("the server sends the file only from its start".into())),
            status => Err(Error::Http(status)),
        }
    }
}

use zentro_newpipe_extractor::http::body as hyper_body;

async fn frame(body: &mut hyper_body::Incoming) -> Result<Option<Bytes>> {
    loop {
        match tokio::time::timeout(PATIENCE, body.frame()).await {
            Err(_) => return Err(Error::Timeout),
            Ok(None) => return Ok(None),
            Ok(Some(Err(error))) => return Err(Error::Network(error.to_string())),
            Ok(Some(Ok(frame))) => {
                if let Ok(data) = frame.into_data() {
                    return Ok(Some(data));
                }
            }
        }
    }
}

/// One open file of libmpv.
pub struct Reader {
    http: HttpClient,
    file: Arc<File>,
    at: u64,
    flow: Option<mpsc::Receiver<Result<Bytes>>>,
    rest: Bytes,
    failures: u32,
}

impl Drop for Reader {
    fn drop(&mut self) {
        self.file.readers.fetch_sub(1, Ordering::Relaxed);
    }
}

impl Reader {
    pub fn size(&self) -> u64 {
        self.file.info.size
    }

    pub fn seek(&mut self, to: u64) -> Option<u64> {
        if to > self.size() {
            return None;
        }
        if to != self.at {
            let ahead = to.checked_sub(self.at).filter(|n| *n <= self.rest.len() as u64);
            match ahead {
                Some(n) => self.rest.advance(n as usize),
                None => (self.flow, self.rest) = (None, Bytes::new()),
            }
            self.at = to;
            self.failures = 0;
        }
        Some(to)
    }

    /// Fills [`buffer`] with what is there, and waits only if there is nothing.
    /// 0 is the end of the file.
    pub async fn read(&mut self, buffer: &mut [u8]) -> Result<usize> {
        loop {
            if self.at >= self.size() || buffer.is_empty() {
                return Ok(0);
            }
            if !self.rest.is_empty() {
                if self.at == 0 && !is_video(&self.rest) {
                    return Err(Error::Parse("not a video".into()));
                }
                let n = self.rest.len().min(buffer.len());
                self.rest.copy_to_slice(&mut buffer[..n]);
                self.at += n as u64;
                return Ok(n);
            }
            let file = self.file.clone();
            let grown = file.grown.notified();
            tokio::pin!(grown);
            // From here on, nothing that is added goes unnoticed.
            grown.as_mut().enable();
            let on_its_way = {
                let head = file.head.lock().unwrap();
                let at = self.at as usize;
                if at < head.bytes.len() {
                    if at == 0 && !is_video(&head.bytes) {
                        return Err(Error::Parse("not a video".into()));
                    }
                    let n = (head.bytes.len() - at).min(buffer.len());
                    buffer[..n].copy_from_slice(&head.bytes[at..at + n]);
                    self.at += n as u64;
                    file.served_from_head.fetch_add(n as u64, Ordering::Relaxed);
                    // A flow that began before this part was there is in the wrong place.
                    self.flow = None;
                    return Ok(n);
                }
                self.at < head.goal
            };
            if on_its_way {
                grown.await;
                continue;
            }
            match self.next_part().await {
                Ok(part) => self.rest = part,
                Err(error) if self.gives_up(&error) => return Err(error),
                Err(_) => tokio::time::sleep(Duration::from_millis(250 * self.failures as u64)).await,
            }
        }
    }

    fn gives_up(&mut self, error: &Error) -> bool {
        self.flow = None;
        self.failures += 1;
        self.failures >= TRIES || matches!(error, Error::Blocked(_) | Error::Http(401 | 403 | 404 | 410) | Error::Parse(_))
    }

    async fn next_part(&mut self) -> Result<Bytes> {
        let flow = self.flow.get_or_insert_with(|| flow(self.http.clone(), self.file.clone(), self.at));
        let part = flow.recv().await.unwrap_or_else(|| Err(Error::Network("the connection ended early".into())))?;
        self.failures = 0;
        Ok(part)
    }
}

/// Whether these first bytes are those of an MP4 or a WebM. libmpv would take a
/// list of other addresses as well, files of this computer among them, and
/// nobody who runs a server may choose what is opened here.
fn is_video(bytes: &[u8]) -> bool {
    let boxes: [&[u8]; 7] = [b"ftyp", b"styp", b"moov", b"mdat", b"free", b"skip", b"wide"];
    bytes.starts_with(&[0x1a, 0x45, 0xdf, 0xa3]) || bytes.get(4..8).is_some_and(|name| boxes.contains(&name))
}

/// Loads the file from [`at`] to its end, no faster than it is read. Ends by
/// itself when the reader lets go of the other side.
fn flow(http: HttpClient, file: Arc<File>, at: u64) -> mpsc::Receiver<Result<Bytes>> {
    let (send, receive) = mpsc::channel(32);
    tokio::spawn(async move {
        let mut pieces = Pieces { http: &http, info: &file.info, at, end: file.info.size };
        loop {
            let mut answer = tokio::select! {
                answer = pieces.next() => match answer {
                    Ok(Some(answer)) => answer,
                    Ok(None) => return,
                    Err(error) => { let _ = send.send(Err(error)).await; return; }
                },
                () = send.closed() => return,
            };
            let start = pieces.at;
            loop {
                let data = tokio::select! {
                    data = frame(&mut answer) => data,
                    () = send.closed() => return,
                };
                match data {
                    Ok(Some(data)) => {
                        file.loaded_playing.fetch_add(data.len() as u64, Ordering::Relaxed);
                        let had = (file.head.lock().unwrap().bytes.len() as u64).saturating_sub(pieces.at).min(data.len() as u64);
                        file.twice.fetch_add(had, Ordering::Relaxed);
                        pieces.at += data.len() as u64;
                        if send.send(Ok(data)).await.is_err() {
                            return;
                        }
                    }
                    Ok(None) if pieces.at > start => break,
                    Ok(None) => { let _ = send.send(Err(Error::Network("an empty answer".into()))).await; return; }
                    Err(error) => { let _ = send.send(Err(error)).await; return; }
                }
            }
        }
    });
    receive
}

/// Tells a reader to stop waiting, from any thread.
#[derive(Default)]
pub struct Stop {
    stopped: AtomicBool,
    told: Notify,
}

impl Stop {
    pub fn stop(&self) {
        self.stopped.store(true, Ordering::SeqCst);
        self.told.notify_waiters();
    }

    pub async fn wait(&self) {
        let told = self.told.notified();
        tokio::pin!(told);
        told.as_mut().enable();
        if !self.stopped.load(Ordering::SeqCst) {
            told.await;
        }
    }
}

/// Where the segments that cover the first [`millis`] end, from the `sidx` box
/// at the start of a fragmented MP4 (ISO/IEC 14496-12, 8.16.3).
fn segments_end(bytes: &[u8], millis: u64) -> Option<u64> {
    let u16_at = |at: usize| Some(u16::from_be_bytes(bytes.get(at..at + 2)?.try_into().ok()?));
    let u32_at = |at: usize| Some(u32::from_be_bytes(bytes.get(at..at + 4)?.try_into().ok()?));
    let u64_at = |at: usize| Some(u64::from_be_bytes(bytes.get(at..at + 8)?.try_into().ok()?));
    let mut at = 0usize;
    loop {
        let size = u32_at(at)? as usize;
        if size < 8 {
            return None;
        }
        if bytes.get(at + 4..at + 8)? != b"sidx" {
            at = at.checked_add(size)?;
            continue;
        }
        let version = *bytes.get(at + 8)?;
        let scale = u32_at(at + 16)? as u64;
        let (first, mut entry) = if version == 0 { (u32_at(at + 24)? as u64, at + 28) } else { (u64_at(at + 28)?, at + 36) };
        let count = u16_at(entry + 2)?;
        entry += 4;
        let mut end = (at as u64 + size as u64).checked_add(first)?;
        let mut played = 0u64;
        let wanted = millis.checked_mul(scale)? / 1000;
        for _ in 0..count {
            bytes.get(entry..entry + 12)?;
            // The highest bit says that it leads to another list instead.
            let length = u32_at(entry)?;
            if length >> 31 == 1 {
                return None;
            }
            end += length as u64;
            played += u32_at(entry + 4)? as u64;
            if played >= wanted {
                break;
            }
            entry += 12;
        }
        return Some(end);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sidx(version: u8, scale: u32, parts: &[(u32, u32)]) -> Vec<u8> {
        let mut body = vec![version, 0, 0, 0];
        body.extend(1u32.to_be_bytes());
        body.extend(scale.to_be_bytes());
        body.extend(vec![0; if version == 0 { 8 } else { 16 }]);
        body.extend(0u16.to_be_bytes());
        body.extend((parts.len() as u16).to_be_bytes());
        for (length, duration) in parts {
            body.extend(length.to_be_bytes());
            body.extend(duration.to_be_bytes());
            body.extend([0; 4]);
        }
        let mut all = [0, 0, 0, 12, b'f', b't', b'y', b'p', 0, 0, 0, 0].to_vec();
        all.extend((body.len() as u32 + 8).to_be_bytes());
        all.extend(b"sidx");
        all.extend(body);
        all
    }

    #[test]
    fn whole_segments_that_cover_the_time_are_taken() {
        for version in [0, 1] {
            let bytes = sidx(version, 1000, &[(100, 1500), (200, 1500), (400, 1500)]);
            let start = bytes.len() as u64;
            assert_eq!(segments_end(&bytes, 1000), Some(start + 100));
            assert_eq!(segments_end(&bytes, 2000), Some(start + 300));
            assert_eq!(segments_end(&bytes, 60_000), Some(start + 700));
        }
    }

    #[test]
    fn a_broken_list_does_no_harm() {
        let whole = sidx(0, 1000, &[(100, 1500), (200, 1500)]);
        for length in 0..whole.len() {
            assert_eq!(segments_end(&whole[..length], 60_000), None);
        }
        assert_eq!(segments_end(&[0; 64], 1), None);
        assert_eq!(segments_end(&[255; 64], 1), None);
        assert_eq!(segments_end(&sidx(0, 1000, &[(1 << 31 | 5, 1)]), 1), None);
    }
}
