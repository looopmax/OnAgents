//! One consented public HTTPS GET. Never use the account client, proxies,
//! cookies, redirects, page subresources or a second DNS lookup.
use super::plan::Output;
use onagents_tools::scoped::TEXT_MAX;
use reqwest::{header, redirect, Client, Url};
use std::{net::IpAddr, time::Duration};

const BLOCKED: &str = "仅允许公开 HTTPS 网页，请移除账号、端口、查询参数与片段。";
const ERROR: &str = "网页不可用。请检查网络、目标证书或地址后重新申请。";
const UNSUPPORTED: &str = "仅支持不超过 32 KiB 的 UTF-8 公开文本网页，不接受跳转或附件。";

pub(super) fn validate(raw: &str) -> Result<Url, String> {
    if raw.len() > 1024
        || !raw.starts_with("https://")
        || raw.contains(['@', '\\', '?', '#'])
        || !raw.bytes().all(|b| b.is_ascii_graphic())
    {
        return Err(BLOCKED.into());
    }
    let url = Url::parse(raw).map_err(|_| BLOCKED)?;
    let host = url.domain().ok_or(BLOCKED)?;
    if host.len() > 253
        || !host.contains('.')
        || host.split('.').any(|s| {
            s.is_empty()
                || s.len() > 63
                || s.starts_with('-')
                || s.ends_with('-')
                || !s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
        })
        || matches!(
            host.rsplit('.').next(),
            Some(
                "lan"
                    | "localhost"
                    | "internal"
                    | "local"
                    | "home"
                    | "arpa"
                    | "onion"
                    | "invalid"
                    | "test"
            )
        )
        || url.port().is_some()
        || url.password().is_some()
        || !url.username().is_empty()
        || url.query().is_some()
        || url.fragment().is_some()
        || !url.as_str().starts_with("https://")
    {
        return Err(BLOCKED.into());
    }
    Ok(url)
}

fn public(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let [a, b, c, _] = ip.octets();
            !matches!(
                (a, b, c),
                (0 | 10 | 127 | 224..=255, _, _)
                    | (100, 64..=127, _)
                    | (169, 254, _)
                    | (172, 16..=31, _)
                    | (192, 0, 0 | 2)
                    | (192, 88, 99)
                    | (192, 168, _)
                    | (198, 18..=19, _)
                    | (198, 51, 100)
                    | (203, 0, 113)
            )
        }
        IpAddr::V6(ip) => {
            let [a, b, ..] = ip.segments();
            (0x2000..=0x3fff).contains(&a)
                && a != 0x2002
                && !(a == 0x2001 && (b < 0x200 || b == 0xdb8))
                && !(a == 0x3fff && b < 0x1000)
        }
    }
}

// The renderer receives a plain string only. Strip markup for readability,
// without constructing a browser DOM, running scripts or following links.
fn visible(html: &str) -> String {
    let mut out = String::new();
    let mut rest = html;
    let mut ignore = String::new();
    while let Some((text, tail)) = rest.split_once('<') {
        if ignore.is_empty() {
            out.push_str(text);
            out.push(' ');
        }
        let Some((tag, after)) = tail.split_once('>') else {
            rest = "";
            break;
        };
        let name = tag
            .split_ascii_whitespace()
            .next()
            .unwrap_or("")
            .to_ascii_lowercase();
        if ignore.is_empty()
            && matches!(
                name.as_str(),
                "head" | "script" | "style" | "template" | "svg" | "iframe"
            )
        {
            ignore = format!("/{name}");
        } else if name == ignore {
            ignore.clear();
        }
        rest = after;
    }
    if ignore.is_empty() {
        out.push_str(rest);
    }
    out.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&nbsp;", " ")
        .replace("&amp;", "&")
}

