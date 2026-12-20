use super::*;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{fs, sync::Mutex};
use tauri::Emitter;
use tauri_plugin_global_shortcut::Shortcut;
use tauri_plugin_store::StoreExt;

const FILE: &str = "settings.json";
const DEFAULT: &str = r#"{"version":1,"shortcut":"Alt+Space","shortcutEnabled":true,"classicMode":false,"alwaysOnTop":false,"launcherTarget":"main","closeToTray":true,"startHidden":false}"#;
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
    if p.version != 1 || !matches!(p.launcher_target.as_str(), "main" | "mini") {
        return Err("Invalid settings.".into());
    }
    key(&p.shortcut)?;
    Ok(p)
}
fn key(s: &str) -> Result<Shortcut, String> {
    s.parse().map_err(|_| "Invalid shortcut.".into())
}
#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct State {
    #[serde(flatten)]
    prefs: Prefs,
    active_shortcut: Option<String>,
    error: Option<String>,
    app_version: String,
}
pub struct Model(Mutex<State>);
fn register_first(
    p: &Prefs,
    mut register: impl FnMut(&str) -> Result<(), String>,
) -> (Option<String>, Option<String>) {
    let mut errors = vec![];
    if p.shortcut_enabled {
        for s in std::iter::once(p.shortcut.as_str()).chain(FALLBACK) {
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
        let mut prefs: Prefs = serde_json::from_str(DEFAULT)?;
        if path.try_exists()? {
            let data = fs::read(&path)?;
            if let Some(p) = serde_json::from_slice(&data)
                .ok()
                .and_then(|v| parse(v).ok())
            {
                prefs = p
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
        persist(app, &prefs)?;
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
        })))
    }
}
fn persist(app: &AppHandle, p: &Prefs) -> Result<(), String> {
    let store = app
        .store_builder(FILE)
        .disable_auto_save()
        .build()
        .map_err(|e| e.to_string())?;
    for (k, v) in serde_json::to_value(p).unwrap().as_object().unwrap() {
        store.set(k, v.clone());
    }
    store.save().map_err(|e| e.to_string())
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
            w.set_always_on_top(p.always_on_top)?;
            w.eval(style(p.classic_mode))?;
        }
    }
    Ok(())
}
pub fn change(app: &AppHandle, patch: Value) -> Result<State, String> {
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
    if desired != previous {
        if let Some(k) = desired {
            shortcuts
                .register(k)
                .map_err(|e| format!("Shortcut unavailable: {e}"))?;
        }
    }
    let result = apply(app, &next.prefs)
        .map_err(|e| e.to_string())
        .and_then(|_| persist(app, &next.prefs))
        .and_then(|_| {
            if desired != previous {
                if let Some(k) = previous {
                    shortcuts.unregister(k).map_err(|e| e.to_string())?;
                }
                DOWN.store(false, Ordering::Relaxed);
            }
            Ok(())
        });
    if let Err(e) = result {
        if desired != previous {
            if let Some(k) = desired {
                let _ = shortcuts.unregister(k);
            }
        }
        let _ = apply(app, &old.prefs);
        let _ = persist(app, &old.prefs);
        return Err(e);
    }
    *app.state::<Model>().0.lock().unwrap() = next.clone();
    let _ = app.emit_to("settings", "settings-changed", ());
    Ok(next)
}
fn local(window: &Window) -> Result<(), String> {
    if window.label() == "settings" {
        Ok(())
    } else {
        Err("Access denied.".into())
    }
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
