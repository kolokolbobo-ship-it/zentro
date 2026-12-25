use std::future::Future;
use std::io::Read;
use std::net::SocketAddr;
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::Duration;

use bytes::Bytes;
use http_body_util::{BodyExt, Full};
use hyper::body::Incoming;
use hyper::header::{HeaderMap, HeaderName, HeaderValue, ACCEPT_ENCODING, CONTENT_ENCODING, CONTENT_LENGTH, LOCATION};
use hyper::{Method, Request, Uri};
use hyper_rustls::HttpsConnector;
use hyper_util::client::legacy::connect::dns::Name;
use hyper_util::client::legacy::connect::HttpConnector;
use hyper_util::client::legacy::Client;
use hyper_util::rt::{TokioExecutor, TokioTimer};
use rustls::pki_types::{pem::PemObject, CertificateDer};
use serde_json::Value;

use crate::error::{Error, Result};
use crate::guard;

pub use hyper::body;

/// The certificates the whole app trusts, the same that libmpv gets.
const ROOTS: &[u8] = include_bytes!("../../../assets/certs/roots.pem");

const CONNECT: Duration = Duration::from_secs(6);
const REDIRECTS: usize = 5;
/// The largest page of YouTube is about 2 MB.
const PAGE_LIMIT: usize = 16 * 1024 * 1024;

pub const BROWSER: &str =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";

/// One pool of connections for everything the engine asks. Cloning shares it.
/// Dropping the future of a request cancels it.
#[derive(Clone)]
pub struct HttpClient {
    client: Client<HttpsConnector<HttpConnector<Resolver>>, Full<Bytes>>,
    random: &'static dyn rustls::crypto::SecureRandom,
    guarded: bool,
}

pub struct Answer {
    pub status: u16,
    pub headers: HeaderMap,
    pub body: Bytes,
}

/// An answer whose body is still on its way.
pub struct Opened {
    pub status: u16,
    pub headers: HeaderMap,
    pub body: Incoming,
}

impl Opened {
    /// The whole size of the file, from `Content-Range` or the length.
    pub fn size(&self) -> Option<u64> {
        let text = |name: HeaderName| self.headers.get(name).and_then(|v| v.to_str().ok());
        match text(hyper::header::CONTENT_RANGE) {
            Some(range) => range.rsplit('/').next()?.parse().ok(),
            None => text(CONTENT_LENGTH)?.parse().ok(),
        }
    }

    /// The first byte that the server says it sends.
    pub fn starts_at(&self) -> Option<u64> {
        let range = self.headers.get(hyper::header::CONTENT_RANGE)?.to_str().ok()?;
        range.trim_start_matches("bytes").trim_start().split('-').next()?.parse().ok()
    }
}

impl HttpClient {
    pub fn new() -> Result<Self> {
        Self::build(ROOTS, true)
    }

    /// Without the guard and with certificates of the test's own.
    #[cfg(any(test, feature = "test-util"))]
    pub fn unguarded(roots: Option<&[u8]>) -> Result<Self> {
        Self::build(roots.unwrap_or(ROOTS), false)
    }

    fn build(pem: &[u8], guarded: bool) -> Result<Self> {
        let mut roots = rustls::RootCertStore::empty();
        for certificate in CertificateDer::pem_slice_iter(pem) {
            let certificate = certificate.map_err(|e| Error::Network(format!("certificates: {e}")))?;
            // Old roots that rustls no longer reads are left out, as in a browser.
            let _ = roots.add(certificate);
        }
        if roots.is_empty() {
            return Err(Error::Network("no certificates".into()));
        }
        // The other one, aws-lc, needs CMake and an assembler to build. The note is
        // about a key exchange that ring does not have yet.
        #[allow(deprecated)]
        let provider = Arc::new(rustls::crypto::ring::default_provider());
        let random = provider.secure_random;
        let tls = rustls::ClientConfig::builder_with_provider(provider)
            .with_safe_default_protocol_versions()
            .map_err(|e| Error::Network(e.to_string()))?
            .with_root_certificates(roots)
            .with_no_client_auth();
        let mut tcp = HttpConnector::new_with_resolver(Resolver { guarded });
        tcp.enforce_http(false);
        tcp.set_nodelay(true);
        tcp.set_connect_timeout(Some(CONNECT));
        let builder = hyper_rustls::HttpsConnectorBuilder::new().with_tls_config(tls);
        let https = if guarded { builder.https_only() } else { builder.https_or_http() }.enable_http1().wrap_connector(tcp);
        let client = Client::builder(TokioExecutor::new())
            .pool_timer(TokioTimer::new())
            .pool_idle_timeout(Duration::from_secs(50))
            .pool_max_idle_per_host(4)
            .build(https);
        Ok(Self { client, random, guarded })
    }

