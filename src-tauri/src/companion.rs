use super::{chat, show, AppHandle, Manager, Url, HOSTS};

const NEW: &str = "companion-new";
const OPEN: &str = "companion-main";
#[cfg(target_os = "macos")]
use super::{Menu, MenuItem};
#[cfg(target_os = "macos")]
const NEW_LABEL: &str = "New Chat";
#[cfg(target_os = "macos")]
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
pub(super) fn conversation(url: &Url) -> Option<Url> {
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

fn can_navigate(url: &Url) -> bool {
    #[cfg(any(windows, target_os = "macos"))]
    if super::offline::local(url) {
        return true;
    }
    on_site(url)
}

pub(super) fn new_chat(app: &AppHandle) -> tauri::Result<()> {
    let mini = match app.get_webview_window("mini") {
        Some(w) => {
            let url = w.url()?;
            if can_navigate(&url) {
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
    if !can_navigate(&current) {
        return show(&main);
    }
    if let Some(target) = destination(&source, &current) {
        main.navigate(target)?;
    }
    show(&main)?;
    mini.hide()
}

fn destination(source: &Url, current: &Url) -> Option<Url> {
    match conversation(source) {
        Some(saved) => (conversation(current).as_ref() != Some(&saved)).then_some(saved),
        None if !on_site(current) => Some(home()),
        None => None,
    }
}

#[cfg(all(test, any(windows, target_os = "macos")))]
#[test]
fn recover_main_after_disconnect() {
    #[cfg(windows)]
    let offline = "http://tauri.localhost/offline.html";
    #[cfg(target_os = "macos")]
    let offline = "tauri://localhost/offline.html";
    let error: Url = offline.parse().unwrap();
    let saved = home().join("c/123").unwrap();
    assert!(can_navigate(&error));
    assert!(!can_navigate(&format!("{offline}?other").parse().unwrap()));
    assert!(!can_navigate(&"https://auth.openai.com/".parse().unwrap()));
    assert_eq!(destination(&home(), &error), Some(home()));
    assert_eq!(destination(&home(), &saved), None);
    assert_eq!(destination(&saved, &saved), None);
    assert_eq!(destination(&saved, &error), Some(saved));
}

#[cfg(target_os = "macos")]
fn actions(app: &AppHandle) -> tauri::Result<(MenuItem<tauri::Wry>, MenuItem<tauri::Wry>)> {
    Ok((
        MenuItem::with_id(app, NEW, NEW_LABEL, true, Some("CmdOrCtrl+Shift+O"))?,
        MenuItem::with_id(app, OPEN, OPEN_LABEL, true, Some("CmdOrCtrl+Shift+M"))?,
    ))
}

#[cfg(all(test, windows))]
pub(super) static BINDINGS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

#[cfg(windows)]
pub(super) fn dispatch(app: &AppHandle, action: &'static str) {
    // Browser calls must run outside WebView2's synchronous key callback.
    let app = app.clone();
    tauri::async_runtime::spawn_blocking(move || {
        let Some(mini) = app.get_webview_window("mini") else {
            return;
        };
        if !super::foreground_window(&mini) {
            return;
        }
        let result = match action {
            NEW => new_chat(&app),
            OPEN => open_main(&app),
            _ => return,
        };
        if let Err(error) = result {
            eprintln!("Mini Chat: {error}");
        }
    });
}

#[cfg(windows)]
#[derive(Default)]
struct Zoom(std::sync::atomic::AtomicI32);

#[cfg(windows)]
impl Zoom {
    // Store tenths relative to 100% to avoid accumulating rounding errors.
    fn adjust(&self, action: &str) {
        use std::sync::atomic::Ordering::SeqCst;
        // Both WebView2 accelerator handlers run on the same UI thread.
        let next = match action {
            "zoom-in" => (self.0.load(SeqCst) + 1).min(40),
            "zoom-out" => (self.0.load(SeqCst) - 1).max(-5),
            "zoom-reset" => 0,
            _ => return,
        };
        self.0.store(next, SeqCst);
    }

    fn factor(&self) -> f64 {
        f64::from(10 + self.0.load(std::sync::atomic::Ordering::SeqCst)) / 10.
    }
}

#[cfg(windows)]
fn sync_zoom(app: &AppHandle) {
    let factor = app.state::<Zoom>().factor();
    for label in ["main", "mini"] {
        if let Some(chat) = app.get_webview_window(label) {
            if let Err(error) = chat.set_zoom(factor) {
                eprintln!("{label} zoom: {error}");
            }
        }
    }
}

#[cfg(windows)]
pub(super) fn shortcut(key: u32, ctrl: bool, shift: bool, extra: bool) -> Option<&'static str> {
    if ctrl && !extra {
        match key {
            0xbb | 0x6b => return Some("zoom-in"),
            0xbd | 0x6d if !shift => return Some("zoom-out"),
            0x30 | 0x60 if !shift => return Some("zoom-reset"),
            0xbc if !shift => return Some("settings"),
            _ => {}
        }
    }
    if !ctrl || !shift || extra {
        return None;
    }
    match key {
        0x4f => Some(NEW),
        0x4d => Some(OPEN),
        0x53 => Some(super::capture::ID),
        _ => None,
    }
}

#[cfg(windows)]
pub(super) fn bind(window: &super::Window) -> tauri::Result<()> {
    use webview2_com::{AcceleratorKeyPressedEventHandler, Microsoft::Web::WebView2::Win32::*};
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetKeyState, VIRTUAL_KEY, VK_CONTROL, VK_LWIN, VK_MENU, VK_RWIN, VK_SHIFT,
    };
    let is_mini = window.label() == "mini";
    let app = window.app_handle().clone();
    app.manage(Zoom::default());
    let factor = app.state::<Zoom>().factor();
    if factor != 1. {
        window.set_zoom(factor)?;
    }
    window.with_webview(move |platform| {
        let handler = AcceleratorKeyPressedEventHandler::create(Box::new(move |_, args| {
            let Some(args) = args else { return Ok(()) };
            let mut kind = COREWEBVIEW2_KEY_EVENT_KIND::default();
            let mut key = 0;
            let mut status = COREWEBVIEW2_PHYSICAL_KEY_STATUS::default();
            unsafe {
                args.KeyEventKind(&mut kind)?;
                if kind != COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN {
                    return Ok(());
                }
                args.VirtualKey(&mut key)?;
                args.PhysicalKeyStatus(&mut status)?;
            }
            let held = |vk: VIRTUAL_KEY| unsafe { GetKeyState(vk.0 as i32) < 0 };
            let Some(action) = shortcut(
                key,
                held(VK_CONTROL),
                held(VK_SHIFT),
                held(VK_MENU) || held(VK_LWIN) || held(VK_RWIN),
            ) else {
                return Ok(());
            };
            if !is_mini && matches!(action, NEW | OPEN) {
                return Ok(());
            }
            unsafe {
                args.SetHandled(true)?;
            }
            if matches!(action, "zoom-in" | "zoom-out" | "zoom-reset") {
                app.state::<Zoom>().adjust(action);
                // Leave WebView2's synchronous accelerator callback before
                // changing either controller. Always apply the latest value.
                let owner = app.clone();
                tauri::async_runtime::spawn_blocking(move || {
                    let app = owner.clone();
                    let _ = owner.run_on_main_thread(move || sync_zoom(&app));
                });
            } else if !status.WasKeyDown.as_bool() {
                if matches!(action, NEW | OPEN) {
                    dispatch(&app, action);
                } else {
                    let app = app.clone();
                    let label = if is_mini { "mini" } else { "main" };
                    tauri::async_runtime::spawn_blocking(move || {
                        let owner = app.clone();
                        let _ = app.run_on_main_thread(move || {
                            if !owner
                                .get_webview_window(label)
                                .is_some_and(|w| super::foreground_window(&w))
                            {
                                return;
                            }
                            if action == "settings" {
                                let _ = super::settings(&owner);
                            } else {
                                super::capture::start(&owner);
                            }
                        });
                    });
                }
            }
            Ok(())
        }));
        let mut token = 0;
        if let Err(error) = unsafe {
            platform
                .controller()
                .add_AcceleratorKeyPressed(&handler, &mut token)
        } {
            eprintln!("Mini Chat shortcut registration: {error}");
        } else {
            #[cfg(test)]
            if is_mini {
                BINDINGS.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            }
        }
    })
}

#[cfg(windows)]
#[test]
fn exact_shortcuts() {
    for key in 0..=255 {
        for mask in 0..8 {
            let expected = match (key, mask) {
                (0x4f, 3) => Some(NEW),
                (0x4d, 3) => Some(OPEN),
                (0x53, 3) => Some(super::capture::ID),
                (0xbc, 1) => Some("settings"),
                (0xbb | 0x6b, 1 | 3) => Some("zoom-in"),
                (0xbd | 0x6d, 1) => Some("zoom-out"),
                (0x30 | 0x60, 1) => Some("zoom-reset"),
                _ => None,
            };
            assert_eq!(
                shortcut(key, mask & 1 != 0, mask & 2 != 0, mask & 4 != 0),
                expected
            );
        }
    }
}

#[cfg(windows)]
#[test]
fn zoom_steps_and_bounds() {
    let zoom = Zoom::default();
    assert_eq!(zoom.factor(), 1.);
    for _ in 0..60 {
        zoom.adjust("zoom-in");
    }
    assert_eq!(zoom.factor(), 5.);
    zoom.adjust("zoom-out");
    assert_eq!(zoom.factor(), 4.9);
    for _ in 0..60 {
        zoom.adjust("zoom-out");
    }
    assert_eq!(zoom.factor(), 0.5);
    zoom.adjust("zoom-reset");
    assert_eq!(zoom.factor(), 1.);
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
