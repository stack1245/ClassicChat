const field = document.getElementById("shortcut");
const record = document.getElementById("record");
const status = document.getElementById("status");
if (field.value !== "Option+Space" || field.placeholder !== "Option+Space" ||
    status.textContent !== "Active shortcut: Control+Option+Space") {
  throw Error("Incorrect default or fallback shortcut");
}
record.click();
record.dispatchEvent(new KeyboardEvent("keydown", {
  code: "KeyJ", key: "j", altKey: true, metaKey: true, bubbles: true, cancelable: true
}));
if (field.value !== "Option+Command+J") throw Error("Incorrect recording");
document.getElementById("apply").click();
await new Promise(resolve => setTimeout(resolve, 0));
return window.qaPrefs.shortcut === "Alt+Super+J" && field.value === "Option+Command+J";
