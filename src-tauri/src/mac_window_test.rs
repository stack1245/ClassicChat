use super::*;
use std::{thread, time::Duration};

static STAGE: std::sync::Mutex<&str> = std::sync::Mutex::new("initialization");

fn stage(name: &'static str) {
    *STAGE.lock().unwrap() = name;
}

pub fn isolated(mut context: tauri::Context<tauri::Wry>) -> tauri::Context<tauri::Wry> {
    assert_eq!(
        std::env::var("RUNNER_ENVIRONMENT").as_deref(),
        Ok("github-hosted")
    );
    let pass = std::env::var("WINDOW_PASS").unwrap();
    if matches!(pass.as_str(), "first" | "restart" | "offscreen") {
        thread::spawn(move || {
            thread::sleep(Duration::from_secs(45));
            let location = *STAGE.lock().unwrap();
            eprintln!("::error::Mac window check stalled during {pass} at {location}");
            std::process::exit(1);
        });
    }
    let previous = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        if let Some(location) = info.location() {
            println!(
                "::error::Native Mac assertion at {} line {}",
                location.file(),
                location.line()
            );
        }
        previous(info);
    }));
    context.config_mut().identifier.push_str(".windowqa");
    let run = std::env::var("WINDOW_RUN").unwrap().parse::<u32>().unwrap();
    context.config_mut().identifier.push_str(&run.to_string());
    context
}

fn wait(label: &str, condition: impl Fn() -> bool) {
    wait_attempts(label, 80, condition)
}

fn wait_attempts(label: &str, attempts: usize, condition: impl Fn() -> bool) {
    for _ in 0..attempts {
        if condition() {
            println!("PASS {label}");
            return;
        }
        thread::sleep(Duration::from_millis(100));
    }
    println!("::error::Native Mac timeout at {label}");
    panic!("Timeout: {label}");
}

fn js(window: &Window, script: &str) -> bool {
    let (tx, rx) = std::sync::mpsc::channel();
    window
        .eval_with_callback(script, move |value| {
            let _ = tx.send(value);
        })
        .unwrap();
    match rx.recv_timeout(Duration::from_secs(5)) {
        Ok(value) => value == "true",
        Err(error) => {
            eprintln!(
                "::warning::WebKit callback on {} failed ({error})",
                window.label()
            );
            false
        }
    }
}

fn retry_offline_once(window: &Window, retried: &mut bool) {
    if !*retried
        && window.url().is_ok_and(|url| offline::local(&url))
        && js(
            window,
            r#"(()=>{
                const retry=document.querySelector('a[href="https://chatgpt.com/"]');
                if (location.protocol==='https:' || !retry || retry.textContent!=='Try again') return false;
                setTimeout(()=>retry.click(),100);
                return true;
            })()"#,
        )
    {
        *retried = true;
        println!("::notice::Clicked Try again once on {}", window.label());
    }
}

fn storage(window: &Window, write: bool) {
    let id = std::env::var("GITHUB_RUN_ID")
        .unwrap()
        .parse::<u64>()
        .unwrap();
    let script = include_str!("../../tests/storage-probe.js")
        .replace("__ID__", &id.to_string())
        .replace("__WRITE__", if write { "true" } else { "false" });
    let deadline = std::time::Instant::now() + Duration::from_secs(45);
    let mut retried = false;
    while !js(
        window,
        "location.origin==='https://chatgpt.com' && document.readyState!=='loading'",
    ) {
        retry_offline_once(window, &mut retried);
        if std::time::Instant::now() >= deadline {
            let state = match window.url() {
                Ok(url) if offline::local(&url) => "offline",
                Ok(url) if url.origin().ascii_serialization() == "https://chatgpt.com" => "loading",
                Ok(_) => "other origin",
                Err(_) => "unavailable",
            };
            println!(
                "::error::Storage page unavailable window={} write={write} state={state}",
                window.label()
            );
            panic!("Storage origin unavailable");
        }
        thread::sleep(Duration::from_millis(100));
    }
    wait(
        &format!(
            "{} persistent cookie, localStorage and IndexedDB write={write}",
            window.label()
        ),
        || js(window, &script),
    );
}

