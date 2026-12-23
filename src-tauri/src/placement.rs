use super::{Manager, Window};
use tauri::{LogicalSize, PhysicalPosition, PhysicalSize};

// tauri-plugin-window-state 2.5.1 deserializes the entire map before restoring
// any window. A malformed sibling also invalidates an otherwise valid entry.
pub(super) fn has_saved_bounds(bytes: &[u8], label: &str) -> bool {
    #[derive(serde::Deserialize, serde::Serialize)]
    struct SavedWindow {
        width: u32,
        height: u32,
        x: i32,
        y: i32,
        prev_x: i32,
        prev_y: i32,
        maximized: bool,
        visible: bool,
        decorated: bool,
        fullscreen: bool,
    }
    serde_json::from_slice::<std::collections::HashMap<String, SavedWindow>>(bytes).is_ok_and(
        |windows| {
            windows
                .get(label)
                .is_some_and(|w| w.width > 0 && w.height > 0)
        },
    )
}

#[test]
fn saved_bounds_require_a_restorable_window_map() {
    use serde_json::json;
    let valid = json!({
        "x":-1920,"y":45,"width":390,"height":418,"prev_x":-1440,"prev_y":60,
        "maximized":false,"visible":false,"decorated":true,"fullscreen":false
    });
    let mut state = json!({"mini":valid});
    let saved = |s: &serde_json::Value, label| has_saved_bounds(s.to_string().as_bytes(), label);
    assert!(saved(&state, "mini"));
    assert!(!saved(&state, "main"));
    state["main"] = json!({"width":912});
    assert!(!saved(&state, "mini"));
    assert!(!saved(&state, "main"));
    state["main"] = valid;
    state["main"]["maximized"] = json!(true);
    assert!(saved(&state, "main"));
    state["mini"]["height"] = json!(0);
    assert!(!saved(&state, "mini"));
    assert!(saved(&state, "main"));
    state["mini"]["x"] = json!(2147483648i64);
    assert!(!saved(&state, "main"));
    assert!(!has_saved_bounds(b"{", "mini"));
}

#[derive(Debug, PartialEq)]
struct Layout {
    limit: (f64, f64),
    size: (f64, f64),
}

// Work in display-local logical units. Desktop coordinates can be negative and
// monitors on the same desktop can have different scale factors.
fn layout(width: f64, height: f64, requested: (f64, f64)) -> Layout {
    let limit = (
        (width / 2. - 12.).round().max(360.),
        (height - 24.).round().max(280.),
    );
    let size = (
        requested.0.clamp(360., limit.0),
        requested.1.clamp(280., limit.1),
    );
    Layout { limit, size }
}

fn position(
    origin: PhysicalPosition<i32>,
    work: PhysicalSize<u32>,
    plan: &Layout,
    scale: f64,
) -> PhysicalPosition<i32> {
    // Subtract rounded physical extents directly. Converting the work area
    // to logical units and back can shift a centered window by one pixel.
    let size = LogicalSize::new(plan.size.0, plan.size.1).to_physical::<u32>(scale);
    bottom_center(origin, work, size, scale)
}

fn bottom_center(
    origin: PhysicalPosition<i32>,
    work: PhysicalSize<u32>,
    size: PhysicalSize<u32>,
    scale: f64,
) -> PhysicalPosition<i32> {
    let gap = (12. * scale).round() as u32;
    PhysicalPosition::new(
        origin.x + (work.width.saturating_sub(size.width) / 2) as i32,
        origin.y + work.height.saturating_sub(size.height + gap) as i32,
    )
}

