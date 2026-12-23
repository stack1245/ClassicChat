use super::*;
use serde_json::json;
use std::{
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

// Use OS input only on the dedicated hosted runner with our own foreground WebView.
fn hosted_keys(window: &Window, keys: &[u16]) -> bool {
    hosted_input(window, keys, false)
}

fn hosted_input(window: &Window, keys: &[u16], menu: bool) -> bool {
    use windows::Win32::UI::{
        Input::KeyboardAndMouse::*, WindowsAndMessaging::GetForegroundWindow,
    };
    if std::env::var("RUNNER_ENVIRONMENT").as_deref() != Ok("github-hosted")
        || std::env::var("GITHUB_ACTIONS").as_deref() != Ok("true")
        || std::env::var_os("CLASSICCHAT_TEST_ID").is_none()
    {
        return false;
    }
    if !menu {
        if !foreground_window(window) || !js(window, "document.hasFocus()") {
            show(window).unwrap();
        }
        eventually("shortcut target has keyboard focus", || {
            foreground_window(window) && js(window, "document.hasFocus()")
        });
    }
    let input: Vec<_> = keys
        .iter()
        .chain(keys.iter().rev())
        .enumerate()
        .map(|(i, &key)| INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: VIRTUAL_KEY(key),
                    dwFlags: if i < keys.len() {
                        KEYBD_EVENT_FLAGS(0)
                    } else {
                        KEYEVENTF_KEYUP
                    },
                    ..Default::default()
                },
            },
        })
        .collect();
    assert_eq!(unsafe { GetForegroundWindow() }.0, window.hwnd().unwrap().0);
    assert_eq!(
        unsafe { SendInput(&input, std::mem::size_of::<INPUT>() as i32) },
        input.len() as u32
    );
    println!("Sent Windows keys {keys:x?} to {}", window.label());
    true
}

fn focused_child(window: &Window) -> Option<isize> {
    use windows::Win32::UI::WindowsAndMessaging::{GetGUIThreadInfo, IsChild, GUITHREADINFO};
    let mut info = GUITHREADINFO {
        cbSize: std::mem::size_of::<GUITHREADINFO>() as u32,
        ..Default::default()
    };
    unsafe { GetGUIThreadInfo(0, &mut info) }.ok()?;
    (info.hwndActive.0 == window.hwnd().ok()?.0
        && unsafe { IsChild(info.hwndActive, info.hwndFocus) }.as_bool())
    .then_some(info.hwndFocus.0 as isize)
}

fn check_recall(app: &AppHandle, window: &Window) {
    eventually("browser child focused before minimize", || {
        focused_child(window).is_some()
    });
    let original = focused_child(window).unwrap();
    window.minimize().unwrap();
    eventually("native frame minimized", || window.is_minimized().unwrap());
    toggle(app, window.label()).unwrap();
    eventually("original browser focused after restore", || {
        window.is_visible().unwrap()
            && !window.is_minimized().unwrap()
            && focused_child(window) == Some(original)
    });
    for _ in 0..5 {
        thread::sleep(Duration::from_millis(100));
        assert_eq!(focused_child(window), Some(original), "{}", window.label());
    }
    println!(
        "::notice::Stable restored browser focus on {}",
        window.label()
    );
}

fn eventually(name: &str, mut condition: impl FnMut() -> bool) {
    wait_until(name, Duration::from_secs(20), &mut condition);
}

fn wait_until(name: &str, timeout: Duration, mut condition: impl FnMut() -> bool) {
    let deadline = Instant::now() + timeout;
    while !condition() {
        if Instant::now() >= deadline {
            println!("::error::Windows native timeout: {name}");
            panic!("timeout: {name}");
        }
        thread::sleep(Duration::from_millis(200));
    }
    println!("PASS {name}");
}

fn js(window: &Window, script: &str) -> bool {
    let (tx, rx) = mpsc::channel();
    window
        .eval_with_callback(script, move |result| {
            let _ = tx.send(result);
        })
        .unwrap();
    rx.recv_timeout(Duration::from_secs(3))
        .is_ok_and(|v| v == "true")
}

fn check_frame_repair(window: &Window, background: Option<Window>) {
    use windows::Win32::{
        Foundation::{HWND, LPARAM, LRESULT, WPARAM},
        UI::{
            Input::KeyboardAndMouse::{GetFocus, SetFocus},
            Shell::{DefSubclassProc, RemoveWindowSubclass, SetWindowSubclass},
            WindowsAndMessaging::WM_SETFOCUS,
        },
    };
    // Reproduce a restore where the frame retains keyboard focus. Suppress
    // automatic forwarding for one synchronous test event only.
    unsafe extern "system" fn hold(
        hwnd: HWND,
        msg: u32,
        wp: WPARAM,
        lp: LPARAM,
        _: usize,
        _: usize,
    ) -> LRESULT {
        if msg == WM_SETFOCUS {
            return LRESULT(0);
        }
        unsafe { DefSubclassProc(hwnd, msg, wp, lp) }
    }
    let original = focused_child(window).unwrap();
    let target = window.clone();
    let (send, receive) = mpsc::channel();
    window
        .run_on_main_thread(move || {
            let run = || -> tauri::Result<bool> {
                let hwnd = HWND(target.hwnd()?.0);
                if repair_frame_focus(&target)? {
                    return Ok(false);
                }
                if let Some(other) = background {
                    if repair_frame_focus(&other)? {
                        return Ok(false);
                    }
                }
                if !foreground_window(&target) {
                    return Ok(false);
                }
                unsafe {
                    if !SetWindowSubclass(hwnd, Some(hold), 0x4643, 0).as_bool() {
                        return Ok(false);
                    }
                    let _ = SetFocus(Some(hwnd));
                    if !RemoveWindowSubclass(hwnd, Some(hold), 0x4643).as_bool()
                        || GetFocus() != hwnd
                    {
                        return Ok(false);
                    }
                }
                repair_frame_focus(&target)
            };
            let _ = send.send(run());
        })
        .unwrap();
    assert!(receive
        .recv_timeout(Duration::from_secs(5))
        .unwrap()
        .unwrap());
    eventually("frame-only focus returned to same browser", || {
        focused_child(window) == Some(original)
    });
    println!(
        "::notice::Verified frame-only focus repair on {}",
        window.label()
    );
}

