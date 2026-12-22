use crate::{show, AppHandle, Builder, Manager, NewWindowResponse, WebviewUrl, Window};
use std::sync::atomic::{AtomicUsize, Ordering};
use tauri_plugin_opener::OpenerExt;

const PICKER: &str = "http://tauri.localhost/capture.html";
const CHANGED: &str = "The original chat is unavailable. Close this preview and try again.";
const PASTE: &str = include_str!("../../ui/attach.js");
static NEXT: AtomicUsize = AtomicUsize::new(1);

fn system(app: &AppHandle) {
    if let Err(error) = app.opener().open_url("ms-screenclip:", None::<&str>) {
        eprintln!("Cannot open Windows screen snipping: {error}");
    }
}

#[cfg(test)]
fn fixture(w: &Window) -> bool {
    w.label() == "main" && w.url().is_ok_and(|url| crate::offline::local(&url))
}

fn attachment_script(_target: &Window, id: &str, png: &str) -> String {
    let script = PASTE.replace("__ID__", id).replace("__PNG__", png);
    #[cfg(test)]
    if fixture(_target) {
        return script.replace("https://chatgpt.com", "http://tauri.localhost");
    }
    script
}

fn chat(w: &Window) -> bool {
    w.url().is_ok_and(|u| {
        crate::allowed(&u)
            && u.host_str() == Some("chatgpt.com")
            && u.username().is_empty()
            && u.password().is_none()
    })
}

// Opening the tray menu transfers keyboard focus to the shell. Remember the
// actual window for this short handoff, never infer a target from visibility.
use std::time::{Duration, Instant};
fn foreground() -> usize {
    unsafe { windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow().0 as usize }
}
static LAST_CHAT: std::sync::Mutex<Option<(usize, Instant)>> = std::sync::Mutex::new(None);

pub fn track(window: &Window) -> tauri::Result<()> {
    let hwnd = window.hwnd()?.0 as usize;
    window.on_window_event(move |event| {
        use tauri::WindowEvent;
        let Ok(mut last) = LAST_CHAT.lock() else {
            return;
        };
        match event {
            WindowEvent::Focused(true) if foreground() == hwnd => {
                *last = Some((hwnd, Instant::now()))
            }
            WindowEvent::Focused(false) if last.is_some_and(|(id, _)| id == hwnd) => {
                *last = Some((hwnd, Instant::now()))
            }
            WindowEvent::Destroyed if last.is_some_and(|(id, _)| id == hwnd) => *last = None,
            _ => {}
        }
    });
    Ok(())
}

pub(crate) fn target(app: &AppHandle, opening: bool) -> Option<Window> {
    // Synthetic crop tests bind both endpoints to a local fixture. Foreground
    // tracking is exercised separately with the live main and mini windows.
    #[cfg(test)]
    if let Some(local) = app.get_webview_window("main").filter(fixture) {
        return Some(local);
    }
    let windows = ["mini", "main"]
        .into_iter()
        .filter_map(|label| app.get_webview_window(label));
    let active = foreground();
    let focused = windows
        .clone()
        .find(|w| w.hwnd().is_ok_and(|handle| handle.0 as usize == active));
    let selected = focused.or_else(|| {
        let (hwnd, when) = (*LAST_CHAT.lock().ok()?)?;
        if opening && when.elapsed() > Duration::from_secs(15) {
            return None;
        }
        windows
            .into_iter()
            .find(|w| w.hwnd().is_ok_and(|handle| handle.0 as usize == hwnd))
    })?;
    (selected.is_visible().unwrap_or(false)
        && !selected.is_minimized().unwrap_or(true)
        && chat(&selected))
    .then_some(selected)
}

pub fn start(app: &AppHandle) {
    if let Some(window) = app
        .webview_windows()
        .values()
        .find(|w| w.label().starts_with("selection-"))
    {
        let _ = show(window);
        return;
    }
    let Some(target) = target(app, true) else {
        return system(app);
    };
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    if target
        .eval(attachment_script(&target, &id.to_string(), ""))
        .is_err()
    {
        return system(app);
    }
    let label = format!("selection-{}-{id}", target.label());
    if Builder::new(app, label, WebviewUrl::App("capture.html".into()))
        .title("Take Screenshot")
        .inner_size(720., 500.)
        .min_inner_size(400., 300.)
        .center()
        .always_on_top(true)
        .disable_drag_drop_handler()
        .on_navigation(|url| url.as_str() == PICKER)
        .on_new_window(|_, _| NewWindowResponse::Deny)
        .build()
        .is_err()
    {
        system(app);
    }
}

pub async fn finish(window: Window, image: String) -> Result<(), String> {
    let mut parts = window.label().split('-');
    let (Some("selection"), Some(label @ ("main" | "mini")), Some(id), None) =
        (parts.next(), parts.next(), parts.next(), parts.next())
    else {
        return Err(CHANGED.into());
    };
    if id.parse::<usize>().is_err() || !window.url().is_ok_and(|u| u.as_str() == PICKER) {
        return Err(CHANGED.into());
    }
    if image == "cancel" || image == "system" {
        window.close().map_err(|_| CHANGED)?;
        if image == "system" {
            system(window.app_handle());
        }
        return Ok(());
    }
    if image.len() > 16 * 1024 * 1024
        || !image.starts_with("iVBORw0KGgo")
        || !image
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"+/=".contains(&c))
    {
        return Err("Choose a smaller area.".into());
    }
    let target = target(window.app_handle(), false)
        .filter(|w| w.label() == label)
        .ok_or(CHANGED)?;
    let script = attachment_script(&target, id, &image);
    let (send, recv) = std::sync::mpsc::channel();
    target
        .eval_with_callback(script, move |value| {
            let _ = send.send(value);
        })
        .map_err(|_| CHANGED)?;
    let ok = tauri::async_runtime::spawn_blocking(move || {
        recv.recv_timeout(std::time::Duration::from_secs(6))
            .is_ok_and(|v| v == "true")
    })
    .await
    .map_err(|_| CHANGED)?;
    if !ok {
        return Err("Attachment not confirmed. Close this preview and check the chat before taking another screenshot.".into());
    }
    window.close().map_err(|_| CHANGED)?;
    show(&target).map_err(|_| CHANGED.into())
}
