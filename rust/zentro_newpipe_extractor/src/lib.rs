//! Finds the streams and the catalogue of YouTube without a Java runtime.
//!
//! This is a derived work of NewPipe Extractor by Team NewPipe and its
//! contributors, <https://github.com/TeamNewPipe/NewPipeExtractor>, commit
//! `def45736808393c2fd9bef01377c9fd6749ead47`, licensed GPL-3.0-or-later. The
//! file `NEWPIPE.md` beside this crate lists what was taken from where.

pub mod error;
pub mod guard;
pub mod http;
pub mod model;
pub mod base64;
pub mod provider;
pub mod text;
pub mod youtube;

pub use error::{Error, Result, Unavailable};
pub use http::HttpClient;
pub use provider::{BoxFuture, Capabilities, Provider};
