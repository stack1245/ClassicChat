use windows::{
    core::{w, Interface, Result, HSTRING},
    Win32::{
        Foundation::{HWND, LPARAM, LRESULT, PROPERTYKEY, WPARAM},
        System::Com::{CoCreateInstance, StructuredStorage::PROPVARIANT, CLSCTX_INPROC_SERVER},
        UI::Shell::{
            Common::{IObjectArray, IObjectCollection},
            DefSubclassProc, DestinationList, EnumerableObjectCollection, ICustomDestinationList,
            IShellLinkW,
            PropertiesSystem::{IPropertyStore, PSGetPropertyKeyFromName},
            RemoveWindowSubclass, SetWindowSubclass, ShellLink,
        },
    },
};

pub const STARTUP: &str = "--startup";
pub const MINI: &str = "--open-companion";
pub const RELOAD: &str = "--reload";
pub const QUIT: &str = "--quit";
const TASKS: [(&str, &str, &str); 3] = [
    ("Open companion window", MINI, "companion.ico"),
    ("Reload", RELOAD, "reload.ico"),
    ("Quit ClassicChat", QUIT, "quit.ico"),
];

fn light_shell() -> bool {
    light_mode(w!("SystemUsesLightTheme"))
}
pub(super) fn light_mode(value: windows::core::PCWSTR) -> bool {
    use windows::Win32::System::Registry::{RegGetValueW, HKEY_CURRENT_USER, RRF_RT_REG_DWORD};
    let mut light = 0u32;
    let mut size = std::mem::size_of_val(&light) as u32;
    // The taskbar follows Windows mode independently of the app's theme.
    let status = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            w!(r"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"),
            value,
            RRF_RT_REG_DWORD,
            None,
            Some(std::ptr::addr_of_mut!(light).cast()),
            Some(&mut size),
        )
    };
    status.is_err() || light != 0
}

fn tasks(exe: &std::path::Path, light: bool) -> Result<IObjectCollection> {
    // The WebView2 UI thread owns the COM apartment. Property values and
    // shell links stay alive until their respective stores copy them.
    unsafe {
        let collection: IObjectCollection =
            CoCreateInstance(&EnumerableObjectCollection, None, CLSCTX_INPROC_SERVER)?;
        let mut key = PROPERTYKEY::default();
        PSGetPropertyKeyFromName(w!("System.Title"), &mut key)?;
        for (title, arg, icon) in TASKS {
            let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)?;
            link.SetPath(&HSTRING::from(exe.as_os_str()))?;
            link.SetArguments(&HSTRING::from(arg))?;
            let file = if light {
                format!("light-{icon}")
            } else {
                icon.to_owned()
            };
            link.SetIconLocation(&HSTRING::from(exe.with_file_name(file).as_os_str()), 0)?;
            let store: IPropertyStore = link.cast()?;
            store.SetValue(&key, &PROPVARIANT::from(title))?;
            store.Commit()?;
            collection.AddObject(&link)?;
        }
        Ok(collection)
    }
}

pub fn configure_identity(id: &str) -> Result<()> {
    // Set the same identity as the Start menu link before the first window exists.
    unsafe {
        windows::Win32::UI::Shell::SetCurrentProcessExplicitAppUserModelID(&HSTRING::from(id))
    }
}

// Windows mode can change without an app ThemeChanged event. The main
// window owns this listener, and all shell calls run on its COM thread.
thread_local! {
    static SHELL: std::cell::RefCell<Option<(String, bool)>> = const { std::cell::RefCell::new(None) };
}