    /// Letters that nobody can guess, for the marks YouTube's own apps send.
    pub fn random_id(&self, length: usize) -> String {
        const LETTERS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
        let mut bytes = vec![0; length];
        // Without randomness the marks are only less varied.
        let _ = self.random.fill(&mut bytes);
        bytes.iter().map(|b| LETTERS[(b & 63) as usize] as char).collect()
    }

    /// Whether a request to [`url`] would be let out at all.
    pub fn check(&self, url: &str) -> Result<Uri> {
        if self.guarded {
            guard::check(url)
        } else {
            url.parse().map_err(|_| Error::Blocked("malformed".into()))
        }
    }

    /// Sends one request and follows its redirects, each checked anew.
    async fn send(&self, method: Method, url: &str, headers: &[(&'static str, &str)], body: Bytes, gzip: bool) -> Result<Opened> {
        let mut uri = self.check(url)?;
        let mut body = body;
        let mut method = method;
        for _ in 0..=REDIRECTS {
            let mut request = Request::builder().method(method.clone()).uri(uri.clone());
            for (name, value) in headers {
                let value = HeaderValue::from_str(value).map_err(|_| Error::BadRequest("header".into()))?;
                request = request.header(*name, value);
            }
            if gzip {
                request = request.header(ACCEPT_ENCODING, "gzip");
            }
            let request = request.body(Full::new(body.clone())).map_err(|e| Error::BadRequest(e.to_string()))?;
            let answer = self.client.request(request).await.map_err(network)?;
            let status = answer.status().as_u16();
            let location = answer.headers().get(LOCATION).and_then(|v| v.to_str().ok());
            match (status, location) {
                (301 | 302 | 303 | 307 | 308, Some(location)) => {
                    uri = self.check(&guard::join(&uri, location)?)?;
                    if matches!(status, 301..=303) && method == Method::POST {
                        method = Method::GET;
                        body = Bytes::new();
                    }
                }
                _ => {
                    let (parts, body) = answer.into_parts();
                    return Ok(Opened { status, headers: parts.headers, body });
                }
            }
        }
        Err(Error::Network("too many redirects".into()))
    }

    /// Starts to read [`url`], from byte `range.0` to `range.1` inclusive.
    /// [`patience`] is for the headers; the reader watches over the rest.
    pub async fn open(&self, url: &str, headers: &[(&'static str, &str)], range: Option<(u64, u64)>, patience: Duration) -> Result<Opened> {
        let range = range.map(|(from, to)| format!("bytes={from}-{to}"));
        let mut all = headers.to_vec();
        if let Some(range) = &range {
            all.push(("range", range));
        }
        timed(patience, self.send(Method::GET, url, &all, Bytes::new(), false)).await
    }

    pub async fn get(&self, url: &str, headers: &[(&'static str, &str)], patience: Duration) -> Result<Answer> {
        timed(patience, async { collect(self.send(Method::GET, url, headers, Bytes::new(), true).await?).await }).await
    }

    pub async fn get_json(&self, url: &str, headers: &[(&'static str, &str)], patience: Duration) -> Result<Value> {
        parse(self.get(url, headers, patience).await?)
    }

    pub async fn post_json(&self, url: &str, headers: &[(&'static str, &str)], body: &Value, patience: Duration) -> Result<Value> {
        let mut all = vec![("content-type", "application/json")];
        all.extend_from_slice(headers);
        let body = Bytes::from(body.to_string());
        parse(timed(patience, async { collect(self.send(Method::POST, url, &all, body, true).await?).await }).await?)
    }
}

async fn timed<T>(patience: Duration, work: impl Future<Output = Result<T>>) -> Result<T> {
    tokio::time::timeout(patience, work).await.unwrap_or(Err(Error::Timeout))
}

fn parse(answer: Answer) -> Result<Value> {
    if !(200..300).contains(&answer.status) {
        return Err(Error::Http(answer.status));
    }
    serde_json::from_slice(&answer.body).map_err(|_| Error::Parse("not JSON".into()))
}

async fn collect(opened: Opened) -> Result<Answer> {
    let Opened { status, headers, mut body } = opened;
    let mut raw = Vec::new();
    while let Some(frame) = body.frame().await {
        if let Ok(data) = frame.map_err(|e| Error::Network(e.to_string()))?.into_data() {
            if raw.len() + data.len() > PAGE_LIMIT {
                return Err(Error::TooLarge);
            }
            raw.extend_from_slice(&data);
        }
    }
    let packed = headers.get(CONTENT_ENCODING).is_some_and(|v| v.as_bytes().eq_ignore_ascii_case(b"gzip"));
    let body = if packed { unpack(&raw)? } else { raw };
    Ok(Answer { status, headers, body: body.into() })
}

/// A small packed answer can unfold into gigabytes, so this has a limit too.
fn unpack(packed: &[u8]) -> Result<Vec<u8>> {
    let mut plain = Vec::new();
    flate2::read::MultiGzDecoder::new(packed)
        .take(PAGE_LIMIT as u64 + 1)
        .read_to_end(&mut plain)
        .map_err(|_| Error::Parse("broken gzip".into()))?;
    if plain.len() > PAGE_LIMIT {
        return Err(Error::TooLarge);
    }
    Ok(plain)
}

/// The cause at the bottom of [`error`], without the address asked for.
fn network(error: hyper_util::client::legacy::Error) -> Error {
    let mut cause: &(dyn std::error::Error + 'static) = &error;
    loop {
        if let Some(refused) = cause.downcast_ref::<Refused>() {
            return Error::Blocked(refused.0.clone());
        }
        // An error of the system hides the one inside it from `source`.
        if let Some(inner) = cause.downcast_ref::<std::io::Error>().and_then(|e| e.get_ref()) {
            cause = inner;
            continue;
        }
        match cause.source() {
            Some(next) => cause = next,
            None => return Error::Network(cause.to_string()),
        }
    }
}

#[derive(Debug)]
struct Refused(String);

impl std::fmt::Display for Refused {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} is inside a private network", self.0)
    }
}

impl std::error::Error for Refused {}

/// Looks a name up and gives only the public addresses to connect to, so a
/// name cannot point somewhere else between the check and the connection.
#[derive(Clone)]
pub struct Resolver {
    guarded: bool,
}

type Addresses = std::vec::IntoIter<SocketAddr>;

impl tower_service::Service<Name> for Resolver {
    type Response = Addresses;
    type Error = Box<dyn std::error::Error + Send + Sync>;
    type Future = Pin<Box<dyn Future<Output = std::result::Result<Addresses, Self::Error>> + Send>>;

    fn poll_ready(&mut self, _: &mut Context<'_>) -> Poll<std::result::Result<(), Self::Error>> {
        Poll::Ready(Ok(()))
    }

    fn call(&mut self, name: Name) -> Self::Future {
        let open = !self.guarded || guard::is_trusted(name.as_str());
        Box::pin(async move {
            let mut found: Vec<SocketAddr> = tokio::net::lookup_host((name.as_str(), 0)).await?.collect();
            if !open {
                found.retain(|address| guard::is_public(address.ip()));
                if found.is_empty() {
                    return Err(Refused(name.as_str().to_owned()).into());
                }
            }
            Ok(found.into_iter())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn a_packed_bomb_is_refused() {
        let mut packer = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::fast());
        let zeros = vec![0; 1024 * 1024];
        for _ in 0..20 {
            packer.write_all(&zeros).unwrap();
        }
        assert!(matches!(unpack(&packer.finish().unwrap()), Err(Error::TooLarge)));
    }

    #[test]
    fn random_marks_have_the_length_asked_for() {
        let client = HttpClient::new().unwrap();
        let (a, b) = (client.random_id(16), client.random_id(16));
        assert_eq!(a.len(), 16);
        assert_ne!(a, b);
    }
}
