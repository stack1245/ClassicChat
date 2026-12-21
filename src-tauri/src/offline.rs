use super::{Url, Window, HOSTS};
use webview2_com::{
    take_pwstr, ContentLoadingEventHandler, Microsoft::Web::WebView2::Win32::*,
    NavigationCompletedEventHandler,
};
use windows::core::{HSTRING, PWSTR};

pub(super) const PAGE: &str = "http://tauri.localhost/offline.html";

pub fn local(url: &Url) -> bool {
    super::retry::target(url).is_some()
}

fn connection_error(status: COREWEBVIEW2_WEB_ERROR_STATUS) -> bool {
    matches!(
        status,
        COREWEBVIEW2_WEB_ERROR_STATUS_SERVER_UNREACHABLE
            | COREWEBVIEW2_WEB_ERROR_STATUS_CANNOT_CONNECT
            | COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_ABORTED
            | COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_RESET
            | COREWEBVIEW2_WEB_ERROR_STATUS_DISCONNECTED
            | COREWEBVIEW2_WEB_ERROR_STATUS_HOST_NAME_NOT_RESOLVED
            | COREWEBVIEW2_WEB_ERROR_STATUS_TIMEOUT
    )
}

// A connection refusal can report UNKNOWN, while a superseded navigation
// can report CONNECTION_ABORTED without ever showing an error document.
fn recover(
    status: COREWEBVIEW2_WEB_ERROR_STATUS,
    success: bool,
    document: Option<u64>,
    id: u64,
) -> bool {
    !success
        && document == Some(id)
        && (connection_error(status) || status == COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN)
}

pub fn install(window: &Window) -> tauri::Result<()> {
    #[cfg(test)]
    let fixture = window.label() == "network-failure-test";
    window.with_webview(move |platform| {
        // WebView2 owns this handler for the life of the view. Do not capture
        // a window handle or keep it alive after the companion closes.
        let failed = std::rc::Rc::new(std::cell::Cell::new(None));
        let loading = failed.clone();
        let content = ContentLoadingEventHandler::create(Box::new(move |_, args| {
            let Some(args) = args else { return Ok(()) };
            let mut error = windows::core::BOOL::default();
            let mut id = 0;
            unsafe {
                args.IsErrorPage(&mut error)?;
                args.NavigationId(&mut id)?;
            }
            loading.set(error.as_bool().then_some(id));
            Ok(())
        }));
        let handler = NavigationCompletedEventHandler::create(Box::new(move |view, args| {
            let (Some(view), Some(args)) = (view, args) else {
                return Ok(());
            };
            // All COM pointers are supplied by WebView2 on its own UI thread.
            unsafe {
                let mut status = COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
                args.WebErrorStatus(&mut status)?;
                let mut id = 0;
                args.NavigationId(&mut id)?;
                let mut success = windows::core::BOOL::default();
                args.IsSuccess(&mut success)?;
                if !recover(status, success.as_bool(), failed.get(), id) {
                    return Ok(());
                }
                failed.set(None);
                let mut source = PWSTR::null();
                view.Source(&mut source)?;
                let Ok(url) = Url::parse(&take_pwstr(source)) else {
                    return Ok(());
                };
                let site = super::allowed(&url) && url.host_str() == Some(HOSTS[0]);
                #[cfg(test)]
                let site = site || (fixture && url.host_str() == Some("127.0.0.1"));
                if site {
                    view.Navigate(&HSTRING::from(super::retry::page(&url).as_str()))?;
                }
            }
            Ok(())
        }));
        // The controller and registration token belong to this view.
        let mut token = 0;
        if let Err(error) = unsafe {
            platform.controller().CoreWebView2().and_then(|view| {
                view.add_ContentLoading(&content, &mut token)?;
                view.add_NavigationCompleted(&handler, &mut token)
            })
        } {
            eprintln!("Network error handler: {error}");
        }
    })
}

#[test]
fn network_failures_only() {
    assert!(connection_error(COREWEBVIEW2_WEB_ERROR_STATUS_TIMEOUT));
    assert!(connection_error(COREWEBVIEW2_WEB_ERROR_STATUS_DISCONNECTED));
    assert!(!connection_error(
        COREWEBVIEW2_WEB_ERROR_STATUS_OPERATION_CANCELED
    ));
    assert!(!connection_error(
        COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_EXPIRED
    ));
    assert!(recover(
        COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN,
        false,
        Some(1),
        1
    ));
    assert!(!recover(
        COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN,
        true,
        Some(1),
        1
    ));
    assert!(!recover(
        COREWEBVIEW2_WEB_ERROR_STATUS_CONNECTION_ABORTED,
        false,
        None,
        1
    ));
    assert!(!recover(
        COREWEBVIEW2_WEB_ERROR_STATUS_TIMEOUT,
        false,
        Some(2),
        1
    ));
    assert!(!recover(
        COREWEBVIEW2_WEB_ERROR_STATUS_CERTIFICATE_EXPIRED,
        false,
        Some(1),
        1
    ));
    assert!(!local(
        &Url::parse("http://tauri.localhost/settings.html").unwrap()
    ));
}
