const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const source = fs.readFileSync("ui/classic.js","utf8");
const css = fs.readFileSync("ui/classic.css","utf8");
for (const blocked of [false,true]) {
  test("Classic toggle, CSP blocked = "+blocked,()=>{
    const styles = new Set();
    const base = {};
    const document = {
      head:{append(node){styles.add(node);node.isConnected=true;node.sheet=!blocked;}},
      createElement(tag){assert.equal(tag,"style");return {remove(){styles.delete(this);this.isConnected=false;}}},
      adoptedStyleSheets:[base]
    };
    const window = {};
    window.top=window;
    const context = vm.createContext({document,window,location:{origin:"https://chatgpt.com"},
      CSSStyleSheet:class {replaceSync(text){assert.equal(text,css);}}});
    const apply = enabled=>vm.runInContext(source.replace("__CSS__",JSON.stringify(css))
      .replace("__ORIGIN__",JSON.stringify("https://chatgpt.com")).replace("__ENABLED__",String(enabled)),context);
    for(let i=0;i<3;i++){
      apply(true);apply(true);
      assert.equal(styles.size,blocked?0:1);
      assert.equal(document.adoptedStyleSheets.length,blocked?2:1);
      apply(false);apply(false);
      assert.equal(styles.size,0);
      assert.equal(document.adoptedStyleSheets.length,1);
      assert.equal(document.adoptedStyleSheets[0],base);
    }
    context.location.origin="https://auth.openai.com";
    apply(true);
    assert.equal(styles.size,0);
    assert.equal(document.adoptedStyleSheets.length,1);
  });
}
test("Settings only capability",()=>{
  const folder="src-tauri/capabilities/";
  assert.deepEqual(fs.readdirSync(folder),["local-ui.json"]);
  assert.deepEqual(JSON.parse(fs.readFileSync(folder+"local-ui.json")),{
    identifier:"local-ui",windows:["settings"],permissions:["core:default"]});
  assert.equal(JSON.parse(fs.readFileSync("src-tauri/tauri.conf.json")).app.security?.capabilities,undefined);
});
