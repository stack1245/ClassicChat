use super::*;
use std::{thread, time::Duration};

pub fn isolated(mut context: tauri::Context<tauri::Wry>) -> tauri::Context<tauri::Wry> {
    assert_eq!(
        std::env::var("RUNNER_ENVIRONMENT").as_deref(),
        Ok("github-hosted")
    );
    context.config_mut().identifier.push_str(".windowqa");
    let run = std::env::var("WINDOW_RUN").unwrap().parse::<u32>().unwrap();
    context.config_mut().identifier.push_str(&run.to_string());
    context
}

fn wait(label: &str, condition: impl Fn() -> bool) {
    for _ in 0..80 {
        if condition() {
            println!("PASS {label}");
            return;
        }
        thread::sleep(Duration::from_millis(100));
    }
    panic!("Timeout: {label}");
}

fn check(app: &AppHandle) {
    let main = app.get_webview_window("main").unwrap();
    wait("main visible", || main.is_visible().unwrap());
    assert_eq!(snapshot(app).launcher_target, "mini");
    assert!(app.global_shortcut().is_registered("Alt+Space"));
    println!("PASS Option+Space registered");
    tray_click(app).unwrap();
    let w = app.get_webview_window("mini").unwrap();
    wait("mini visible", || w.is_visible().unwrap());
    assert!(w.is_always_on_top().unwrap());
    let monitor = w.current_monitor().unwrap().unwrap();
    let scale = monitor.scale_factor();
    let area = monitor.work_area();
    let pos =
        |x: i32, y: i32| tauri::PhysicalPosition::new(area.position.x + x, area.position.y + y);
    let custom = pos((48. * scale).round() as i32, (34. * scale).round() as i32);
    let frame = || (w.outer_position().unwrap(), w.outer_size().unwrap());
    let size = tauri::LogicalSize::new(440., 572.).to_physical::<u32>(scale);
    let first = pos(
        ((area.size.width - size.width) / 2) as i32,
        (area.size.height - size.height - (12. * scale).round() as u32) as i32,
    );
    let pass = std::env::var("WINDOW_PASS").unwrap();
    let resized = tauri::LogicalSize::new(390., 418.).to_physical::<u32>(scale);
    if pass == "offscreen" {
        for window in [&main, &w] {
            let p = window.outer_position().unwrap();
            let s = window.outer_size().unwrap();
            let x = p.x - area.position.x;
            let y = p.y - area.position.y;
            println!("Recovered {} at {p:?} {s:?}", window.label());
            assert!(
                x >= 0
                    && y >= 0
                    && x as u32 + s.width <= area.size.width
                    && y as u32 + s.height <= area.size.height
            );
        }
        assert_eq!(frame().1, resized);
        println!("PASS both windows in work area after simulated display removal");
        return;
    }
    let restart = pass == "restart";
    let size = if restart { resized } else { size };
    let expected = if restart { custom } else { first };
    println!(
        "work area {area:?} scale {scale} actual {:?} expected {expected:?} {size:?}",
        frame()
    );
    wait(
        if restart {
            "restart position and size"
        } else {
            "bottom center and size"
        },
        || frame() == (expected, size),
    );
    if !restart {
        let inner = w.inner_size().unwrap();
        w.set_size(tauri::PhysicalSize::new(
            resized.width - (size.width - inner.width),
            resized.height - (size.height - inner.height),
        ))
        .unwrap();
        w.set_position(custom).unwrap();
        wait("manual move and resize", || frame() == (custom, resized));
    }
    tray_click(app).unwrap();
    wait("mini hidden independently", || {
        !w.is_visible().unwrap() && main.is_visible().unwrap()
    });
    tray_click(app).unwrap();
    wait("same mini frame recalled", || {
        w.is_visible().unwrap() && frame() == (custom, resized)
    });
    app.save_window_state(flags()).unwrap();
}

pub fn start(app: AppHandle) {
    thread::spawn(move || {
        let owner = app.clone();
        let ok = thread::spawn(move || check(&owner)).join().is_ok();
        app.exit(i32::from(!ok));
    });
}