fn context_commands(w: &Window, page: &str) {
    use webview2_com::{
        take_pwstr, ContextMenuRequestedEventHandler, Microsoft::Web::WebView2::Win32::*,
    };
    use windows::core::{Interface, PWSTR};
    let (tx, rx) = mpsc::channel();
    let (ready, installed) = mpsc::channel();
    let spelling = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
    let check_spelling = spelling.clone();
    w.with_webview(move |platform| unsafe {
        let view: ICoreWebView2_11 = platform
            .controller()
            .CoreWebView2()
            .unwrap()
            .cast()
            .unwrap();
        let undo = context_menu::UndoPlaceholder::new(&view).unwrap();
        let mut browser = 0;
        view.BrowserProcessId(&mut browser).unwrap();
        let copied = std::cell::Cell::new(false);
        let handler = ContextMenuRequestedEventHandler::create(Box::new(move |_, args| {
            if let Some(args) = args {
                let spell = check_spelling.load(Ordering::SeqCst);
                if spell {
                    let items = args.MenuItems()?;
                    let mut count = 0;
                    items.Count(&mut count)?;
                    let mut suggestions = 0;
                    for index in 0..count {
                        let mut name = PWSTR::null();
                        items.GetValueAtIndex(index)?.Name(&mut name)?;
                        if take_pwstr(name) == "spellcheck" {
                            suggestions += 1;
                        }
                    }
                    println!(
                        "::notice::WebView2 spelling suggestions before filtering={suggestions}"
                    );
                }
                context_menu::filter(&args, Some(&undo))?;
                args.SetHandled(!spell)?;
                let items = args.MenuItems()?;
                let mut count = 0;
                items.Count(&mut count)?;
                let mut names = Vec::new();
                let image_command = if copied.get() {
                    "saveImageAs"
                } else {
                    "copyImage"
                };
                for index in 0..count {
                    let mut name = PWSTR::null();
                    let item = items.GetValueAtIndex(index)?;
                    item.Name(&mut name)?;
                    let mut name = take_pwstr(name);
                    let mut label = PWSTR::null();
                    item.Label(&mut label)?;
                    let label = take_pwstr(label);
                    let mut enabled = windows::core::BOOL::default();
                    item.IsEnabled(&mut enabled)?;
                    let mut kind = COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND::default();
                    item.Kind(&mut kind)?;
                    if kind == COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND_SEPARATOR {
                        name = "separator".into();
                    } else if label == "Undo" && !enabled.as_bool() {
                        name = "disabled-undo".into();
                    }
                    if (count == 1 && matches!(name.as_str(), "copy" | "copyLinkLocation"))
                        || (!spell && name == "undo" && enabled.as_bool())
                        || name == image_command
                    {
                        let mut id = 0;
                        item.CommandId(&mut id)?;
                        args.SetSelectedCommandId(id)?;
                        if name == "copyImage" {
                            copied.set(true);
                        }
                    }
                    names.push(name);
                }
                let _ = tx.send(names);
            }
            Ok(())
        }));
        let mut token = 0;
        view.add_ContextMenuRequested(&handler, &mut token).unwrap();
        ready.send((token, browser)).unwrap();
    })
    .unwrap();
    let (token, browser) = installed.recv_timeout(Duration::from_secs(5)).unwrap();
    for (kind, html) in [
        ("editor", "<textarea>sample</textarea>"),
        ("edited", "<textarea>sample</textarea>"),
        (
            "spelling",
            "<textarea lang=en-US spellcheck=true></textarea>",
        ),
        ("blank", "<div tabindex=0>sample</div>"),
        ("text", "<p tabindex=0>sample</p>"),
        ("link", "<a href='https://example.org/'>example</a>"),
        ("image", "<img tabindex=0 width=90 height=90>"),
        ("internal", "<a href='https://chatgpt.com/'>home</a>"),
    ] {
        if (kind == "image") != (w.label() == "cache-test") {
            continue;
        }
        let setup = format!(
            r#"(()=>{{
            if(location.href!=='{page}')return false;
            document.body.innerHTML="{html}";
            const el=document.body.firstChild;
            if(el.tagName==='IMG'){{
                el.src='/sample.png';
            }}
            el.focus(); getSelection().removeAllRanges();
            if(el.tagName==='P')getSelection().selectAllChildren(el);
            if(el.tagName==='TEXTAREA')el.select();
            return document.activeElement===el;
        }})()"#
        );
        assert!(js(w, &setup));
        if kind == "image" {
            eventually("original image decoded before context copy", || {
                js(
                    w,
                    "document.images[0].naturalWidth===4 && document.images[0].naturalHeight===3",
                )
            });
        }
        spelling.store(kind == "spelling", Ordering::SeqCst);
        if kind == "spelling" {
            for key in b"HELLLO " {
                assert!(hosted_keys(w, &[u16::from(*key)]));
            }
            eventually("misspelling typed", || {
                js(w, "document.activeElement.value==='helllo ' && document.activeElement.selectionStart===7 && document.activeElement.selectionEnd===7")
            });
            // Let WebView2 initialize its dictionary before moving back into the word.
            thread::sleep(Duration::from_secs(5));
            for _ in 0..4 {
                assert!(hosted_keys(w, &[0x25]));
            }
            eventually("caret inside misspelling", || {
                js(w, "document.activeElement.value==='helllo ' && document.activeElement.selectionStart===3 && document.activeElement.selectionEnd===3")
            });
        }
        if kind == "edited" {
            assert!(hosted_keys(w, &[0x58]));
            eventually("typed replacement before Undo", || {
                js(w, "document.activeElement.value==='x'")
            });
        }
        thread::sleep(Duration::from_millis(150));
        assert!(hosted_keys(w, &[0x5d]));
        let commands = rx.recv_timeout(Duration::from_secs(5)).expect(kind);
        println!("::notice::Context {kind} {}", commands.join(","));
        match kind {
            "blank" | "internal" => assert!(commands.is_empty()),
            "link" => assert_eq!(commands, ["copyLinkLocation"]),
            "text" => assert_eq!(commands, ["copy"]),
            "image" => {
                assert_eq!(commands, ["copyImage", "saveImageAs"]);
                eventually("copied original image pixels", || {
                    use clipboard_win::{
                        formats::{RawData, CF_DIB},
                        get_clipboard,
                    };
                    let Ok(dib) = get_clipboard::<Vec<u8>, _>(RawData(CF_DIB)) else {
                        return false;
                    };
                    if dib.len() < 40 {
                        return false;
                    }
                    let field = |i| u32::from_le_bytes(dib[i..i + 4].try_into().unwrap());
                    let stride = match dib[14] {
                        24 => 3,
                        32 => 4,
                        _ => return false,
                    };
                    let offset = field(0) as usize
                        + if field(0) == 40 && field(16) == 3 {
                            12
                        } else {
                            0
                        };
                    field(4) == 4
                        && (field(8) as i32).unsigned_abs() == 3
                        && dib.get(offset..offset + 12 * stride).is_some_and(|pixels| {
                            pixels
                                .chunks_exact(stride)
                                .all(|p| p[..3] == [0x56, 0x34, 0x12])
                        })
                });
                println!(
                    "::notice::Copy image preserved all 4x3 source pixels at 90x90 display size"
                );
                use std::os::windows::process::CommandExt;
                assert!(hosted_keys(w, &[0x5d]));
                assert_eq!(rx.recv_timeout(Duration::from_secs(5)).unwrap(), commands);
                // A modal picker can prevent Tauri teardown after a failed probe.
                let (finished, wait) = mpsc::channel::<()>();
                thread::spawn(move || {
                    if matches!(
                        wait.recv_timeout(Duration::from_secs(65)),
                        Err(mpsc::RecvTimeoutError::Timeout)
                    ) {
                        println!("::error::Image save probe did not return within 65 seconds");
                        std::process::exit(1);
                    }
                });
                let result = std::process::Command::new("pwsh.exe")
                    .creation_flags(0x08000000)
                    .args(["-NoProfile", "-NonInteractive", "-File"])
                    .arg(
                        std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
                            .join("../tests/save-image.ps1"),
                    )
                    .arg(std::process::id().to_string())
                    .arg(browser.to_string())
                    .output()
                    .unwrap();
                println!("{}", String::from_utf8_lossy(&result.stdout));
                if !result.status.success() {
                    for line in String::from_utf8_lossy(&result.stderr).lines().take(8) {
                        println!("::error::Save dialog {line}");
                    }
                    std::process::exit(1);
                }
                drop(finished);
            }
            "editor" => assert_eq!(
                commands,
                [
                    "emoji",
                    "separator",
                    "disabled-undo",
                    "separator",
                    "cut",
                    "copy",
                    "paste",
                    "selectAll"
                ]
            ),
            "spelling" => {
                // Never activate Emoji or Undo if the dictionary supplied no suggestion.
                assert_eq!(commands.first().map(String::as_str), Some("spellcheck"));
                // Suggestions are populated when the native menu is displayed.
                thread::sleep(Duration::from_millis(1500));
                assert!(hosted_input(w, &[0x24], true));
                thread::sleep(Duration::from_millis(200));
                assert!(hosted_input(w, &[0x0d], true));
                thread::sleep(Duration::from_millis(400));
                println!(
                    "::notice::Spelling unchanged={} corrected={} ",
                    js(w, "document.activeElement.value==='helllo '"),
                    js(w, "document.activeElement.value==='hello '")
                );
                eventually(
                    "native suggestion corrects the word and preserves trailing space",
                    || js(w, "document.activeElement.value==='hello '"),
                );
            }
            "edited" => {
                assert_eq!(commands.iter().filter(|s| s.as_str() == "undo").count(), 1);
                assert!(!commands.iter().any(|s| s == "disabled-undo"));
                eventually("Undo restores original text", || {
                    js(w, "document.activeElement.value==='sample'")
                });
            }
            _ => unreachable!(),
        }
        if matches!(kind, "text" | "link") {
            let expected = if kind == "text" {
                "sample"
            } else {
                "https://example.org/"
            };
            eventually("context command copied expected text", || {
                clipboard_win::get_clipboard_string().is_ok_and(|value| value == expected)
            });
        }
    }
    w.with_webview(move |platform| unsafe {
        let view: ICoreWebView2_11 = platform
            .controller()
            .CoreWebView2()
            .unwrap()
            .cast()
            .unwrap();
        view.remove_ContextMenuRequested(token).unwrap();
    })
    .unwrap();
}

fn local_selection(app: &AppHandle) {
    assert_eq!(
        std::env::var("RUNNER_ENVIRONMENT").as_deref(),
        Ok("github-hosted")
    );
    assert_eq!(std::env::var("GITHUB_ACTIONS").as_deref(), Ok("true"));
    for label in ["main", "mini"] {
        let w = app
            .get_webview_window(label)
            .unwrap_or_else(|| chat(app, label).unwrap());
        w.navigate(offline::PAGE.parse().unwrap()).unwrap();
        eventually("local selection test page", || {
            js(&w, "location.href==='http://tauri.localhost/offline.html' && document.readyState==='complete'")
        });
        show(&w).unwrap();
        eventually("local selection browser ready for input", || {
            focused_child(&w).is_some() && js(&w, "document.hasFocus()")
        });
        if label == "mini" {
            let main = app.get_webview_window("main").unwrap();
            let check_zoom = |percent: u32| {
                let script = format!(
                    "Math.abs(devicePixelRatio - {} * {percent}/100) < 0.005",
                    w.scale_factor().unwrap()
                );
                eventually("both browsers share zoom", || {
                    js(&w, &script) && js(&main, &script)
                });
            };
            check_zoom(110);
            assert!(hosted_keys(&w, &[0x11, 0xbd]));
            check_zoom(100);
            assert!(hosted_keys(&w, &[0x11, 0xbd]));
            check_zoom(90);
            assert!(hosted_keys(&w, &[0x11, 0x30]));
            check_zoom(100);
            println!("::notice::Companion inherited 110% and both views followed 100%, 90%, reset");
        }
        check_recall(app, &w);
        check_frame_repair(
            &w,
            if label == "mini" {
                app.get_webview_window("main")
            } else {
                None
            },
        );
        for tag in ["textarea", "div"] {
            for pass in 1..=5 {
                let sample = format!("한글 초안 {label} {tag} {pass} 📎");
                let script = r#"(()=>{
                    if(location.href!=='http://tauri.localhost/offline.html')return false;
                    const el=document.createElement('TAG');
                    el.id='prompt-textarea';
                    if(el.tagName==='TEXTAREA')el.value='SAMPLE';
                    else { el.contentEditable='true'; el.textContent='SAMPLE'; }
                    document.body.replaceChildren(el);
                    el.focus();
                    return document.activeElement===el;
                })()"#
                    .replace("TAG", tag)
                    .replace("SAMPLE", &sample);
                assert!(js(&w, &script));
                eventually("clipboard ready for selection test", || {
                    clipboard_win::set_clipboard_string("reset").is_ok()
                });
                assert!(hosted_keys(&w, &[0x11, 0x41]));
                let selected = || {
                    js(&w, &r#"(()=>{
                    const el=document.activeElement;
                    if(el.id!=='prompt-textarea')return false;
                    return (el.tagName==='TEXTAREA' ? el.value.slice(el.selectionStart,el.selectionEnd) :
                        getSelection().toString())==='SAMPLE';
                })()"#.replace("SAMPLE",&sample))
                };
                eventually("Ctrl+A selected complete draft before close", selected);
                if pass == 5 {
                    use windows::Win32::{
                        Foundation::{HWND, LPARAM, WPARAM},
                        UI::WindowsAndMessaging::{PostMessageW, WM_CLOSE},
                    };
                    let hwnd = w.hwnd().unwrap();
                    unsafe { PostMessageW(Some(HWND(hwnd.0)), WM_CLOSE, WPARAM(0), LPARAM(0)) }
                        .unwrap();
                    eventually("close hides retained chat", || !w.is_visible().unwrap());
                    assert_eq!(app.get_webview_window(label).unwrap().hwnd().unwrap(), hwnd);
                    show(&w).unwrap();
                    eventually("same draft editor refocused", || {
                        js(
                            &w,
                            "document.hasFocus() && document.activeElement.id==='prompt-textarea'",
                        )
                    });
                    eventually("close and recall retained the original selection", selected);
                    println!("::notice::{label} {tag} close preserved draft and selection");
                }
                assert!(hosted_keys(&w, &[0x11, 0x43]));
                eventually("Ctrl+C copied complete draft", || {
                    clipboard_win::get_clipboard_string().is_ok_and(|s| s == sample)
                });
            }
            println!("::notice::{label} {tag} selection and copy x5");
        }
        if label == "main" {
            context_commands(&w, "http://tauri.localhost/offline.html");
            assert!(hosted_keys(&w, &[0x11, 0xbb]));
            eventually("main zoom before companion creation", || {
                js(
                    &w,
                    &format!(
                        "Math.abs(devicePixelRatio - {} * 1.1) < 0.005",
                        w.scale_factor().unwrap()
                    ),
                )
            });
        }
    }
}

