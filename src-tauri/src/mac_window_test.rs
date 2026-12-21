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

fn js(window: &Window, script: &str) -> bool {
    let (tx, rx) = std::sync::mpsc::channel();
    window
        .eval_with_callback(script, move |value| {
            let _ = tx.send(value);
        })
        .unwrap();
    rx.recv_timeout(Duration::from_secs(2))
        .is_ok_and(|value| value == "true")
}

fn storage(window: &Window, write: bool) {
    let id = std::env::var("GITHUB_RUN_ID")
        .unwrap()
        .parse::<u64>()
        .unwrap();
    let script = include_str!("../../tests/storage-probe.js")
        .replace("__ID__", &id.to_string())
        .replace("__WRITE__", if write { "true" } else { "false" });
    wait(&format!("{} ChatGPT origin", window.label()), || {
        js(
            window,
            "location.origin==='https://chatgpt.com' && document.readyState!=='loading'",
        )
    });
    wait(
        &format!(
            "{} localStorage and IndexedDB write={write}",
            window.label()
        ),
        || js(window, &script),
    );
}

// The WKWebView popup shares its opener's IPC handler. Correlate the real
// synchronous command result with the test request, independent of JS delivery.
thread_local! {
    static PROBE: std::cell::Cell<u64> = const { std::cell::Cell::new(0) };
}
static DENIED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static SEQUENCE: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);

pub fn observe(
    handler: impl Fn(tauri::ipc::Invoke<tauri::Wry>) -> bool,
) -> impl Fn(tauri::ipc::Invoke<tauri::Wry>) -> bool {
    move |invoke| {
        let probe = match invoke.message.payload() {
            tauri::ipc::InvokeBody::Json(data) if invoke.message.command() == "get_settings" => {
                data.get("qaRequest").and_then(|v| v.as_u64()).unwrap_or(0)
            }
            _ => 0,
        };
        let previous = PROBE.replace(probe);
        let handled = handler(invoke);
        PROBE.set(previous);
        handled
    }
}

pub fn record_denial(label: &str) {
    let id = PROBE.get();
    if id != 0 {
        println!("Native settings denial request={id} receiver={label}");
        DENIED.store(id, Ordering::SeqCst);
    }
}

fn denied(window: &Window, origin: &str) -> bool {
    let id = SEQUENCE.fetch_add(1, Ordering::SeqCst);
    println!(
        "Settings request={id} sender={} origin={origin}",
        window.label()
    );
    // A redirect replaces the document and its pending JS callback. Probe once
    // per document, and distinguish missing bindings from a rejected request.
    let script = r#"(()=>{
        if (location.origin !== '__ORIGIN__' || document.readyState !== 'complete') return 'loading';
        if (window.__qaProbe) return window.__qaProbe;
        const invoke = window.__TAURI__?.core?.invoke ?? window.__TAURI_INTERNALS__?.invoke;
        if (!invoke) return 'no-invoke';
        window.__qaProbe='pending';
        invoke('get_settings',{qaRequest:__REQUEST__}).then(
            ()=>window.__qaProbe='allowed',
            e=>window.__qaProbe=/denied|not allowed/i.test(String(e))?'denied':'other-error');
        return 'pending';
    })()"#.replace("__ORIGIN__", origin).replace("__REQUEST__",&id.to_string());
    let mut last = String::new();
    for _ in 0..60 {
        let (tx, rx) = std::sync::mpsc::channel();
        window
            .eval_with_callback(&script, move |value| {
                let _ = tx.send(value);
            })
            .unwrap();
        let value = rx.recv_timeout(Duration::from_secs(1)).unwrap_or_default();
        if value != last {
            println!("{} settings probe {value}", window.label());
            last = value;
        }
        match last.as_str() {
            "\"denied\"" => return DENIED.load(Ordering::SeqCst) == id,
            "\"allowed\"" | "\"other-error\"" => return false,
            _ => thread::sleep(Duration::from_millis(150)),
        }
    }
    if window.label().starts_with("auth-")
        && last == "\"pending\""
        && DENIED.load(Ordering::SeqCst) == id
    {
        println!("PASS native denial request={id}, popup promise still pending");
        return true;
    }
    false
}

fn check_storage(app: &AppHandle, write: bool) {
    let main = app.get_webview_window("main").unwrap();
    storage(&main, write);
    assert!(denied(&main, "https://chatgpt.com"));
    tray_click(app).unwrap();
    let mini = app.get_webview_window("mini").unwrap();
    storage(&mini, false);
    assert!(denied(&mini, "https://chatgpt.com"));
    if write {
        return;
    }
    show(&main).unwrap();
    main.eval("void window.open('https://auth.openai.com/','_blank')")
        .unwrap();
    wait("auth popup created", || {
        app.get_webview_window("auth-1").is_some()
    });
    let popup = app.get_webview_window("auth-1").unwrap();
    wait("authentication origin", || {
        js(
            &popup,
            "location.origin==='https://auth.openai.com' && document.readyState!=='loading'",
        )
    });
    let auth_denied = denied(&popup, "https://auth.openai.com");
    // Only reproduce the return navigation; this does not perform authentication.
    popup
        .navigate("https://chatgpt.com/".parse().unwrap())
        .unwrap();
    storage(&popup, false);
    let return_denied = denied(&popup, "https://chatgpt.com");
    main.hide().unwrap();
    log_out(app).unwrap();
    wait(
        "logout restores main and closes popup and companion",
        || {
            main.is_visible().unwrap()
                && !app
                    .webview_windows()
                    .keys()
                    .any(|k| k == "mini" || k.starts_with("auth-"))
        },
    );
    assert!(auth_denied && return_denied, "Missing popup denial");
}

fn check(app: &AppHandle) {
    match std::env::var("WINDOW_PASS").unwrap().as_str() {
        "seed" => return check_storage(app, true),
        "read" => return check_storage(app, false),
        _ => {}
    }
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
