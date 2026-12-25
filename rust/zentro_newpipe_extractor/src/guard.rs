//! Decides where a request may go. Addresses come from servers that anybody
//! can run (Invidious, PeerTube), so none of them may lead into the network of
//! the person who uses the app.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

use hyper::Uri;

use crate::error::{Error, Result};

/// Hosts that a certificate proves to be Google's. Their addresses are not
/// checked: a VPN or a filter on the person's own network may answer for them
/// with an address of its own, and then nothing would play.
const TRUSTED: [&str; 5] = ["youtube.com", "googlevideo.com", "youtubei.googleapis.com", "ytimg.com", "ggpht.com"];

pub fn is_trusted(host: &str) -> bool {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    TRUSTED.iter().any(|t| host == *t || host.strip_suffix(t).is_some_and(|rest| rest.ends_with('.')))
}

/// Whether [`ip`] is out in the internet, not in somebody's own network.
pub fn is_public(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => is_public_v4(ip),
        IpAddr::V6(ip) => is_public_v6(ip),
    }
}

fn is_public_v4(ip: Ipv4Addr) -> bool {
    let [a, b, c, _] = ip.octets();
    !(a == 0
        || a == 10
        || a == 127
        || a >= 224
        || (a == 100 && (64..128).contains(&b))
        || (a == 169 && b == 254)
        || (a == 172 && (16..32).contains(&b))
        || (a == 192 && b == 168)
        || (a == 192 && b == 0 && (c == 0 || c == 2))
        || (a == 192 && b == 88 && c == 99)
        || (a == 198 && b == 51 && c == 100)
        || (a == 203 && b == 0 && c == 113))
    // 198.18.0.0/15 stays allowed: VPN programs answer with it for every name,
    // and it does not belong to any real network.
}

fn is_public_v6(ip: Ipv6Addr) -> bool {
    let s = ip.segments();
    let tail = || Ipv4Addr::new((s[6] >> 8) as u8, s[6] as u8, (s[7] >> 8) as u8, s[7] as u8);
    if let Some(v4) = ip.to_ipv4_mapped() {
        return is_public_v4(v4);
    }
    // Networks without IPv4 reach the rest of the internet through this one.
    if s[..6] == [0x64, 0xff9b, 0, 0, 0, 0] {
        return is_public_v4(tail());
    }
    if s[0] == 0x2002 {
        return is_public_v4(Ipv4Addr::new((s[1] >> 8) as u8, s[1] as u8, (s[2] >> 8) as u8, s[2] as u8));
    }
    (s[0] & 0xe000) == 0x2000 && !(s[0] == 0x2001 && (s[1] == 0 || s[1] == 0xdb8))
}

/// Checks the written form of an address; the numbers behind the name are
/// checked when it is looked up, see `http::Resolver`.
pub fn check(url: &str) -> Result<Uri> {
    let refuse = |why: &str| Error::Blocked(format!("{why} ({})", host_of(url)));
    if url.len() > 16 * 1024 || url.contains(|c: char| c.is_whitespace() || c.is_control() || c == '\\') {
        return Err(refuse("malformed"));
    }
    let uri: Uri = url.split('#').next().unwrap_or("").parse().map_err(|_| refuse("malformed"))?;
    if uri.scheme_str() != Some("https") {
        return Err(refuse("not https"));
    }
    let authority = uri.authority().ok_or_else(|| refuse("no host"))?;
    if authority.as_str().contains('@') {
        return Err(refuse("carries a user name"));
    }
    let host = authority.host();
    if host.is_empty() {
        return Err(refuse("no host"));
    }
    let bare = host.trim_start_matches('[').trim_end_matches(']');
    if let Ok(ip) = bare.parse::<IpAddr>() {
        if !is_public(ip) {
            return Err(refuse("inside a private network"));
        }
    } else if !host.contains('.') || host.ends_with(".local") || host.ends_with(".internal") || host.ends_with(".localhost") {
        return Err(refuse("a local name"));
    }
    Ok(uri)
}

