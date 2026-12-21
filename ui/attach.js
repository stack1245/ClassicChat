(() => {
  if (location.origin !== "https://chatgpt.com") return false;
  const editor = document.getElementById("prompt-textarea");
  if (!editor?.matches("textarea:enabled:not([readonly]),[contenteditable=true]")) return false;
  const key = Symbol.for("ClassicChat.selection");
  const id = "__ID__";
  const png = "__PNG__";
  if (!png) {
    window[key] = { id, href: location.href, targets: new WeakSet([editor]) };
    return true;
  }
  const start = window[key];
  if (start?.id !== id || start.href !== location.href || !start.targets.has(editor)) return false;
  delete window[key];
  const bytes = Uint8Array.from(atob(png), c => c.charCodeAt(0));
  const data = new DataTransfer();
  data.items.add(new File([bytes], "Screenshot.png", {type: "image/png"}));
  return !editor.dispatchEvent(new ClipboardEvent("paste", {
    clipboardData: data, bubbles: true, cancelable: true, composed: true
  }));
})()