// WKWebView uses the opener's content controller. If a popup promise remains
// pending, match only Tauri's missing-callback diagnostic for this probe.
// Never treat silence or a success callback as an access denial.
fn denied(window: &Window, origin: &str, opener: Option<&Window>) -> bool {
    if let Some(parent) = opener {
        assert!(js(
            parent,
            r#"(()=>{
            const warn=console.warn;
            const ids=new Set();
            window.__qaMissed=ids;
            window.__qaRestore=()=>{console.warn=warn; delete window.__qaMissed; delete window.__qaRestore;};
            console.warn=function(...args){
                const match=typeof args[0]==='string' && /^\[TAURI\] Couldn't find callback id (\d+)\./.exec(args[0]);
                if(match) ids.add(Number(match[1]));
                return warn.apply(this,args);
            };
            return true;
        })()"#
        ));
    }
    let script = r#"(()=>{
        if (location.origin !== '__ORIGIN__' || document.readyState !== 'complete') return 'loading';
        if (window.__qaProbe) return window.__qaProbe;
        const api=window.__TAURI_INTERNALS__;
        if(!api?.invoke) return 'no-invoke';
        const before=new Set(api.callbacks.keys());
        window.__qaProbe='pending';
        api.invoke('get_settings').then(
            ()=>window.__qaProbe='allowed',
            e=>window.__qaProbe=/denied|not allowed/i.test(String(e))?'denied':'other-error');
        // Tauri 2.13.1 scripts/core.js registers success first and error second.
        const pair=[...api.callbacks.keys()].filter(id=>!before.has(id));
        if(pair.length===2) window.__qaProbe=pair;
        return window.__qaProbe;
    })()"#.replace("__ORIGIN__", origin);
    let mut rejected = false;
    for _ in 0..60 {
        let (tx, rx) = std::sync::mpsc::channel();
        window
            .eval_with_callback(&script, move |value| {
                let _ = tx.send(value);
            })
            .unwrap();
        let value = rx.recv_timeout(Duration::from_secs(1)).unwrap_or_default();
        match value.as_str() {
            "\"denied\"" => {
                rejected = true;
                break;
            }
            "\"allowed\"" | "\"other-error\"" => break,
            _ => {}
        }
        if let (Some(parent), Ok([success, error])) =
            (opener, serde_json::from_str::<[u32; 2]>(&value))
        {
            if success != error
                && js(
                    parent,
                    &format!(
                        "window.__qaMissed?.has({error}) && !window.__qaMissed.has({success})"
                    ),
                )
            {
                println!(
                    "PASS popup error callback reached opener for {origin}, popup promise pending"
                );
                rejected = true;
                break;
            }
        }
        thread::sleep(Duration::from_millis(150));
    }
    if let Some(parent) = opener {
        parent.eval("window.__qaRestore?.()").unwrap();
    }
    println!("{} {origin} rejection confirmed={rejected}", window.label());
    rejected
}

fn check_storage(app: &AppHandle, write: bool) {
    let main = app.get_webview_window("main").unwrap();
    storage(&main, write);
    assert!(denied(&main, "https://chatgpt.com", None));
    tray_click(app).unwrap();
    let mini = app.get_webview_window("mini").unwrap();
    storage(&mini, false);
    assert!(denied(&mini, "https://chatgpt.com", None));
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
    wait_attempts("authentication origin", 300, || {
        js(
            &popup,
            "location.origin==='https://auth.openai.com' && document.readyState!=='loading'",
        )
    });
    let auth_denied = denied(&popup, "https://auth.openai.com", Some(&main));
    // Only reproduce the return navigation; this does not perform authentication.
    popup
        .navigate("https://chatgpt.com/".parse().unwrap())
        .unwrap();
    storage(&popup, false);
    let return_denied = denied(&popup, "https://chatgpt.com", Some(&main));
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
    assert!(auth_denied, "Missing auth origin popup denial");
    assert!(return_denied, "Missing return origin popup denial");
    let fresh = chat(app, "mini").unwrap();
    let probe = include_str!("../../tests/storage-cleared.js").replace(
        "__ID__",
        &std::env::var("GITHUB_RUN_ID")
            .unwrap()
            .parse::<u64>()
            .unwrap()
            .to_string(),
    );
    wait_attempts(
        "logout clears shared persistent cookie, localStorage and IndexedDB markers",
        450,
        || js(&fresh, &probe),
    );
    println!("::notice::Mac logout cleared persistent cookie, localStorage and IndexedDB markers");
}

