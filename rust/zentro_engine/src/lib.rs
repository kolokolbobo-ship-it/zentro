//! Zentro's sources of video. The app asks through [`zentro_ask`], libmpv reads
//! through [`zentro_open`]; both sides are plain C, and no panic crosses them.

pub mod calls;
pub mod invidious;
pub mod media;
pub mod peertube;

use std::collections::HashMap;
use std::ffi::{c_char, c_int, c_void, CStr};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::{json, Value};
use tokio::runtime::Runtime;
use tokio::task::AbortHandle;
use zentro_newpipe_extractor::HttpClient;

use calls::Engine;
use media::{Reader, Stop};

struct Running {
    runtime: Runtime,
    engine: Arc<Engine>,
    asked: Mutex<HashMap<i64, AbortHandle>>,
}

/// None when the engine could not start; every question is answered with that.
fn running() -> Option<&'static Running> {
    static RUNNING: OnceLock<Option<Running>> = OnceLock::new();
    RUNNING
        .get_or_init(|| {
            let runtime = tokio::runtime::Builder::new_multi_thread().worker_threads(2).thread_name("zentro-engine").enable_all().build().ok()?;
            let engine = Arc::new(Engine::new(HttpClient::new().ok()?));
            Some(Running { runtime, engine, asked: Mutex::default() })
        })
        .as_ref()
}

/// Gets the number of the question and the answer, to be given back to
/// [`zentro_free`]. Is called from a thread of the engine.
type Reply = extern "C" fn(i64, *mut u8, usize);

fn reply(to: Reply, number: i64, answer: &Value) {
    let bytes = answer.to_string().into_bytes().into_boxed_slice();
    let length = bytes.len();
    to(number, Box::into_raw(bytes).cast(), length);
}

/// Asks the engine something; the question is JSON of [`length`] bytes.
///
/// # Safety
/// [`question`] must point to [`length`] readable bytes, and [`to`] must stay
/// callable until the answer or [`zentro_cancel`].
#[no_mangle]
pub unsafe extern "C" fn zentro_ask(number: i64, question: *const u8, length: usize, to: Reply) {
    // SAFETY: promised by the caller; the bytes are copied before returning.
    let question = if question.is_null() { &[] } else { unsafe { std::slice::from_raw_parts(question, length) } };
    let refuse = |code: &str| reply(to, number, &json!({ "error": { "code": code, "message": code } }));
    let started = catch_unwind(AssertUnwindSafe(|| {
        let Some(running) = running() else { return refuse("engine") };
        let Ok(question) = serde_json::from_slice::<Value>(question) else { return refuse("bad_request") };
        let engine = running.engine.clone();
        // Locked until the handle is in, or a quick answer would leave it there.
        let mut asked = running.asked.lock().unwrap();
        let task = running.runtime.spawn(async move {
            // The inner task turns a panic into an error; aborting this one aborts it.
            let mut work = tokio::task::JoinSet::new();
            work.spawn(async move { engine.ask(&question).await });
            let answer = match work.join_next().await {
                Some(Ok(Ok(value))) => json!({ "ok": value }),
                Some(Ok(Err(error))) => json!({ "error": { "code": error.code(), "message": error.to_string() } }),
                _ => json!({ "error": { "code": "engine", "message": "the engine failed" } }),
            };
            // Whoever takes the number out may answer, so a cancelled question stays silent.
            if running.asked.lock().unwrap().remove(&number).is_some() {
                reply(to, number, &answer);
            }
        });
        asked.insert(number, task.abort_handle());
    }));
    if started.is_err() {
        refuse("engine");
    }
}

/// Ends a question with its requests. No answer comes after this returns.
#[no_mangle]
pub extern "C" fn zentro_cancel(number: i64) {
    let _ = catch_unwind(|| {
        if let Some(task) = running().and_then(|r| r.asked.lock().unwrap().remove(&number)) {
            task.abort();
        }
    });
}

/// # Safety
/// [`answer`] and [`length`] must come from one call of a [`Reply`].
#[no_mangle]
pub unsafe extern "C" fn zentro_free(answer: *mut u8, length: usize) {
    if !answer.is_null() {
        // SAFETY: made by `reply` out of a box with this length.
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(answer, length)) });
    }
}