unsafe extern "system" fn shell_event(
    hwnd: HWND,
    msg: u32,
    w: WPARAM,
    l: LPARAM,
    key: usize,
    _: usize,
) -> LRESULT {
    use windows::Win32::UI::WindowsAndMessaging::{
        WM_NCDESTROY, WM_SETTINGCHANGE, WM_THEMECHANGED,
    };
    if msg == WM_NCDESTROY {
        let _ = unsafe { RemoveWindowSubclass(hwnd, Some(shell_event), key) };
        SHELL.set(None);
    } else if matches!(msg, WM_SETTINGCHANGE | WM_THEMECHANGED) {
        // Never keep a borrow alive across COM calls that can pump messages.
        let light = light_shell();
        let changed = SHELL.with_borrow_mut(|state| {
            let (id, previous) = state.as_mut()?;
            if *previous == light {
                return None;
            }
            *previous = light;
            Some(id.clone())
        });
        if let Some(id) = changed {
            if let Err(error) = install(&id, light) {
                SHELL.with_borrow_mut(|state| {
                    if let Some((_, previous)) = state {
                        *previous = !light;
                    }
                });
                eprintln!("Jump List theme: {error}");
            }
        }
    }
    unsafe { DefSubclassProc(hwnd, msg, w, l) }
}

pub fn watch(hwnd: HWND, id: &str) -> Result<()> {
    let light = light_shell();
    install(id, light)?;
    unsafe { SetWindowSubclass(hwnd, Some(shell_event), 1, 0).ok()? };
    SHELL.set(Some((id.to_owned(), light)));
    Ok(())
}

fn install(id: &str, light: bool) -> Result<()> {
    let exe = std::env::current_exe().map_err(|_| windows::core::Error::from_thread())?;
    // Avoid replacing installed shortcuts with paths to development builds.
    if !exe.with_file_name("unins000.exe").is_file() {
        return Ok(());
    }
    let collection = tasks(&exe, light)?;
    // Commit only a complete list. The shell retains the previous list on failure.
    unsafe {
        let list: ICustomDestinationList =
            CoCreateInstance(&DestinationList, None, CLSCTX_INPROC_SERVER)?;
        list.SetAppID(&HSTRING::from(id))?;
        let mut slots = 0;
        let _: IObjectArray = list.BeginList(&mut slots)?;
        if let Err(error) = list
            .AddUserTasks(&collection)
            .and_then(|_| list.CommitList())
        {
            let _ = list.AbortList();
            return Err(error);
        }
    }
    Ok(())
}

#[test]
fn shell_task_roundtrip() -> Result<()> {
    use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_APARTMENTTHREADED};
    // A dedicated thread avoids reusing the test harness apartment.
    std::thread::spawn(|| unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
        struct Apartment;
        impl Drop for Apartment {
            fn drop(&mut self) {
                unsafe { CoUninitialize() }
            }
        }
        let _guard = Apartment;
        let path = std::env::current_exe().unwrap();
        for light in [false, true] {
            let collection = tasks(&path, light)?;
            assert_eq!(collection.GetCount()?, TASKS.len() as u32);
            let mut key = PROPERTYKEY::default();
            PSGetPropertyKeyFromName(w!("System.Title"), &mut key)?;
            for (i, (label, action, icon)) in TASKS.iter().enumerate() {
                let link: IShellLinkW = collection.GetAt(i as u32)?;
                let mut buf = [0; 128];
                let mut icon_path = [0; 1024];
                let mut index = -1;
                link.GetIconLocation(&mut icon_path, &mut index)?;
                assert_eq!(index, 0);
                assert_eq!(
                    String::from_utf16(
                        &icon_path[..icon_path.iter().position(|&c| c == 0).unwrap()]
                    )
                    .unwrap(),
                    path.with_file_name(if light {
                        format!("light-{icon}")
                    } else {
                        icon.to_string()
                    })
                    .to_string_lossy()
                );
                link.GetArguments(&mut buf)?;
                let arg =
                    String::from_utf16(&buf[..buf.iter().position(|&c| c == 0).unwrap()]).unwrap();
                assert_eq!(super::task(&["classicchat.exe".into(), arg]), Some(*action));
                let store: IPropertyStore = link.cast()?;
                assert_eq!(store.GetValue(&key)?.to_string(), *label);
            }
        }
        assert_eq!(
            super::task(&["app".into(), "--quit".into(), "unexpected".into()]),
            None
        );
        Ok(())
    })
    .join()
    .unwrap()
}