fn check_settings(app: &AppHandle, restart: bool) {
    let main = app.get_webview_window("main").unwrap();
    assert_eq!(main.is_visible().unwrap(), !restart);
    settings(app).unwrap();
    let panel = app.get_webview_window("settings").unwrap();
    wait("local settings loaded", || {
        js(&panel,
        "document.getElementById('controls')?.disabled===false && document.getElementById('startupApps').hidden")
    });
    let shortcuts = app.global_shortcut();
    if !restart {
        for (theme, color) in [
            (tauri::Theme::Light, "rgb(255, 255, 255)"),
            (tauri::Theme::Dark, "rgb(10, 10, 10)"),
        ] {
            app.set_theme(Some(theme));
            for width in [520, 380] {
                panel
                    .set_size(tauri::LogicalSize::new(width as f64, 480.))
                    .unwrap();
                wait(&format!("settings {theme:?} {width}"), || {
                    js(
                        &panel,
                        &format!(
                            r#"
                    innerWidth==={width} &&
                    getComputedStyle(document.documentElement).backgroundColor==='{color}' &&
                    document.documentElement.scrollWidth<=document.documentElement.clientWidth &&
                    [...document.querySelectorAll('input, select, button')].filter(e=>!e.hidden).every(e=>{{
                        const r=e.getBoundingClientRect();
                        return r.width>0 && r.left>=0 && r.right<=innerWidth;
                    }})"#
                        ),
                    )
                });
            }
        }
        app.set_theme(None);
        assert!(js(
            &panel,
            "document.getElementById('shortcut').value==='Option+Space'"
        ));
        let occupied = "Ctrl+Alt+Shift+F10";
        shortcuts.register(occupied).unwrap();
        let before =
            std::fs::read(app.path().app_data_dir().unwrap().join("settings.json")).unwrap();
        assert!(js(
            &panel,
            r#"(()=>{
            const input=document.getElementById('shortcut');
            input.value='Control+Option+Shift+F10';
            input.dispatchEvent(new Event('input'));
            document.getElementById('apply').click();
            return true;
        })()"#
        ));
        wait("shortcut conflict preserves active Option+Space", || {
            js(&panel,
            "document.getElementById('shortcut').getAttribute('aria-invalid')==='true' && document.getElementById('status').textContent==='Active shortcut: Option+Space'")
        });
        assert!(shortcuts.is_registered("Alt+Space"));
        assert_eq!(
            before,
            std::fs::read(app.path().app_data_dir().unwrap().join("settings.json")).unwrap()
        );
        shortcuts.unregister(occupied).unwrap();
        assert!(js(
            &panel,
            r#"(()=>{
            const id=s=>document.getElementById(s);
            id('record').click();
            id('record').dispatchEvent(new KeyboardEvent('keydown',{
                code:'KeyJ',key:'j',altKey:true,metaKey:true,cancelable:true,bubbles:true
            }));
            if(id('shortcut').value!=='Option+Command+J') return false;
            id('apply').click();
            id('launcherTarget').value='main';
            id('launcherTarget').dispatchEvent(new Event('change'));
            for(const name of ['classicMode','alwaysOnTop','startHidden']) id(name).click();
            return true;
        })()"#
        ));
    }
    wait(
        "saved shortcut, target and switches agree with native state",
        || {
            let p = snapshot(app);
            p.start_hidden
                && p.always_on_top
                && p.classic_mode
                && p.launcher_target == "main"
                && main.is_always_on_top().unwrap()
                && app.state::<Checks>().top.is_checked().unwrap()
                && app.state::<Checks>().classic.is_checked().unwrap()
                && shortcuts.is_registered("Alt+Super+J")
                && !shortcuts.is_registered("Alt+Space")
                && js(
                    &panel,
                    r#"(()=>{
                const id=s=>document.getElementById(s);
                return id('status').textContent==='Active shortcut: Option+Command+J'
                    && id('shortcut').value==='Option+Command+J' && id('launcherTarget').value==='main'
                    && ['classicMode','alwaysOnTop','startHidden'].every(name=>id(name).checked)
                    && !id('error').textContent;
            })()"#,
                )
        },
    );
    if restart {
        toggle(app, &snapshot(app).launcher_target).unwrap();
        wait("saved target restores main only", || {
            main.is_visible().unwrap() && app.get_webview_window("mini").is_none()
        });
    }
}

