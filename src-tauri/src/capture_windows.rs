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

fn chat(w: &Window) -> bool {
    w.url().is_ok_and(|u| {
        crate::allowed(&u)
            && u.host_str() == Some("chatgpt.com")
            && u.username().is_empty()
            && u.password().is_none()
    })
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
    let Some(target) = ["mini", "main"]
        .iter()
        .filter_map(|label| app.get_webview_window(label))
        .find(|w| w.is_focused().unwrap_or(false) && chat(w))
    else {
        return system(app);
    };
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    if target
        .eval(
            PASTE
                .replace("__ID__", &id.to_string())
                .replace("__PNG__", ""),
        )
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
    let target = window
        .get_webview_window(label)
        .filter(chat)
        .ok_or(CHANGED)?;
    let script = PASTE.replace("__ID__", id).replace("__PNG__", &image);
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
        return Err("Attachment not confirmed. Check the chat before trying again.".into());
    }
    window.close().map_err(|_| CHANGED)?;
    show(&target).map_err(|_| CHANGED.into())
}