fn record_launcher(app: &AppHandle) {
    let (progress, stages) = mpsc::channel();
    thread::spawn(move || {
        let mut stage = "settings";
        loop {
            match stages.recv_timeout(Duration::from_secs(90)) {
                Ok(next) => stage = next,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
                Err(mpsc::RecvTimeoutError::Timeout) => {
                    println!("::error::Recorder stalled during {stage}");
                    std::process::exit(1);
                }
            }
        }
    });
    let mini = app.get_webview_window("mini").unwrap();
    mini.hide().unwrap();
    settings(app).unwrap();
    let panel = app.get_webview_window("settings").unwrap();
    show(&panel).unwrap();
    eventually("record the active launcher", || {
        js(
            &panel,
            r#"(()=>{
            if (!document.hasFocus() || document.getElementById('controls')?.disabled !== false ||
                !document.getElementById('status').textContent.endsWith('Alt+Space')) return false;
            document.getElementById('shortcut').value = 'Ctrl+F8';
            document.getElementById('record').click();
            return document.activeElement.id==='record';
        })()"#,
        )
    });
    eventually("native recorder ready", recording::ready);
    println!(
        "Recording ready foreground={} focused={}",
        foreground_window(&panel),
        panel.is_focused().unwrap()
    );
    assert!(hosted_keys(&panel, &[0x12, 0x20]));
    eventually(
        "registered Alt+Space reached recorder without toggling mini",
        || {
            !mini.is_visible().unwrap() && js(&panel,
            "document.activeElement.id==='apply' && document.getElementById('shortcut').value==='Alt+Space'")
        },
    );
    println!("::notice::Recorded first physical launcher");
    thread::sleep(Duration::from_millis(400));
    assert!(hosted_keys(&panel, &[0x12, 0x20]));
    eventually("Alt+Space resumes after recording", || {
        mini.is_visible().unwrap()
            && focused_child(&mini).is_some()
            && js(&mini, "document.hasFocus()")
    });
    println!("::notice::Registered Alt+Space recorded once then reopened companion");
    progress.send("switch launcher").unwrap();
    mini.hide().unwrap();
    eventually(
        "companion relinquished focus before launcher change",
        || !mini.is_visible().unwrap() && !foreground_window(&mini),
    );
    change(app, json!({"shortcut":"Ctrl+Shift+F9"})).unwrap();
    show(&panel).unwrap();
    eventually("alternate launcher registered", || {
        js(&panel, "document.hasFocus() && document.getElementById('status').textContent.endsWith('Ctrl+Shift+F9')")
    });
    let available = || {
        use windows::Win32::UI::Input::KeyboardAndMouse::{
            RegisterHotKey, UnregisterHotKey, MOD_ALT, VK_SPACE,
        };
        // Probe from a separate OS thread, without modifying plugin state.
        unsafe {
            if RegisterHotKey(None, 42, MOD_ALT, VK_SPACE.0.into()).is_err() {
                return false;
            }
            UnregisterHotKey(None, 42).unwrap();
        }
        true
    };
    assert!(available());
    let mut actions =
        std::collections::VecDeque::from(["capture", "cancel", "blur", "timeout", "close"]);
    let mut interrupted = false;
    while let Some(action) = actions.pop_front() {
        progress.send(action).unwrap();
        println!("Starting reservation test {action}");
        let start = Instant::now();
        eventually("recorder ready for next input", || {
            js(
                &panel,
                r#"(()=>{
                const button = document.getElementById('record');
                if (!document.hasFocus() || !button || button.matches(':disabled')) return false;
                if (button.getAttribute('aria-pressed') !== 'true') {
                    window.qaLostFocus = false;
                    window.addEventListener('blur', () => { window.qaLostFocus = true; }, {once:true});
                    document.getElementById('shortcut').value='Ctrl+F8';
                    button.focus();
                    button.click();
                }
                return document.activeElement===button && button.getAttribute('aria-pressed')==='true';
            })()"#,
            )
        });
        eventually("Alt+Space temporarily reserved", || {
            recording::RESERVED.load(Ordering::SeqCst)
        });
        assert!(!available());
        match action {
            "capture" => {
                assert!(hosted_keys(&panel, &[0x12, 0x20]));
                eventually("temporary Alt+Space registration consumed", || {
                    !recording::RESERVED.load(Ordering::SeqCst)
                });
                println!(
                    "::notice::Recording focus lost={} foreground={} companion visible={}",
                    js(&panel, "window.qaLostFocus === true"),
                    foreground_window(&panel),
                    mini.is_visible().unwrap()
                );
                eventually("reserved key recorded without opening mini", || {
                    !mini.is_visible().unwrap() && js(&panel, "document.activeElement.id==='apply' && document.getElementById('shortcut').value==='Alt+Space'")
                });
            }
            "cancel" => {
                assert!(hosted_keys(&panel, &[0x1b]));
                eventually("Escape canceled recording", || {
                    js(
                        &panel,
                        "document.getElementById('record').getAttribute('aria-pressed')==='false'",
                    )
                });
            }
            "blur" => {
                show(&app.get_webview_window("main").unwrap()).unwrap();
                eventually("focus loss cancels recording without editing", || {
                    js(&panel, "window.qaLostFocus && !document.hasFocus() && document.getElementById('record').getAttribute('aria-pressed')==='false' && document.getElementById('shortcut').value==='Ctrl+F8'")
                });
            }
            "timeout" => {
                eventually("recording timed out", || {
                    js(
                        &panel,
                        "document.getElementById('record').getAttribute('aria-pressed')==='false'",
                    )
                });
                let elapsed = start.elapsed();
                println!(
                    "::notice::Recorder timeout observed at {} ms",
                    elapsed.as_millis()
                );
                if js(&panel, "window.qaLostFocus === true") {
                    assert!(
                        !interrupted,
                        "recorder lost focus twice during timeout check"
                    );
                    interrupted = true;
                    actions.push_front("timeout");
                    println!(
                        "::notice::Window blur interrupted timeout, requiring a full new interval"
                    );
                } else {
                    assert!(elapsed >= Duration::from_millis(14900));
                }
            }
            "close" => panel.close().unwrap(),
            _ => unreachable!(),
        }
        eventually("Alt+Space released", || {
            !recording::RESERVED.load(Ordering::SeqCst)
        });
        assert!(available());
        assert!(app.global_shortcut().is_registered("Ctrl+Shift+F9"));
        if action == "blur" || (action == "timeout" && actions.front() == Some(&"timeout")) {
            show(&panel).unwrap();
        }
        println!("Alt+Space released after {action} with custom launcher intact");
    }
    println!("::notice::Custom launcher retained and Alt+Space released after capture, cancel, timeout and close");
}

fn live_draft(app: &AppHandle) {
    assert_eq!(
        std::env::var("RUNNER_ENVIRONMENT").as_deref(),
        Ok("github-hosted")
    );
    assert!(std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").is_some());
    let main = app.get_webview_window("main").unwrap();
    show(&main).unwrap();
    tray_click(app).unwrap();
    let mini = app.get_webview_window("mini").unwrap();
    let mut retried = false;
    wait_until(
        "empty live companion composer",
        Duration::from_secs(45),
        || {
            if !retried && mini.url().is_ok_and(|url| offline::local(&url)) {
                retried = js(&mini, "(()=>{const link=document.querySelector('a'); if(location.href!=='http://tauri.localhost/offline.html'||!link)return false;link.click();return true})()");
            }
            js(
                &mini,
                r#"(()=>{
        if(location.origin!=='https://chatgpt.com' || document.readyState!=='complete')return false;
        [...document.querySelectorAll('button')].find(b=>/^(Reject non-essential|Reject non-essential cookies|Reject all)$/i.test(b.textContent.trim()))?.click();
        const c=[...document.querySelectorAll('textarea,[contenteditable=true]')].find(e=>
            e.getClientRects().length && !e.disabled && !e.readOnly &&
            (e.id.includes('prompt') || e.id.includes('composer') || e.closest('form')));
        if(!c || (c.value??c.innerText).trim())return false;
        c.focus();
        if(window.__draftField!==c){window.__draftField=c;window.__draftSince=performance.now();}
        return document.activeElement===c && performance.now()-window.__draftSince>600;
    })()"#,
            )
        },
    );
    for (key, expected) in [(0x51, "q"), (0x41, "qa"), (0x54, "qat")] {
        assert!(hosted_keys(&mini, &[key]));
        eventually(
            &format!("composer received {} character(s)", expected.len()),
            || {
                js(&mini,&format!(
            "(()=>{{const c=window.__draftField;return c?.isConnected && document.activeElement===c && (c.value??c.innerText).trim()==='{expected}'}})()"
        ))
            },
        );
    }
    thread::sleep(Duration::from_millis(400));
    assert!(hosted_keys(&mini, &[0x10, 0x25]));
    let intact = r#"(()=>{
        const c=window.__draftField;
        if(!c?.isConnected || document.activeElement!==c || !document.hasFocus())return false;
        const text=(c.value??c.innerText).trim();
        const selection=c.value===undefined?getSelection().toString():text.slice(c.selectionStart,c.selectionEnd);
        return text==='qat' && selection==='t';
    })()"#;
    eventually("draft with last character selected", || js(&mini, intact));
    assert!(hosted_keys(&mini, &[0x11, 0x10, 0x4d]));
    eventually("handoff hides mini and focuses main", || {
        !mini.is_visible().unwrap() && foreground_window(&main)
    });
    tray_click(app).unwrap();
    eventually(
        "original composer, draft, focus and selection restored",
        || js(&mini, intact),
    );
    let handle = mini.hwnd().unwrap();
    mini.close().unwrap();
    eventually("close hides live companion", || !mini.is_visible().unwrap());
    open_companion(app).unwrap();
    eventually(
        "close retained the live composer, draft and selection",
        || mini.hwnd().unwrap() == handle && foreground_window(&mini) && js(&mini, intact),
    );
    println!("::notice::Live companion close retained composer, draft and selection");
    offline_handoff(&main, &mini);
}