#[cfg(target_os = "macos")]
pub(super) fn align_visible_mini(w: &Window) -> tauri::Result<()> {
    // AppKit can adjust a hidden frame on first presentation. Use the visible
    // frame and its actual screen, even if the pointer has changed screens.
    if let Some(screen) = w.current_monitor()? {
        let area = screen.work_area();
        let size = w.outer_size()?;
        let scale = screen.scale_factor();
        let target = bottom_center(area.position, area.size, size, scale);
        if w.outer_position()? != target {
            w.set_position(target)?;
        }
        // The Dock can finish changing the visible work area after first show.
        // Recheck once, on the UI thread, only while our initial frame is intact.
        let window = w.clone();
        std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(600));
            let _ = window.clone().run_on_main_thread(move || {
                let Ok(Some(now)) = window.current_monitor() else {
                    return;
                };
                if now.position() != screen.position()
                    || now.size() != screen.size()
                    || now.scale_factor() != scale
                    || !window.is_visible().unwrap_or(false)
                    || window.is_minimized().unwrap_or(true)
                    || window.is_fullscreen().unwrap_or(true)
                    || window.outer_position().ok() != Some(target)
                    || window.outer_size().ok() != Some(size)
                {
                    return;
                }
                let work = now.work_area();
                let updated = bottom_center(work.position, work.size, size, scale);
                if updated != target {
                    if let Err(error) = window.set_position(updated) {
                        eprintln!("Unable to align companion after Dock change: {error}");
                    }
                }
            });
        });
    }
    Ok(())
}

#[test]
fn visible_mini_uses_final_work_area() {
    for scale in [1u32, 2] {
        let actual = bottom_center(
            PhysicalPosition::new(0, 25 * scale as i32),
            PhysicalSize::new(1024 * scale, 684 * scale),
            PhysicalSize::new(440 * scale, 572 * scale),
            scale as f64,
        );
        assert_eq!(
            actual,
            PhysicalPosition::new(292 * scale as i32, 125 * scale as i32)
        );
    }
}

pub(super) fn client_size(
    size: (f64, f64),
    scale: f64,
    outer: PhysicalSize<u32>,
    inner: PhysicalSize<u32>,
) -> PhysicalSize<u32> {
    let mut pixels = LogicalSize::new(size.0, size.1).to_physical::<u32>(scale);
    pixels.width = pixels
        .width
        .saturating_sub(outer.width.saturating_sub(inner.width));
    pixels.height = pixels
        .height
        .saturating_sub(outer.height.saturating_sub(inner.height));
    pixels
}

pub(super) enum DisplayTarget {
    Pointer,
    #[cfg(windows)]
    Current,
}

pub(super) fn recall(w: &Window, target: DisplayTarget) -> tauri::Result<()> {
    match target {
        DisplayTarget::Pointer => prepare(w, false),
        #[cfg(windows)]
        DisplayTarget::Current => apply_layout(w, false, None),
    }
}

pub(super) fn prepare(w: &Window, initial: bool) -> tauri::Result<()> {
    let app = w.app_handle();
    let target = app.cursor_position().ok().and_then(|p| {
        app.monitor_from_point(p.x, p.y).ok().flatten().or_else(|| {
            // A topology change can put the sampled cursor in a gap. Compare
            // physical screen bounds, including taskbars, before using work areas.
            app.available_monitors().ok()?.into_iter().min_by(|a, b| {
                screen_distance(p, *a.position(), *a.size()).total_cmp(&screen_distance(
                    p,
                    *b.position(),
                    *b.size(),
                ))
            })
        })
    });
    apply_layout(w, initial, target)
}

fn screen_distance(
    point: PhysicalPosition<f64>,
    origin: PhysicalPosition<i32>,
    size: PhysicalSize<u32>,
) -> f64 {
    if size.width == 0 || size.height == 0 {
        return f64::INFINITY;
    }
    let delta = |v: f64, start: i32, extent: u32| {
        let first = f64::from(start);
        v - v.clamp(first, first + f64::from(extent - 1))
    };
    delta(point.x, origin.x, size.width).hypot(delta(point.y, origin.y, size.height))
}

