// The OS owns the interactive selection and clipboard. No screenshot data
// or clipboard content passes through the remote IPC bridge.
use super::{AppHandle, MenuItem};

pub const ID: &str = "capture-selection";
pub const LABEL: &str = "Take Screenshot…";

pub fn menu_item(app: &AppHandle) -> tauri::Result<MenuItem<tauri::Wry>> {
    MenuItem::with_id(app, ID, LABEL, true, None::<&str>)
}

#[cfg(windows)]
pub fn start(app: &AppHandle) {
    use tauri_plugin_opener::OpenerExt;
    // A fixed OS protocol, never a URL supplied by a webview.
    if let Err(error) = app.opener().open_url("ms-screenclip:", None::<&str>) {
        eprintln!("Cannot open Windows screen snipping: {error}");
    }
}

#[cfg(target_os = "macos")]
pub fn start(_: &AppHandle) {
    use std::sync::atomic::{AtomicBool, Ordering};
    static CHOOSING: AtomicBool = AtomicBool::new(false);
    if CHOOSING.swap(true, Ordering::AcqRel) {
        return;
    }
    tauri::async_runtime::spawn_blocking(|| {
        // -i requires an explicit user selection. Escape cancels it.
        if let Err(error) = std::process::Command::new("/usr/sbin/screencapture")
            .args(["-i", "-c"])
            .status()
        {
            eprintln!("Cannot open macOS screen selection: {error}");
        }
        CHOOSING.store(false, Ordering::Release);
    });
}