fn display_error(main: &Window) {
    main.navigate("http://tauri.localhost/offline.html".parse().unwrap())
        .unwrap();
    eventually("main displays local error page", || {
        offline::local(&main.url().unwrap())
            && js(
                main,
                "document.querySelector('h1')?.textContent==='Unable to connect'",
            )
    });
}

fn observe_navigation(main: &Window, cancel: bool) -> mpsc::Receiver<String> {
    use webview2_com::{take_pwstr, NavigationStartingEventHandler};
    use windows::core::PWSTR;
    let (tx, rx) = mpsc::channel();
    let (ready, installed) = mpsc::channel();
    main.with_webview(move |platform| {
        let handler = NavigationStartingEventHandler::create(Box::new(move |_, args| {
            if let Some(args) = args {
                unsafe {
                    if cancel {
                        args.SetCancel(true)?;
                    }
                    let mut uri = PWSTR::null();
                    args.Uri(&mut uri)?;
                    let _ = tx.send(take_pwstr(uri));
                }
            }
            Ok(())
        }));
        let mut token = 0;
        unsafe {
            platform
                .controller()
                .CoreWebView2()
                .unwrap()
                .add_NavigationStarting(&handler, &mut token)
                .unwrap();
        }
        ready.send(()).unwrap();
    })
    .unwrap();
    installed.recv_timeout(Duration::from_secs(5)).unwrap();
    rx
}

fn offline_handoff(main: &Window, mini: &Window) {
    display_error(main);
    let rx = observe_navigation(main, true);
    assert!(js(mini, "(()=>{history.replaceState(history.state,'','/g/g-test/c/qa-123/?temporary=1#selection');return true})()"));
    eventually("companion route updated", || {
        mini.url().unwrap().as_str()
            == "https://chatgpt.com/g/g-test/c/qa-123/?temporary=1#selection"
    });
    assert!(hosted_keys(mini, &[0x11, 0x10, 0x4d]));
    assert_eq!(
        rx.recv_timeout(Duration::from_secs(10)).unwrap(),
        "https://chatgpt.com/g/g-test/c/qa-123"
    );
    eventually("offline handoff hides mini and focuses main", || {
        !mini.is_visible().unwrap() && foreground_window(main)
    });
    println!("PASS sanitized saved chat navigation from offline main");
}

fn companion_menu(app: &AppHandle, main: &Window, mini: &Window) {
    assert!(mini.menu().is_none() && main.menu().is_none());
    println!("PASS no menu attached to mini or main");
    let scale = mini.scale_factor().unwrap();
    let inner = mini.inner_size().unwrap();
    let outer = mini.outer_size().unwrap();
    let chrome = outer.width - inner.width;
    let narrow = (360. * scale).round() as u32;
    mini.set_size(tauri::PhysicalSize::new(narrow - chrome, inner.height))
        .unwrap();
    eventually("minimum companion width", || {
        mini.outer_size().unwrap().width.abs_diff(narrow) <= 1
    });
    assert!(
        mini.inner_size().unwrap().height.abs_diff(inner.height) <= 1,
        "menu wrapped at minimum width"
    );
    mini.set_size(inner).unwrap();
    eventually("companion size restored", || {
        mini.outer_size().unwrap() == outer
    });

    // Fragment changes distinguish the two windows without extra page loads.
    let hwnd = mini.hwnd().unwrap();
    // The site may append mweb_fallback during initialization.
    let stable_url = |mut url: Url| {
        // A signed-out session can redirect during handoff. Only recognize
        // the exact local test marker preserved in the service's next URL.
        if url.origin().ascii_serialization() == "https://chatgpt.com"
            && url.path() == "/auth/login"
            && url.fragment().is_none()
            && matches!(
                url.query(),
                Some("next=%2F%3Fmweb_fallback%3D1%23qa-main" | "next=%2F%23qa-main")
            )
        {
            return Url::parse("https://chatgpt.com/#qa-main").unwrap();
        }
        if url.query() == Some("mweb_fallback=1") {
            url.set_query(None);
        }
        url
    };
    let mut original = main.url().unwrap();
    original.set_fragment(Some("qa-main"));
    main.navigate(original.clone()).unwrap();
    let mut marked = mini.url().unwrap();
    marked.set_fragment(Some("qa-mini"));
    mini.navigate(marked.clone()).unwrap();
    eventually("distinct window URLs", || {
        stable_url(main.url().unwrap()) == stable_url(original.clone())
            && stable_url(mini.url().unwrap()) == stable_url(marked.clone())
    });
    let bindings = companion::BINDINGS.load(Ordering::SeqCst);
    assert!(bindings > 0);
    show(mini).unwrap();
    eventually("mini focused before shortcut", || foreground_window(mini));
    if !hosted_keys(mini, &[0x11, 0x10, 0x4f]) {
        companion::dispatch(app, companion::shortcut(0x4f, true, true, false).unwrap());
    }
    eventually("new chat at home", || {
        stable_url(mini.url().unwrap()).as_str() == "https://chatgpt.com/"
            && mini.is_visible().unwrap()
            && js(mini, "document.readyState==='complete'")
    });
    main.minimize().unwrap();
    eventually("main minimized before handoff", || {
        main.is_minimized().unwrap()
    });
    show(mini).unwrap();
    eventually("mini focused before handoff", || foreground_window(mini));
    if !hosted_keys(mini, &[0x11, 0x10, 0x4d]) {
        companion::dispatch(app, companion::shortcut(0x4d, true, true, false).unwrap());
    }
    eventually("main restored and mini hidden", || {
        main.is_visible().unwrap() && !main.is_minimized().unwrap() && !mini.is_visible().unwrap()
    });
    assert_eq!(
        stable_url(main.url().unwrap()),
        stable_url(original.clone())
    );
    toggle(app, "mini").unwrap();
    let reused = app.get_webview_window("mini").unwrap();
    assert_eq!(reused.hwnd().unwrap(), hwnd);
    eventually("same mini visible again", || reused.is_visible().unwrap());
    assert_eq!(
        stable_url(main.url().unwrap()),
        stable_url(original.clone())
    );
}

fn reload_cache(app: &AppHandle) {
    use std::io::{BufRead, BufReader, Read, Write};
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let origin = format!("http://{}", listener.local_addr().unwrap());
    let (stop, stopped) = mpsc::channel();
    let server = thread::spawn(move || {
        let hits = AtomicUsize::new(0);
        thread::scope(|scope| {
            // WebView2 may preconnect without sending a request. An idle socket
            // must not delay another connection's document or stylesheet.
            let count = &hits;
            let mut connections = 0;
            while let Err(mpsc::TryRecvError::Empty) = stopped.try_recv() {
                let (mut stream, _) = match listener.accept() {
                    Ok(pair) => pair,
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(10));
                        continue;
                    }
                    Err(e) => panic!("Cache fixture: {e}"),
                };
                connections += 1;
                assert!(
                    connections <= 32,
                    "unexpected cache fixture connection count"
                );
                scope.spawn(move || {
            stream
                .set_read_timeout(Some(Duration::from_secs(1)))
                .unwrap();
            let mut lines = BufReader::new((&stream).take(32768)).lines();
            let Some(Ok(request)) = lines.next() else {
                return;
            };
            if !lines.any(|line| line.is_ok_and(|s| s.is_empty())) {
                return;
            }
            let (mime, cache, body) = match request.split_whitespace().nth(1) {
                Some("/sample.png") => {
                    let png = include_bytes!("../../tests/sample.png");
                    write!(stream,"HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",png.len()).unwrap();
                    stream.write_all(png).unwrap();
                    return;
                }
                Some("/version.css") => {
                    let hits = count.fetch_add(1, Ordering::SeqCst) + 1;
                    println!("::notice::Cache fixture stylesheet request {hits}");
                    ("text/css", "public, max-age=3600", format!(":root{{--version:{hits}}}"))
                }
                Some(path @ ("/first" | "/second")) => {
                    println!("::notice::Cache fixture document {path}");
                    ("text/html", "no-store",
                    "<!doctype html><link rel=icon href='data:,'><link rel=stylesheet href='/version.css'><body>Reload</body>".to_owned())
                }
                _ => return,
            };
            if let Err(error) = write!(stream,"HTTP/1.1 200 OK\r\nContent-Type: {mime}\r\nCache-Control: {cache}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",body.len()) {
                println!("::error::Cache fixture {mime} write failed: {error}");
                panic!("fixture response failed");
            }
                });
            }
        });
        hits.load(Ordering::SeqCst)
    });
    let url = |path: &str| format!("{origin}/{path}").parse::<Url>().unwrap();
    let view = Builder::new(app, "cache-test", WebviewUrl::External(url("first")))
        .visible(false)
        .build()
        .unwrap();
    let loaded = |path: &str, version: u32| {
        js(&view, &format!(
        "location.pathname==='/{path}' && document.readyState==='complete' && getComputedStyle(document.documentElement).getPropertyValue('--version').trim()==='{version}'"
    ))
    };
    eventually("cache primed", || loaded("first", 1));
    view.navigate(url("second")).unwrap();
    eventually("ordinary navigation reuses cached CSS", || {
        loaded("second", 1)
    });
    reload(&view).unwrap();
    eventually("Reload fetches fresh CSS", || loaded("second", 2));
    // The production offline page disallows images. Use the already loaded
    // loopback fixture to test a fully decoded image without weakening CSP.
    show(&view).unwrap();
    eventually("image fixture focused", || js(&view, "document.hasFocus()"));
    context_commands(&view, url("second").as_str());
    stop.send(()).unwrap();
    assert_eq!(server.join().unwrap(), 2);
    view.destroy().unwrap();
    println!("::notice::WebView2 reused CSS on navigation and fetched version 2 on Reload");
}

