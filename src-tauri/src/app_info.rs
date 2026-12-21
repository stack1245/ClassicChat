use super::{AppHandle, NAME};

pub fn label(app: &AppHandle) -> String {
    format!("Copy app info: {NAME} {}", app.package_info().version)
}

fn summary(version: &str, os: &str, release: &str, architecture: &str) -> String {
    format!("name: {NAME}\nversion: {version}\nos_name: {os}\nos_version: {release}\narch: {architecture}")
}

#[cfg(windows)]
pub fn copy(app: &AppHandle) -> Result<(), String> {
    let os = windows_version::OsVersion::current();
    let release = format!("{}.{}.{}", os.major, os.minor, os.build);
    let text = summary(
        &app.package_info().version.to_string(),
        "Windows",
        &release,
        std::env::consts::ARCH,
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

#[test]
fn app_info_fields() {
    let text = summary("1.0.0", "Windows", "10.0.17763", "x86_64");
    assert_eq!(
        text,
        "name: ClassicChat\nversion: 1.0.0\nos_name: Windows\nos_version: 10.0.17763\narch: x86_64"
    );
}