pub(super) async fn fetch(url: Url) -> Result<Output, String> {
    let host = url.domain().ok_or(BLOCKED)?;
    let addrs: Vec<_> = tokio::net::lookup_host((format!("{host}."), 443))
        .await
        .map_err(|_| ERROR)?
        .collect();
    if addrs.is_empty() || !addrs.iter().all(|a| public(a.ip())) {
        return Err(BLOCKED.into());
    }
    get(url, &addrs, Client::builder()).await
}

async fn get(
    url: Url,
    addrs: &[std::net::SocketAddr],
    builder: reqwest::ClientBuilder,
) -> Result<Output, String> {
    let host = url.domain().ok_or(BLOCKED)?;
    let client = builder
        .https_only(true)
        .no_proxy()
        .referer(false)
        .redirect(redirect::Policy::none())
        .resolve_to_addrs(host, addrs)
        .connect_timeout(Duration::from_secs(4))
        .timeout(Duration::from_secs(8))
        .build()
        .map_err(|_| ERROR)?;
    let mut response = client
        .get(url)
        .header(header::ACCEPT, "text/plain, text/html, text/markdown")
        .header(header::ACCEPT_ENCODING, "identity")
        .send()
        .await
        .map_err(|_| ERROR)?;
    let media = response
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|x| x.to_str().ok())
        .unwrap_or("")
        .split(';')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    if response.status() != reqwest::StatusCode::OK
        || response.remote_addr().is_none_or(|r| !addrs.contains(&r))
        || response
            .content_length()
            .is_some_and(|n| n > TEXT_MAX as u64)
        || response.headers().contains_key(header::CONTENT_DISPOSITION)
        || !matches!(
            media.as_str(),
            "text/plain" | "text/markdown" | "text/html" | "application/json"
        )
    {
        return Err(UNSUPPORTED.into());
    }
    let mut result = Vec::new();
    while let Some(part) = response.chunk().await.map_err(|_| ERROR)? {
        if result.len() + part.len() > TEXT_MAX {
            return Err(UNSUPPORTED.into());
        }
        result.extend_from_slice(&part);
    }
    if media == "text/html" {
        result = visible(std::str::from_utf8(&result).map_err(|_| UNSUPPORTED)?).into_bytes();
    }
    Output::text(result)
}

#[cfg(test)]
mod tls;

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn public_https_has_no_credentials_or_local_routes() {
        assert!(validate("https://agentclientprotocol.com/robots.txt").is_ok());
        for raw in [
            "http://example.com",
            "https://127.0.0.1",
            "https://[::1]",
            "https://foo.local",
            "https://username:pass@example.com",
            "https://example.com:8443",
            "https://example.com/?q=1",
            "https://example.com/#link",
            "https://localhost",
            "https://0x7f000001",
            "https://example.com\\x",
        ] {
            assert!(validate(raw).is_err(), "{raw}");
        }
        for ip in [
            "127.0.0.1",
            "::1",
            "::ffff:10.0.0.1",
            "10.1.1.1",
            "192.168.1.1",
            "172.29.1.1",
            "100.100.100.200",
            "169.254.169.254",
            "2002:7f00:1::",
            "198.18.0.1",
            "fe80::1",
            "fc00::1",
            "64:ff9b::7f00:1",
        ] {
            assert!(!public(ip.parse().unwrap()), "{ip}");
        }
        assert!(public("1.1.1.1".parse().unwrap()));
        assert!(public("2606:4700:4700::1111".parse().unwrap()));
    }
    #[test]
    fn never_execute_page_actions() {
        assert_eq!(visible("<head><title>no</title></head><script>write()</script><div>hi &amp; hello</div><img src='x'><a href='x'>open</a>"),"hi & hello open");
    }
    #[tokio::test]
    #[ignore = "opt in to a public HTTPS request"]
    async fn live_small_public_text() {
        let out = fetch(validate("https://example.com/").unwrap())
            .await
            .unwrap();
        assert!(String::from_utf8(out.bytes)
            .unwrap()
            .contains("Example Domain"));
    }
}
