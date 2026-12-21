#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod companion;
mod prefs;
use prefs::{change, snapshot, Model};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use tauri::{
    menu::{CheckMenuItem, Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    webview::{NewWindowResponse, PageLoadEvent},
    AppHandle, Manager, Url, WebviewUrl, WebviewWindow as Window, WebviewWindowBuilder as Builder,
    WindowEvent,
};
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use tauri_plugin_opener::OpenerExt;
use tauri_plugin_window_state::{AppHandleExt, StateFlags};

const NAME: &str = "ClassicChat";
const SETTINGS: &str = "Settings…";
const TOP: &str = "Always on Top";
const CLASSIC: &str = "Classic Mode";
const MINI: &str = "Mini Chat";
const SHOW: &str = "Show / Hide ClassicChat";
const QUIT: &str = "Quit ClassicChat";
// TODO(verify): confirm OAuth redirects, popup origins and IdP embedded-browser support.
const HOSTS: &[&str] = &[
    "chatgpt.com",
    "auth.openai.com",
    "auth0.openai.com",
    "openai.auth0.com",
    "accounts.google.com",
    "appleid.apple.com",
    "account.apple.com",
    "login.live.com",
    "login.microsoftonline.com",
    "login.microsoft.com",
];
static NEXT: AtomicUsize = AtomicUsize::new(1);
static DOWN: AtomicBool = AtomicBool::new(false);
fn flags() -> StateFlags {
    StateFlags::SIZE | StateFlags::POSITION | StateFlags::MAXIMIZED
}
fn allowed(url: &Url) -> bool {
    url.scheme() == "https"
        && url.port().is_none()
        && url.host_str().is_some_and(|h| HOSTS.contains(&h))
}
fn navigate(app: &AppHandle, url: &Url) -> bool {
    if allowed(url) {
        return true;
    }
    if matches!(url.scheme(), "https" | "http") {
        let _ = app.opener().open_url(url.as_str(), None::<&str>);
    }
    false
}
fn remote<'a>(app: &'a AppHandle, label: &str, url: Url) -> Builder<'a, tauri::Wry, AppHandle> {
    let nav = app.clone();
    let popup = app.clone();
    Builder::new(app, label, WebviewUrl::External(url))
        .title(NAME)
        .on_navigation(move |url| navigate(&nav, url))
        .on_new_window(move |url, features| {
            if navigate(&popup, &url) {
                let label = format!("auth-{}", NEXT.fetch_add(1, Ordering::Relaxed));
                if let Ok(window) = remote(&popup, &label, url)
                    .window_features(features)
                    .build()
                {
                    return NewWindowResponse::Create { window };
                }
            }
            NewWindowResponse::Deny
        })
}
fn style(enabled: bool) -> String {
    include_str!("../../ui/classic.js")
        .replace("__ORIGIN__", &format!("\"https://{}\"", HOSTS[0]))
        .replace("__ENABLED__", &enabled.to_string())
        .replace(
            "__CSS__",
            &serde_json::to_string(include_str!("../../ui/classic.css")).unwrap(),
        )
}
fn companion_origin(left: i32, top: i32, width: u32, height: u32, scale: f64) -> (f64, f64) {
    (
        left as f64 / scale + ((width as f64 / scale - 420.) / 2.).max(0.),
        top as f64 / scale + (height as f64 / scale - 640. - 24.).max(0.),
    )
}
#[test]
fn companion_placement() {
    assert_eq!(companion_origin(0, 0, 1920, 1040, 1.), (750., 376.));
    assert_eq!(companion_origin(-1920, 0, 1920, 1080, 2.), (-690., 0.));
}
fn chat(app: &AppHandle, label: &str) -> tauri::Result<Window> {
    let settings = snapshot(app);
    let url = format!("https://{}/", HOSTS[0]).parse().unwrap();
    let mut b = remote(app, label, url)
        .disable_drag_drop_handler()
        .visible(false)
        .always_on_top(settings.always_on_top)
        .initialization_script(style(settings.classic_mode))
        .on_page_load(|w, p| {
            if p.event() == PageLoadEvent::Finished && p.url().host_str() == Some(HOSTS[0]) {
                let _ = w.eval(style(snapshot(w.app_handle()).classic_mode));
            }
        });
    if label == "mini" {
        b = b
            .inner_size(420., 640.)
            .min_inner_size(320., 400.)
            .skip_taskbar(true);
        #[cfg(windows)]
        {
            b = b.title(MINI);
        }
        if let Some(m) = app.primary_monitor()? {
            let area = m.work_area();
            let scale = m.scale_factor();
            let (x, y) = companion_origin(
                area.position.x,
                area.position.y,
                area.size.width,
                area.size.height,
                scale,
            );
            b = b.position(x, y);
        }
    } else {
        b = b
            .inner_size(1040., 760.)
            .min_inner_size(480., 400.)
            .center();
    }
    let w = b.build()?;
    #[cfg(windows)]
    if label == "mini" {
        let client = w.inner_size()?;
        w.set_menu(companion::menu(app)?)?;
        w.set_size(client)?;
    }
    {
        let pos = w.outer_position()?;
        let size = w.outer_size()?;
        if !w.available_monitors()?.iter().any(|m| {
            let a = m.position();
            let s = m.size();
            pos.x < a.x + s.width as i32
                && pos.x + size.width as i32 > a.x
                && pos.y >= a.y - 10
                && pos.y < a.y + s.height as i32
        }) {
            w.center()?;
        }
    }
    Ok(w)
}
fn show(w: &Window) -> tauri::Result<()> {
    if w.is_minimized()? {
        w.unminimize()?;
    }
    w.show()?;
    w.set_focus()?;
    tauri::Webview::set_focus(w.as_ref())
}
fn toggle(app: &AppHandle, label: &str) -> tauri::Result<()> {
    if let Some(w) = app.get_webview_window(label) {
        if w.is_visible()? && w.is_focused()? && !w.is_minimized()? {
            w.hide()
        } else {
            show(&w)
        }
    } else if label == "mini" {
        show(&chat(app, label)?)
    } else {
        Ok(())
    }
}
fn settings(app: &AppHandle) -> tauri::Result<()> {
    if let Some(w) = app.get_webview_window("settings") {
        return show(&w);
    }
    Builder::new(app, "settings", WebviewUrl::App("settings.html".into()))
        .title(SETTINGS.trim_end_matches('…'))
        .inner_size(520., 720.)
        .min_inner_size(380., 480.)
        .center()
        .on_navigation(|url| {
            matches!(
                (url.scheme(), url.host_str()),
                ("tauri", Some("localhost")) | ("http" | "https", Some("tauri.localhost"))
            ) && url.path() == "/settings.html"
        })
        .on_new_window(|_, _| NewWindowResponse::Deny)
        .build()?;
    Ok(())
}
fn quit(app: &AppHandle) {
    let _ = app.save_window_state(flags());
    app.exit(0);
}
struct Checks {
    top: CheckMenuItem<tauri::Wry>,
    classic: CheckMenuItem<tauri::Wry>,
}
fn tray(app: &AppHandle) -> tauri::Result<()> {
    companion::install(app)?;
    let p = snapshot(app);
    let item = |id: &str, text: &str| MenuItem::with_id(app, id, text, true, None::<&str>);
    let top = CheckMenuItem::with_id(app, "top", TOP, true, p.always_on_top, None::<&str>)?;
    let classic =
        CheckMenuItem::with_id(app, "classic", CLASSIC, true, p.classic_mode, None::<&str>)?;
    let menu = Menu::with_items(
        app,
        &[
            &item("show", SHOW)?,
            &item("mini", MINI)?,
            &top,
            &classic,
            &item("settings", SETTINGS)?,
            &item("quit", QUIT)?,
        ],
    )?;
    app.manage(Checks { top, classic });
    TrayIconBuilder::new()
        .icon(app.default_window_icon().unwrap().clone())
        .tooltip(NAME)
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_tray_icon_event(|t, e| {
            if matches!(
                e,
                TrayIconEvent::Click {
                    button: MouseButton::Left,
                    button_state: MouseButtonState::Up,
                    ..
                }
            ) {
                let _ = toggle(t.app_handle(), "main");
            }
        })
        .on_menu_event(|app, e| {
            let p = snapshot(app);
            match e.id.as_ref() {
                "show" => {
                    let _ = toggle(app, "main");
                }
                "mini" => {
                    let _ = toggle(app, "mini");
                }
                "top" => {
                    let _ = change(app, serde_json::json!({"alwaysOnTop":!p.always_on_top}));
                }
                "classic" => {
                    let _ = change(app, serde_json::json!({"classicMode":!p.classic_mode}));
                }
                "settings" => {
                    let _ = settings(app);
                }
                "quit" => quit(app),
                _ => (),
            }
        })
        .build(app)?;
    Ok(())
}
fn main() {
    let result = tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            if let Some(w) = app.get_webview_window("main") {
                let _ = show(&w);
            }
        }))
        .plugin(tauri_plugin_store::Builder::new().build())
        .plugin(
            tauri_plugin_opener::Builder::new()
                .open_js_links_on_click(false)
                .build(),
        )
        .plugin(
            tauri_plugin_window_state::Builder::default()
                .with_filter(|label| matches!(label, "main" | "mini"))
                .with_state_flags(flags())
                .build(),
        )
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(|app, _, event| {
                    if event.state == ShortcutState::Released {
                        DOWN.store(false, Ordering::Relaxed);
                    } else if !DOWN.swap(true, Ordering::Relaxed) {
                        let _ = toggle(app, &snapshot(app).launcher_target);
                    }
                })
                .build(),
        )
        .invoke_handler(tauri::generate_handler![
            prefs::get_settings,
            prefs::update_settings
        ])
        .setup(|app| {
            let a = app.handle();
            a.manage(Model::load(a)?);
            tray(a)?;
            let w = chat(a, "main")?;
            if !snapshot(a).start_hidden {
                show(&w)?;
            }
            Ok(())
        })
        .on_window_event(|w, e| {
            if w.label() == "main" {
                if let WindowEvent::CloseRequested { api, .. } = e {
                    api.prevent_close();
                    if snapshot(w.app_handle()).close_to_tray {
                        let _ = w.hide();
                    } else {
                        quit(w.app_handle());
                    }
                }
            }
        })
        .build(tauri::generate_context!());
    let app = match result {
        Ok(app) => app,
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1);
        }
    };
    app.run(|_app, _event| {
        #[cfg(target_os = "macos")]
        if let tauri::RunEvent::Reopen {
            has_visible_windows: false,
            ..
        } = _event
        {
            if let Some(w) = _app.get_webview_window("main") {
                let _ = show(&w);
            }
        }
    });
}
#[test]
fn origins() {
    for host in HOSTS {
        assert!(allowed(&format!("https://{host}/").parse().unwrap()));
    }
    for s in [
        "https://chatgpt.com.example.org",
        "http://chatgpt.com",
        "https://chatgpt.com@other.test",
        "https://chatgpt.com:8443",
        "javascript:void(0)",
        "data:,x",
        "file:///x",
        "tauri://localhost",
        "about:blank",
    ] {
        assert!(!allowed(&s.parse().unwrap()));
    }
}

#[cfg(all(test, target_os = "windows"))]
mod desktop_test;
