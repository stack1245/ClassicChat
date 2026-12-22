use windows::{
    core::{w, PCWSTR},
    Win32::{
        Foundation::{COLORREF, HWND, LPARAM, LRESULT, WPARAM},
        Graphics::Gdi::*,
        UI::{
            Accessibility::{HCF_HIGHCONTRASTON, HIGHCONTRASTW},
            Controls::{DRAWITEMSTRUCT, MEASUREITEMSTRUCT, ODS_SELECTED, ODT_MENU},
            HiDpi::GetDpiForWindow,
            Shell::{DefSubclassProc, RemoveWindowSubclass, SetWindowSubclass},
            WindowsAndMessaging::*,
        },
    },
};

// Only subclass the hidden tray-icon window owned by this process. The native
// popup retains its item strings, command IDs, navigation and dismissal.
pub fn install() {
    let mut after = None;
    unsafe {
        while let Ok(hwnd) = FindWindowExW(None, after, w!("tray_icon_app"), PCWSTR::null()) {
            let mut pid = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            if pid == std::process::id() {
                let _ = SetWindowSubclass(hwnd, Some(popup), 42, 0);
                break;
            }
            after = Some(hwnd);
        }
    }
}

thread_local! {
    static SYSTEM_COLORS: std::cell::Cell<bool> = const { std::cell::Cell::new(true) };
    // WM_MEASUREITEM supplies the command ID but no menu handle.
    static LAST_COMMAND: std::cell::Cell<u32> = const { std::cell::Cell::new(u32::MAX) };
}

unsafe fn prepare(menu: HMENU) {
    let mut contrast = HIGHCONTRASTW {
        cbSize: size_of::<HIGHCONTRASTW>() as u32,
        ..Default::default()
    };
    let high_contrast = SystemParametersInfoW(
        SPI_GETHIGHCONTRAST,
        contrast.cbSize,
        Some((&mut contrast as *mut HIGHCONTRASTW).cast()),
        Default::default(),
    )
    .is_err()
        || contrast.dwFlags.contains(HCF_HIGHCONTRASTON);
    let count = GetMenuItemCount(Some(menu));
    if count <= 0 {
        return;
    }
    // USER32 paints the padding outside the owner-drawn rows. Keep this
    // shared brush alive for the lifetime of the process and its popup.
    static DARK: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
    SYSTEM_COLORS.set(high_contrast);
    let background = if high_contrast {
        GetSysColorBrush(COLOR_MENU)
    } else if super::jumplist::light_mode(w!("AppsUseLightTheme")) {
        HBRUSH(GetStockObject(WHITE_BRUSH).0)
    } else {
        HBRUSH(*DARK.get_or_init(|| CreateSolidBrush(COLORREF(0x1f1f1f)).0 as usize) as _)
    };
    let info = MENUINFO {
        cbSize: size_of::<MENUINFO>() as u32,
        fMask: MIM_BACKGROUND,
        hbrBack: background,
        ..Default::default()
    };
    let _ = SetMenuInfo(menu, &info);
    LAST_COMMAND.set(GetMenuItemID(menu, count - 1));
    for i in 0..count {
        let mut item = MENUITEMINFOW {
            cbSize: size_of::<MENUITEMINFOW>() as u32,
            fMask: MIIM_FTYPE,
            ..Default::default()
        };
        if GetMenuItemInfoW(menu, i as u32, true, &mut item).is_ok() {
            // Changing the drawing mode on an existing popup can leave
            // cached rows blank. Switch palettes without replacing the rows.
            item.fType |= MFT_OWNERDRAW;
            let _ = SetMenuItemInfoW(menu, i as u32, true, &item);
        }
    }
}

unsafe extern "system" fn popup(
    hwnd: HWND,
    msg: u32,
    wp: WPARAM,
    lp: LPARAM,
    key: usize,
    _: usize,
) -> LRESULT {
    let px = |n: i32| (n * GetDpiForWindow(hwnd) as i32 + 48) / 96;
    match msg {
        WM_NCDESTROY => {
            let _ = RemoveWindowSubclass(hwnd, Some(popup), key);
        }
        WM_INITMENUPOPUP => prepare(HMENU(wp.0 as _)),
        WM_MEASUREITEM if wp.0 == 0 && lp.0 != 0 => {
            let item = &mut *(lp.0 as *mut MEASUREITEMSTRUCT);
            if item.CtlType == ODT_MENU {
                // Windows adds its native gutter and border outside these dimensions.
                item.itemWidth = px(247) as u32;
                item.itemHeight = px(if item.itemID == LAST_COMMAND.get() {
                    33
                } else {
                    28
                }) as u32;
                return LRESULT(1);
            }
        }
        WM_DRAWITEM if wp.0 == 0 && lp.0 != 0 => {
            let item = &*(lp.0 as *const DRAWITEMSTRUCT);
            if item.CtlType == ODT_MENU {
                let mut text = [0u16; 256];
                let len = GetMenuStringW(
                    HMENU(item.hwndItem.0),
                    item.itemID,
                    Some(&mut text),
                    MF_BYCOMMAND,
                );
                let selected = item.itemState.0 & ODS_SELECTED.0 != 0;
                let dark = !super::jumplist::light_mode(w!("AppsUseLightTheme"));
                let color = match (dark, selected) {
                    (true, false) => 0x1f1f1f,
                    (true, true) => 0x383838,
                    (false, false) => 0xffffff,
                    (false, true) => 0xeeeeee,
                };
                let foreground = if SYSTEM_COLORS.get() {
                    let (bg, fg) = if selected {
                        (COLOR_HIGHLIGHT, COLOR_HIGHLIGHTTEXT)
                    } else {
                        (COLOR_MENU, COLOR_MENUTEXT)
                    };
                    FillRect(item.hDC, &item.rcItem, GetSysColorBrush(bg));
                    COLORREF(GetSysColor(fg))
                } else {
                    let brush = CreateSolidBrush(COLORREF(color));
                    FillRect(item.hDC, &item.rcItem, brush);
                    let _ = DeleteObject(brush.into());
                    COLORREF(if dark { 0xffffff } else { 0 })
                };
                let saved = SaveDC(item.hDC);
                SetBkMode(item.hDC, TRANSPARENT);
                SetTextColor(item.hDC, foreground);
                let mut rect = item.rcItem;
                rect.left += px(10);
                rect.bottom = rect.top + px(22);
                DrawTextW(
                    item.hDC,
                    &mut text[..len.max(0) as usize],
                    &mut rect,
                    DT_SINGLELINE | DT_VCENTER | DT_NOPREFIX,
                );
                let _ = RestoreDC(item.hDC, saved);
                return LRESULT(1);
            }
        }
        _ => {}
    }
    DefSubclassProc(hwnd, msg, wp, lp)
}
