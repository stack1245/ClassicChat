//! Temporary Windows system-menu shortcut reservation owned by Settings.
use super::{foreground_window, Window};
use std::cell::RefCell;
use windows::Win32::{
    Foundation::{HWND, LPARAM, LRESULT, WPARAM},
    UI::{
        Input::KeyboardAndMouse::{
            RegisterHotKey, UnregisterHotKey, MOD_ALT, MOD_NOREPEAT, VK_SPACE,
        },
        Shell::{DefSubclassProc, RemoveWindowSubclass, SetWindowSubclass},
        WindowsAndMessaging::{
            KillTimer, SetTimer, WM_ACTIVATE, WM_HOTKEY, WM_NCDESTROY, WM_TIMER,
        },
    },
};

const ID: usize = 0x4343;
#[cfg(test)]
pub(super) static RESERVED: super::AtomicBool = super::AtomicBool::new(false);
thread_local! {
    static PANEL: RefCell<Option<(usize, Window)>> = const { RefCell::new(None) };
}

fn release(hwnd: HWND) -> Option<Window> {
    let (_, panel) =
        PANEL.with_borrow_mut(|owner| owner.take_if(|(id, _)| *id == hwnd.0 as usize))?;
    unsafe {
        let _ = KillTimer(Some(hwnd), ID);
        let _ = UnregisterHotKey(Some(hwnd), ID as i32);
        let _ = RemoveWindowSubclass(hwnd, Some(event), ID);
    }
    #[cfg(test)]
    RESERVED.store(false, super::Ordering::SeqCst);
    Some(panel)
}

unsafe extern "system" fn event(
    hwnd: HWND,
    msg: u32,
    wp: WPARAM,
    lp: LPARAM,
    _: usize,
    _: usize,
) -> LRESULT {
    match msg {
        WM_HOTKEY if wp.0 == ID => {
            if let Some(panel) = release(hwnd) {
                // Leave the native key callback before entering WebView2.
                tauri::async_runtime::spawn_blocking(move || {
                    if foreground_window(&panel) {
                        let _ = panel
                            .eval("document.hasFocus() && window.recordLauncher?.('Alt+Space')");
                    }
                });
            }
            return LRESULT(0);
        }
        WM_TIMER if wp.0 == ID => {
            release(hwnd);
            return LRESULT(0);
        }
        WM_NCDESTROY => {
            release(hwnd);
        }
        WM_ACTIVATE if wp.0 & 0xffff == 0 => {
            release(hwnd);
        }
        _ => {}
    }
    unsafe { DefSubclassProc(hwnd, msg, wp, lp) }
}

pub fn set(panel: Window, active: bool) -> tauri::Result<()> {
    let handle = panel.hwnd()?.0 as usize;
    panel.clone().run_on_main_thread(move || {
        let hwnd = HWND(handle as _);
        release(hwnd);
        if !active
            || unsafe { windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow() } != hwnd
        {
            return;
        }
        unsafe {
            // Never unregister an existing app launcher or another app's binding.
            if RegisterHotKey(
                Some(hwnd),
                ID as i32,
                MOD_ALT | MOD_NOREPEAT,
                VK_SPACE.0.into(),
            )
            .is_err()
            {
                return;
            }
            PANEL.set(Some((handle, panel)));
            if !SetWindowSubclass(hwnd, Some(event), ID, 0).as_bool()
                || SetTimer(Some(hwnd), ID, 15_000, None) == 0
            {
                release(hwnd);
            } else {
                #[cfg(test)]
                RESERVED.store(true, super::Ordering::SeqCst);
            }
        }
    })
}
