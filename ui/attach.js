(() => {
  if (location.origin !== "https://chatgpt.com") return false;
  const key = Symbol.for("ClassicChat.selection");
  const id = "__ID__";
  const png = "__PNG__";
  const start = window[key];
  // Consume only this preview. A failed delivery must not become valid again
  // when the previous conversation or its editor reappears.
  if (png && start?.id !== id) return false;
  start?.watch?.abort();
  delete window[key];
  const editor = document.getElementById("prompt-textarea");
  if (!editor?.matches("textarea:enabled:not([readonly]),[contenteditable=true]") ||
      editor.closest('[inert],[hidden],[aria-hidden="true"],[aria-disabled="true"],[aria-readonly="true"]') ||
      !editor.getClientRects().length || getComputedStyle(editor).visibility !== "visible") return false;
  if (!png) {
    const watch = new AbortController();
    const state = { id, href: location.href, targets: new WeakSet([editor]), watch };
    window[key] = state;
    const invalidate = () => {
      watch.abort();
      if (window[key] === state) delete window[key];
    };
    // A SPA can reuse the composer when switching chats and returning.
    // Same-URL history updates alone do not change the destination.
    const changed = () => {
      if (location.href !== state.href) invalidate();
    };
    const options = { signal: watch.signal };
    window.navigation?.addEventListener("currententrychange", changed, options);
    window.addEventListener("popstate", changed, options);
    window.addEventListener("pagehide", invalidate, options);
    return true;
  }
  if (start.href !== location.href || !start.targets.has(editor)) return false;
  const bytes = Uint8Array.from(atob(png), c => c.charCodeAt(0));
  const data = new DataTransfer();
  data.items.add(new File([bytes], "Screenshot.png", {type: "image/png"}));
  return !editor.dispatchEvent(new ClipboardEvent("paste", {
    clipboardData: data, bubbles: true, cancelable: true, composed: true
  }));
})()
