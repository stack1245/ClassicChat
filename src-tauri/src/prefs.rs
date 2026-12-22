use super::*;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{fs, sync::Mutex};
use std::{io::Write, path::Path};
use tauri::Emitter;
use tauri_plugin_global_shortcut::Shortcut;

const FILE: &str = "settings.json";
const DEFAULT: &str = r#"{"version":1,"shortcut":"Alt+Space","shortcutEnabled":true,"classicMode":false,"alwaysOnTop":false,"launcherTarget":"mini","closeToTray":true,"startHidden":false}"#;
const FALLBACK: [&str; 2] = ["Ctrl+Alt+Space", "Alt+Shift+Space"];
#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Prefs {
    version: u8,
    shortcut: String,
    shortcut_enabled: bool,
    pub classic_mode: bool,
    pub always_on_top: bool,
    pub launcher_target: String,
    pub close_to_tray: bool,
    pub start_hidden: bool,
}
fn parse(v: Value) -> Result<Prefs, String> {
    let p: Prefs = serde_json::from_value(v).map_err(|e| e.to_string())?;
    validate(p)
}
fn validate(p: Prefs) -> Result<Prefs, String> {
    if p.version != 1 || !matches!(p.launcher_target.as_str(), "main" | "mini") {
        return Err("Invalid settings.".into());
    }
    key(&p.shortcut)?;
    Ok(p)
}
fn key(s: &str) -> Result<Shortcut, String> {
    if s.len() > 128 || s.chars().any(char::is_control) {
        return Err("Invalid shortcut.".into());
    }
    let k: Shortcut = s.parse().map_err(|_| "Invalid shortcut.")?;
    if k.mods.is_empty() || k.mods.bits().count_ones() as usize != s.matches('+').count() {
        return Err("Use a shortcut with distinct modifiers.".into());
    }
    Ok(k)
}
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct State {
    #[serde(flatten)]
    prefs: Prefs,
    active_shortcut: Option<String>,
    error: Option<String>,
    app_version: String,
    windows_startup: bool,
    mac_key_names: bool,
}
pub struct Model(Mutex<State>);
fn register_first(
    p: &Prefs,
    mut register: impl FnMut(&str) -> Result<(), String>,
) -> (Option<String>, Option<String>) {
    let mut errors = vec![];
    if p.shortcut_enabled {
        let mut seen = Vec::new();
        for s in std::iter::once(p.shortcut.as_str()).chain(FALLBACK) {
            if let Ok(k) = key(s) {
                if seen.contains(&k) {
                    continue;
                }
                seen.push(k);
            }
            match register(s) {
                Ok(()) => {
                    return (
                        Some(s.into()),
                        (!errors.is_empty()).then(|| errors.join(" ")),
                    )
                }
                Err(e) => errors.push(format!("{s}: {e}")),
            }
        }
    }
    (None, (!errors.is_empty()).then(|| errors.join(" ")))
}
impl Model {
    pub fn load(app: &AppHandle) -> Result<Self, Box<dyn std::error::Error>> {
        let path = app.path().app_data_dir()?.join(FILE);
        let prefs = read_settings(&path)?;
        let (active_shortcut, error) = register_first(&prefs, |s| {
            app.global_shortcut()
                .register(key(s)?)
                .map_err(|e| e.to_string())
        });
        Ok(Self(Mutex::new(State {
            prefs,
            active_shortcut,
            error,
            app_version: app.package_info().version.to_string(),
            windows_startup: cfg!(windows),
            mac_key_names: cfg!(target_os = "macos"),
        })))
    }
}
fn read_settings(path: &Path) -> Result<Prefs, Box<dyn std::error::Error>> {
    let prefs: Prefs = serde_json::from_str(DEFAULT)?;
    if path.try_exists()? {
        let data = fs::read(path)?;
        if let Some(p) = serde_json::from_slice(&data)
            .ok()
            .and_then(|v| validate(v).ok())
        {
            return Ok(p);
        } else {
            let mut backup = path.with_extension("json.bak");
            let mut n = 0;
            while backup.try_exists()? {
                n += 1;
                backup = path.with_extension(format!("json.{n}.bak"));
            }
            fs::rename(path, backup)?;
        }
    }
    write_settings(path, &prefs)?;
    Ok(prefs)
}
fn write_settings(path: &Path, p: &Prefs) -> std::io::Result<()> {
    let data = serde_json::to_vec_pretty(p)?;
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension(format!("json.{}.tmp", std::process::id()));
    let mut file = fs::File::create_new(&tmp)?;
    let result = file.write_all(&data).and_then(|_| file.sync_all());
    drop(file);
    let result = result.and_then(|_| fs::rename(&tmp, path));
    if result.is_err() {
        let _ = fs::remove_file(tmp);
    }
    result
}
fn current(app: &AppHandle) -> State {
    app.state::<Model>().0.lock().unwrap().clone()
}
pub fn snapshot(app: &AppHandle) -> Prefs {
    current(app).prefs
}
fn apply(app: &AppHandle, p: &Prefs) -> tauri::Result<()> {
    let checks = app.state::<Checks>();
    checks.top.set_checked(p.always_on_top)?;
    checks.classic.set_checked(p.classic_mode)?;
    for label in ["main", "mini"] {
        if let Some(w) = app.get_webview_window(label) {
            w.set_always_on_top(label == "mini" || p.always_on_top)?;
            w.eval(style(p.classic_mode))?;
        }
    }
    Ok(())
}
pub fn change(app: &AppHandle, patch: Value) -> Result<State, String> {
    static UPDATE: Mutex<()> = Mutex::new(());
    let _guard = UPDATE
        .try_lock()
        .map_err(|_| "Settings update in progress.")?;
    let path = app
        .path()
        .app_data_dir()
        .map_err(|e| e.to_string())?
        .join(FILE);
    let old = current(app);
    let mut next = old.clone();
    let mut value = serde_json::to_value(&old.prefs).unwrap();
    let fields = patch.as_object().ok_or("Invalid settings.")?;
    value.as_object_mut().unwrap().extend(fields.clone());
    next.prefs = parse(value)?;
    let previous = old.active_shortcut.as_deref().map(key).transpose()?;
    let mut desired = previous;
    if fields.contains_key("shortcut") || next.prefs.shortcut_enabled != old.prefs.shortcut_enabled
    {
        desired = next
            .prefs
            .shortcut_enabled
            .then(|| key(&next.prefs.shortcut))
            .transpose()?;
        next.active_shortcut = desired.map(|_| next.prefs.shortcut.clone());
        next.error = None;
    }
    let shortcuts = app.global_shortcut();
    transact(
        &old.prefs,
        &next.prefs,
        (previous, desired),
        |k| {
            shortcuts
                .register(k)
                .map_err(|e| format!("Shortcut unavailable: {e}"))
        },
        |k| shortcuts.unregister(k).map_err(|e| e.to_string()),
        |p| apply(app, p).map_err(|e| e.to_string()),
        |p| write_settings(&path, p).map_err(|e| e.to_string()),
    )?;
    if desired != previous {
        #[cfg(not(windows))]
        DOWN.store(false, Ordering::Relaxed);
    }
    *app.state::<Model>().0.lock().unwrap() = next.clone();
    let _ = app.emit_to("settings", "settings-changed", ());
    Ok(next)
}
fn transact(
    old: &Prefs,
    next: &Prefs,
    keys: (Option<Shortcut>, Option<Shortcut>),
    register: impl FnOnce(Shortcut) -> Result<(), String>,
    mut unregister: impl FnMut(Shortcut) -> Result<(), String>,
    mut apply: impl FnMut(&Prefs) -> Result<(), String>,
    mut save: impl FnMut(&Prefs) -> Result<(), String>,
) -> Result<(), String> {
    let (previous, desired) = keys;
    let changed = previous != desired;
    if let Some(k) = desired.filter(|_| changed) {
        register(k)?;
    }
    let mut saved = false;
    let result = apply(next).and_then(|_| save(next)).and_then(|_| {
        saved = true;
        if let Some(k) = previous.filter(|_| changed) {
            unregister(k)?;
        }
        Ok(())
    });
    result.map_err(|mut error| {
        let mut rollback = |stage: &str, result: Result<(), String>| {
            if let Err(e) = result {
                error.push_str(&format!(" Rollback ({stage}): {e}"));
            }
        };
        if let Some(k) = desired.filter(|_| changed) {
            rollback("shortcut", unregister(k));
        }
        rollback("window", apply(old));
        if saved {
            rollback("settings", save(old));
        }
        error
    })
}
fn local(window: &Window) -> Result<(), String> {
    if window.label() == "settings" {
        Ok(())
    } else {
        Err("Access denied.".into())
    }
}
#[tauri::command]
pub async fn recording_changed(window: Window, active: bool) -> Result<(), String> {
    local(&window)?;
    #[cfg(windows)]
    return super::recording::set(window, active).map_err(|e| e.to_string());
    #[cfg(not(windows))]
    {
        let _ = active;
        Ok(())
    }
}
#[tauri::command]
pub fn open_startup_settings(window: Window) -> Result<(), String> {
    local(&window)?;
    #[cfg(windows)]
    {
        use tauri_plugin_opener::OpenerExt;
        window
            .app_handle()
            .opener()
            .open_url("ms-settings:startupapps", None::<&str>)
            .map_err(|e| e.to_string())
    }
    #[cfg(not(windows))]
    Err("Windows only.".into())
}
#[tauri::command]
pub fn get_settings(window: Window) -> Result<State, String> {
    local(&window)?;
    Ok(current(window.app_handle()))
}
#[tauri::command]
pub fn update_settings(window: Window, patch: Value) -> Result<State, String> {
    local(&window)?;
    change(window.app_handle(), patch)
}
#[test]
fn validation() {
    let mut v: Value = serde_json::from_str(DEFAULT).unwrap();
    assert!(parse(v.clone()).is_ok());
    v["launcherTarget"] = serde_json::json!("auth-1");
    assert!(parse(v).is_err());
    assert!(key("InvalidKey123").is_err());
}
#[test]
fn collisions() {
    let p = serde_json::from_str(DEFAULT).unwrap();
    for failures in 0..=3 {
        let mut tried = vec![];
        let (active, error) = register_first(&p, |s| {
            tried.push(s.to_string());
            if tried.len() <= failures {
                Err("busy".into())
            } else {
                Ok(())
            }
        });
        let order = ["Alt+Space", FALLBACK[0], FALLBACK[1]];
        assert_eq!(tried, order[..(failures + 1).min(3)]);
        assert_eq!(active.as_deref(), order.get(failures).copied());
        assert_eq!(error.is_some(), failures > 0);
    }
}
#[test]
fn recovery_preserves_backups_and_saved_target() {
    let dir = std::env::temp_dir().join(format!(
        "classicchat-prefs-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    let path = dir.join(FILE);
    let mut prefs = read_settings(&path).unwrap();
    assert_eq!(prefs.launcher_target, "mini");
    prefs.launcher_target = "main".into();
    write_settings(&path, &prefs).unwrap();
    assert_eq!(read_settings(&path).unwrap().launcher_target, "main");
    let duplicate = DEFAULT.replacen('{', r#"{"version":1,"#, 1);
    for (bad, backup) in [("{", "json.bak"), (&duplicate, "json.1.bak")] {
        fs::write(&path, bad).unwrap();
        assert_eq!(read_settings(&path).unwrap().launcher_target, "mini");
        assert_eq!(
            fs::read_to_string(path.with_extension(backup)).unwrap(),
            bad
        );
    }
    assert_eq!(
        fs::read_to_string(path.with_extension("json.bak")).unwrap(),
        "{"
    );
    fs::remove_dir_all(dir).unwrap();
}
#[test]
fn shortcuts_are_unique() {
    for bad in ["A", "Ctrl+Control+A", "Alt+Space\n"] {
        assert!(key(bad).is_err());
    }
    let mut p: Prefs = serde_json::from_str(DEFAULT).unwrap();
    p.shortcut = "Alt+Ctrl+Space".into();
    let mut count = 0;
    register_first(&p, |_| {
        count += 1;
        Err("busy".into())
    });
    assert_eq!(count, 2);
    p.shortcut_enabled = false;
    assert_eq!(register_first(&p, |_| panic!()), (None, None));
}
#[test]
fn rollback_at_each_failure() {
    let old: Prefs = serde_json::from_str(DEFAULT).unwrap();
    let mut next = old.clone();
    next.always_on_top = true;
    let a = key(&old.shortcut).unwrap();
    let b = key(FALLBACK[0]).unwrap();
    for stage in 0..4 {
        let mut removed = vec![];
        let mut applied = vec![];
        let mut saved = vec![];
        let err = transact(
            &old,
            &next,
            (Some(a), Some(b)),
            |_| {
                if stage == 0 {
                    Err("busy".into())
                } else {
                    Ok(())
                }
            },
            |k| {
                removed.push(k);
                if k == a {
                    Err("release".into())
                } else {
                    Ok(())
                }
            },
            |p| {
                applied.push(p.always_on_top);
                if stage == 1 && p.always_on_top {
                    Err("apply".into())
                } else {
                    Ok(())
                }
            },
            |p| {
                saved.push(p.always_on_top);
                if stage == 2 || !p.always_on_top {
                    Err("disk".into())
                } else {
                    Ok(())
                }
            },
        )
        .unwrap_err();
        assert_eq!(err.contains("Rollback (settings)"), stage == 3);
        assert_eq!(
            removed,
            match stage {
                0 => vec![],
                3 => vec![a, b],
                _ => vec![b],
            }
        );
        assert_eq!(
            applied,
            if stage == 0 {
                vec![]
            } else {
                vec![true, false]
            }
        );
        assert_eq!(
            saved,
            match stage {
                2 => vec![true],
                3 => vec![true, false],
                _ => vec![],
            }
        );
    }
}
