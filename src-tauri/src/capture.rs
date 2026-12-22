// The OS owns source selection. No screenshot data
// or clipboard content passes through the remote IPC bridge.
#[cfg(target_os = "macos")]
use super::AppHandle;
#[cfg(target_os = "macos")]
use super::MenuItem;

pub const ID: &str = "capture-selection";
#[cfg(target_os = "macos")]
pub const LABEL: &str = "Take Screenshot…";

#[cfg(target_os = "macos")]
pub fn menu_item(app: &AppHandle) -> tauri::Result<MenuItem<tauri::Wry>> {
    MenuItem::with_id(app, ID, LABEL, true, None::<&str>)
}

#[cfg(windows)]
#[path = "capture_windows.rs"]
mod windows_capture;
#[cfg(all(windows, test))]
pub(crate) use windows_capture::target;
#[cfg(windows)]
pub use windows_capture::{start, track};

#[tauri::command]
pub async fn finish_capture(window: super::Window, image: String) -> Result<(), String> {
    #[cfg(windows)]
    return windows_capture::finish(window, image).await;
    #[cfg(not(windows))]
    {
        let _ = (window, image);
        Err("Unavailable".into())
    }
}

#[cfg(target_os = "macos")]
pub fn start(app: &AppHandle) {
    let owner = app.clone();
    let _ = app.run_on_main_thread(move || start_on_main_thread(&owner));
}

#[cfg(target_os = "macos")]
fn start_on_main_thread(app: &AppHandle) {
    use tauri::Manager;
    extern "C" {
        fn classicchat_screen_access() -> bool;
        fn classicchat_capture(view: *mut std::ffi::c_void);
    }
    if !unsafe { classicchat_screen_access() } {
        return;
    }
    for label in ["mini", "main"] {
        if let Some(window) = app.get_webview_window(label) {
            if window.is_focused().unwrap_or(false) {
                let _ = window
                    .with_webview(|platform| unsafe { classicchat_capture(platform.inner()) });
                return;
            }
        }
    }
    // No focused conversation: keep the OS clipboard-only selection.
    clipboard_only();
}

#[cfg(target_os = "macos")]
fn clipboard_only() {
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
