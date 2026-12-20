"use strict";

const labels = {
  heading: "Settings",
  shortcutEnabledLabel: "Launch shortcut",
  apply: "Apply",
  launcherTargetLabel: "Launcher target",
  main: "Main window",
  mini: "Mini Chat",
  classicModeLabel: "Classic Mode",
  alwaysOnTopLabel: "Always on Top",
  closeToTrayLabel: "Close to tray",
  startHiddenLabel: "Start hidden",
  about: "About",
  notice: "Unofficial app. ClassicChat is not affiliated with OpenAI."
};
const copy = {
  title: "ClassicChat Settings",
  shortcut: "Shortcut combination",
  hint: "Alt+Space",
  active: key => "Active shortcut: " + key,
  inactive: "No shortcut registered",
  version: value => "ClassicChat " + value + " · MIT License"
};
const byId = id => document.getElementById(id);
document.title = copy.title;
for (const [id, text] of Object.entries(labels)) byId(id).textContent = text;
const shortcut = byId("shortcut");
shortcut.setAttribute("aria-label", copy.shortcut);
shortcut.placeholder = copy.hint;
const switches = document.querySelectorAll('[role="switch"]');
const target = byId("launcherTarget");
let saved;
let dirty = false;
let failure = "";

function render() {
  if (saved) {
    for (const control of switches) control.checked = saved[control.id];
    target.value = saved.launcherTarget;
    if (!dirty) shortcut.value = saved.shortcut;
    byId("status").textContent = saved.activeShortcut
      ? copy.active(saved.activeShortcut) : copy.inactive;
    byId("version").textContent = copy.version(saved.appVersion);
    byId("controls").disabled = false;
  }
  byId("error").textContent = failure || saved?.error || "";
}

// Serialize tray refreshes and edits so older responses cannot undo newer ones.
let queue = Promise.resolve();
function sync(patch) {
  queue = queue.then(async () => {
    try {
      const { invoke } = window.__TAURI__.core;
      saved = patch ? await invoke("update_settings", { patch }) : await invoke("get_settings");
      if (patch) failure = "";
    } catch (error) {
      failure = String(error);
    }
    render();
  });
}

shortcut.addEventListener("input", () => { dirty = true; });
byId("editor").addEventListener("submit", event => {
  event.preventDefault();
  dirty = false;
  sync({ shortcut: shortcut.value.trim() });
});
for (const control of switches) {
  control.addEventListener("change", () => sync({ [control.id]: control.checked }));
}
target.addEventListener("change", () => sync({ launcherTarget: target.value }));
window.__TAURI__.event.listen("settings-changed", () => sync())
  .catch(error => { failure = String(error); render(); })
  .finally(() => sync());
