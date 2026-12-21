(() => {
  const state = window[Symbol.for("io.github.stack1245.classicchat.style")];
  const visible = element => element && getComputedStyle(element).display !== "none"
    && getComputedStyle(element).visibility === "visible";
  const protectedNodes = document.querySelectorAll("main,article,p,form,textarea,[contenteditable]");
  const buttons = [...document.querySelectorAll("button")];
  const baseline = document.querySelectorAll("style").length === 1
    && !document.querySelector("style").sheet && visible(document.body)
    && protectedNodes.length === 6 && [...protectedNodes].every(visible)
    && document.querySelector("textarea").value === "Draft" && buttons.length === 2;
  if (!baseline) return false;
  if (__EXPECTED__) {
    return !!state?.sheet && !state.style && document.adoptedStyleSheets.length === 1
      && document.adoptedStyleSheets[0] === state.sheet && state.sheet.cssRules.length === 3
      && buttons.every(button => !visible(button));
  }
  return !state && document.adoptedStyleSheets.length === 0 && buttons.every(visible);
})()
