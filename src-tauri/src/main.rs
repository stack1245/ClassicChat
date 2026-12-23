#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod app_info;
mod capture;
mod companion;
#[cfg(windows)]
mod context_menu;
#[cfg(windows)]
mod jumplist;
#[cfg(all(target_os = "macos", mac_window_test))]
mod mac_window_test;
#[cfg(windows)]
mod offline;
#[cfg(target_os = "macos")]
#[path = "offline_mac.rs"]
mod offline;
mod prefs;
#[cfg(windows)]
mod recording;
#[cfg(any(windows, target_os = "macos"))]
mod retry;
#[cfg(windows)]
mod tray_style;
use prefs::{change, snapshot, Model};
#[cfg(any(not(windows), test))]
use std::sync::atomic::AtomicBool;
use std::sync::atomic::{AtomicUsize, Ordering};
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
const TOP: &str = "Main Window Always on Top";
const CLASSIC: &str = "Classic Mode";
const MINI: &str = "Mini Chat";
const SHOW: &str = "Open ClassicChat window";
#[cfg(target_os = "macos")]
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
#[cfg(not(windows))]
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
    #[cfg(any(windows, target_os = "macos"))]
    let chat_window = matches!(label, "main" | "mini");
    let nav = app.clone();
    let popup = app.clone();
    #[cfg(windows)]
    let opener_label = label.to_owned();
    Builder::new(app, label, WebviewUrl::External(url))
        .title(NAME)
        .on_navigation(move |url| {
            #[cfg(any(windows, target_os = "macos"))]
            if chat_window && offline::local(url) {
                return true;
            }
            navigate(&nav, url)
        })
        .on_new_window(move |url, features| {
            if navigate(&popup, &url) {
                let label = format!("auth-{}", NEXT.fetch_add(1, Ordering::Relaxed));
                let builder = remote(&popup, &label, url).window_features(features);
                // Keep authentication above its opener, including a topmost
                // companion, without making it topmost over unrelated apps.
                #[cfg(windows)]
                let builder = {
                    let Some(opener) = popup.get_webview_window(&opener_label) else {
                        return NewWindowResponse::Deny;
                    };
                    let Ok(owned) = builder.owner(&opener) else {
                        return NewWindowResponse::Deny;
                    };
                    owned
                };
                match builder.build() {
                    Ok(window) => return NewWindowResponse::Create { window },
                    Err(_) => eprintln!("Unable to create authentication window"),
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
mod placement;
struct MainCreated;
struct MiniCreated;
#[cfg(target_os = "macos")]
struct FirstMiniPlacement(AtomicBool);

fn configure_bounds(app: &AppHandle, w: &Window) -> tauri::Result<()> {
    let mini = w.label() == "mini";
    let first = if mini {
        app.manage(MiniCreated)
    } else {
        app.manage(MainCreated)
    };
    let scale = w.scale_factor()?;
    let outer = w.outer_size()?;
    let inner = w.inner_size()?;
    // Classic specifies outer bounds. Account for platform chrome and the native menu.
    let client = |width, height| placement::client_size((width, height), scale, outer, inner);
    w.set_min_size(Some(client(360., if mini { 280. } else { 340. })))?;
    if first {
        let saved = std::fs::read(
            app.path()
                .app_config_dir()?
                .join(tauri_plugin_window_state::DEFAULT_FILENAME),
        )
        .ok()
        .and_then(|bytes| serde_json::from_slice::<serde_json::Value>(&bytes).ok())
        .is_some_and(|state| state[w.label()]["width"].as_u64().unwrap_or(0) > 0);
        if !saved {
            w.set_size(if mini {
                client(440., 572.)
            } else {
                let default = client(912., 596.);
                #[cfg(windows)]
                let default = match w.current_monitor()?.or(w.primary_monitor()?) {
                    Some(m) => placement::fit_main(default, outer, inner, m.work_area().size),
                    None => default,
                };
                default
            })?;
            if mini {
                placement::prepare(w, true)?;
                #[cfg(target_os = "macos")]
                app.manage(FirstMiniPlacement(AtomicBool::new(true)));
            } else {
                placement::center(w)?;
            }
        }
    }
    Ok(())
}
fn chat(app: &AppHandle, label: &str) -> tauri::Result<Window> {
    let settings = snapshot(app);
    let url = format!("https://{}/", HOSTS[0]).parse().unwrap();
    let mut b = remote(app, label, url)
        .disable_drag_drop_handler()
        .visible(false)
        .always_on_top(label == "mini" || settings.always_on_top)
        .initialization_script(style(settings.classic_mode))
        .on_page_load(|w, p| {
            if p.event() == PageLoadEvent::Finished && p.url().host_str() == Some(HOSTS[0]) {
                let _ = w.eval(style(snapshot(w.app_handle()).classic_mode));
            }
        });
    if label == "mini" {
        b = b
            .inner_size(440., 572.)
            .maximizable(false)
            .skip_taskbar(true);
        #[cfg(windows)]
        {
            b = b.title(MINI);
        }
    } else {
        b = b.inner_size(912., 596.).center();
    }
    let w = b.build()?;
    #[cfg(windows)]
    if label == "mini" {
        placement::display::watch(&w)?;
    }
    #[cfg(windows)]
    capture::track(&w)?;
    #[cfg(any(windows, target_os = "macos"))]
    offline::install(&w)?;
    #[cfg(windows)]
    companion::bind(&w)?;
    #[cfg(windows)]
    context_menu::bind(&w)?;
    configure_bounds(app, &w)?;
    placement::recover(&w)?;
    Ok(w)
}
fn show(w: &Window) -> tauri::Result<()> {
    show_on(w, placement::DisplayTarget::Pointer)
}

fn open_companion(app: &AppHandle) -> tauri::Result<()> {
    let mini = match app.get_webview_window("mini") {
        Some(window) => window,
        None => chat(app, "mini")?,
    };
    // Explicit Windows shell commands restore the existing companion in place.
    #[cfg(windows)]
    let target = placement::DisplayTarget::Current;
    #[cfg(not(windows))]
    let target = placement::DisplayTarget::Pointer;
    show_on(&mini, target)
}

fn show_on(w: &Window, target: placement::DisplayTarget) -> tauri::Result<()> {
    let restoring = w.is_minimized()?;
    #[cfg(windows)]
    let needs_focus_check = restoring || !w.is_visible()?;
    if restoring {
        w.unminimize()?;
    }
    if w.label() == "mini" {
        placement::recall(w, target)?;
    }
    // The monitor layout can change while a window is hidden in the tray.
    if matches!(w.label(), "main" | "mini") {
        placement::recover(w)?;
    }
    w.show()?;
    #[cfg(target_os = "macos")]
    if w.label() == "mini"
        && w.try_state::<FirstMiniPlacement>()
            .is_some_and(|pending| pending.0.swap(false, Ordering::Relaxed))
    {
        placement::align_visible_mini(w)?;
    }
    w.set_focus()?;
    tauri::Webview::set_focus(w.as_ref())?;
    #[cfg(windows)]
    if needs_focus_check && matches!(w.label(), "main" | "mini") {
        check_restored_focus(w.clone());
    }
    Ok(())
}

#[cfg(windows)]
fn check_restored_focus(w: Window) {
    // A native show or restore can finish after WebView2's initial MoveFocus.
    // Only repair focus left on the frame itself, never reactivate a window.
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(250));
        let restored = w.clone();
        let _ = w.run_on_main_thread(move || {
            if let Err(error) = repair_frame_focus(&restored) {
                eprintln!("{} restore focus: {error}", restored.label());
            }
        });
    });
}

// GetFocus is thread-local. Call only on the window's UI thread.
#[cfg(windows)]
fn repair_frame_focus(restored: &Window) -> tauri::Result<bool> {
    use windows::Win32::UI::{
        Input::KeyboardAndMouse::GetFocus,
        WindowsAndMessaging::{GetForegroundWindow, IsIconic, IsWindowVisible},
    };
    let frame = windows::Win32::Foundation::HWND(restored.hwnd()?.0);
    if unsafe {
        GetForegroundWindow() == frame
            && IsWindowVisible(frame).as_bool()
            && !IsIconic(frame).as_bool()
            && GetFocus() == frame
    } {
        tauri::Webview::set_focus(restored.as_ref())?;
        return Ok(true);
    }
    Ok(false)
}
fn toggle(app: &AppHandle, label: &str) -> tauri::Result<()> {
    if let Some(w) = app.get_webview_window(label) {
        #[cfg(windows)]
        let active = foreground_window(&w);
        #[cfg(not(windows))]
        let active = w.is_focused()?;
        if w.is_visible()? && !w.is_minimized()? && (label == "mini" || active) {
            #[cfg(windows)]
            if label == "mini" && active {
                shortcut_origin::restore(w.hwnd()?);
            }
            w.hide()?;
            #[cfg(windows)]
            if label == "mini" && active {
                // Windows chooses the previous foreground window. If it chooses
                // our main frame, finish the handoff without activating it.
                if let Some(main) = app.get_webview_window("main") {
                    check_restored_focus(main);
                }
            }
            Ok(())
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
fn log_out(app: &AppHandle) -> tauri::Result<()> {
    #[cfg(windows)]
    return end_session(app, |app| {
        let _ = app.save_window_state(flags());
        app.request_restart();
    });
    #[cfg(not(windows))]
    end_session(app)
}

fn end_session(
    app: &AppHandle,
    #[cfg(windows)] cleared: impl Fn(&AppHandle) + Clone + Send + 'static,
) -> tauri::Result<()> {
    let Some(main) = app.get_webview_window("main") else {
        return Ok(());
    };
    show(&main)?;
    for (label, window) in app.webview_windows() {
        if label == "mini" || label.starts_with("auth-") || label.starts_with("selection-") {
            // Logout must discard the companion even when ordinary close hides it.
            let result = if cfg!(windows) && label == "mini" {
                window.destroy()
            } else {
                window.close()
            };
            if let Err(error) = result {
                eprintln!("Close during logout: {error}");
            }
        }
    }
    // Only explicit tray logout clears the app's shared web profile. Keep
    // native settings and window state, including when the service is offline.
    #[cfg(windows)]
    {
        use webview2_com::{
            ClearBrowsingDataCompletedHandler,
            Microsoft::Web::WebView2::Win32::{ICoreWebView2Profile2, ICoreWebView2_13},
        };
        use windows::core::Interface;
        let window = main.clone();
        let finish = move |result: windows::core::Result<()>| {
            if let Err(error) = result {
                eprintln!("Clear local web data: {error}");
            } else {
                cleared(main.app_handle());
                return;
            }
            if let Err(error) = main.navigate("https://chatgpt.com/auth/logout".parse().unwrap()) {
                eprintln!("Logout navigation: {error}");
            }
        };

        window.with_webview(move |platform| {
            let fallback = finish.clone();
            let done = ClearBrowsingDataCompletedHandler::create(Box::new(move |result| {
                finish(result);
                Ok(())
            }));
            let started = unsafe {
                platform.controller().CoreWebView2().and_then(|view| {
                    view.cast::<ICoreWebView2_13>()?
                        .Profile()?
                        .cast::<ICoreWebView2Profile2>()?
                        .ClearBrowsingDataAll(&done)
                })
            };
            if let Err(error) = started {
                fallback(Err(error));
            }
        })
    }
    #[cfg(target_os = "macos")]
    {
        extern "C" {
            fn classicchat_logout(view: *mut std::ffi::c_void);
        }
        main.with_webview(|platform| unsafe { classicchat_logout(platform.inner()) })
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    main.navigate("https://chatgpt.com/auth/logout".parse().unwrap())
}
fn quit(app: &AppHandle) {
    let _ = app.save_window_state(flags());
    app.exit(0);
}

fn handle_window_event(w: &tauri::Window, event: &WindowEvent) {
    #[cfg(windows)]
    if w.label() == "mini"
        && matches!(
            event,
            WindowEvent::Focused(false)
                | WindowEvent::Destroyed
                | WindowEvent::CloseRequested { .. }
        )
    {
        shortcut_origin::clear();
    }
    let WindowEvent::CloseRequested { api, .. } = event else {
        return;
    };
    if w.label() != "main" && !(cfg!(windows) && w.label() == "mini") {
        return;
    }
    api.prevent_close();
    if w.label() == "main" && !snapshot(w.app_handle()).close_to_tray {
        quit(w.app_handle());
    } else if let Err(error) = w.hide() {
        eprintln!("Hide {} on close: {error}", w.label());
    }
}
struct Checks {
    top: CheckMenuItem<tauri::Wry>,
    classic: CheckMenuItem<tauri::Wry>,
}
fn reload(w: &Window) -> tauri::Result<()> {
    #[cfg(any(windows, target_os = "macos"))]
    if let Some(target) = retry::target(&w.url()?) {
        return w.navigate(target);
    }
    #[cfg(windows)]
    {
        use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
        use windows::core::HSTRING;
        // Ignore the HTTP cache for this navigation only. Keep profile data.
        w.with_webview(|platform| unsafe {
            let Ok(view) = platform.controller().CoreWebView2() else {
                eprintln!("Reload: WebView2 unavailable");
                return;
            };
            let fallback = view.clone();
            let done =
                CallDevToolsProtocolMethodCompletedHandler::create(Box::new(move |result, _| {
                    if result.is_err() {
                        fallback.Reload()?;
                    }
                    Ok(())
                }));
            if view
                .CallDevToolsProtocolMethod(
                    &HSTRING::from("Page.reload"),
                    &HSTRING::from(r#"{"ignoreCache":true}"#),
                    &done,
                )
                .is_err()
            {
                let _ = view.Reload();
            }
        })
    }
    #[cfg(not(windows))]
    w.reload()
}

fn reload_chats(app: &AppHandle) {
    for label in [
        #[cfg(windows)]
        "mini",
        "main",
    ] {
        if let Some(window) = app.get_webview_window(label) {
            #[cfg(windows)]
            if label == "mini" && window.url().is_ok_and(|u| u.host_str() == Some(HOSTS[0])) {
                // Ask only whether the companion can reload. Never copy the
                // draft into native state or another conversation.
                let mini = window.clone();
                let idle = r#"(() => {
                    if (location.origin !== 'https://chatgpt.com') return false;
                    const editors = document.querySelectorAll('#prompt-textarea, textarea, [contenteditable=true], [role=textbox]');
                    for (const editor of editors) {
                        if ((editor.value ?? editor.textContent ?? '').length) return false;
                    }
                    if (getSelection()?.toString().length) return false;
                    return !document.querySelector('[data-testid="stop-button"],[data-testid="remove-file-button"],[data-testid="composer-attachment"]');
                })()"#;
                if let Err(error) = window.eval_with_callback(idle, move |answer| {
                    if answer == "true" {
                        if let Err(error) = reload(&mini) {
                            eprintln!("Reload companion: {error}");
                        }
                    }
                }) {
                    eprintln!("Check companion before reload: {error}");
                }
                continue;
            }
            if let Err(error) = reload(&window) {
                eprintln!("Reload {label}: {error}");
            }
        }
    }
}
fn tray_click(app: &AppHandle) -> tauri::Result<()> {
    toggle(app, "mini")
}
fn tray(app: &AppHandle) -> tauri::Result<()> {
    companion::install(app)?;
    let p = snapshot(app);
    let item = |id: &str, text: &str| MenuItem::with_id(app, id, text, true, None::<&str>);
    let top = CheckMenuItem::with_id(app, "top", TOP, true, p.always_on_top, None::<&str>)?;
    let classic =
        CheckMenuItem::with_id(app, "classic", CLASSIC, true, p.classic_mode, None::<&str>)?;
    #[cfg(windows)]
    let menu = Menu::with_items(
        app,
        &[
            &item("info", &app_info::label(app))?,
            &item("reload", "Reload")?,
            &item("show", SHOW)?,
            &item("mini", "Open companion window")?,
            &item("logout", "Log out")?,
            &item("quit", "Quit")?,
        ],
    )?;
    #[cfg(target_os = "macos")]
    let menu = Menu::with_items(
        app,
        &[
            &item("info", &app_info::label(app))?,
            &item("reload", "Reload")?,
            &item("show", SHOW)?,
            &item("mini", "Open companion window")?,
            &capture::menu_item(app)?,
            &top,
            &classic,
            &item("settings", SETTINGS)?,
            &item("logout", "Log Out")?,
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
                let _ = tray_click(t.app_handle());
            }
        })
        .on_menu_event(|app, e| {
            let p = snapshot(app);
            match e.id.as_ref() {
                "info" => {
                    if let Err(error) = app_info::copy(app) {
                        eprintln!("Copy app info: {error}");
                    }
                }
                "show" => {
                    if let Some(w) = app.get_webview_window("main") {
                        let _ = show(&w);
                    }
                }
                "mini" => {
                    let _ = open_companion(app);
                }
                "reload" => reload_chats(app),
                "top" => {
                    let _ = change(app, serde_json::json!({"alwaysOnTop":!p.always_on_top}));
                }
                "classic" => {
                    let _ = change(app, serde_json::json!({"classicMode":!p.classic_mode}));
                }
                "settings" => {
                    let _ = settings(app);
                }
                "logout" => {
                    if let Err(error) = log_out(app) {
                        eprintln!("Log Out: {error}");
                    }
                }
                "quit" => quit(app),
                _ => (),
            }
        })
        .build(app)?;
    #[cfg(windows)]
    tray_style::install();
    Ok(())
}
#[cfg(windows)]
fn task(args: &[String]) -> Option<&str> {
    match args {
        [_, action]
            if matches!(
                action.as_str(),
                jumplist::MINI | jumplist::RELOAD | jumplist::QUIT | jumplist::STARTUP
            ) =>
        {
            Some(action)
        }
        _ => None,
    }
}
#[cfg(windows)]
fn foreground_window(w: &Window) -> bool {
    use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;
    w.hwnd()
        .is_ok_and(|h| h.0 == unsafe { GetForegroundWindow() }.0)
}

#[cfg(windows)]
mod shortcut_origin {
    use windows::Win32::{Foundation::HWND, UI::WindowsAndMessaging::*};

    // Only the foreground window's identity is retained, never its contents.
    static ORIGIN: std::sync::Mutex<Option<(usize, u32, u32)>> = std::sync::Mutex::new(None);

    fn identity(window: HWND) -> Option<(usize, u32, u32)> {
        let mut pid = 0;
        let thread = unsafe { GetWindowThreadProcessId(window, Some(&mut pid)) };
        (thread != 0
            && pid != 0
            && unsafe { IsWindowVisible(window).as_bool() && !IsIconic(window).as_bool() })
        .then_some((window.0 as usize, pid, thread))
    }

    pub fn remember() {
        let origin = identity(unsafe { GetForegroundWindow() });
        *ORIGIN.lock().unwrap() = origin;
    }

    pub fn clear() {
        ORIGIN.lock().unwrap().take();
    }

    pub fn restore(mini: HWND) {
        let saved = ORIGIN.lock().unwrap().take();
        if let Some((handle, _, _)) = saved {
            let target = HWND(handle as *mut _);
            if target != mini
                && identity(target) == saved
                && unsafe { GetForegroundWindow() } == mini
            {
                // Let the previous app restore its own caret and selection.
                let _ = unsafe { SetForegroundWindow(target) };
            }
        }
    }
}

#[cfg(windows)]
fn launch_shortcut(app: &AppHandle) -> tauri::Result<()> {
    // Only a live, focused recorder may consume a press. A normal launcher
    // never depends on a reply from the settings WebView.
    if let Some(panel) = app.get_webview_window("settings").filter(foreground_window) {
        if recording::take(&panel) {
            return panel.eval("document.hasFocus() && window.recordLauncher?.()");
        }
    }
    let label = snapshot(app).launcher_target;
    if label == "mini" {
        let opening = match app.get_webview_window("mini") {
            Some(w) => !w.is_visible()? || w.is_minimized()?,
            None => true,
        };
        if opening {
            shortcut_origin::remember();
        }
    }
    toggle(app, &label)
}

fn main() {
    // WebView2 creation pumps messages. Keep it out of both WM_HOTKEY and
    // synchronous WM_COPYDATA handlers, preserving request order.
    #[cfg(windows)]
    enum Launch {
        Shortcut,
        ShowMain,
        ShowCompanion,
    }
    #[cfg(windows)]
    let (launch, requests) = std::sync::mpsc::channel::<(AppHandle, Launch)>();
    #[cfg(windows)]
    let instance_launch = launch.clone();
    #[cfg(windows)]
    std::thread::spawn(move || {
        for (app, request) in requests {
            let result = match request {
                Launch::Shortcut => launch_shortcut(&app),
                Launch::ShowMain => match app.get_webview_window("main") {
                    Some(w) => show(&w),
                    None => toggle(&app, "main"),
                },
                Launch::ShowCompanion => open_companion(&app),
            };
            if let Err(error) = result {
                eprintln!("Launcher: {error}");
            }
        }
    });
    let result = tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(move |app, _args, _| {
            #[cfg(windows)]
            match task(&_args) {
                Some(jumplist::STARTUP) => (),
                Some(jumplist::QUIT) => quit(app),
                Some(jumplist::MINI) => {
                    let _ = instance_launch.send((app.clone(), Launch::ShowCompanion));
                }
                Some(jumplist::RELOAD) => reload_chats(app),
                _ => {
                    // Let the synchronous WM_COPYDATA handler return before
                    // restoring the frame and focusing the existing WebView.
                    let _ = instance_launch.send((app.clone(), Launch::ShowMain));
                }
            }
            #[cfg(not(windows))]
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
                .with_handler(move |app, _, event| {
                    // Windows registers MOD_NOREPEAT. Its polled release can arrive
                    // after another distinct press, so never gate WM_HOTKEY on it.
                    #[cfg(windows)]
                    let trigger = event.state == ShortcutState::Pressed;
                    #[cfg(not(windows))]
                    let trigger = if event.state == ShortcutState::Released {
                        DOWN.store(false, Ordering::Relaxed);
                        false
                    } else {
                        !DOWN.swap(true, Ordering::Relaxed)
                    };
                    if trigger {
                        #[cfg(windows)]
                        let _ = launch.send((app.clone(), Launch::Shortcut));
                        #[cfg(not(windows))]
                        let _ = toggle(app, &snapshot(app).launcher_target);
                    }
                })
                .build(),
        )
        .invoke_handler(tauri::generate_handler![
            prefs::get_settings,
            prefs::update_settings,
            prefs::open_startup_settings,
            prefs::recording_changed,
            capture::finish_capture
        ])
        .setup(|app| {
            let a = app.handle();
            #[cfg(windows)]
            let args = std::env::args().collect::<Vec<_>>();
            #[cfg(windows)]
            if task(&args) == Some(jumplist::QUIT) {
                a.exit(0);
                return Ok(());
            }
            #[cfg(windows)]
            if let Err(error) = jumplist::configure_identity(&a.config().identifier) {
                eprintln!("App identity: {error}");
            }
            a.manage(Model::load(a)?);
            tray(a)?;
            let w = chat(a, "main")?;
            #[cfg(windows)]
            {
                let hwnd = windows::Win32::Foundation::HWND(w.hwnd()?.0);
                if let Err(error) = jumplist::watch(hwnd, &a.config().identifier) {
                    eprintln!("Jump List: {error}");
                }
                if task(&args) == Some(jumplist::STARTUP) {
                    return Ok(());
                }
                if task(&args) == Some(jumplist::MINI) {
                    open_companion(a)?;
                    return Ok(());
                }
            }
            if !snapshot(a).start_hidden {
                show(&w)?;
            }
            Ok(())
        })
        .on_window_event(handle_window_event)
        .build({
            let context = tauri::generate_context!();
            #[cfg(all(target_os = "macos", mac_window_test))]
            let context = mac_window_test::isolated(context);
            context
        });
    let app = match result {
        Ok(app) => app,
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1);
        }
    };
    app.run(|_app, _event| {
        // Native checks create and resize windows through the running UI loop.
        #[cfg(all(target_os = "macos", mac_window_test))]
        if matches!(&_event, tauri::RunEvent::Ready) {
            mac_window_test::start(_app.clone());
        }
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