fn check_login(app: &AppHandle) {
    let provider = std::env::var("LOGIN_PROVIDER").unwrap_or_default();
    let origins = match provider.as_str() {
        "Google" => &["https://accounts.google.com"][..],
        "Apple" => &["https://appleid.apple.com", "https://account.apple.com"][..],
        "" => &[][..],
        _ => panic!("Unknown provider"),
    };
    for label in ["main", "mini"] {
        if !provider.is_empty() && std::env::var("LOGIN_WINDOW").unwrap() != label {
            continue;
        }
        if label == "mini" {
            tray_click(app).unwrap();
        }
        let window = app.get_webview_window(label).unwrap();
        let mut clicked = false;
        let mut verified = false;
        let mut retried = false;
        let deadline = std::time::Instant::now() + Duration::from_secs(45);
        while std::time::Instant::now() < deadline {
            retry_offline_once(&window, &mut retried);
            thread::sleep(Duration::from_millis(250));
            if !clicked {
                clicked = js(
                    &window,
                    r#"(() => {
                    if (location.origin !== 'https://chatgpt.com' || document.readyState !== 'complete') return false;
                    const buttons = [...document.querySelectorAll('button,a,[role=button]')].filter(b => b.getClientRects().length && !b.disabled && !b.closest('[inert],[aria-disabled=true]'));
                    const reject = buttons.find(b => /^(Reject non-essential|Reject non-essential cookies|Reject all)$/i.test(b.innerText.trim()));
                    if (reject) { reject.click(); return false; }
                    const login = buttons.find(b => {
                        if (!/^log in$/i.test((b.getAttribute('aria-label') || b.innerText).trim())) return false;
                        const r = b.getBoundingClientRect();
                        return r.width > 0 && r.height > 0 &&
                            b.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2));
                    });
                    if (!login) { window.__loginCandidate = null; return false; }
                    // A rerender may replace a button at the same clickable position.
                    const rect = login.getBoundingClientRect();
                    const target = [rect.x,rect.y,rect.width,rect.height].map(Math.round).join(',');
                    if (window.__loginCandidate !== target) {
                        window.__loginCandidate = target;
                        window.__loginSince = performance.now();
                        return false;
                    }
                    if (performance.now()-window.__loginSince < 3000) return false;
                    login.click();
                    return true;
                })()"#,
                );
                if clicked {
                    println!("PASS {label} invoked Log in");
                    break;
                }
            }
        }
        if !clicked {
            let challenge = js(
                &window,
                "/Just a moment|Access denied|Attention Required/i.test(document.title)",
            );
            let ready = js(
                &window,
                "location.origin==='https://chatgpt.com' && document.readyState==='complete'",
            );
            let present = js(
                &window,
                r#"[...document.querySelectorAll('button,a,[role=button]')].some(b=>/^log in$/i.test((b.getAttribute('aria-label')||b.innerText).trim()))"#,
            );
            let clickable = js(&window, "!!window.__loginCandidate");
            println!("::error::Login entry unavailable window={label} provider={provider} ready={ready} challenge={challenge} present={present} clickable={clickable}");
            panic!("Login entry unavailable");
        }
        for attempt in 0..100 {
            thread::sleep(Duration::from_millis(250));
            if (50..=52).contains(&attempt) {
                let target = ["Google", "Apple", "email"][attempt - 50];
                let script = r#"(() => {
                    if(location.origin!=='https://chatgpt.com') return false;
                    const target = '__TARGET__';
                    const item = [...document.querySelectorAll('button,a,[role=button],input[type=email]')]
                        .find(b=>b.getClientRects().length && (target==='email' ? b.type==='email' :
                            (b.innerText+' '+b.getAttribute('aria-label')).includes(target)));
                    if(!item) return false;
                    item.scrollIntoView({block:'center',behavior:'instant'});
                    const r = item.getBoundingClientRect();
                    return !item.disabled && r.top>=0 && r.bottom<=innerHeight &&
                        r.left>=0 && r.right<=innerWidth &&
                        item.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2));
                })()"#.replace("__TARGET__", target);
                println!(
                    "Scroll probe {label} {target} reachable={}",
                    js(&window, &script)
                );
            } else if js(
                &window,
                r#"(() => {
                if (location.origin !== 'https://chatgpt.com') return false;
                function visible(el) {
                    const r = el.getBoundingClientRect();
                    return !el.disabled && r.width > 0 && r.height > 0 &&
                        r.left >= 0 && r.top >= 0 && r.bottom <= innerHeight && r.right <= innerWidth &&
                        el.contains(document.elementFromPoint(r.left+r.width/2, r.top+r.height/2));
                }
                const buttons = [...document.querySelectorAll('button,a,[role=button]')];
                const controls = [[...document.querySelectorAll('input[type=email],input[autocomplete=email]')],
                    ...['Google','Apple'].map(provider => buttons.filter(b =>
                        [b.innerText,b.getAttribute('aria-label')].filter(Boolean).some(text =>
                            [provider,'Continue with '+provider,'Sign in with '+provider,'Log in with '+provider]
                                .includes(text.trim().replace(/\s+/g,' ')))))];
                if (!controls.every(group=>group.some(visible))) {
                    delete window.__providerReady;
                    return false;
                }
                const provider = '@provider@';
                if (provider) {
                    const choice = controls[provider==='Google'?1:2].find(visible);
                    if (choice.closest('[inert],[aria-disabled=true],[aria-busy=true]')) {
                        delete window.__providerReady;
                        return false;
                    }
                    // Wait for the dialog to settle before the single provider click.
                    const r = choice.getBoundingClientRect();
                    const pos = [r.x,r.y,r.width,r.height].map(Math.round).join(',');
                    if (window.__providerReady?.pos !== pos) {
                        window.__providerReady = {pos, since:performance.now()};
                        return false;
                    }
                    if (performance.now()-window.__providerReady.since < 1000) return false;
                    choice.click();
                }
                return true;
            })()"#.replace("@provider@", &provider).as_str(),
            ) {
                println!("PASS {label} visible email, Google and Apple login controls");
                if !provider.is_empty() {
                    let mut reached = false;
                    let mut found = false;
                    let deadline = std::time::Instant::now() + Duration::from_secs(45);
                    while std::time::Instant::now() < deadline {
                        found = app.webview_windows().values().any(|view| {
                            if !view.is_visible().unwrap_or(false)
                                || !view.url().is_ok_and(|url| origins.contains(&url.origin().ascii_serialization().as_str())) {
                                return false;
                            }
                            reached = true;
                            js(view, &format!(r#"(() => {{
                                    if (!{origins:?}.includes(location.origin)) return false;
                                    return [...document.querySelectorAll('input[type=email],input[autocomplete=username],input#account_name_text_field')].some(el => {{
                                        const r = el.getBoundingClientRect();
                                        return !el.disabled && !el.readOnly && r.width>0 && r.height>0 &&
                                            document.elementFromPoint(r.left+r.width/2,r.top+r.height/2) === el;
                                    }});
                                }})()"#))
                        });
                        if found { break; }
                        thread::sleep(Duration::from_millis(100));
                    }
                    if !found {
                        for view in app.webview_windows().values() {
                            let stage = match view.url() {
                                Ok(url) if offline::local(&url) => "offline",
                                Ok(url) if url.host_str() == Some("chatgpt.com") => "chat",
                                Ok(url) if url.host_str() == Some("auth.openai.com") => "auth",
                                Ok(url) if origins.contains(&url.origin().ascii_serialization().as_str()) => "provider",
                                _ => "other",
                            };
                            println!("::notice::Login stage {stage} visible={}", view.is_visible().unwrap_or(false));
                            if stage == "auth" {
                                let ready = js(view, "document.readyState==='complete'");
                                let challenge = js(view, "/Just a moment|Access denied|Attention Required/i.test(document.title)");
                                let form = js(view, "!!document.querySelector('input[type=email],input[autocomplete=username]')");
                                println!("::notice::Auth page ready={ready} challenge={challenge} accountForm={form}");
                            }
                        }
                        println!("::error::Account input unavailable window={label} provider={provider} reachedOrigin={reached}");
                        panic!("Provider account input unavailable");
                    }
                    println!("PASS {label} {provider} account input");
                }
                verified = true;
                break;
            }
        }
        if !verified {
            let ready = js(
                &window,
                "location.origin==='https://chatgpt.com' && document.readyState==='complete'",
            );
            let email = js(
                &window,
                "!!document.querySelector('input[type=email],input[autocomplete=email]')",
            );
            let google = js(
                &window,
                "document.body.innerText.includes('Continue with Google')",
            );
            let apple = js(
                &window,
                "document.body.innerText.includes('Continue with Apple')",
            );
            println!("::error::Login form unavailable window={label} provider={provider} ready={ready} email={email} google={google} apple={apple}");
            panic!("Login form missing or clipped");
        }
    }
}