#[test]
fn nearest_screen_in_desktop_gap_uses_edges_and_negative_origins() {
    let left = |p| {
        screen_distance(
            p,
            PhysicalPosition::new(-3840, -1080),
            PhysicalSize::new(3840, 2160),
        )
    };
    let right = |p| screen_distance(p, PhysicalPosition::new(0, 0), PhysicalSize::new(1280, 720));
    let p = PhysicalPosition::new(9., -80.);
    assert_eq!(left(p), 10.);
    assert_eq!(right(p), 80.);
    let p = PhysicalPosition::new(300., -10.);
    assert!(right(p) < left(p));
    assert_eq!(left(PhysicalPosition::new(-1., 1079.)), 0.);
    assert_eq!(right(PhysicalPosition::new(1282., 723.)), 5.);
}

fn apply_layout(w: &Window, initial: bool, target: Option<tauri::Monitor>) -> tauri::Result<()> {
    let app = w.app_handle();
    let current = w.current_monitor()?;
    let Some(m) = target
        .or_else(|| current.clone())
        .or(app.primary_monitor()?)
    else {
        return Ok(());
    };
    let moved = current
        .as_ref()
        .is_none_or(|old| old.position() != m.position());
    let area = m.work_area();
    let scale = m.scale_factor();
    let old_scale = w.scale_factor()?;
    let outer = w.outer_size()?.to_logical::<f64>(old_scale);
    let work = area.size.to_logical::<f64>(scale);
    let requested = if initial {
        (440., 572.)
    } else {
        (outer.width.round(), outer.height.round())
    };
    let plan = layout(work.width, work.height, requested);
    if initial || moved {
        w.set_position(position(area.position, area.size, &plan, scale))?;
    }
    // Measure the actual frame after moving. Native menu and border pixels
    // do not necessarily scale proportionally between monitors.
    let outer = w.outer_size()?;
    let inner = w.inner_size()?;
    let client = |size| client_size(size, scale, outer, inner);
    if moved {
        w.set_max_size(None::<PhysicalSize<u32>>)?;
    }
    w.set_min_size(Some(client((360., 280.))))?;
    w.set_max_size(Some(client(plan.limit)))?;
    if initial || moved || plan.size != requested {
        w.set_size(client(plan.size))?;
    }
    // AppKit constraints and Windows DPI transitions can shift the origin.
    // Never re-anchor a user-positioned frame on same-display recall.
    if initial || moved {
        let area = m.work_area();
        let target = position(area.position, area.size, &plan, scale);
        if w.outer_position()? != target {
            w.set_position(target)?;
        }
    }
    Ok(())
}

#[cfg(windows)]
pub(super) mod display {
    use super::*;
    use windows::Win32::{
        Foundation::{HWND, LPARAM, LRESULT, WPARAM},
        UI::{
            Shell::{DefSubclassProc, RemoveWindowSubclass, SetWindowSubclass},
            WindowsAndMessaging::{
                KillTimer, SetTimer, WM_DISPLAYCHANGE, WM_DPICHANGED, WM_EXITSIZEMOVE,
                WM_NCDESTROY, WM_SETTINGCHANGE, WM_TIMER,
            },
        },
    };
    const TIMER: usize = 0x43434d49;
    thread_local! {
        static OWNER: std::cell::RefCell<Option<crate::AppHandle>> = const { std::cell::RefCell::new(None) };
    }

    pub fn watch(w: &Window) -> tauri::Result<()> {
        let handle = w.hwnd()?.0 as usize;
        let app = w.app_handle().clone();
        w.run_on_main_thread(move || {
            let hwnd = HWND(handle as _);
            if unsafe { SetWindowSubclass(hwnd, Some(event), TIMER, 0) }.as_bool() {
                OWNER.set(Some(app));
            } else {
                eprintln!("Unable to monitor companion display changes");
            }
        })
    }

