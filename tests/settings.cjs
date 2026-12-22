const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const read = ext => fs.readFileSync(__dirname + "/../ui/settings." + ext, "utf8");
const flush = () => new Promise(resolve => setImmediate(resolve));

async function setup(offline = false, macKeyNames = false) {
  const html = read("html");
  const nodes = {};
  const document = {
    getElementById: id => nodes[id],
    querySelectorAll: () => Array.from(html.matchAll(/id="(\w+)"[^>]*role="switch"/g), m => nodes[m[1]])
  };
  for (const [, id] of html.matchAll(/id="(\w+)"/g)) {
    nodes[id] = {
      id,
      addEventListener(type, fn) { this[type] = fn; },
      setAttribute(key, value) { this[key] = value; },
      removeAttribute(key) { delete this[key]; },
      focus() { document.activeElement = this; }
    };
  }
  const state = { macKeyNames, shortcut: "Alt+Space", activeShortcut: "Alt+Space", launcherTarget: "main" };
  const calls = [];
  const window = {
    addEventListener(type, fn) { this[type] = fn; },
    __TAURI__: {
      event: { async listen(name, fn) {
        if (offline) throw "offline";
        window[name] = fn;
      } },
      core: { async invoke(name, args) {
        calls.push(name);
        if (offline) throw "offline";
        if (name === "update_settings") {
          if (args.patch.shortcut === "Ctrl+K") throw "busy";
          Object.assign(state, args.patch);
        }
        return { ...state };
      } }
    }
  };
  let expiry;
  vm.runInNewContext(read("js"), { document, window,
    setTimeout(fn, ms) { assert.equal(ms, 15000); expiry = fn; return 1; },
    clearTimeout() { expiry = undefined; }
  });
  await flush();
  return {
    ...nodes, window, calls, state,
    expire() { expiry(); },
    reconnect() { offline = false; return nodes.retry.click(); },
    key(code, props) { nodes.record.keydown({ code, key: code, preventDefault() {}, ...props }); },
    submit() { nodes.editor.submit({ preventDefault() {} }); }
  };
}

test("registered launcher is captured only during focused recording and never auto-applied", async () => {
  const ui = await setup();
  assert.equal(ui.window.recordLauncher(), false);
  ui.record.click();
  ui.expire();
  assert.equal(ui.window.recordLauncher(), false);
  ui.record.click();
  ui.shortcut.focus();
  assert.equal(ui.window.recordLauncher(), false);
  ui.record.focus();
  assert.equal(ui.window.recordLauncher(), true);
  assert.equal(ui.shortcut.value, "Alt+Space");
  assert.equal(ui.window.recordLauncher(), false);
  assert.equal(ui.calls.includes("update_settings"), false);
});

test("Mac modifiers render in native terms while retaining portable settings", async () => {
  const ui = await setup(false, true);
  assert.equal(ui.shortcut.placeholder, "Option+Space");
  assert.equal(ui.shortcut.value, "Option+Space");
  assert.equal(ui.status.textContent, "Active shortcut: Option+Space");
  ui.record.click();
  ui.key("KeyJ", { altKey: true, metaKey: true });
  assert.equal(ui.shortcut.value, "Option+Command+J");
  ui.submit();
  await flush();
  assert.equal(ui.state.shortcut, "Alt+Super+J");
  assert.equal(ui.shortcut.value, "Option+Command+J");
  ui.shortcut.value = "control+option+Space";
  ui.shortcut.input();
  ui.submit();
  await flush();
  assert.equal(ui.state.shortcut, "Ctrl+Alt+Space");
  assert.equal(ui.shortcut.value, "Control+Option+Space");
  assert.equal(ui.status.textContent, "Active shortcut: Option+Space");
});

test("recording requires a modifier and explicit Apply", async () => {
  const ui = await setup();
  ui.record.click();
  ui.key("KeyJ");
  assert.equal(ui.record["aria-pressed"], "true");
  ui.key("KeyJ", { ctrlKey: true, shiftKey: true });
  assert.equal(ui.shortcut.value, "Ctrl+Shift+J");
  assert.deepEqual(ui.calls, ["get_settings"]);
  ui.submit();
  await flush();
  assert.equal(ui.state.shortcut, "Ctrl+Shift+J");
});

test("Escape and focus loss cancel without changing draft", async () => {
  const ui = await setup();
  for (const cancel of [() => ui.key("Escape"), ui.record.blur, ui.window.blur]) {
    ui.record.click();
    cancel();
    ui.key("Space", { ctrlKey: true });
    assert.equal(ui.record["aria-pressed"], "false");
    assert.equal(ui.shortcut.value, "Alt+Space");
  }
});

test("conflict preserves draft and active key through tray refresh", async () => {
  const ui = await setup();
  ui.shortcut.value = "Ctrl+K";
  ui.shortcut.input();
  ui.submit();
  await ui.window["settings-changed"]();
  assert.match(ui.error.textContent, /busy/);
  assert.match(ui.status.textContent, /Alt\+Space/);
  assert.equal(ui.shortcut.value, "Ctrl+K");
  assert.equal(ui.shortcut["aria-invalid"], "true");
  ui.shortcut.value = "Ctrl+J";
  ui.shortcut.input();
  ui.submit();
  await flush();
  assert.equal(ui.error.textContent, "");
  assert.equal(ui.state.shortcut, "Ctrl+J");
});

test("late success keeps newer edits", async () => {
  const ui = await setup();
  ui.submit();
  ui.shortcut.value = "Alt+J";
  ui.shortcut.input();
  await flush();
  assert.equal(ui.shortcut.value, "Alt+J");
});

test("retry restores listening and controls", async () => {
  const ui = await setup(true);
  assert.equal(ui.retry.hidden, false);
  await ui.reconnect();
  assert.equal(ui.retry.hidden, true);
  assert.equal(ui.controls.disabled, false);
  ui.state.classicMode = true;
  await ui.window["settings-changed"]();
  assert.equal(ui.classicMode.checked, true);
});

test("Windows startup settings use only the fixed local command", async () => {
  const ui = await setup();
  assert.equal(ui.startupApps.hidden, true);
  ui.state.windowsStartup = true;
  await ui.window["settings-changed"]();
  assert.equal(ui.startupApps.hidden, false);
  await ui.startupApps.click();
  assert.equal(ui.calls.at(-1), "open_startup_settings");
});
