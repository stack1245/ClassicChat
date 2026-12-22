"use strict";

const labels = {
  heading: "Settings",
  shortcutEnabledLabel: "Launch shortcut",
  apply: "Apply",
  launcherTargetLabel: "Launcher target",
  main: "Main window",
  mini: "Mini Chat",
  classicModeLabel: "Classic Mode",
  alwaysOnTopLabel: "Main window always on top",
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
let revision = 0;
let failure = "";
let loadError = "";
let listenError = "";
const retry = byId("retry");
const record = byId("record");
const capture = byId("capture");

// Only translate modifier tokens. Keep the registered shortcut format on disk.
function keyNames(value, storing = false) {
  if (!saved?.macKeyNames) return value;
  const names = storing
    ? { option: "Alt", command: "Super", cmd: "Super", control: "Ctrl" }
    : { alt: "Option", super: "Command", cmd: "Command", ctrl: "Control" };
  const parts = value.split("+");
  const key = parts.pop();
  return [...parts.map(part => {
    const token = part.trim().toLowerCase();
    return Object.hasOwn(names, token) ? names[token] : part;
  }), key].join("+");
}

function render() {
  if (saved) {
    for (const control of switches) control.checked = saved[control.id];
    target.value = saved.launcherTarget;
    byId("startupApps").hidden = !saved.windowsStartup;
    shortcut.placeholder = keyNames(copy.hint);
    if (!dirty) shortcut.value = keyNames(saved.shortcut);
    byId("status").textContent = saved.activeShortcut
      ? copy.active(keyNames(saved.activeShortcut)) : copy.inactive;
    byId("version").textContent = copy.version(saved.appVersion);
    byId("controls").disabled = false;
  }
  byId("error").textContent = failure || saved?.error || "";
  byId("connection").textContent = [listenError, loadError].filter(Boolean).join(" ");
  retry.hidden = !listenError && !loadError;
}

// Keep drafts across tray updates and responses to earlier submissions.
let queue = Promise.resolve();
function sync(patch) {
  const submitted = revision;
  const editingKey = patch?.shortcut !== undefined;
  queue = queue.then(async () => {
    let refocus = false;
    try {
      const { invoke } = window.__TAURI__.core;
      saved = patch ? await invoke("update_settings", { patch }) : await invoke("get_settings");
      if (!patch) loadError = "";
      if (editingKey && submitted === revision) {
        dirty = false;
        shortcut.removeAttribute("aria-invalid");
        capture.textContent = "Shortcut saved.";
      }
      if (patch && (!editingKey || submitted === revision)) failure = "";
    } catch (error) {
      if (!patch) loadError = "Could not refresh settings. " + error;
      else if (editingKey && submitted === revision) {
        failure = "Shortcut not saved. Try another combination. " + error;
        shortcut.setAttribute("aria-invalid", "true");
        refocus = document.activeElement === byId("apply");
      } else if (!editingKey) failure = "Change not saved. " + error;
    }
    render();
    if (refocus) shortcut.focus();
  });
  return queue;
}

function edit() {
  revision++;
  dirty = true;
  failure = "";
  shortcut.removeAttribute("aria-invalid");
  capture.textContent = "";
  byId("error").textContent = saved?.error || "";
}

let recording = false;
let recordingTimeout;
let reservationRequested = false;
let reservationQueue = Promise.resolve();
function setRecording(active, message) {
  const reserve = Boolean(active && saved?.windowsStartup && saved.activeShortcut !== "Alt+Space");
  if (reserve !== reservationRequested) {
    reservationRequested = reserve;
    reservationQueue = reservationQueue
      .then(() => window.__TAURI__.core.invoke("recording_changed", {active: reserve}))
      .catch(() => {
        if (recording) capture.textContent = "Could not reserve Alt+Space.";
      });
  }
  clearTimeout(recordingTimeout);
  if (active) recordingTimeout = setTimeout(cancelRecording, 15000);
  recording = active;
  record.setAttribute("aria-pressed", String(active));
  record.textContent = active ? "Cancel" : "Record";
  capture.textContent = message;
}
function cancelRecording() {
  if (recording) setRecording(false, "Recording canceled.");
}
record.addEventListener("click", () => {
  if (recording) return cancelRecording();
  record.focus();
  setRecording(true, "Press a modifier with a letter, digit, Space or F1–F12.");
});
record.addEventListener("blur", cancelRecording);
window.addEventListener("blur", cancelRecording);
record.addEventListener("keydown", event => {
  if (!recording || event.key === "Tab") return;
  event.preventDefault();
  if (event.repeat || event.isComposing) return;
  if (event.key === "Escape") return cancelRecording();
  if (["Control", "Meta", "Alt", "Shift"].includes(event.key)) return;
  const parts = [];
  if (event.ctrlKey) parts.push("Ctrl");
  if (event.altKey) parts.push("Alt");
  if (event.shiftKey) parts.push("Shift");
  if (event.metaKey) parts.push("Super");
  if (!parts.length || !/^(Key[A-Z]|Digit[0-9]|Space|F[1-9]|F1[0-2])$/.test(event.code)) {
    capture.textContent = "Use a modifier with a letter, digit, Space or F1–F12. Esc cancels.";
    return;
  }
  parts.push(event.code.replace(/^(Key|Digit)/, ""));
  finishRecording(parts.join("+"));
});
function finishRecording(value) {
  shortcut.value = keyNames(value);
  edit();
  setRecording(false, shortcut.value + " recorded. Select Apply to save.");
  byId("apply").focus();
}
// Registered keys reach Windows WM_HOTKEY instead of the DOM keydown handler.
window.recordLauncher = (value = saved?.activeShortcut) => {
  if (!recording || document.activeElement !== record || !value) return false;
  finishRecording(value);
  return true;
};

shortcut.addEventListener("input", edit);
byId("editor").addEventListener("submit", event => {
  event.preventDefault();
  capture.textContent = "";
  sync({ shortcut: keyNames(shortcut.value.trim(), true) });
});
for (const control of switches) {
  control.addEventListener("change", () => sync({ [control.id]: control.checked }));
}
target.addEventListener("change", () => sync({ launcherTarget: target.value }));

let listening = false;
async function connect() {
  retry.disabled = true;
  if (!listening) {
    try {
      await window.__TAURI__.event.listen("settings-changed", () => sync());
      listening = true;
      listenError = "";
    } catch (error) {
      listenError = "Live updates unavailable. " + error;
    }
  }
  await sync();
  retry.disabled = false;
}
byId("startupApps").addEventListener("click", async () => {
  try {
    await window.__TAURI__.core.invoke("open_startup_settings");
  } catch {
    byId("connection").textContent = "Open Windows Settings → Apps → Startup.";
  }
});
retry.addEventListener("click", connect);
connect();