    unsafe extern "system" fn event(
        hwnd: HWND,
        msg: u32,
        wp: WPARAM,
        lp: LPARAM,
        key: usize,
        _: usize,
    ) -> LRESULT {
        match msg {
            WM_DISPLAYCHANGE | WM_DPICHANGED | WM_SETTINGCHANGE => {
                // Reset the same timer for every notification in a display transition.
                unsafe { SetTimer(Some(hwnd), TIMER, 100, None) };
            }
            WM_EXITSIZEMOVE | WM_TIMER if msg == WM_EXITSIZEMOVE || wp.0 == TIMER => {
                // A drag between displays at the same DPI emits no DPI change.
                // Let the native window finish the move before querying its monitor.
                let result = if msg == WM_EXITSIZEMOVE {
                    unsafe { DefSubclassProc(hwnd, msg, wp, lp) }
                } else {
                    let _ = unsafe { KillTimer(Some(hwnd), TIMER) };
                    LRESULT(0)
                };
                let app = OWNER.with_borrow(Clone::clone);
                if let Some(w) = app.and_then(|a| a.get_webview_window("mini")) {
                    if w.hwnd().is_ok_and(|h| h.0 == hwnd.0)
                        && matches!(w.is_minimized(), Ok(false))
                    {
                        // Keep the current monitor even when the pointer is elsewhere.
                        let layout = apply_layout(&w, false, None);
                        // Respect deliberate partial off-screen placement after dragging.
                        let update = if msg == WM_TIMER {
                            layout.and_then(|_| recover(&w))
                        } else {
                            layout
                        };
                        if let Err(e) = update {
                            eprintln!("Companion display update: {e}");
                        }
                    }
                }
                return result;
            }
            WM_NCDESTROY => {
                let _ = unsafe { KillTimer(Some(hwnd), TIMER) };
                let _ = unsafe { RemoveWindowSubclass(hwnd, Some(event), key) };
                OWNER.set(None);
            }
            _ => {}
        }
        unsafe { DefSubclassProc(hwnd, msg, wp, lp) }
    }
}

#[test]
fn companion_placement() {
    let offset = |w: f64, h: f64, size| {
        let p = position(
            PhysicalPosition::new(0, 0),
            PhysicalSize::new(w as u32, h as u32),
            &layout(w, h, size),
            1.,
        );
        (p.x as f64, p.y as f64)
    };
    assert_eq!(offset(1920., 1040., (440., 572.)), (740., 456.));
    assert_eq!(
        layout(1920., 1040., (440., 572.)),
        Layout {
            limit: (948., 1016.),
            size: (440., 572.),
        }
    );
    assert_eq!(offset(1535., 824., (440., 572.)), (547., 240.));
    assert_eq!(layout(1535., 824., (900., 900.)).limit, (756., 800.));
    assert_eq!(offset(960., 540., (440., 572.)), (260., 12.));
    assert_eq!(layout(700., 300., (440., 572.)).size, (360., 280.));
    assert_eq!(offset(1920., 1040., (560., 420.)), (680., 608.));
}

// Limit only a fresh main window. Saved geometry is handled by window state.
#[cfg(windows)]
pub(super) fn fit_main(
    requested: PhysicalSize<u32>,
    outer: PhysicalSize<u32>,
    inner: PhysicalSize<u32>,
    work: PhysicalSize<u32>,
) -> PhysicalSize<u32> {
    let fit = |target: u32, frame: u32, client: u32, available: u32| {
        target.min(
            available
                .saturating_sub(frame.saturating_sub(client))
                .max(1),
        )
    };
    PhysicalSize::new(
        fit(requested.width, outer.width, inner.width, work.width),
        fit(requested.height, outer.height, inner.height, work.height),
    )
}

#[cfg(windows)]
#[test]
fn main_respects_small_work_areas() {
    let size = PhysicalSize::new;
    let fit = |work| fit_main(size(1120, 695), size(1140, 745), size(1120, 695), work);
    assert_eq!(fit(size(1024, 708)), size(1004, 658));
    assert_eq!(fit(size(1280, 708)), size(1120, 658));
    assert_eq!(fit(size(1920, 1020)), size(1120, 695));
}

