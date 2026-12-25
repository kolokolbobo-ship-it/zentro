use std::fmt;

pub type Result<T> = std::result::Result<T, Error>;

/// Why a platform refuses to show a video. After
/// `YoutubeStreamExtractor.checkPlayabilityStatus` of NewPipe Extractor.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Unavailable {
    AgeRestricted,
    Private,
    BotCheck,
    MusicPremium,
    Paid,
    MembersOnly,
    Region,
    AccountTerminated,
    NotLiveYet,
    Other,
}

#[derive(Debug, Clone)]
pub enum Error {
    /// The connection could not be made or broke off.
    Network(String),
    Timeout,
    Http(u16),
    /// The address is not one the app may visit.
    Blocked(String),
    /// More data than any honest answer has.
    TooLarge,
    /// The answer is not what the platform used to send.
    Parse(String),
    Unavailable(Unavailable, String),
    Unsupported,
    BadRequest(String),
}

impl Error {
    /// A name that the app can act upon.
    pub fn code(&self) -> &'static str {
        match self {
            Error::Network(_) => "network",
            Error::Timeout => "timeout",
            Error::Http(_) => "http",
            Error::Blocked(_) => "blocked",
            Error::TooLarge => "too_large",
            Error::Parse(_) => "parse",
            Error::Unsupported => "unsupported",
            Error::BadRequest(_) => "bad_request",
            Error::Unavailable(reason, _) => match reason {
                Unavailable::AgeRestricted => "age_restricted",
                Unavailable::Private => "private",
                Unavailable::BotCheck => "bot_check",
                Unavailable::MusicPremium => "music_premium",
                Unavailable::Paid => "paid",
                Unavailable::MembersOnly => "members_only",
                Unavailable::Region => "region",
                Unavailable::AccountTerminated => "account_terminated",
                Unavailable::NotLiveYet => "not_live_yet",
                Unavailable::Other => "unavailable",
            },
        }
    }

    /// Whether no other way of asking the same platform can help.
    pub fn is_final(&self) -> bool {
        matches!(
            self,
            Error::Unavailable(
                Unavailable::Private
                    | Unavailable::Paid
                    | Unavailable::MembersOnly
                    | Unavailable::MusicPremium
                    | Unavailable::AccountTerminated
                    | Unavailable::NotLiveYet,
                _
            )
        )
    }
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Network(what) => write!(f, "connection failed: {what}"),
            Error::Timeout => write!(f, "timed out"),
            Error::Http(status) => write!(f, "HTTP {status}"),
            Error::Blocked(what) => write!(f, "address refused: {what}"),
            Error::TooLarge => write!(f, "the answer is too large"),
            Error::Parse(what) => write!(f, "unexpected answer: {what}"),
            Error::Unavailable(_, reason) => write!(f, "{reason}"),
            Error::Unsupported => write!(f, "not supported by this source"),
            Error::BadRequest(what) => write!(f, "bad request: {what}"),
        }
    }
}

impl std::error::Error for Error {}
