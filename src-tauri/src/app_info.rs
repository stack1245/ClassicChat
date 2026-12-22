use super::{AppHandle, NAME};

pub fn label(app: &AppHandle) -> String {
    format!("Copy app info: {NAME} {}", app.package_info().version)
}

#[cfg(target_os = "macos")]
fn summary(version: &str, os: &str, release: &str, architecture: &str) -> String {
    format!("name: {NAME}\nversion: {version}\nos_name: {os}\nos_version: {release}\narch: {architecture}")
}

#[cfg(windows)]
fn profile_id(path: &std::path::Path) -> Result<uuid::Uuid, String> {
    use std::io::{ErrorKind, Write};
    match std::fs::read_to_string(path) {
        Ok(value) => uuid::Uuid::parse_str(value.trim()).map_err(|_| "Invalid profile ID".into()),
        Err(e) if e.kind() == ErrorKind::NotFound => {
            let id = uuid::Uuid::new_v4();
            let mut file = std::fs::File::create_new(path).map_err(|e| e.to_string())?;
            write!(file, "{id}").map_err(|e| e.to_string())?;
            Ok(id)
        }
        Err(e) => Err(e.to_string()),
    }
}

#[cfg(windows)]
fn windows_summary(version: &str, release: &str, locale: &str, id: uuid::Uuid) -> String {
    let arch = match std::env::consts::ARCH {
        "aarch64" => "arm64",
        other => other,
    };
    format!("name: {NAME}\nversion: {version}\nlocale: {locale}\ndevice_id: {id}\nos_name: Windows_NT\nos_version: {release}\narch: {arch}\n")
}

#[cfg(windows)]
pub fn copy(app: &AppHandle) -> Result<(), String> {
    use tauri::Manager;
    let mut buffer = [0u16; 85];
    let length = unsafe { windows::Win32::Globalization::GetUserDefaultLocaleName(&mut buffer) };
    if length <= 1 {
        return Err("Locale unavailable".into());
    }
    let locale = String::from_utf16_lossy(&buffer[..length as usize - 1]);
    let dir = app.path().app_local_data_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let id = profile_id(&dir.join("device-id"))?;
    let os = windows_version::OsVersion::current();
    let release = format!("{}.{}.{}", os.major, os.minor, os.build);
    let text = windows_summary(
        &app.package_info().version.to_string(),
        &release,
        &locale,
        id,
    );
    clipboard_win::set_clipboard_string(&text).map_err(|error| error.to_string())
}

#[cfg(target_os = "macos")]
pub fn copy(app: &AppHandle) -> Result<(), String> {
    use std::{
        io::Write,
        process::{Command, Stdio},
    };
    let release = Command::new("/usr/bin/sw_vers")
        .arg("-productVersion")
        .output()
        .map_err(|e| e.to_string())?;
    if !release.status.success() {
        return Err("OS version unavailable".into());
    }
    let text = summary(
        &app.package_info().version.to_string(),
        "macOS",
        String::from_utf8_lossy(&release.stdout).trim(),
        std::env::consts::ARCH,
    );
    let mut writer = Command::new("/usr/bin/pbcopy")
        .stdin(Stdio::piped())
        .spawn()
        .map_err(|e| e.to_string())?;
    let result = writer
        .stdin
        .take()
        .ok_or("Missing clipboard input")?
        .write_all(text.as_bytes());
    let status = writer.wait().map_err(|e| e.to_string())?;
    result.map_err(|e| e.to_string())?;
    if !status.success() {
        return Err("Clipboard unavailable".into());
    }
    Ok(())
}

#[cfg(windows)]
#[test]
fn app_info_fields() {
    let text = windows_summary("1.0.0", "10.0.17763", "ko-KR", uuid::Uuid::nil());
    let arch = if cfg!(target_arch = "aarch64") {
        "arm64"
    } else {
        "x86_64"
    };
    assert_eq!(
        text,
        format!("name: ClassicChat\nversion: 1.0.0\nlocale: ko-KR\ndevice_id: 00000000-0000-0000-0000-000000000000\nos_name: Windows_NT\nos_version: 10.0.17763\narch: {arch}\n")
    );
}