pub(super) fn center(w: &Window) -> tauri::Result<()> {
    let Some(m) = w.current_monitor()?.or(w.primary_monitor()?) else {
        return w.center();
    };
    let work = m.work_area();
    let size = w.outer_size()?;
    w.set_position(PhysicalPosition::new(
        work.position.x + (work.size.width.saturating_sub(size.width) / 2) as i32,
        work.position.y + (work.size.height.saturating_sub(size.height) / 2) as i32,
    ))
}

// Allow the invisible resize frame above a snapped window. A thin sliver
// behind the taskbar or at a screen edge is not a usable drag target.
fn reachable(
    pos: PhysicalPosition<i32>,
    size: PhysicalSize<u32>,
    origin: PhysicalPosition<i32>,
    work: PhysicalSize<u32>,
    scale: f64,
) -> bool {
    let x = i64::from(pos.x) - i64::from(origin.x);
    let y = i64::from(pos.y) - i64::from(origin.y);
    let visible = (x + i64::from(size.width)).min(i64::from(work.width)) - x.max(0);
    let px = |units: f64| (units * scale).round() as i64;
    visible >= px(96.) && y >= -px(10.) && y + px(32.) <= i64::from(work.height)
}

pub(super) fn recover(w: &Window) -> tauri::Result<()> {
    if w.is_maximized()? || w.is_fullscreen()? || w.is_minimized()? {
        return Ok(());
    }
    let pos = w.outer_position()?;
    let size = w.outer_size()?;
    let monitors = w.available_monitors()?;
    if monitors.is_empty()
        || monitors.iter().any(|m| {
            let area = m.work_area();
            reachable(pos, size, area.position, area.size, m.scale_factor())
        })
    {
        return Ok(());
    }
    center(w)
}

#[test]
fn title_bar_access_after_display_change() {
    let check = |x, y| {
        reachable(
            PhysicalPosition::new(x, y),
            PhysicalSize::new(660, 858),
            PhysicalPosition::new(-1920, 60),
            PhysicalSize::new(1920, 1020),
            1.5,
        )
    };
    assert!(check(-1920, 45));
    assert!(check(-144, 1032));
    assert!(!check(-1, 400));
    assert!(!check(-2579, 400));
    assert!(!check(-1200, 1079));
    assert!(!check(-1200, 0));
    assert!(check(-2436, 400));
}

#[test]
fn fractional_scale_keeps_companion_centered_and_bottom_aligned() {
    for scale in [1.25, 1.5, 1.75] {
        for width in 1200..5000 {
            let height = 1032 + width % 3;
            let origin = PhysicalPosition::new(-width, -200);
            let area = PhysicalSize::new(width as u32, height as u32);
            let work = area.to_logical::<f64>(scale);
            let plan = layout(work.width, work.height, (440., 572.));
            let pos = position(origin, area, &plan, scale);
            assert_eq!(
                pos.x - origin.x,
                (width - (plan.size.0 * scale).round() as i32) / 2
            );
            assert_eq!(
                origin.y + height - pos.y - (plan.size.1 * scale).round() as i32,
                (12. * scale).round() as i32
            );
        }
    }
}

#[test]
fn target_frame_uses_native_pixel_dimensions() {
    let outer = PhysicalSize::new(660, 858);
    let inner = PhysicalSize::new(636, 768);
    assert_eq!(client_size((440., 572.), 1.5, outer, inner), inner);
    assert_eq!(
        client_size((360., 280.), 1.5, outer, inner),
        PhysicalSize::new(516, 330)
    );
}

