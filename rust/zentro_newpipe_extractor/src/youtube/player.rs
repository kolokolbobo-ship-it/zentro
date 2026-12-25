//! Reads the answer of the `player` endpoint. A port of the parts of
//! `YoutubeStreamExtractor` and `YoutubeParsingHelper` of NewPipe Extractor
//! named at each function.

use serde_json::Value;

use crate::text::{decode, number, query, text};
use crate::error::{Error, Result, Unavailable};
use crate::guard;
use crate::model::{AudioKind, AudioStream, FileLayout, StreamInfo, Subtitle, VideoStream};

pub fn parse(answer: &Value, id: &str, cpn: &str) -> Result<StreamInfo> {
    check_playable(&answer["playabilityStatus"])?;
    let details = &answer["videoDetails"];
    // From `isPlayerResponseNotValid`: YouTube answers robots with another video.
    if details["videoId"].as_str() != Some(id) {
        return Err(Error::Parse("the answer is about another video".into()));
    }
    let data = &answer["streamingData"];
    let mut info = StreamInfo {
        source: "youtube",
        video_id: id.to_owned(),
        title: details["title"].as_str().unwrap_or_default().to_owned(),
        duration_ms: number(&details["lengthSeconds"]).unwrap_or(0) * 1000,
        is_live: answer["playabilityStatus"].get("liveStreamability").is_some(),
        expires_in_seconds: number(&data["expiresInSeconds"]),
        subtitles: subtitles(answer),
        ..StreamInfo::default()
    };
    if info.is_live {
        let playlist = data["hlsManifestUrl"].as_str().ok_or_else(|| Error::Parse("the broadcast has no playlist".into()))?;
        guard::check(playlist)?;
        info.hls_url = Some(playlist.to_owned());
        return Ok(info);
    }
    for format in list(&data["formats"]) {
        info.video.extend(video(format, true, cpn));
    }
    for format in list(&data["adaptiveFormats"]) {
        match format["mimeType"].as_str().unwrap_or("").split('/').next() {
            Some("video") => info.video.extend(video(format, false, cpn)),
            Some("audio") => info.audio.extend(audio(format, cpn)),
            _ => {}
        }
    }
    if info.video.is_empty() {
        return Err(Error::Parse("no stream has an address".into()));
    }
    Ok(info)
}

fn list(value: &Value) -> impl Iterator<Item = &Value> {
    value.as_array().into_iter().flatten()
}

/// From `YoutubeStreamExtractor.checkPlayabilityStatus`.
fn check_playable(status: &Value) -> Result<()> {
    let state = status["status"].as_str().unwrap_or("OK");
    if state.eq_ignore_ascii_case("ok") {
        return Ok(());
    }
    let reason = status["reason"].as_str().unwrap_or("This video is unavailable");
    let messages: String = list(&status["messages"]).filter_map(Value::as_str).collect();
    let has = |part: &str| reason.contains(part) || messages.contains(part);
    let kind = match state {
        _ if state == "AGE_VERIFICATION_REQUIRED" || state == "AGE_CHECK_REQUIRED" => Unavailable::AgeRestricted,
        "LOGIN_REQUIRED" if has("a bot") => Unavailable::BotCheck,
        "LOGIN_REQUIRED" if has("confirm your age") || has("inappropriate for some users") => Unavailable::AgeRestricted,
        "LOGIN_REQUIRED" if has("private") => Unavailable::Private,
        "LIVE_STREAM_OFFLINE" => Unavailable::NotLiveYet,
        _ if has("Music Premium") => Unavailable::MusicPremium,
        _ if has("payment") => Unavailable::Paid,
        _ if has("members") => Unavailable::MembersOnly,
        _ if has("country") => Unavailable::Region,
        _ if has("terminated") || has("account") && has("closed") => Unavailable::AccountTerminated,
        _ if has("private") => Unavailable::Private,
        _ => Unavailable::Other,
    };
    Err(Error::Unavailable(kind, reason.to_owned()))
}

/// From `buildAndAddItagInfoToList`. A stream without an address of its own is
/// left out: the apps this crate asks as get plain addresses, and to read the
/// locked ones takes YouTube's script. So is one in pieces (`OTF`), which
/// needs a DASH manifest, and libmpv does not survive those.
fn address(format: &Value, cpn: &str) -> Option<String> {
    let url = format["url"].as_str()?;
    if format["type"].as_str() == Some("FORMAT_STREAM_TYPE_OTF") || !format["drmFamilies"].is_null() || query(url, "n").is_some() {
        return None;
    }
    guard::check(url).ok()?;
    Some(format!("{url}&cpn={cpn}"))
}

