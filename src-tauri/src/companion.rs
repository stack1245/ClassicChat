use super::{chat, show, AppHandle, Manager, Menu, MenuItem, Url, HOSTS};

const NEW: &str = "companion-new";
const OPEN: &str = "companion-main";
const NEW_LABEL: &str = "New Chat";
const OPEN_LABEL: &str = "Open in Main Window";

fn home() -> Url {
    format!("https://{}/", HOSTS[0])
        .parse()
        .expect("valid home URL")
}

fn on_site(url: &Url) -> bool {
    super::allowed(url)
        && url.host_str() == Some(HOSTS[0])
        && url.username().is_empty()
        && url.password().is_none()
}

fn valid_segment(segment: &str) -> bool {
    !segment.is_empty()
        && segment
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
}

// Only forward saved conversation routes. Never copy query strings, fragments or auth redirects.
fn conversation(url: &Url) -> Option<Url> {
    if !on_site(url) {
        return None;
    }
    let parts: Vec<_> = url.path().trim_end_matches('/').split('/').collect();
    match parts.as_slice() {
        ["", "c", id] if valid_segment(id) => {}
        ["", "g", space, "c", id] if valid_segment(space) && valid_segment(id) => {}
        _ => return None,
    }
    let mut destination = home();
    destination.set_path(url.path().trim_end_matches('/'));
    Some(destination)
}

pub(super) fn new_chat(app: &AppHandle) -> tauri::Result<()> {
    let mini = match app.get_webview_window("mini") {
        Some(w) => {
            let url = w.url()?;
            let can_reset = on_site(&url);
            #[cfg(any(windows, target_os = "macos"))]
            let can_reset = can_reset || super::offline::local(&url);
            if can_reset {
                w.navigate(home())?;
            }
            w
        }
        None => chat(app, "mini")?,
    };
    show(&mini)
}

pub(super) fn open_main(app: &AppHandle) -> tauri::Result<()> {
    let Some(main) = app.get_webview_window("main") else {
        return Ok(());
    };
    let Some(mini) = app.get_webview_window("mini") else {
        return show(&main);
    };
    let source = mini.url()?;
    let current = main.url()?;
    if !on_site(&source) {
        return show(&mini);
    }
    if !on_site(&current) {
        return show(&main);
    }
    if let Some(saved) = conversation(&source) {
        if conversation(&current).as_ref() != Some(&saved) {
            main.navigate(saved)?;
        }
    }
    show(&main)?;
    mini.hide()
}

#[cfg(any(windows, target_os = "macos"))]
fn actions(app: &AppHandle) -> tauri::Result<(MenuItem<tauri::Wry>, MenuItem<tauri::Wry>)> {
    Ok((
        MenuItem::with_id(app, NEW, NEW_LABEL, true, Some("CmdOrCtrl+Shift+O"))?,
        MenuItem::with_id(app, OPEN, OPEN_LABEL, true, Some("CmdOrCtrl+Shift+M"))?,
    ))
}

#[cfg(windows)]
pub(super) fn menu(app: &AppHandle) -> tauri::Result<Menu<tauri::Wry>> {
    let (new, open) = actions(app)?;
    // Keep accelerators in a submenu so the menu bar fits at 360 DIP.
    let actions = tauri::menu::Submenu::with_items(
        app,
        "More",
        true,
        &[&open, &super::capture::menu_item(app)?],
    )?;
    Menu::with_items(app, &[&new, &actions])
}

pub(super) fn install(app: &AppHandle) -> tauri::Result<()> {
    #[cfg(target_os = "macos")]
    {
        let (new, open) = actions(app)?;
        let submenu = tauri::menu::Submenu::with_items(
            app,
            super::MINI,
            true,
            &[&new, &open, &super::capture::menu_item(app)?],
        )?;
        let menu = match app.menu() {
            Some(m) => m,
            None => Menu::default(app)?,
        };
        menu.insert(&submenu, 1)?;
        app.set_menu(menu)?;
    }
    app.on_menu_event(|app, event| {
        let result = match event.id.as_ref() {
            super::capture::ID => return super::capture::start(app),
            NEW => new_chat(app),
            OPEN => open_main(app),
            _ => return,
        };
        if let Err(error) = result {
            eprintln!("Mini Chat: {error}");
        }
    });
    Ok(())
}

#[test]
fn routes() {
    for path in ["/c/0123-abcd", "/g/g-abc_project/c/123"] {
        let mut url = home();
        url.set_path(&format!("{path}/"));
        url.set_query(Some("temporary=1"));
        url.set_fragment(Some("section"));
        let target = conversation(&url).unwrap();
        assert_eq!(target.path(), path);
        assert_eq!(target.query(), None);
        assert_eq!(target.fragment(), None);
    }
    for path in [
        "/",
        "/c/",
        "/c/a/b",
        "/c/a%2Fb",
        "/g//c/id",
        "/auth/callback",
        "/share/abc",
    ] {
        let mut url = home();
        url.set_path(path);
        assert!(conversation(&url).is_none());
    }
    for raw in [
        "https://auth.openai.com/c/id",
        "http://chatgpt.com/c/id",
        "https://user@chatgpt.com/c/id",
        "https://example.org/c/id",
    ] {
        assert!(conversation(&raw.parse().unwrap()).is_none());
    }
}