/// `mpv_stream_cb_info` of libmpv's `stream_cb.h`.
#[repr(C)]
pub struct StreamCallbacks {
    cookie: *mut c_void,
    read: Option<unsafe extern "C" fn(*mut c_void, *mut c_char, u64) -> i64>,
    seek: Option<unsafe extern "C" fn(*mut c_void, i64) -> i64>,
    size: Option<unsafe extern "C" fn(*mut c_void) -> i64>,
    close: Option<unsafe extern "C" fn(*mut c_void)>,
    cancel: Option<unsafe extern "C" fn(*mut c_void)>,
}

/// libmpv reads, seeks and closes from one thread, but may cancel from another.
struct Cookie {
    reader: Mutex<Reader>,
    stop: Stop,
}

const LOADING_FAILED: c_int = -13;
const FAILED: i64 = -1;

/// `mpv_stream_cb_open_ro_fn`: libmpv calls it for addresses of `media::SCHEME`.
///
/// # Safety
/// Only for `mpv_stream_cb_add_ro`, which passes valid pointers.
#[no_mangle]
pub unsafe extern "C" fn zentro_open(_: *mut c_void, address: *mut c_char, info: *mut StreamCallbacks) -> c_int {
    catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: libmpv passes a text that ends with a zero byte.
        let Ok(address) = unsafe { CStr::from_ptr(address) }.to_str() else { return LOADING_FAILED };
        let Some(reader) = running().and_then(|r| r.engine.media.open(address)) else { return LOADING_FAILED };
        let cookie = Box::new(Cookie { reader: Mutex::new(reader), stop: Stop::default() });
        // SAFETY: libmpv owns the struct and gives it to be filled in.
        unsafe {
            *info = StreamCallbacks {
                cookie: Box::into_raw(cookie).cast(),
                read: Some(read),
                seek: Some(seek),
                size: Some(size),
                close: Some(close),
                cancel: Some(cancel),
            };
        }
        0
    }))
    .unwrap_or(LOADING_FAILED)
}

/// # Safety
/// [`cookie`] must come from [`zentro_open`] and not be closed yet.
unsafe fn cookie<'a>(cookie: *mut c_void) -> &'a Cookie {
    // SAFETY: promised by the caller.
    unsafe { &*cookie.cast::<Cookie>() }
}

unsafe extern "C" fn read(at: *mut c_void, buffer: *mut c_char, length: u64) -> i64 {
    catch_unwind(AssertUnwindSafe(|| {
        // SAFETY: libmpv passes its cookie and a buffer of this length. The
        // buffer is only written to.
        let (cookie, buffer) = unsafe {
            std::ptr::write_bytes(buffer, 0, length as usize);
            (cookie(at), std::slice::from_raw_parts_mut(buffer.cast::<u8>(), length as usize))
        };
        let Some(running) = running() else { return FAILED };
        let Ok(mut reader) = cookie.reader.lock() else { return FAILED };
        running.runtime.block_on(async {
            tokio::select! {
                biased;
                () = cookie.stop.wait() => FAILED,
                got = reader.read(buffer) => got.map_or(FAILED, |n| n as i64),
            }
        })
    }))
    .unwrap_or(FAILED)
}

unsafe extern "C" fn seek(at: *mut c_void, to: i64) -> i64 {
    // SAFETY: called by libmpv with its cookie, as in the two below.
    let cookie = unsafe { cookie(at) };
    catch_unwind(AssertUnwindSafe(|| {
        let to = u64::try_from(to).ok()?;
        Some(cookie.reader.lock().ok()?.seek(to)? as i64)
    }))
    .ok()
    .flatten()
    .unwrap_or(FAILED)
}

unsafe extern "C" fn size(at: *mut c_void) -> i64 {
    let cookie = unsafe { cookie(at) };
    cookie.reader.lock().map_or(FAILED, |reader| reader.size() as i64)
}

unsafe extern "C" fn close(at: *mut c_void) {
    // SAFETY: the last call for this cookie, which came out of a box.
    let cookie = unsafe { Box::from_raw(at.cast::<Cookie>()) };
    let _ = catch_unwind(AssertUnwindSafe(|| drop(cookie)));
}

unsafe extern "C" fn cancel(at: *mut c_void) {
    unsafe { cookie(at) }.stop.stop();
}