fn check(app: &AppHandle) {
    if std::env::var_os("LOGIN_PROVIDER").is_some() {
        assert!(matches!(
            std::env::var("LOGIN_WINDOW").as_deref(),
            Ok("main" | "mini")
        ));
        assert!(!std::env::var("LOGIN_PROVIDER").unwrap().is_empty());
    }
    match std::env::var("WINDOW_PASS").unwrap().as_str() {
        "corrupt" => {
            let folder = app.path().app_data_dir().unwrap();
            assert_eq!(
                std::fs::read(folder.join("settings.json.bak")).unwrap(),
                b"older backup"
            );
            assert_eq!(
                std::fs::read(folder.join("settings.json.1.bak")).unwrap(),
                b"{invalid"
            );
            assert_eq!(snapshot(app).launcher_target, "mini");
            assert!(app.global_shortcut().is_registered("Alt+Space"));
            settings(app).unwrap();
            let panel = app.get_webview_window("settings").unwrap();
            wait(
                "damaged settings preserved alongside earlier backup, defaults loaded",
                || {
                    js(&panel,
                "document.getElementById('controls')?.disabled===false && document.getElementById('launcherTarget').value==='mini' && document.getElementById('status').textContent==='Active shortcut: Option+Space'")
                },
            );
            return;
        }
        "configure" => return check_settings(app, false),
        "configured" => return check_settings(app, true),
        "login" => return check_login(app),
        "seed" => return check_storage(app, true),
        "read" => return check_storage(app, false),
        _ => {}
    }
    let main = app.get_webview_window("main").unwrap();
    stage("main visible");
    wait("main visible", || main.is_visible().unwrap());
    assert_eq!(snapshot(app).launcher_target, "mini");
    assert!(app.global_shortcut().is_registered("Alt+Space"));
    println!("PASS Option+Space registered");
    stage("companion toggle");
    tray_click(app).unwrap();
    let w = app.get_webview_window("mini").unwrap();
    stage("companion geometry");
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
        "::notice::work area {area:?} scale {scale} actual {:?} expected {expected:?} {size:?}",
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
        stage("resize and move");
        let inner = w.inner_size().unwrap();
        w.set_size(tauri::PhysicalSize::new(
            resized.width - (size.width - inner.width),
            resized.height - (size.height - inner.height),
        ))
        .unwrap();
        w.set_position(custom).unwrap();
        wait("manual move and resize", || frame() == (custom, resized));
    }
    stage("companion toggle");
    tray_click(app).unwrap();
    wait("mini hidden independently", || {
        !w.is_visible().unwrap() && main.is_visible().unwrap()
    });
    stage("companion toggle");
    tray_click(app).unwrap();
    wait("same mini frame recalled", || {
        w.is_visible().unwrap() && frame() == (custom, resized)
    });
    stage("persist window state");
    // The plugin locks its state map while querying AppKit. A worker waiting
    // for those queries can deadlock with a pending move event on the UI thread.
    let (tx, rx) = std::sync::mpsc::channel();
    let owner = app.clone();
    app.run_on_main_thread(move || {
        let _ = tx.send(owner.save_window_state(flags()).map_err(|e| e.to_string()));
    })
    .unwrap();
    rx.recv_timeout(std::time::Duration::from_secs(10))
        .expect("UI thread did not finish saving window state")
        .expect("window state save failed");
}

pub fn start(app: AppHandle) {
    stage("event loop ready");
    thread::spawn(move || {
        let owner = app.clone();
        let ok = thread::spawn(move || check(&owner)).join().is_ok();
        stage("application exit");
        app.exit(i32::from(!ok));
    });
}