fn network_failure(app: &AppHandle) {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let failed: Url = format!("http://{}/", listener.local_addr().unwrap())
        .parse()
        .unwrap();
    let view = Builder::new(
        app,
        "network-failure-test",
        WebviewUrl::External("about:blank".parse().unwrap()),
    )
    .visible(false)
    .on_navigation(|url| offline::local(url) || allowed(url) || url.host_str() == Some("127.0.0.1"))
    .build()
    .unwrap();
    offline::install(&view).unwrap();
    drop(listener);
    view.navigate(failed).unwrap();
    eventually("local network recovery screen", || {
        offline::local(&view.url().unwrap()) && js(&view, "document.querySelector('h1')?.textContent==='Unable to connect' && document.querySelector('a')?.href==='https://chatgpt.com/'")
    });
    assert!(js(&view, "document.querySelector('a').click(); true"));
    eventually("retry leaves local recovery screen", || {
        view.url().unwrap().host_str() == Some(HOSTS[0])
    });
    let failed = "https://chatgpt.com/c/qa-123/?temporary=1#pos"
        .parse()
        .unwrap();
    view.navigate(retry::page(&failed).parse().unwrap())
        .unwrap();
    eventually("retry link retains only the saved chat route", || {
        offline::local(&view.url().unwrap())
            && js(
                &view,
                "document.querySelector('a')?.href==='https://chatgpt.com/c/qa-123'",
            )
    });
    let requests = observe_navigation(&view, true);
    assert!(js(&view, "document.querySelector('a').click(); true"));
    assert_eq!(
        requests.recv_timeout(Duration::from_secs(5)).unwrap(),
        "https://chatgpt.com/c/qa-123"
    );
    reload(&view).unwrap();
    assert_eq!(
        requests.recv_timeout(Duration::from_secs(5)).unwrap(),
        "https://chatgpt.com/c/qa-123"
    );
    view.destroy().unwrap();
}
fn synthetic_capture(app: &AppHandle) {
    let picker = Builder::new(
        app,
        "selection-main-999",
        WebviewUrl::App("capture.html".into()),
    )
    .title("Capture QA")
    .inner_size(720., 500.)
    .build()
    .unwrap();
    eventually("local capture controls", || {
        js(&picker, "typeof choose==='function' && !!window.__TAURI__")
    });
    assert!(js(
        &picker,
        r#"(()=>{
        const frame=document.createElement('canvas');
        frame.width=120; frame.height=80;
        frame.getContext('2d').fillRect(0,0,120,80);
        const fake=frame.captureStream(5);
        window.testTrack=fake.getVideoTracks()[0];
        Object.defineProperty(navigator.mediaDevices,'getDisplayMedia',{value:async()=>fake});
        choose();
        return true;
    })()"#
    ));
    eventually("one frame then stream stopped", || {
        js(&picker,
        "testTrack.readyState==='ended' && !canvas.hidden && canvas.width===120 && !attach.disabled")
    });
    assert!(js(
        &picker,
        r#"(()=>{
        const box=canvas.getBoundingClientRect();
        anchor=[90,60];
        canvas.onpointerup({isPrimary:true,clientX:box.left+10,clientY:box.top+20});
        if(crop.join(',')!=='10,20,80,40')return false;
        const input=document.createElement('textarea');
        input.id='prompt-textarea';input.value='draft';document.body.append(input);
        window.received=0;
        input.onpaste=e=>{
            e.preventDefault();
            const file=e.clipboardData.files[0];
            if(file.type==='image/png' && file.name==='Screenshot.png')window.received++;
        };
        return true;
    })()"#
    ));
    let paste = include_str!("../../ui/attach.js")
        .replace("https://chatgpt.com", "http://tauri.localhost")
        .replace("__ID__", "999");
    let begin = paste.replace("__PNG__", "");
    let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";
    let finish = paste.replace("__PNG__", png);
    assert!(js(&picker, &begin));
    assert!(js(
        &picker,
        r#"(()=>{
        const url=location.href;
        history.replaceState(history.state,'',url+'#other-chat');
        history.replaceState(history.state,'',url);
        return location.href===url;
    })()"#
    ));
    assert!(!js(&picker, &finish));
    assert!(js(
        &picker,
        "received===0 && document.querySelector('textarea').value==='draft'"
    ));
    assert!(js(&picker, &begin));
    assert!(js(
        &picker,
        "(history.replaceState(history.state,'',location.href),true)"
    ));
    assert!(js(&picker, &finish));
    assert!(!js(&picker, &finish));
    assert!(js(
        &picker,
        "received===1 && document.querySelector('textarea').value==='draft'"
    ));
    assert!(js(&picker, &begin));
    assert!(js(&picker,"(()=>{const old=document.querySelector('textarea');old.replaceWith(old.cloneNode());return true})()"));
    assert!(!js(&picker, &finish));
    assert!(js(
        &picker,
        r#"(()=>{
        const editor=document.createElement('div');
        editor.contentEditable='true';
        editor.id='prompt-textarea';
        editor.textContent='sample draft';
        document.querySelector('textarea').replaceWith(editor);
        editor.onpaste=e=>{
            e.preventDefault();
            if(e.clipboardData.files[0]?.type==='image/png') received++;
        };
        return true;
    })()"#
    ));
    for attr in [
        "hidden",
        "inert",
        "aria-hidden",
        "aria-disabled",
        "aria-readonly",
    ] {
        assert!(js(&picker, &begin));
        assert!(js(
            &picker,
            &format!(
                "(document.getElementById('prompt-textarea').setAttribute('{attr}','true'),true)"
            )
        ));
        assert!(!js(&picker, &finish));
        assert!(js(
            &picker,
            &format!("(document.getElementById('prompt-textarea').removeAttribute('{attr}'),true)")
        ));
        assert!(!js(&picker, &finish));
    }
    assert!(js(
        &picker,
        "received===1 && document.getElementById('prompt-textarea').textContent==='sample draft'"
    ));
    eventually(
        "capture editor focusable after restoring attributes",
        || {
            js(
                &picker,
                r#"(()=>{
            const editor=document.getElementById('prompt-textarea');
            if (!editor.isContentEditable || !editor.getClientRects().length) return false;
            editor.focus();
            return document.activeElement===editor;
        })()"#,
            )
        },
    );
    assert!(js(
        &picker,
        r#"(()=>{
        const text=document.getElementById('prompt-textarea').firstChild;
        getSelection().setBaseAndExtent(text,7,text,12);
        return getSelection().toString()==='draft';
    })()"#
    ));
    assert!(js(&picker, &begin));
    assert!(js(&picker, &finish));
    assert!(js(&picker, "received===2 && getSelection().toString()==='draft' && document.getElementById('prompt-textarea').textContent==='sample draft'"));
    println!("PASS synthetic PNG paste, retained draft and selection, unavailable editor denied");
    picker
        .eval("document.getElementById('cancel').click()")
        .unwrap();
    eventually("cancel closes selection", || {
        app.get_webview_window("selection-main-999").is_none()
    });
}

fn capture_round_trip(app: &AppHandle, main: &Window) {
    main.navigate("http://tauri.localhost/offline.html".parse().unwrap())
        .unwrap();
    eventually("isolated capture destination", || {
        offline::local(&main.url().unwrap()) && js(main, "location.href==='http://tauri.localhost/offline.html' && document.readyState==='complete'")
    });
    show(main).unwrap();
    assert!(js(
        main,
        r#"(()=>{
        if(location.href!=='http://tauri.localhost/offline.html')return false;
        const input=document.createElement('textarea');
        input.id='prompt-textarea'; input.value='draft';document.body.append(input);
        window.received=0;
        input.onpaste=async e=>{
            e.preventDefault();
            received++;
            const files=e.clipboardData.files;
            if(files.length!==1 || files[0].type!=='image/png')return;
            const bitmap=await createImageBitmap(files[0]);
            const c=document.createElement('canvas');
            c.width=bitmap.width;c.height=bitmap.height;
            const ctx=c.getContext('2d');ctx.drawImage(bitmap,0,0);bitmap.close();
            const pixels=ctx.getImageData(0,0,c.width,c.height).data;
            if(c.width===80 && c.height===40)window.decoded=Array.from(pixels);
        };
        return true;
    })()"#
    ));
    if hosted_keys(main, &[0x11, 0x10, 0x53]) {
        eventually("Ctrl+Shift+S opens main picker", || {
            app.webview_windows()
                .keys()
                .any(|k| k.starts_with("selection-main-"))
        });
    } else {
        capture::start(app);
    }
    let picker = app
        .webview_windows()
        .into_values()
        .find(|w| w.label().starts_with("selection-main-"))
        .unwrap();
    eventually("production picker ready", || {
        js(&picker, "typeof choose==='function' && !!window.__TAURI__")
    });
    assert!(js(
        &picker,
        r#"(()=>{
        const frame=document.createElement('canvas');
        frame.width=120;frame.height=80;
        const ctx=frame.getContext('2d');
        ctx.fillStyle='red';ctx.fillRect(0,0,120,80);
        ctx.fillStyle='lime';ctx.fillRect(10,20,80,40);
        const stream=frame.captureStream(5);
        Object.defineProperty(navigator.mediaDevices,'getDisplayMedia',{value:async()=>stream});
        window.track=stream.getVideoTracks()[0];
        document.getElementById('choose').click();
        return true;
    })()"#
    ));
    eventually("capture stream stopped before attach", || {
        js(&picker, "track.readyState==='ended' && !attach.disabled")
    });
    // Video conversion can alter edge colors. Compare every decoded channel
    // to the captured frame before cropping, not to the pre-video canvas.
    let (tx, rx) = mpsc::channel();
    picker
        .eval_with_callback(
            "Array.from(source.getContext('2d').getImageData(10,20,80,40).data)",
            move |s| {
                let _ = tx.send(s);
            },
        )
        .unwrap();
    let expected = rx.recv_timeout(Duration::from_secs(5)).unwrap();
    let pixels: Vec<u8> = serde_json::from_str(&expected).unwrap();
    assert_eq!(pixels.len(), 80 * 40 * 4);
    assert!(pixels[(20 * 80 + 40) * 4 + 1] > 200);
    picker
        .eval(
            r#"(()=>{
        const box=canvas.getBoundingClientRect();
        anchor=[90,60];
        canvas.onpointerup({isPrimary:true,clientX:box.left+10,clientY:box.top+20});
        attach.click();
    })()"#,
        )
        .unwrap();
    eventually(
        "only selected PNG pixels reached original editor once",
        || {
            app.get_webview_window(picker.label()).is_none() &&
        js(main, "Array.isArray(window.decoded) && received===1 && document.querySelector('textarea').value==='draft'")
        },
    );
    assert!(js(main, &format!("((expected)=>decoded.length===expected.length && decoded.every((v,i)=>v===expected[i]))({expected})")));
}

