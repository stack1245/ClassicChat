"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {once} = require("node:events");
const {setTimeout: sleep} = require("node:timers/promises");
const port = Number(process.argv[2]);
assert(Number.isInteger(port) && port > 0 && port <= 65535);
const origin = "https://chatgpt.com";
const source = fs.readFileSync(path.join(__dirname,"../ui/classic.js"),"utf8");
const css = fs.readFileSync(path.join(__dirname,"../ui/classic.css"),"utf8");
const style = enabled => source.replace("__ORIGIN__",JSON.stringify(origin))
  .replace("__ENABLED__", String(enabled)).replace("__CSS__",JSON.stringify(css));
const state = 'window[Symbol.for("io.github.stack1245.classicchat.style")]';

async function main() {
  let target;
  for(let i=0; i<40 && !target; i++){
    await sleep(500);
    const pages = await (await fetch("http://127.0.0.1:"+port+"/json/list")).json();
    target = pages.find(page=>page.type==="page" && new URL(page.url).origin===origin);
  }
  assert(target,"Missing app webview");
  const url = new URL(target.webSocketDebuggerUrl);
  assert(["127.0.0.1","localhost"].includes(url.hostname) && Number(url.port)===port);
  const ws = new WebSocket(url);
  await once(ws,"open");
  let id=0;
  function evaluate(expression) {
    return request("Runtime.evaluate",{expression,returnByValue:true,awaitPromise:true});
  }
  async function request(method,params) {
    const result = new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(Error("Evaluation timed out")),10000);
      function receive(event){
        const msg=JSON.parse(event.data);
        if(msg.id!==id)return;
        ws.removeEventListener("message",receive);
        clearTimeout(timer);
        if(msg.error || msg.result.exceptionDetails)reject(Error("Webview evaluation failed"));
        else resolve(msg.result.result?.value);
      }
      ws.addEventListener("message",receive);
    });
    ws.send(JSON.stringify({id:++id,method,params}));
    return result;
  }
  try {
    if (process.argv[3] === "jump-reload") {
      assert.equal(process.env.RUNNER_ENVIRONMENT, "github-hosted");
      const before = process.argv[4] ? JSON.parse(process.argv[4]) : null;
      if (before) assert.equal(target.id, before.id, "Main WebView was replaced");
      for (let attempt = 0; attempt < 60; attempt++) {
        const documentState = await evaluate(`location.origin === "https://chatgpt.com" &&
          document.readyState === "complete" && ({
            start: performance.timeOrigin,
            type: performance.getEntriesByType("navigation")[0]?.type
          })`);
        if (documentState && !before) {
          console.log(JSON.stringify({id:target.id, start:documentState.start}));
          return;
        }
        if (documentState && documentState.start > before.start && documentState.type === "reload") {
          console.log("PASS same main WebView completed a new reload navigation");
          return;
        }
        await sleep(500);
      }
      throw Error("Expected completed ChatGPT navigation was not observed");
    }
    await sleep(5000);
    assert.equal(await evaluate('location.origin'),origin);
    const markerKey = "io.github.stack1245.classicchat.test." + process.argv[3];
    assert(/^[a-f0-9]{32}$/.test(process.argv[3]));
    if(process.argv[4]==="verify"){
      const survived = await evaluate('localStorage.getItem("'+markerKey+'")==="test-only"');
      assert.equal(survived,true);
      await evaluate('localStorage.removeItem("'+markerKey+'")');
      console.log("PASS isolated localStorage marker survived process restart");
      return;
    }
    await evaluate('localStorage.setItem("'+markerKey+'","test-only")');
    const denied = await evaluate('window.__TAURI__?.core?.invoke ? window.__TAURI__.core.invoke("get_settings").then(()=>false,e=>/access denied|not allowed|forbidden/i.test(String(e))) : "unavailable"');
    console.log("Remote settings command denied:", denied);
    assert.equal(denied,true);
    const writeDenied = await evaluate('window.__TAURI__.core.invoke("update_settings",{patch:{launcherTarget:"invalid-test-target"}}).then(()=>false,e=>/access denied|not allowed|forbidden/i.test(String(e)))');
    assert.equal(writeDenied,true);
    const startupDenied = await evaluate('window.__TAURI__.core.invoke("open_startup_settings").then(()=>false,e=>/access denied|not allowed|forbidden/i.test(String(e)))');
    assert.equal(startupDenied,true);
    console.log("PASS remote OS settings request denied");
    console.log("PASS settings read and write rejected");
    // This test runs in the throwaway profile created by webview.ps1.
    // Decline optional cookies and leave the test draft unsent.
    const composer = `[...document.querySelectorAll("textarea, [contenteditable=true]")]
      .find(node => node.getClientRects().length && !node.disabled && !node.readOnly &&
        (node.id.includes("composer") || node.id.includes("prompt") || node.closest("form")))`;
    let ready=false;
    for(let attempt=0; attempt<25 && !ready; attempt++){
      await evaluate(`[...document.querySelectorAll("button")].find(b=>
        /^(비필수사항 거부|Reject non-essential|Reject non-essential cookies|Reject all)$/i.test(b.textContent.trim()))?.click()`);
      await sleep(400);
      // Hydration may replace the initial textarea with an editable element.
      // Require a stable target before the single insertion, never retry a lost draft.
      ready=await evaluate(`(async()=>{
        const c=${composer};
        if(!c || document.readyState!=="complete") return false;
        c.focus();
        const stable=()=>c.isConnected && document.activeElement===c &&
          getComputedStyle(c).visibility==="visible" && !(c.value ?? c.innerText).trim();
        if(!stable()) return false;
        await new Promise(resolve=>setTimeout(resolve,500));
        return stable() && c===${composer};
      })()`);
    }
    assert(ready,"No empty, focusable composer");
    const draft="ClassicChat QA · 입력 유지";
    await request("Input.insertText",{text:draft});
    const draftIntact = `(()=>{const c=${composer};return !!c && c===document.activeElement &&
      (c.value ?? c.innerText).trim()===${JSON.stringify(draft)} && getComputedStyle(c).visibility==="visible"})()`;
    await sleep(300);
    assert.equal(await evaluate(draftIntact),true,"Draft did not reach composer");
    const before = await evaluate("performance.timeOrigin");
    for(let round=0; round<2; round++) {
      await evaluate(style(true));
      await evaluate(style(true));
      const applied = await evaluate('(()=>{const s='+state+';return [!!s?.style?.sheet,!!s?.sheet && document.adoptedStyleSheets.includes(s.sheet),(s?.style?.sheet||s?.sheet)?.cssRules.length]})()');
      console.log("Inline, adopted, rule count:",applied);
      assert.equal(applied.filter(n=>n===true).length,1);
      assert.equal(applied[2],3);
      assert.equal(await evaluate(draftIntact),true,"Draft or focus lost when enabled");
      const removed=await evaluate('(()=>{const s='+state+';const node=s.style,sheet=s.sheet;'+style(false)+';return !node?.isConnected && !document.adoptedStyleSheets.includes(sheet) && !'+state+'})()');
      assert.equal(removed,true);
      assert.equal(await evaluate(draftIntact),true,"Draft or focus lost when disabled");
    }
    assert.equal(await evaluate("performance.timeOrigin"),before);
    console.log("PASS unsent draft, focus and visibility across repeated live toggles");
    const popup = await evaluate('window.open("about:blank","_blank")===null');
    await sleep(800);
    const pages = await (await fetch("http://127.0.0.1:"+port+"/json/list")).json();
    assert(!pages.some(p=>p.type==="page" && p.url==="about:blank"));
    assert.equal(popup,true);
    console.log("PASS blank popup blocked");
    await evaluate('void window.open("https://auth.openai.com/","_blank")');
    let created=false;
    for(let i=0; i<20 && !created; i++){
      await sleep(300);
      const targets = await (await fetch("http://127.0.0.1:"+port+"/json/list")).json();
      created = targets.some(p=>p.type==="page" && p.id!==target.id && p.url.startsWith("https://auth.openai.com/"));
    }
    assert(created,"No authentication popup");
    assert.equal(await evaluate("performance.timeOrigin"),before);
    console.log("PASS separate authentication webview and unchanged main");
    console.log("PASS live stylesheet application, cleanup and unchanged navigation");
  } finally { ws.close(); }
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