/// The host alone, for messages: the rest of an address may be private.
pub fn host_of(url: &str) -> String {
    let rest = url.split_once("://").map_or(url, |(_, rest)| rest);
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    authority.rsplit('@').next().unwrap_or("").chars().filter(|c| !c.is_control()).take(80).collect()
}

/// Where a redirect from [`from`] to [`location`] leads.
pub fn join(from: &Uri, location: &str) -> Result<String> {
    let origin = format!("https://{}", from.authority().map_or("", |a| a.as_str()));
    if location.contains("://") {
        Ok(location.to_owned())
    } else if let Some(rest) = location.strip_prefix("//") {
        Ok(format!("https://{rest}"))
    } else if location.starts_with('/') {
        Ok(format!("{origin}{location}"))
    } else if location.is_empty() || location.contains(':') {
        Err(Error::Blocked("redirect without an address".into()))
    } else {
        let folder = from.path().rsplit_once('/').map_or("", |(folder, _)| folder);
        Ok(format!("{origin}{folder}/{location}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn addresses_inside_a_network_are_not_public() {
        for ip in [
            "0.0.0.0", "10.1.2.3", "127.0.0.1", "100.64.0.1", "169.254.169.254", "172.16.0.1", "172.31.255.255", "192.168.0.1",
            "192.0.0.1", "224.0.0.1", "255.255.255.255", "::", "::1", "fe80::1", "fc00::1", "fd12::1", "ff02::1", "::ffff:127.0.0.1",
            "::ffff:192.168.1.1", "64:ff9b::7f00:1", "64:ff9b::a00:1", "2002:7f00:1::", "2002:c0a8:101::", "2001::1", "2001:db8::1", "::127.0.0.1",
        ] {
            assert!(!is_public(ip.parse().unwrap()), "{ip}");
        }
    }

    #[test]
    fn addresses_of_the_internet_are_public() {
        for ip in ["8.8.8.8", "172.32.0.1", "192.169.0.1", "100.128.0.1", "198.18.0.5", "2a00:1450:4001::1", "::ffff:8.8.8.8", "64:ff9b::808:808"] {
            assert!(is_public(ip.parse().unwrap()), "{ip}");
        }
    }

    #[test]
    fn only_plain_https_addresses_pass() {
        assert!(check("https://video.blender.org/w/1?a=b#c").is_ok());
        for url in [
            "http://example.com/", "file:///etc/passwd", "ftp://example.com/", "https://", "https://user@example.com/", "https://a.b@127.0.0.1/",
            "https://localhost/", "https://127.0.0.1/", "https://127.0.0.1:8911/", "https://[::1]/", "https://[::ffff:10.0.0.1]/", "https://192.168.1.1/admin",
            "https://router.local/", "https://intranet/", "https://exa mple.com/", "https://example.com\\@evil.com/", "https://example.com/\r\nHost: x", "", "data:text/plain,1",
        ] {
            assert!(matches!(check(url), Err(Error::Blocked(_))), "{url}");
        }
    }

    #[test]
    fn trust_needs_the_whole_name() {
        assert!(is_trusted("rr1---sn-4g5e6n7s.googlevideo.com") && is_trusted("www.youtube.com") && is_trusted("YouTube.com."));
        assert!(!is_trusted("evilyoutube.com") && !is_trusted("youtube.com.evil.org") && !is_trusted("googleapis.com"));
    }

    #[test]
    fn redirects_are_joined_like_a_browser_does() {
        let from: Uri = "https://a.org/x/y?z=1".parse().unwrap();
        for (location, to) in [("/n", "https://a.org/n"), ("n", "https://a.org/x/n"), ("//b.org/n", "https://b.org/n"), ("http://b.org/", "http://b.org/")] {
            assert_eq!(join(&from, location).unwrap(), to);
        }
        assert!(join(&from, "javascript:1").is_err());
    }

    #[test]
    fn messages_name_only_the_host() {
        assert_eq!(host_of("https://user:secret@host.org/path?token=1"), "host.org");
    }
}