// Test-only. Use the owned local settings controller, never a debugging port.
fn settings_interaction(local: &Window) {
    use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
    use windows::core::HSTRING;
    let send = |method: &'static str, params: serde_json::Value| {
        assert_eq!(local.label(), "settings");
        assert_eq!(
            local.url().unwrap().as_str(),
            "http://tauri.localhost/settings.html"
        );
        let (tx, rx) = mpsc::channel();
        local
            .with_webview(move |platform| {
                let done = CallDevToolsProtocolMethodCompletedHandler::create(Box::new(
                    move |result, _| {
                        let _ = tx.send(result);
                        Ok(())
                    },
                ));
                unsafe {
                    platform
                        .controller()
                        .CoreWebView2()
                        .unwrap()
                        .CallDevToolsProtocolMethod(
                            &HSTRING::from(method),
                            &HSTRING::from(params.to_string()),
                            &done,
                        )
                        .unwrap();
                }
            })
            .unwrap();
        rx.recv_timeout(Duration::from_secs(5)).unwrap().unwrap();
    };
    for (theme, color) in [("light", "rgb(255, 255, 255)"), ("dark", "rgb(10, 10, 10)")] {
        send(
            "Emulation.setEmulatedMedia",
            json!({"features":[{"name":"prefers-color-scheme","value":theme}]}),
        );
        for width in [520, 380] {
            send(
                "Emulation.setDeviceMetricsOverride",
                json!({"width":width,"height":480,"deviceScaleFactor":1,"mobile":false}),
            );
            eventually(&format!("settings {theme} {width}"), || {
                js(local,&format!(
                "innerWidth==={width} && document.documentElement.scrollWidth<=document.documentElement.clientWidth && getComputedStyle(document.documentElement).backgroundColor==='{color}'"
            ))
            });
        }
    }
    let press = |key: &str, code: u32, modifiers: u32| {
        for kind in ["keyDown", "keyUp"] {
            let text = if kind == "keyDown" && key == "Enter" {
                "\r"
            } else {
                ""
            };
            send(
                "Input.dispatchKeyEvent",
                json!({"type":kind,"key":key,"code":key,"windowsVirtualKeyCode":code,"modifiers":modifiers,"text":text}),
            );
        }
    };
    assert!(js(
        local,
        "(document.getElementById('shortcut').focus(),document.activeElement.id==='shortcut')"
    ));
    press("Tab", 9, 0);
    assert!(js(local, "document.activeElement.id==='record'"));
    press("Enter", 13, 0);
    assert!(js(
        local,
        "document.getElementById('record').getAttribute('aria-pressed')==='true'"
    ));
    press("Escape", 27, 0);
    assert!(js(
        local,
        "document.getElementById('record').getAttribute('aria-pressed')==='false'"
    ));
    press("Enter", 13, 0);
    press("F9", 120, 10);
    assert!(js(local,"document.activeElement.id==='apply' && document.getElementById('shortcut').value==='Ctrl+Shift+F9'"));
    press("Enter", 13, 0);
    eventually(
        "Tab, Enter, Escape, recording, Apply and settings IPC",
        || {
            js(local, "(()=>{if(window.__qaShortcut==='Ctrl+Shift+F9')return true;window.__TAURI__.core.invoke('get_settings').then(s=>window.__qaShortcut=s.shortcut);return false})()")
        },
    );
    send("Emulation.clearDeviceMetricsOverride", json!({}));
    send("Emulation.setEmulatedMedia", json!({"features":[]}));
}

fn storage_probe(window: &Window, write: bool) {
    let id =
        std::env::var("CLASSICCHAT_TEST_ID").unwrap_or_else(|_| std::process::id().to_string());
    assert!(id.bytes().all(|b| b.is_ascii_hexdigit()));
    let script = include_str!("../../tests/storage-probe.js")
        .replace("__ID__", &id)
        .replace("__WRITE__", if write { "true" } else { "false" });
    let phase = if write { "commit" } else { "read" };
    eventually(
        &format!(
            "{} persistent cookie, localStorage and IndexedDB {phase}",
            window.label()
        ),
        || js(window, &script),
    );
}

fn verify_popup_owner(opener: &Window, popup: &Window) {
    use windows::Win32::UI::WindowsAndMessaging::{GetWindow, GW_HWNDPREV, GW_OWNER};
    let owner = opener.hwnd().unwrap();
    let child = popup.hwnd().unwrap();
    eventually("auth popup visible above its opener", || {
        if !popup.is_visible().unwrap() || unsafe { GetWindow(child, GW_OWNER) }.ok() != Some(owner)
        {
            return false;
        }
        let mut current = owner;
        for _ in 0..512 {
            let Ok(above) = (unsafe { GetWindow(current, GW_HWNDPREV) }) else {
                return false;
            };
            if above == child {
                return true;
            }
            current = above;
        }
        false
    });
    println!(
        "::notice::Verified auth popup owner and stacking above {}",
        opener.label()
    );
}

