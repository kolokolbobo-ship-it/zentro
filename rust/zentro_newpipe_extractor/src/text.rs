//! Numbers, times and dates as YouTube writes them in English.

use serde_json::Value;

/// From `YoutubeParsingHelper.getTextFromObject`: the three forms of a text.
pub fn text(value: &Value) -> String {
    if let Some(plain) = value["simpleText"].as_str().or_else(|| value["content"].as_str()).or_else(|| value.as_str()) {
        return plain.to_owned();
    }
    value["runs"].as_array().into_iter().flatten().filter_map(|run| run["text"].as_str()).collect()
}

/// YouTube sends some numbers as text.
pub fn number(value: &Value) -> Option<u64> {
    value.as_u64().or_else(|| value.as_str()?.parse().ok())
}

/// From `Utils.mixedNumberWordToLong`: `4,510,754 views` or `4.5M views`.
pub fn count(text: &str) -> Option<u64> {
    let text = text.trim();
    if text.get(..3).is_some_and(|start| start.eq_ignore_ascii_case("no ")) {
        return Some(0);
    }
    let digits: String = text.chars().take_while(|c| c.is_ascii_digit() || matches!(c, ',' | '.')).filter(|c| *c != ',').collect();
    let value: f64 = digits.parse().ok()?;
    let after = text.trim_start_matches(|c: char| c.is_ascii_digit() || matches!(c, ',' | '.')).trim_start();
    let mut letters = after.chars();
    let factor = match (letters.next(), letters.next().is_none_or(|c| !c.is_alphabetic())) {
        (Some('K' | 'k'), true) => 1e3,
        (Some('M'), true) => 1e6,
        (Some('B'), true) => 1e9,
        _ => 1.0,
    };
    Some((value * factor).round() as u64)
}

/// `1:02:03` as seconds.
pub fn clock(text: &str) -> Option<u64> {
    let parts: Vec<u64> = text.trim().split(':').map(|part| part.parse().ok()).collect::<Option<_>>()?;
    (2..=3).contains(&parts.len()).then(|| parts.iter().fold(0, |sum, part| sum * 60 + part))
}

/// From `TimeAgoParser`: how many seconds ago `2 months ago` was.
pub fn ago(text: &str) -> Option<i64> {
    let text = text.trim().strip_suffix("ago")?;
    let mut words = text.split_whitespace().skip_while(|word| word.parse::<i64>().is_err());
    let amount: i64 = words.next()?.parse().ok()?;
    let unit = match words.next()?.trim_end_matches('s') {
        "second" => 1,
        "minute" => 60,
        "hour" => 3600,
        "day" => 86_400,
        "week" => 7 * 86_400,
        "month" => 30 * 86_400,
        "year" => 365 * 86_400,
        _ => return None,
    };
    amount.checked_mul(unit)
}

/// `2014-11-10T07:05:55-08:00`, or only the date, as seconds since 1970.
pub fn date(text: &str) -> Option<i64> {
    let part = |from: usize, to: usize| text.get(from..to)?.parse::<i64>().ok();
    let (year, month, day) = (part(0, 4)?, part(5, 7)?, part(8, 10)?);
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return None;
    }
    // Days since 1970 of the Gregorian calendar, with years that begin in March.
    let y = if month <= 2 { year - 1 } else { year };
    let day_of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    let days = 365 * y + y.div_euclid(4) - y.div_euclid(100) + y.div_euclid(400) + day_of_year - 719_468;
    let mut seconds = days * 86_400;
    if let (Some(h), Some(m), Some(s)) = (part(11, 13), part(14, 16), part(17, 19)) {
        seconds += h * 3600 + m * 60 + s;
        let zone = text.get(19..).unwrap_or("").trim_start_matches(|c: char| c == '.' || c.is_ascii_digit());
        if let (Some(sign @ ('+' | '-')), Some(h), Some(m)) =
            (zone.chars().next(), zone.get(1..3).and_then(|v| v.parse::<i64>().ok()), zone.get(4..6).and_then(|v| v.parse::<i64>().ok()))
        {
            seconds -= (h * 3600 + m * 60) * if sign == '-' { -1 } else { 1 };
        }
    }
    Some(seconds)
}

/// The still encoded value of [`name`] in the query of [`url`].
pub fn query<'a>(url: &'a str, name: &str) -> Option<&'a str> {
    let query = url.split_once('?')?.1.split('#').next()?;
    query.split('&').find_map(|pair| pair.split_once('=').filter(|(key, _)| *key == name).map(|(_, value)| value))
}

pub fn decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut plain = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let hex = |i: usize| bytes.get(i).and_then(|b| (*b as char).to_digit(16));
        if let (b'%', Some(high), Some(low)) = (bytes[at], hex(at + 1), hex(at + 2)) {
            plain.push((high * 16 + low) as u8);
            at += 3;
        } else {
            plain.push(if bytes[at] == b'+' { b' ' } else { bytes[at] });
            at += 1;
        }
    }
    String::from_utf8_lossy(&plain).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts() {
        for (text, value) in [
            ("4,510,754 views", Some(4_510_754)), ("4.5M views", Some(4_500_000)), ("532M subscribers", Some(532_000_000)), ("1K videos", Some(1000)),
            ("No views", Some(0)), ("1 view", Some(1)), ("12 Blenders", Some(12)), ("7 months", Some(7)), ("@MrBeast", None), ("", None), ("Номер", None),
        ] {
            assert_eq!(count(text), value, "{text}");
        }
    }

    #[test]
    fn times_and_dates() {
        assert_eq!((clock("1:27"), clock("1:02:03"), clock("LIVE"), clock("12")), (Some(87), Some(3723), None, None));
        assert_eq!((ago("2 months ago"), ago("Streamed 3 days ago"), ago("1 year ago"), ago("ago"), ago("Premieres")), (Some(5_184_000), Some(259_200), Some(31_536_000), None, None));
        assert_eq!(date("1970-01-01"), Some(0));
        assert_eq!(date("2014-11-10T07:05:55-08:00"), Some(1_415_631_955));
        assert_eq!(date("2026-06-03T15:42:47.900Z"), Some(1_780_501_367));
        assert_eq!(date("2000-02-29T00:00:00+01:00"), Some(951_778_800));
        assert_eq!((date("soon"), date("2020-13-01"), date("")), (None, None, None));
    }

    #[test]
    fn queries() {
        let url = "https://a.org/p?n=1&xtags=acont%3Doriginal%3Alang%3Den&m=";
        assert_eq!((query(url, "n"), query(url, "tags"), query(url, "m")), (Some("1"), None, Some("")));
        assert_eq!(decode(query(url, "xtags").unwrap()), "acont=original:lang=en");
        assert_eq!(decode("%D0%AF+%zz%"), "Я %zz%");
    }
}