#[cfg(all(test, windows))]
#[test]
#[ignore = "Requires two connected displays and an isolated WebView2 profile"]
fn dual_screen() {
    let id = std::env::var("CLASSICCHAT_DUAL_ID").unwrap();
    let suffix = id
        .strip_prefix("io.github.stack1245.classicchat.dual")
        .unwrap();
    assert!(suffix.len() == 32 && suffix.bytes().all(|c| c.is_ascii_hexdigit()));
    let profile = std::path::PathBuf::from(std::env::var_os("LOCALAPPDATA").unwrap()).join(&id);
    assert!(!profile.exists());
    assert_eq!(
        std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").unwrap(),
        profile.as_os_str()
    );
    let mut context = tauri::generate_context!();
    context.config_mut().identifier = id;
    let app = tauri::Builder::default()
        .any_thread()
        .build(context)
        .unwrap();
    let w = crate::Builder::new(
        &app,
        "mini",
        tauri::WebviewUrl::External("about:blank".parse().unwrap()),
    )
    .visible(false)
    .focused(false)
    .skip_taskbar(true)
    .maximizable(false)
    .build()
    .unwrap();
    let monitors = w.available_monitors().unwrap();
    assert!(monitors.len() >= 2);
    // Independently locate the pointer from physical bounds without moving it.
    let pointer_screen = || {
        let p = app.cursor_position().unwrap();
        monitors
            .iter()
            .find(|m| {
                let x = p.x - f64::from(m.position().x);
                let y = p.y - f64::from(m.position().y);
                x >= 0.
                    && x < f64::from(m.size().width)
                    && y >= 0.
                    && y < f64::from(m.size().height)
            })
            .unwrap()
    };
    let target = pointer_screen();
    let remote = monitors
        .iter()
        .find(|m| m.position() != target.position())
        .unwrap();
    apply_layout(&w, true, Some(remote.clone())).unwrap();
    assert_eq!(
        w.current_monitor().unwrap().unwrap().position(),
        remote.position()
    );
    recall(&w, DisplayTarget::Pointer).unwrap();
    assert_eq!(
        pointer_screen().position(),
        target.position(),
        "pointer crossed displays during test"
    );
    assert_eq!(
        w.current_monitor().unwrap().unwrap().position(),
        target.position()
    );
    let area = target.work_area();
    let frame = w.outer_size().unwrap();
    let origin = w.outer_position().unwrap();
    assert_eq!(
        origin.x - area.position.x,
        ((area.size.width - frame.width) / 2) as i32
    );
    assert_eq!(
        origin.y - area.position.y,
        (area.size.height - frame.height) as i32 - (12. * target.scale_factor()).round() as i32
    );
    println!(
        "pointer recall {:?} -> {:?} at {:?}",
        remote.name(),
        target.name(),
        origin
    );
    let saved = PhysicalPosition::new(area.position.x + 60, area.position.y + 42);
    w.set_position(saved).unwrap();
    recall(&w, DisplayTarget::Pointer).unwrap();
    assert_eq!(w.outer_position().unwrap(), saved);
    assert!(!w.is_visible().unwrap());
    for (i, m) in monitors.iter().chain(monitors.first()).enumerate() {
        apply_layout(&w, i == 0, Some(m.clone())).unwrap();
        let work = m.work_area();
        let size = w.outer_size().unwrap();
        let scale = m.scale_factor();
        let pos = w.outer_position().unwrap();
        println!(
            "display {:?} work {:?} scale {} frame {:?} {:?}",
            m.name(),
            work,
            scale,
            pos,
            size
        );
        assert_eq!(
            w.current_monitor().unwrap().unwrap().position(),
            m.position()
        );
        assert_eq!(size, LogicalSize::new(440., 572.).to_physical::<u32>(scale));
        assert_eq!(
            pos.x - work.position.x,
            ((work.size.width - size.width) / 2) as i32
        );
        assert_eq!(
            pos.y - work.position.y,
            (work.size.height - size.height) as i32 - (12. * scale).round() as i32
        );
        let custom = PhysicalPosition::new(work.position.x + 40, work.position.y + 30);
        w.set_position(custom).unwrap();
        recall(&w, DisplayTarget::Current).unwrap();
        recover(&w).unwrap();
        assert_eq!(w.outer_position().unwrap(), custom);
        assert!(!w.is_visible().unwrap());
    }
    w.destroy().unwrap();
}
