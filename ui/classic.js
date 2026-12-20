(() => {
  if (window !== window.top || location.origin !== __ORIGIN__) return;

  const enabled = __ENABLED__;
  const css = __CSS__;
  const key = Symbol.for("io.github.stack1245.classicchat.style");
  const state = window[key] ??= {};
  if (state.pending) document.removeEventListener("DOMContentLoaded", state.pending);
  state.pending = null;

  if (!enabled) {
    state.style?.remove();
    if (state.sheet) {
      document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== state.sheet);
    }
    delete window[key];
    return;
  }

  function apply() {
    state.pending = null;
    if (state.style?.isConnected && state.style.sheet) return;
    if (state.sheet && document.adoptedStyleSheets.includes(state.sheet)) return;
    state.style?.remove();
    const style = document.createElement("style");
    style.textContent = css;
    (document.head || document.documentElement).append(style);
    if (style.sheet) {
      state.style = style;
      return;
    }
    style.remove();
    // TODO(verify): Confirm constructed stylesheets under live CSP in both webviews.
    if ("adoptedStyleSheets" in document && CSSStyleSheet.prototype.replaceSync) {
      const sheet = new CSSStyleSheet();
      sheet.replaceSync(css);
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      state.sheet = sheet;
    }
  }

  if (document.head || document.documentElement) apply();
  else {
    state.pending = apply;
    document.addEventListener("DOMContentLoaded", apply, { once: true });
  }
})();
