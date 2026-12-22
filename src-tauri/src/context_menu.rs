use super::{Url, Window};
use webview2_com::{
    take_pwstr, ContextMenuRequestedEventHandler, Microsoft::Web::WebView2::Win32::*,
};
use windows::core::{Interface, Result, BOOL, PWSTR};

pub(super) struct UndoPlaceholder {
    command: ICoreWebView2ContextMenuItem,
    separator: ICoreWebView2ContextMenuItem,
}

impl UndoPlaceholder {
    pub(super) fn new(view: &ICoreWebView2_11) -> Result<Self> {
        unsafe {
            let env: ICoreWebView2Environment9 = view.Environment()?.cast()?;
            let command = env.CreateContextMenuItem(
                windows::core::w!("Undo"),
                None,
                COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND_COMMAND,
            )?;
            command.SetIsEnabled(false)?;
            let separator = env.CreateContextMenuItem(
                windows::core::w!(""),
                None,
                COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND_SEPARATOR,
            )?;
            Ok(Self { command, separator })
        }
    }
}

fn edit_commands(
    items: &ICoreWebView2ContextMenuItemCollection,
    undo: Option<&UndoPlaceholder>,
) -> Result<()> {
    unsafe {
        let mut count = 0;
        items.Count(&mut count)?;
        let mut remove = Vec::new();
        let mut editing = false;
        let mut native_undo = false;
        let mut clipboard = None;
        let mut separator = None;
        for index in 0..count {
            let item = items.GetValueAtIndex(index)?;
            let mut kind = COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND::default();
            item.Kind(&mut kind)?;
            if kind == COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND_SEPARATOR {
                if index == 0 || separator.is_some() {
                    remove.push(index);
                } else {
                    separator = Some(index);
                }
                continue;
            }
            let mut name = PWSTR::null();
            item.Name(&mut name)?;
            let name = take_pwstr(name);
            if name == "undo" {
                native_undo = true;
            } else if matches!(name.as_str(), "cut" | "copy" | "paste" | "selectAll") {
                clipboard.get_or_insert(index - remove.len() as u32);
            }
            // Preserve localized spelling suggestions before the edit group.
            if matches!(
                name.as_str(),
                "emoji" | "undo" | "cut" | "copy" | "paste" | "selectAll"
            ) {
                editing = true;
            } else if editing
                || matches!(
                    name.as_str(),
                    "redo" | "pasteAndMatchStyle" | "print" | "moreTools" | "inspectElement"
                )
            {
                remove.push(index);
                continue;
            }
            separator = None;
        }
        if let Some(last) = separator {
            remove.push(last);
        }
        remove.sort_unstable();
        for index in remove.into_iter().rev() {
            items.RemoveValueAtIndex(index)?;
        }
        // WebView2 omits Undo entirely for a pristine editor. Retain the real
        // browser command whenever an edit history exists.
        if let (false, Some(index), Some(undo)) = (native_undo, clipboard, undo) {
            items.InsertValueAtIndex(index, &undo.command)?;
            items.InsertValueAtIndex(index + 1, &undo.separator)?;
        }
        Ok(())
    }
}

fn copyable_link(raw: &str) -> bool {
    Url::parse(raw).is_ok_and(|url| {
        matches!(url.scheme(), "https" | "http" | "mailto")
            && !matches!(
                url.host_str(),
                Some(
                    "chatgpt.com"
                        | "oaiusercontent.com"
                        | "challenges.cloudflare.com"
                        | "openai-zerotrust.cloudflareaccess.com"
                )
            )
    })
}

pub(super) fn filter(
    args: &ICoreWebView2ContextMenuRequestedEventArgs,
    undo: Option<&UndoPlaceholder>,
) -> Result<()> {
    unsafe {
        let target = args.ContextMenuTarget()?;
        let mut editable = BOOL::default();
        target.IsEditable(&mut editable)?;
        if editable.as_bool() {
            return edit_commands(&args.MenuItems()?, undo);
        }
        let mut selected = BOOL::default();
        let mut link = BOOL::default();
        let mut kind = COREWEBVIEW2_CONTEXT_MENU_TARGET_KIND::default();
        target.HasSelection(&mut selected)?;
        target.HasLinkUri(&mut link)?;
        target.Kind(&mut kind)?;
        let external = if link.as_bool() {
            let mut uri = PWSTR::null();
            target.LinkUri(&mut uri)?;
            copyable_link(&take_pwstr(uri))
        } else {
            false
        };
        let order: &[&str] = if selected.as_bool() {
            &["copy"]
        } else if external {
            &["copyLinkLocation"]
        } else if kind == COREWEBVIEW2_CONTEXT_MENU_TARGET_KIND_IMAGE {
            &["copyImage", "saveImageAs"]
        } else {
            &[]
        };
        // Keep the browser's own command objects, enabled states and clipboard handlers.
        let items = args.MenuItems()?;
        let mut count = 0;
        items.Count(&mut count)?;
        let mut keep = Vec::new();
        for i in 0..count {
            let item = items.GetValueAtIndex(i)?;
            let mut name = PWSTR::null();
            item.Name(&mut name)?;
            let name = take_pwstr(name);
            if let Some(rank) = order.iter().position(|&entry| entry == name) {
                keep.push((rank, item));
            }
        }
        for i in (0..count).rev() {
            items.RemoveValueAtIndex(i)?;
        }
        if keep.is_empty() {
            return args.SetHandled(true);
        }
        keep.sort_by_key(|entry| entry.0);
        for (index, (_, item)) in keep.iter().enumerate() {
            items.InsertValueAtIndex(index as u32, item)?;
        }
        Ok(())
    }
}

pub(super) fn bind(w: &Window) -> tauri::Result<()> {
    w.with_webview(|platform| unsafe {
        let Ok(view) = platform
            .controller()
            .CoreWebView2()
            .and_then(|v| v.cast::<ICoreWebView2_11>())
        else {
            return;
        };
        let undo = UndoPlaceholder::new(&view).ok();
        let handler = ContextMenuRequestedEventHandler::create(Box::new(move |_, args| {
            if let Some(args) = args {
                let target = args.ContextMenuTarget()?;
                let mut uri = PWSTR::null();
                target.FrameUri(&mut uri)?;
                if Url::parse(&take_pwstr(uri))
                    .is_ok_and(|url| url.origin().ascii_serialization() == "https://chatgpt.com")
                {
                    filter(&args, undo.as_ref())?;
                }
            }
            Ok(())
        }));
        let mut token = 0;
        if let Err(error) = view.add_ContextMenuRequested(&handler, &mut token) {
            eprintln!("Context menu: {error}");
        }
    })
}

#[test]
fn copy_link_targets() {
    assert!(copyable_link("https://example.org/path"));
    assert!(!copyable_link("https://chatgpt.com/c/chat"));
    assert!(!copyable_link("https://oaiusercontent.com/file"));
    assert!(!copyable_link("javascript:void(0)"));
}