/// `video/mp4; codecs="avc1.64002A, mp4a.40.2"` as `mp4` and `avc1.64002A`.
fn kind(format: &Value) -> (String, String) {
    let mime = format["mimeType"].as_str().unwrap_or("");
    let container = mime.split(['/', ';']).nth(1).unwrap_or("").trim();
    let codec = mime.split('"').nth(1).unwrap_or("").split(',').next().unwrap_or("").trim();
    (container.to_owned(), codec.to_owned())
}

fn layout(format: &Value) -> FileLayout {
    FileLayout { size: number(&format["contentLength"]), index_end: number(&format["indexRange"]["end"]) }
}

fn video(format: &Value, has_audio: bool, cpn: &str) -> Option<VideoStream> {
    // Nothing in Zentro shows HDR yet, and every such picture has a plain twin.
    let transfer = format["colorInfo"]["transferCharacteristics"].as_str().unwrap_or("");
    if transfer.contains("2084") || transfer.contains("ARIB") {
        return None;
    }
    // Without a size it cannot be checked, and was refused every time.
    let file = layout(format);
    file.size?;
    let (container, codec) = kind(format);
    Some(VideoStream {
        url: address(format, cpn)?,
        container,
        codec,
        width: number(&format["width"])? as u32,
        height: number(&format["height"])? as u32,
        fps: number(&format["fps"]).unwrap_or(30) as u32,
        bitrate: number(&format["bitrate"]).unwrap_or(0),
        has_audio,
        file,
    })
}

fn audio(format: &Value, cpn: &str) -> Option<AudioStream> {
    // The same sound with loud and quiet brought closer together.
    if format["isDrc"].as_bool() == Some(true) {
        return None;
    }
    let url = address(format, cpn)?;
    let (container, codec) = kind(format);
    let track = &format["audioTrack"];
    let track_id = track["id"].as_str().filter(|id| !id.is_empty()).map(str::to_owned);
    let kind = track_kind(&url);
    Some(AudioStream {
        container,
        codec,
        bitrate: number(&format["bitrate"]).unwrap_or(0),
        // Ids have the form `en-US.4`.
        language: track_id.as_deref().map(|id| id.split('.').next().unwrap_or(id).to_owned()),
        label: track["displayName"].as_str().unwrap_or_default().to_owned(),
        is_default: track_id.is_none() || track["audioIsDefault"].as_bool() == Some(true),
        kind,
        track_id,
        file: layout(format),
        url,
    })
}

/// From `YoutubeParsingHelper.extractAudioTrackType`, but read from the address,
/// where the same tags stand in plain text.
fn track_kind(url: &str) -> AudioKind {
    let tags = query(url, "xtags").map(decode).unwrap_or_default();
    match tags.split(':').find_map(|tag| tag.strip_prefix("acont=")) {
        Some("original") => AudioKind::Original,
        Some("dubbed" | "dubbed-auto") => AudioKind::Dubbed,
        Some("descriptive") => AudioKind::Descriptive,
        Some("secondary") => AudioKind::Secondary,
        _ => AudioKind::Unknown,
    }
}

/// From `YoutubeStreamExtractor.getSubtitles`.
fn subtitles(answer: &Value) -> Vec<Subtitle> {
    let tracks = &answer["captions"]["playerCaptionsTracklistRenderer"]["captionTracks"];
    let mut found: Vec<Subtitle> = Vec::new();
    for track in list(tracks) {
        let (Some(language), Some(url)) = (track["languageCode"].as_str(), track["baseUrl"].as_str()) else { continue };
        let url: String = match url.split_once('?') {
            Some((path, rest)) => {
                let kept: Vec<&str> = rest.split('&').filter(|p| !p.starts_with("fmt=") && !p.starts_with("tlang=")).collect();
                format!("{path}?{}&fmt=vtt", kept.join("&"))
            }
            None => continue,
        };
        let is_auto_generated = track["vssId"].as_str().is_some_and(|id| id.starts_with("a.")) || track["kind"].as_str() == Some("asr");
        if guard::check(&url).is_err() || found.iter().any(|s| s.language == language && s.is_auto_generated == is_auto_generated) {
            continue;
        }
        found.push(Subtitle { url, language: language.to_owned(), label: text(&track["name"]), is_auto_generated });
    }
    found
}

