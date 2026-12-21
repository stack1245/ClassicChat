"use strict";
const assert = require("node:assert/strict");
const { once } = require("node:events");
const { setTimeout: delay } = require("node:timers/promises");
const path = require("node:path");
const fs = require("node:fs");

async function run() {
  const id = process.env.CLASSICCHAT_TEST_ID;
  assert.match(id, /^[0-9a-f]{32}$/);
  const folder = path.join(process.env.LOCALAPPDATA, "io.github.stack1245.classicchat.qa"+id);
  assert.equal(process.env.WEBVIEW2_USER_DATA_FOLDER, folder);
  const marker = path.join(folder,"EBWebView","DevToolsActivePort");
  let port;
  for (let n=0; n<50; n++) {
    try {
      port = Number(fs.readFileSync(marker,"utf8").split("\n")[0]);
      if (port > 0) break;
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
    await delay(200);
  }
  assert(Number.isInteger(port) && port>0 && port<=65535);
  const pages = await (await fetch("http://127.0.0.1:"+port+"/json/list")).json();
  const local = pages.filter(page=>/^https?:\/\/tauri\.localhost\/settings\.html$/.test(page.url));
  assert.equal(local.length,1,"Expected exactly one settings page");
  const url = new URL(local[0].webSocketDebuggerUrl);
  assert.equal(url.hostname,"127.0.0.1");
  assert.equal(Number(url.port),port);
  const ws = new WebSocket(url);
  await once(ws,"open");
  let serial=0;
  async function send(method,params){
    const id=++serial;
    const response=new Promise((resolve,reject)=>{
      const timeout=setTimeout(()=>reject(Error(method+" timeout")),6000);
      function handle(event){
        const reply=JSON.parse(event.data);
        if(reply.id!==id)return;
        clearTimeout(timeout);
        ws.removeEventListener("message",handle);
        if(reply.error||reply.result.exceptionDetails) reject(Error(method+" failed"));
        else resolve(reply.result.result?.value);
      }
      ws.addEventListener("message",handle);
    });
    ws.send(JSON.stringify({id,method,params}));
    return response;
  }
  const read=expression=>send("Runtime.evaluate",{expression,returnByValue:true,awaitPromise:true});
  async function press(key,code,modifiers=0){
    for(const type of ["keyDown","keyUp"]){
      await send("Input.dispatchKeyEvent",{type,key,code:key,windowsVirtualKeyCode:code,modifiers,text:type==="keyDown" && key==="Enter"?"\r":""});
    }
  }
  try{
    for(const theme of ["light","dark"]){
      await send("Emulation.setEmulatedMedia",{features:[{name:"prefers-color-scheme",value:theme}]});
      for(const width of [520,380]){
        await send("Emulation.setDeviceMetricsOverride",{width,height:480,deviceScaleFactor:1,mobile:false});
        await delay(150);
        const metrics=await read("({width:innerWidth,overflow:document.documentElement.scrollWidth>document.documentElement.clientWidth,background:getComputedStyle(document.documentElement).backgroundColor})");
        assert.equal(metrics.width,width);
        assert(!metrics.overflow,"Horizontal overflow "+theme+" "+width);
        assert.equal(metrics.background,theme==="dark"?"rgb(10, 10, 10)":"rgb(255, 255, 255)");
        console.log("PASS settings",theme,width);
      }
    }
    await read("document.getElementById('shortcut').focus()");
    await press("Tab",9);
    assert.equal(await read("document.activeElement.id"),"record");
    await press("Enter",13);
    assert.equal(await read("document.getElementById('record').getAttribute('aria-pressed')"),"true");
    await press("Escape",27);
    assert.equal(await read("document.getElementById('record').getAttribute('aria-pressed')"),"false");
    await press("Enter",13);
    await press("F9",120,10);
    assert.equal(await read("document.activeElement.id"),"apply");
    assert.equal(await read("document.getElementById('shortcut').value"),"Ctrl+Shift+F9");
    await press("Enter",13);
    await delay(600);
    assert.equal(await read("window.__TAURI__.core.invoke('get_settings').then(s=>s.shortcut)"),"Ctrl+Shift+F9");
    console.log("PASS Tab, Enter, Escape, recording, Apply and settings IPC");
  } finally { ws.close(); }
}
run().catch(error=>{console.error(error.message);process.exitCode=1;});
