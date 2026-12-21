use super::{Url, Window};

extern "C" {
    fn classicchat_install_recovery(view: *mut std::ffi::c_void);
}

pub fn local(url: &Url) -> bool {
    url.as_str() == "tauri://localhost/offline.html"
}

pub fn install(window: &Window) -> tauri::Result<()> {
    window.with_webview(|platform| {
        // Tauri borrows the WKWebView on the UI thread for this callback.
        unsafe { classicchat_install_recovery(platform.inner()) }
    })
}
