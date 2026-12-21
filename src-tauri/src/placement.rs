use super::{Manager, Window};
use tauri::{LogicalSize, PhysicalPosition, PhysicalSize};

#[derive(Debug, PartialEq)]
struct Layout {
    limit: (f64, f64),
    size: (f64, f64),
    offset: (f64, f64),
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
    let offset = (
        ((width - size.0) / 2.).floor().max(0.),
        (height - size.1 - 12.).floor().max(0.),
    );
    Layout {
        limit,
        size,
        offset,
    }
}

pub(super) fn prepare(w: &Window, initial: bool) -> tauri::Result<()> {
    let app = w.app_handle();
    let target = app
        .cursor_position()
        .ok()
        .and_then(|p| app.monitor_from_point(p.x, p.y).ok().flatten());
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
    let inner = w.inner_size()?.to_logical::<f64>(old_scale);
    let work = area.size.to_logical::<f64>(scale);
    let requested = if initial {
        (440., 572.)
    } else {
        (outer.width.round(), outer.height.round())
    };
    let plan = layout(work.width, work.height, requested);
    let client = |(width, height): (f64, f64)| -> PhysicalSize<u32> {
        LogicalSize::new(
            width - (outer.width - inner.width),
            height - (outer.height - inner.height),
        )
        .to_physical(scale)
    };
    if initial || moved {
        let pos = PhysicalPosition::new(
            area.position.x + (plan.offset.0 * scale).round() as i32,
            area.position.y + (plan.offset.1 * scale).round() as i32,
        );
        w.set_position(pos)?;
    }
    w.set_max_size(Some(client(plan.limit)))?;
    if initial || moved || plan.size != requested {
        w.set_size(client(plan.size))?;
    }
    Ok(())
}

#[test]
fn companion_placement() {
    assert_eq!(
        layout(1920., 1040., (440., 572.)),
        Layout {
            limit: (948., 1016.),
            size: (440., 572.),
            offset: (740., 456.)
        }
    );
    assert_eq!(layout(1535., 824., (440., 572.)).offset, (547., 240.));
    assert_eq!(layout(1535., 824., (900., 900.)).limit, (756., 800.));
    assert_eq!(layout(960., 540., (440., 572.)).offset, (260., 12.));
    assert_eq!(layout(700., 300., (440., 572.)).size, (360., 280.));
    assert_eq!(layout(1920., 1040., (560., 420.)).offset, (680., 608.));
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
pub(super) fn reachable(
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
