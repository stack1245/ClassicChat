use super::{companion, offline::PAGE, Url};

fn safe_path(path: &str) -> Option<Url> {
    let mut url = Url::parse("https://chatgpt.com/").unwrap();
    url.set_path(path);
    if path == "/auth/logout" {
        return Some(url);
    }
    companion::conversation(&url).filter(|saved| saved.path() == path)
}

#[cfg(any(windows, test))]
pub fn page(failed: &Url) -> String {
    let path = failed.path().trim_end_matches('/');
    if failed.origin().ascii_serialization() == "https://chatgpt.com"
        && failed.username().is_empty()
        && failed.password().is_none()
        && safe_path(path).is_some()
    {
        format!("{PAGE}#{path}")
    } else {
        PAGE.to_owned()
    }
}

pub fn target(url: &Url) -> Option<Url> {
    let suffix = url.as_str().strip_prefix(PAGE)?;
    if suffix.is_empty() {
        return Some(Url::parse("https://chatgpt.com/").unwrap());
    }
    safe_path(suffix.strip_prefix('#')?)
}

#[test]
fn retry_only_known_routes() {
    for path in ["/auth/logout", "/c/a-1", "/g/g_xyz/c/abc"] {
        let url = format!("https://chatgpt.com{path}");
        let failed = format!("{url}/?token=ignored#pos").parse().unwrap();
        let local = page(&failed);
        assert_eq!(local, format!("{PAGE}#{path}"));
        assert_eq!(target(&local.parse().unwrap()).unwrap().as_str(), url);
    }
    for raw in [
        "https://example.org/c/a",
        "https://chatgpt.com/auth/callback",
        "https://user@chatgpt.com/c/a",
    ] {
        assert_eq!(page(&raw.parse().unwrap()), PAGE);
    }
    for suffix in [
        "?other",
        "#//example.org",
        "#/auth/callback",
        "#/c/a?x",
        "#/c/%2F",
        "#/c/../c/a",
    ] {
        assert!(target(&format!("{PAGE}{suffix}").parse().unwrap()).is_none());
    }
}