/// The address of the best stream in a live playlist, or none when its sound
/// comes separately and the player needs the whole playlist. Given the whole,
/// libmpv also opens the subtitles and waits for them for good.
pub fn best_variant(playlist: &str) -> Option<String> {
    let lines: Vec<&str> = playlist.lines().map(str::trim).collect();
    let mut best: Option<(u64, &str)> = None;
    for pair in lines.windows(2) {
        let Some(facts) = pair[0].strip_prefix("#EXT-X-STREAM-INF:") else { continue };
        let fact = |name: &str| facts.split(',').find_map(|f| f.strip_prefix(name));
        if fact("AUDIO=").is_some() {
            return None;
        }
        let rate = fact("BANDWIDTH=").and_then(|v| v.parse().ok()).unwrap_or(0);
        if guard::check(pair[1]).is_ok() && best.is_none_or(|(most, _)| rate > most) {
            best = Some((rate, pair[1]));
        }
    }
    best.map(|(_, url)| url.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn refusal(status: &str, reason: &str) -> &'static str {
        parse(&json!({ "playabilityStatus": { "status": status, "reason": reason } }), "x", "c").unwrap_err().code()
    }

    #[test]
    fn refusals_are_told_apart() {
        for (status, reason, code) in [
            ("LOGIN_REQUIRED", "Sign in to confirm your age", "age_restricted"),
            ("LOGIN_REQUIRED", "Sign in to confirm you’re not a bot", "bot_check"),
            ("LOGIN_REQUIRED", "This is a private video. Please sign in", "private"),
            ("UNPLAYABLE", "The uploader has not made this video available in your country", "region"),
            ("UNPLAYABLE", "Join this channel to get access to members-only content", "members_only"),
            ("UNPLAYABLE", "This video requires payment to watch", "paid"),
            ("UNPLAYABLE", "This video is only available to Music Premium members", "music_premium"),
            ("ERROR", "This video is no longer available because the YouTube account associated with this video has been terminated.", "account_terminated"),
            ("ERROR", "This video is unavailable", "unavailable"),
            ("LIVE_STREAM_OFFLINE", "This live event will begin in 2 hours.", "not_live_yet"),
        ] {
            assert_eq!(refusal(status, reason), code, "{reason}");
        }
    }

    fn answer(format: Value) -> Value {
        json!({ "videoDetails": { "videoId": "x", "lengthSeconds": "10" }, "streamingData": { "adaptiveFormats": [
            { "url": "https://r1.googlevideo.com/v?itag=137", "mimeType": "video/mp4; codecs=\"avc1.640028\"", "width": 1920, "height": 1080, "contentLength": "99", "indexRange": { "end": "9" } },
            format,
        ] } })
    }

    #[test]
    fn a_voice_over_keeps_its_language_and_kind() {
        let info = parse(
            &answer(json!({ "url": "https://r1.googlevideo.com/v?xtags=acont%3Ddubbed-auto%3Alang%3Dru", "mimeType": "audio/mp4; codecs=\"mp4a.40.2\"",
                "bitrate": 130000, "audioTrack": { "id": "ru.10", "displayName": "Russian", "audioIsDefault": false } })),
            "x",
            "cpn1",
        )
        .unwrap();
        let sound = &info.audio[0];
        assert_eq!((sound.track_id.as_deref(), sound.language.as_deref(), sound.kind, sound.is_default), (Some("ru.10"), Some("ru"), AudioKind::Dubbed, false));
        assert!(info.video[0].url.ends_with("&cpn=cpn1"));
        assert_eq!((info.video[0].file.size, info.video[0].file.index_end, info.video[0].codec.as_str()), (Some(99), Some(9), "avc1.640028"));
    }

    #[test]
    fn streams_that_cannot_play_are_left_out() {
        for format in [
            json!({ "signatureCipher": "s=1&url=x", "mimeType": "audio/mp4" }),
            json!({ "url": "https://r1.googlevideo.com/v?n=abc", "mimeType": "audio/mp4" }),
            json!({ "url": "https://r1.googlevideo.com/v?a=b", "mimeType": "audio/mp4", "isDrc": true }),
            json!({ "url": "https://192.168.0.1/v?a=b", "mimeType": "audio/mp4" }),
            json!({ "url": "https://r1.googlevideo.com/v?a=b", "mimeType": "audio/mp4", "type": "FORMAT_STREAM_TYPE_OTF" }),
        ] {
            assert!(parse(&answer(format.clone()), "x", "c").unwrap().audio.is_empty(), "{format}");
        }
    }

    #[test]
    fn an_answer_about_another_video_is_refused() {
        assert_eq!(parse(&answer(Value::Null), "y", "c").unwrap_err().code(), "parse");
    }

    #[test]
    fn the_best_live_stream_is_taken_unless_sound_is_apart() {
        let list = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=5,RESOLUTION=1x1\nhttps://a.org/low\n#EXT-X-STREAM-INF:BANDWIDTH=9\nhttps://a.org/high\n";
        assert_eq!(best_variant(list).as_deref(), Some("https://a.org/high"));
        assert_eq!(best_variant(&list.replace("BANDWIDTH=9", "BANDWIDTH=9,AUDIO=\"1\"")), None);
        assert_eq!(best_variant("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=5\nfile:///c:/x\n"), None);
    }
}