fn popup_and_logout(app: &AppHandle) {
    assert!(std::env::var_os("CLASSICCHAT_TEST_ID").is_some());
    assert!(std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").is_some());
    let main = app.get_webview_window("main").unwrap();
    show(&main).unwrap();
    storage_probe(&main, false);
    let mini = chat(app, "mini").unwrap();
    show(&mini).unwrap();
    storage_probe(&mini, false);
    mini.eval("void window.open('https://auth.openai.com/','_blank')")
        .unwrap();
    eventually("sign-out fixture popup", || {
        app.get_webview_window("auth-1").is_some()
    });
    let popup = app.get_webview_window("auth-1").unwrap();
    verify_popup_owner(&mini, &popup);
    eventually("popup at authentication origin", || {
        js(
            &popup,
            "location.origin==='https://auth.openai.com' && document.readyState!=='loading'",
        )
    });
    // Simulate only the return navigation. No account, tokens or IdP login.
    popup
        .navigate("https://chatgpt.com/".parse().unwrap())
        .unwrap();
    storage_probe(&popup, false);
    display_error(&main);
    let picker = Builder::new(
        app,
        "selection-mini-998",
        WebviewUrl::App("capture.html".into()),
    )
    .title("Capture QA")
    .build()
    .unwrap();
    eventually("capture picker open before logout", || {
        js(&picker, "typeof choose==='function' && !!window.__TAURI__")
    });
    main.hide().unwrap();
    let (done, cleared) = mpsc::channel();
    end_session(app, move |_| {
        done.send(()).unwrap();
    })
    .unwrap();
    cleared.recv_timeout(Duration::from_secs(15)).unwrap();
    println!("PASS offline logout completed local cleanup before restart");
    eventually(
        "logout restores main and closes companion, authentication popup and capture picker",
        || {
            main.is_visible().unwrap()
                && !main.is_minimized().unwrap()
                && !app.webview_windows().keys().any(|label| {
                    label == "mini" || label.starts_with("auth-") || label.starts_with("selection-")
                })
        },
    );
    let fresh = chat(app, "mini").unwrap();
    let probe = include_str!("../../tests/storage-cleared.js")
        .replace("__ID__", &std::env::var("CLASSICCHAT_TEST_ID").unwrap());
    eventually(
        "reopened companion has no previous persistent cookie, localStorage or IndexedDB marker",
        || js(&fresh, &probe),
    );
    println!(
        "::notice::Windows logout cleared persistent cookie, localStorage and IndexedDB markers"
    );
}

fn exercise(app: &AppHandle) {
    let recipient = app.get_webview_window("main").unwrap();
    capture_round_trip(app, &recipient);
    synthetic_capture(app);
    recipient
        .navigate("https://chatgpt.com/".parse().unwrap())
        .unwrap();
    eventually("live chat after isolated attachment", || {
        recipient.url().unwrap().host_str() == Some("chatgpt.com")
    });
    network_failure(app);
    strict_csp(app);
    let main = app.get_webview_window("main").unwrap();
    show(&main).unwrap();
    let monitor = main.current_monitor().unwrap().unwrap();
    let area = monitor.work_area();
    let initial = main.outer_position().unwrap();
    let extent = main.outer_size().unwrap();
    let dx = initial.x - area.position.x;
    let dy = initial.y - area.position.y;
    println!("Main initial offset {dx},{dy} extent {extent:?} work area {area:?}");
    assert!((2 * dx + extent.width as i32 - area.size.width as i32).abs() <= 2);
    assert!((2 * dy + extent.height as i32 - area.size.height as i32).abs() <= 2);
    check_recall(app, &main);
    assert_eq!(main.outer_position().unwrap(), initial);
    assert!(app.get_webview_window("mini").is_none());
    assert_eq!(snapshot(app).launcher_target, "mini");
    toggle(app, "mini").unwrap();
    let mini = app.get_webview_window("mini").unwrap();
    eventually("mini visible", || mini.is_visible().unwrap());
    let main_size = main
        .outer_size()
        .unwrap()
        .to_logical::<f64>(main.scale_factor().unwrap());
    assert!(
        (main_size.width - 912.).abs() < 2. && (main_size.height - 596.).abs() < 2.,
        "{main_size:?}"
    );
    assert!(!mini.is_maximizable().unwrap());
    assert!(mini.is_always_on_top().unwrap());
    let size = mini
        .outer_size()
        .unwrap()
        .to_logical::<f64>(mini.scale_factor().unwrap());
    let display = mini.current_monitor().unwrap().unwrap();
    let work = display.work_area();
    let scale = display.scale_factor();
    let bounds = work.size.to_logical::<f64>(scale);
    let width = 440_f64.min((bounds.width * 0.5 - 12.).round().max(360.));
    let height = 572_f64.min((bounds.height - 24.).round().max(280.));
    assert!(
        (size.width - width).abs() < 2. && (size.height - height).abs() < 2.,
        "{size:?}"
    );
    let actual = mini.outer_position().unwrap();
    let left = (actual.x - work.position.x) as f64 / scale;
    let top = (actual.y - work.position.y) as f64 / scale;
    assert!((left - ((bounds.width - width) / 2.).floor().max(0.)).abs() < 2.);
    assert!((top - (bounds.height - height - 12.).floor().max(0.)).abs() < 2.);
    println!("PASS initial mini work area {bounds:?}, offset {left},{top}, size {size:?}");
    check_recall(app, &mini);
    assert_eq!(mini.outer_position().unwrap(), actual);
    let moved = tauri::PhysicalPosition::new(actual.x + 12, actual.y - 8);
    mini.set_position(moved).unwrap();
    eventually("manual companion position", || {
        mini.outer_position().unwrap() == moved
    });
    mini.hide().unwrap();
    for _ in 0..2 {
        open_companion(app).unwrap();
        eventually("explicit open restores the same companion in place", || {
            mini.is_visible().unwrap()
                && foreground_window(&mini)
                && mini.outer_position().unwrap() == moved
                && app.get_webview_window("mini").unwrap().hwnd().unwrap() == mini.hwnd().unwrap()
        });
    }
    mini.set_position(actual).unwrap();
    settings(app).unwrap();
    let local = app.get_webview_window("settings").unwrap();
    settings(app).unwrap();
    assert_eq!(
        local.hwnd().unwrap(),
        app.get_webview_window("settings").unwrap().hwnd().unwrap()
    );
    eventually("local settings IPC", || {
        js(
            &local,
            "document.getElementById('controls')?.disabled===false",
        )
    });
    if std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").is_some()
        && std::env::var_os("CLASSICCHAT_TEST_ID").is_some()
    {
        change(app, json!({"shortcutEnabled":false})).unwrap();
        settings_interaction(&local);
        change(app, json!({"shortcut":"Alt+Space"})).unwrap();
        change(app, json!({"shortcutEnabled":true}))
            .or_else(|_| {
                change(
                    app,
                    json!({"shortcut":"Ctrl+Alt+Space","shortcutEnabled":true}),
                )
            })
            .unwrap();
    }
    eventually("mini origin", || {
        js(
            &mini,
            "location.origin==='https://chatgpt.com' && document.readyState!=='loading'",
        )
    });
    mini.eval("window.__TAURI__.core.invoke('get_settings').then(()=>false,e=>{window.__qaDenied=/denied|not allowed/i.test(String(e))})").unwrap();
    eventually("remote mini denied", || {
        js(&mini, "window.__qaDenied===true")
    });
    local
        .eval("document.getElementById('alwaysOnTop').click()")
        .unwrap();
    eventually("topmost on both windows and tray", || {
        snapshot(app).always_on_top
            && main.is_always_on_top().unwrap()
            && mini.is_always_on_top().unwrap()
            && app.state::<Checks>().top.is_checked().unwrap()
    });
    local
        .eval("document.getElementById('classicMode').click()")
        .unwrap();
    storage_probe(&main, true);
    storage_probe(&mini, false);
    let styled = "!!window[Symbol.for('io.github.stack1245.classicchat.style')]";
    eventually("classic settings to main, mini and tray", || {
        app.state::<Checks>().classic.is_checked().unwrap()
            && js(&main, styled)
            && js(&mini, styled)
    });
    mini.eval("window.__qaReload=true;location.reload()")
        .unwrap();
    eventually("classic restored after reload", || {
        js(&mini, "window.__qaReload===undefined && document.readyState==='complete' && location.origin==='https://chatgpt.com'") && js(&mini,styled)
    });
    main.eval("void window.open('https://auth.openai.com/','_blank')")
        .unwrap();
    eventually("auth popup created", || {
        app.get_webview_window("auth-1").is_some()
    });
    let auth = app.get_webview_window("auth-1").unwrap();
    verify_popup_owner(&main, &auth);
    eventually("auth origin", || {
        js(
            &auth,
            "location.origin==='https://auth.openai.com' && document.readyState!=='loading'",
        )
    });
    assert!(js(&auth, &format!("!({styled})")));
    auth.eval("window.__TAURI__.core.invoke('get_settings').catch(e=>{window.__qaDenied=/denied|not allowed/i.test(String(e))})").unwrap();
    eventually("auth IPC denied", || js(&auth, "window.__qaDenied===true"));
    auth.close().unwrap();
    let occupied = "Ctrl+Alt+Shift+F10";
    let shortcuts = app.global_shortcut();
    shortcuts.register(occupied).unwrap();
    let before = serde_json::to_value(prefs::get_settings(local.clone()).unwrap()).unwrap();
    assert!(change(app, json!({"shortcut":occupied})).is_err());
    shortcuts.unregister(occupied).unwrap();
    let after = serde_json::to_value(prefs::get_settings(local.clone()).unwrap()).unwrap();
    assert_eq!(before, after);
    assert!(shortcuts.is_registered(before["activeShortcut"].as_str().unwrap()));
    println!("PASS occupied shortcut preserves active binding");
    change(app, json!({"classicMode":false,"alwaysOnTop":false})).unwrap();
    eventually("settings event and style cleanup", || {
        js(&local,"!document.getElementById('classicMode').checked && !document.getElementById('alwaysOnTop').checked") && js(&main,&format!("!({styled})")) && js(&mini,&format!("!({styled})")) && mini.is_always_on_top().unwrap() && !main.is_always_on_top().unwrap()
    });
    // The local settings window takes focus in place of the shell tray.
    for chat in [&main, &mini] {
        show(chat).unwrap();
        eventually("capture source focused", || {
            foreground_window(chat)
                && !chat.is_minimized().unwrap()
                && capture::target(app, true).is_some_and(|w| w.label() == chat.label())
        });
        if !hosted_keys(chat, &[0x11, 0xbc]) {
            show(&local).unwrap();
        }
        eventually("selection retained after losing focus", || {
            foreground_window(&local)
                && capture::target(app, true).is_some_and(|w| w.label() == chat.label())
        });
    }
    mini.hide().unwrap();
    eventually("hidden capture source never redirects to main", || {
        !mini.is_visible().unwrap() && capture::target(app, true).is_none()
    });
    show(&mini).unwrap();
    eventually("mini capture source restored", || foreground_window(&mini));
    show(&main).unwrap();
    eventually("companion visible without focus", || {
        mini.is_visible().unwrap() && !foreground_window(&mini)
    });
    let original_mini = mini.hwnd().unwrap();
    tray_click(app).unwrap();
    eventually("tray hides unfocused companion only", || {
        !mini.is_visible().unwrap() && main.is_visible().unwrap()
    });
    tray_click(app).unwrap();
    eventually("tray reopens existing companion", || {
        mini.is_visible().unwrap()
            && mini.hwnd().unwrap() == original_mini
            && main.is_visible().unwrap()
    });
    companion_menu(app, &main, &mini);
    let mut position = mini.outer_position().unwrap();
    position.x += 35;
    position.y -= 45;
    mini.set_position(position).unwrap();
    eventually("mini moved", || mini.outer_position().unwrap() == position);
    mini.hide().unwrap();
    toggle(app, "mini").unwrap();
    eventually("same-display recall preserves user position", || {
        mini.is_visible().unwrap() && mini.outer_position().unwrap() == position
    });
    change(app, json!({"launcherTarget":"main"})).unwrap();
    let bindings = companion::BINDINGS.load(Ordering::SeqCst);
    mini.close().unwrap();
    eventually("mini hidden on close", || !mini.is_visible().unwrap());
    toggle(app, "mini").unwrap();
    let reopened = app.get_webview_window("mini").unwrap();
    eventually("mini placement restored", || {
        reopened.is_visible().unwrap() && reopened.outer_position().unwrap() == position
    });
    assert!(reopened.menu().is_none());
    assert_eq!(reopened.hwnd().unwrap(), mini.hwnd().unwrap());
    assert_eq!(companion::BINDINGS.load(Ordering::SeqCst), bindings);
    reopened.destroy().unwrap();
    local.close().unwrap();
    eventually("independent close", || {
        app.get_webview_window("settings").is_none()
            && app.get_webview_window("mini").is_none()
            && app.get_webview_window("main").is_some()
    });
}

#[test]
#[ignore = "Requires an interactive Windows desktop and WebView2"]
fn native_windows() {
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if let Some(location) = info.location() {
            println!(
                "::error::Native Windows assertion at {} line {}",
                location.file(),
                location.line()
            );
        }
        previous(info);
    }));
    let mut context = tauri::generate_context!();
    let suffix =
        std::env::var("CLASSICCHAT_TEST_ID").unwrap_or_else(|_| std::process::id().to_string());
    assert!(
        !suffix.is_empty() && suffix.len() <= 32 && suffix.bytes().all(|b| b.is_ascii_hexdigit())
    );
    let id = format!("io.github.stack1245.classicchat.qa{suffix}");
    let restart = std::env::var_os("CLASSICCHAT_TEST_RESTART").is_some();
    context.config_mut().identifier = id.clone();
    let app = tauri::Builder::default()
        .any_thread()
        .on_window_event(handle_window_event)
        .invoke_handler(tauri::generate_handler![
            prefs::get_settings,
            prefs::update_settings,
            prefs::open_startup_settings,
            prefs::recording_changed,
            capture::finish_capture
        ])
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(|app, _, event| {
                    if event.state == ShortcutState::Pressed
                        && std::env::var("CLASSICCHAT_DRAFT_TEST").as_deref() == Ok("selection")
                    {
                        let app = app.clone();
                        thread::spawn(move || {
                            println!("::notice::Received Windows shortcut press");
                            launch_shortcut(&app).unwrap();
                        });
                    }
                })
                .build(),
        )
        .plugin(
            tauri_plugin_opener::Builder::new()
                .open_js_links_on_click(false)
                .build(),
        )
        .plugin(
            tauri_plugin_window_state::Builder::default()
                .with_filter(|s| matches!(s, "main" | "mini"))
                .with_state_flags(flags())
                .build(),
        )
        .build(context)
        .unwrap();
    let path = app.path().app_data_dir().unwrap();
    assert!(path.ends_with(&id) && path.exists() == restart);
    println!("QA profile {id}");
    let result = std::sync::Arc::new(AtomicBool::new(false));
    let finished = result.clone();
    let code = app.run_return(move |app, event| {
        if matches!(event, tauri::RunEvent::Ready) {
            if std::env::var("CLASSICCHAT_DRAFT_TEST").as_deref()==Ok("selection") {
                use windows::Win32::UI::Input::KeyboardAndMouse::{RegisterHotKey,UnregisterHotKey,MOD_ALT,VK_SPACE};
                let (ready,wait)=mpsc::channel();
                let (release,hold)=mpsc::channel();
                let owner=thread::spawn(move || unsafe {
                    RegisterHotKey(None,43,MOD_ALT,VK_SPACE.0.into()).unwrap();
                    ready.send(()).unwrap();
                    let _=hold.recv();
                    UnregisterHotKey(None,43).unwrap();
                });
                wait.recv().unwrap();
                app.manage(Model::load(app).unwrap());
                let cfg=serde_json::to_value(prefs::current(app)).unwrap();
                assert_eq!(cfg["shortcut"],"Alt+Space");
                assert!(cfg["activeShortcut"].is_null());
                assert!(cfg["error"].as_str().unwrap().contains("Alt+Space"));
                release.send(()).unwrap();
                owner.join().unwrap();
            } else {
                app.manage(Model::load(app).unwrap());
            }
            tray(app).unwrap();
            chat(app, "main").unwrap();
            let a = app.clone();
            let flag = finished.clone();
            thread::spawn(move || {
                let b = a.clone();
                let ok = thread::spawn(move || {
                    if std::env::var("CLASSICCHAT_DRAFT_TEST").as_deref()==Ok("selection"){
                        let cfg=serde_json::to_value(prefs::change(&b,json!({"shortcut":"Alt+Space"})).unwrap()).unwrap();
                        assert_eq!(cfg["activeShortcut"],"Alt+Space");
                        assert!(cfg["error"].is_null());
                        println!("Shortcut conflict cleared and configured key restored");
                        local_selection(&b);
                        record_launcher(&b);
                        reload_cache(&b);
                    } else if std::env::var("CLASSICCHAT_DRAFT_TEST").as_deref()==Ok("1"){
                        live_draft(&b);
                    } else if std::env::var_os("CLASSICCHAT_CHECK_BROWSER").is_some() {
                        external_link(&b);
                    } else if std::env::var("CLASSICCHAT_TEST_RESTART").as_deref()==Ok("logout"){
                        popup_and_logout(&b);
                    } else if std::env::var("CLASSICCHAT_TEST_RESTART").as_deref()==Ok("legacy"){
                        settings(&b).unwrap();
                        let local=b.get_webview_window("settings").unwrap();
                        let cfg=serde_json::to_value(prefs::get_settings(local.clone()).unwrap()).unwrap();
                        for (field,value) in json!({"version":1,"shortcut":"Ctrl+Alt+F10","shortcutEnabled":false,"classicMode":true,"alwaysOnTop":true,"launcherTarget":"main","closeToTray":false,"startHidden":true,"activeShortcut":null}).as_object().unwrap(){
                            assert_eq!(&cfg[field],value,"{field}");
                        }
                        assert!(b.get_webview_window("main").unwrap().is_always_on_top().unwrap());
                        assert!(b.state::<Checks>().top.is_checked().unwrap() && b.state::<Checks>().classic.is_checked().unwrap());
                        eventually("legacy settings shown",||js(&local,"document.getElementById('launcherTarget')?.value==='main' && document.getElementById('startHidden').checked && !document.getElementById('controls').disabled"));
                    } else if std::env::var("CLASSICCHAT_TEST_RESTART").as_deref() == Ok("offscreen") {
                        assert_eq!(snapshot(&b).launcher_target, "main");
                        toggle(&b, "mini").unwrap();
                        for label in ["main", "mini"] {
                            let w = b.get_webview_window(label).unwrap();
                            let accessible = || {
                                let pos = w.outer_position().unwrap();
                                let size = w.outer_size().unwrap();
                                w.available_monitors().unwrap().iter().any(|monitor| {
                                    let area = monitor.work_area();
                                    let center = pos.x + size.width as i32 / 2;
                                    center >= area.position.x
                                        && center < area.position.x + area.size.width as i32
                                        && pos.y >= area.position.y - 10
                                        && pos.y + 32 < area.position.y + area.size.height as i32
                                })
                            };
                            eventually(&format!("removed monitor recovery {label}"), accessible);
                            w.hide().unwrap();
                            let edge = w.available_monitors().unwrap().iter().map(|m| {
                                m.position().x + m.size().width as i32
                            }).max().unwrap();
                            let y = w.outer_position().unwrap().y;
                            w.set_position(tauri::PhysicalPosition::new(edge - 1, y)).unwrap();
                            eventually("hidden window left on removed display", || !accessible());
                            show(&w).unwrap();
                            eventually(&format!("recalled window recovered {label}"), || {
                                w.is_visible().unwrap() && accessible()
                            });
                        }
                    } else if restart {
                        let state: serde_json::Value = serde_json::from_slice(
                            &std::fs::read(
                                b.path()
                                    .app_config_dir()
                                    .unwrap()
                                    .join(".window-state.json"),
                            )
                            .unwrap(),
                        )
                        .unwrap();
                        toggle(&b, "mini").unwrap();
                        for label in ["main", "mini"] {
                            let w = b.get_webview_window(label).unwrap();
                            storage_probe(&w, false);
                            let saved = &state[label];
                            eventually(&format!("restart placement {label}"), || {
                                let pos = w.outer_position().unwrap();
                                let size = w.inner_size().unwrap();
                                saved["x"] == pos.x
                                    && saved["y"] == pos.y
                                    && saved["width"] == size.width
                                    && saved["height"] == size.height
                            });
                        }
                    } else {
                        exercise(&b)
                    }
                })
                .join()
                .is_ok();
                flag.store(ok, Ordering::SeqCst);
                a.exit(i32::from(!ok));
            });
        }
    });
    assert_eq!(code, 0);
    assert!(result.load(Ordering::SeqCst));
}

