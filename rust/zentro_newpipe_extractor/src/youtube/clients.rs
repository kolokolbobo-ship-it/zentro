//! The apps of YouTube that the extractor asks as.
//!
//! From `ClientsConstants`, `InnertubeClientRequestInfo` and
//! `YoutubeParsingHelper.prepareJsonBuilder` of NewPipe Extractor. The three
//! after `VISIONOS` are no longer in NewPipe; they are second ways for the day
//! that one stops working.

use serde_json::{json, Value};

pub struct ClientInfo {
    pub name: &'static str,
    pub number: &'static str,
    pub version: &'static str,
    pub user_agent: &'static str,
    /// Further fields of the `client` object.
    pub extra: &'static [(&'static str, &'static str)],
    pub sdk: Option<u32>,
}

pub const VISIONOS: ClientInfo = ClientInfo {
    name: "VISIONOS",
    number: "101",
    version: "1.04",
    user_agent: "com.google.visionos.youtube/1.04(RealityDevice17,1; U; CPU visionOS 26_6_0 like Mac OS X; US)",
    extra: &[
        ("clientScreen", "WATCH"),
        ("platform", "MOBILE"),
        ("deviceMake", "Apple"),
        ("deviceModel", "RealityDevice17,1"),
        ("osName", "visionOS"),
        ("osVersion", "26.6.0.23O770"),
    ],
    sdk: None,
};

pub const ANDROID_VR: ClientInfo = ClientInfo {
    name: "ANDROID_VR",
    number: "28",
    version: "1.65.10",
    user_agent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
    extra: &[("deviceMake", "Oculus"), ("deviceModel", "Quest 3"), ("osName", "Android"), ("osVersion", "12L")],
    sdk: Some(32),
};

pub const ANDROID: ClientInfo = ClientInfo {
    name: "ANDROID",
    number: "3",
    version: "20.10.38",
    user_agent: "com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip",
    extra: &[("osName", "Android"), ("osVersion", "11")],
    sdk: None,
};

pub const IOS: ClientInfo = ClientInfo {
    name: "IOS",
    number: "5",
    version: "21.02.3",
    user_agent: "com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
    extra: &[("deviceMake", "Apple"), ("deviceModel", "iPhone16,2"), ("osName", "iPhone"), ("osVersion", "18.3.2.22D82")],
    sdk: None,
};

/// Only for the catalogue: its streams need YouTube's own script.
pub const WEB: ClientInfo = ClientInfo {
    name: "WEB",
    number: "1",
    version: "2.20260805.01.00",
    user_agent: crate::http::BROWSER,
    extra: &[("platform", "DESKTOP")],
    sdk: None,
};

/// In the order they are tried.
pub const FOR_STREAMS: [&ClientInfo; 4] = [&VISIONOS, &ANDROID_VR, &ANDROID, &IOS];

impl ClientInfo {
    /// The `context` that starts every request.
    pub fn context(&self, region: &str, visitor: Option<&str>) -> Value {
        // English, because dates and numbers are read from the text.
        let mut client = json!({
            "clientName": self.name, "clientVersion": self.version, "hl": "en", "gl": region, "utcOffsetMinutes": 0,
        });
        for (name, value) in self.extra {
            client[*name] = json!(value);
        }
        if let Some(sdk) = self.sdk {
            client["androidSdkVersion"] = json!(sdk);
        }
        if let Some(visitor) = visitor {
            client["visitorData"] = json!(visitor);
        }
        json!({
            "client": client,
            "request": { "internalExperimentFlags": [], "useSsl": true },
            "user": { "lockedSafetyMode": false },
        })
    }
}