fn external_link(app: &AppHandle) {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    assert_eq!(
        std::env::var("RUNNER_ENVIRONMENT").as_deref(),
        Ok("github-hosted")
    );
    let w = app.get_webview_window("main").unwrap();
    eventually("main loaded", || {
        js(
            &w,
            "location.origin==='https://chatgpt.com' && document.readyState!=='loading'",
        )
    });
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let route = format!("/check-{}", std::process::id());
    let url = format!("http://{}{route}", listener.local_addr().unwrap());
    let deadline = Instant::now() + Duration::from_secs(40);
    w.eval(format!(
        "window.__qaBefore=performance.timeOrigin;location.assign('{url}')"
    ))
    .unwrap();
    loop {
        assert!(Instant::now() < deadline, "No external browser request");
        if let Ok((mut conn, _)) = listener.accept() {
            conn.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
            let mut data = [0u8; 1024];
            let Ok(n) = conn.read(&mut data) else {
                continue;
            };
            let requested = data[..n].starts_with(format!("GET {route} HTTP/").as_bytes());
            let _=conn.write_all(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK");
            if requested {
                break;
            }
        }
        thread::sleep(Duration::from_millis(100));
    }
    thread::sleep(Duration::from_secs(1));
    assert!(js(
        &w,
        "location.origin==='https://chatgpt.com' && window.__qaBefore===performance.timeOrigin"
    ));
    assert_eq!(app.webview_windows().len(), 1);
    println!("PASS loopback URL reached outside the unchanged main WebView");
}

fn strict_csp(app: &AppHandle) {
    use std::io::{Read, Write};
    use std::net::TcpListener;
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let origin = format!("http://{}", listener.local_addr().unwrap());
    let fixture = thread::spawn(move || {
        let mut stream = loop {
            let (mut stream, _) = listener.accept().unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(5)))
                .unwrap();
            // WebView2 may close or leave a speculative connection idle while using another socket.
            let mut prefix = [0; 6];
            match stream.read_exact(&mut prefix) {
                Ok(()) => {
                    assert_eq!(&prefix, b"GET / ");
                    let mut headers = Vec::new();
                    while !headers.ends_with(b"\r\n\r\n") {
                        assert!(headers.len() < 32768);
                        let mut byte = [0];
                        stream.read_exact(&mut byte).unwrap();
                        headers.push(byte[0]);
                    }
                    break stream;
                }
                Err(e)
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::UnexpectedEof
                            | std::io::ErrorKind::ConnectionReset
                            | std::io::ErrorKind::TimedOut
                            | std::io::ErrorKind::WouldBlock
                    ) =>
                {
                    continue
                }
                Err(e) => panic!("fixture request failed: {e}"),
            }
        };
        let page = include_str!("../../tests/strict.html");
        write!(stream,"HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",page.len(),page).unwrap();
    });
    let view = Builder::new(
        app,
        "offline-test",
        WebviewUrl::External(origin.parse().unwrap()),
    )
    .visible(false)
    .build()
    .unwrap();
    eventually("strict CSP fixture", || {
        js(
            &view,
            "document.title==='Classic Mode restriction test' && document.readyState==='complete'",
        )
    });
    fixture.join().unwrap();
    for enabled in [false, true, true, false, true, false] {
        let source = style(enabled).replace(&format!("https://{}", HOSTS[0]), &origin);
        let check = include_str!("../../tests/strict-check.js")
            .replace("__EXPECTED__", &enabled.to_string());
        assert!(
            js(&view, &format!("{source}\n{check}")),
            "strict CSP state {enabled}"
        );
    }
    view.close().unwrap();
    println!("PASS WebView2 strict CSP fallback, protected content and cleanup");
}
