"use strict";
const byId = id => document.getElementById(id);
const canvas = document.querySelector("canvas");
const context = canvas.getContext("2d");
const statusLine = byId("status");
const attach = byId("attach");
const source = document.createElement("canvas");
let crop, anchor, busy = false;

function resetCrop() {
  crop = [0, 0, source.width, source.height];
  context.drawImage(source, 0, 0);
  statusLine.textContent = "Drag to crop or attach the full image.";
}

async function choose() {
  const video = document.createElement("video");
  let stream, deadline;
  byId("choose").disabled = true;
  try {
    stream = await navigator.mediaDevices.getDisplayMedia({video:true, audio:false});
    video.srcObject = stream;
    video.muted = true;
    await Promise.race([
      video.play(),
      new Promise((_, reject) => { deadline = setTimeout(reject, 5000); })
    ]);
    if (!video.videoWidth || !video.videoHeight) throw Error();
    source.width = canvas.width = video.videoWidth;
    source.height = canvas.height = video.videoHeight;
    source.getContext("2d").drawImage(video, 0, 0);
    byId("welcome").hidden = true;
    byId("reset").hidden = canvas.hidden = attach.disabled = false;
    resetCrop();
  } catch {
    statusLine.textContent = "No image captured. Try again or use Snipping Tool and paste manually.";
  } finally {
    clearTimeout(deadline);
    stream?.getTracks().forEach(t => t.stop());
    video.srcObject = null;
    byId("choose").disabled = false;
  }
}
function point(e) {
  const r = canvas.getBoundingClientRect();
  return [[e.clientX-r.left,r.width,canvas.width],[e.clientY-r.top,r.height,canvas.height]]
    .map(([v,size,pixels])=>Math.max(0,Math.min(pixels,Math.round(v*pixels/size))));
}
canvas.onpointerdown = e => {
  if (busy || e.button || !e.isPrimary) return;
  canvas.setPointerCapture(e.pointerId);
  anchor = point(e);
  attach.disabled = true;
};
canvas.onpointermove = e => {
  if (!anchor || !e.isPrimary) return;
  const [a,b] = anchor, [c,d] = point(e);
  const [x,y,w,h] = crop = [Math.min(a,c),Math.min(b,d),Math.abs(c-a),Math.abs(d-b)];
  context.drawImage(source,0,0);
  context.fillStyle = "#0009";
  context.fillRect(0,0,canvas.width,canvas.height);
  if (w && h) context.drawImage(source,x,y,w,h,x,y,w,h);
  statusLine.textContent = w+" × "+h+" px";
};
canvas.onpointerup = e => {
  if (!anchor || !e.isPrimary) return;
  canvas.onpointermove(e);
  anchor = null;
  attach.disabled = !(crop[2] && crop[3]);
};
canvas.onpointercancel = () => { anchor = null; attach.disabled = true; };
byId("reset").onclick = () => { if (!busy) {resetCrop();attach.disabled=false;} };
async function finish(image) {
  if (busy) return;
  busy = true;
  attach.disabled = true;
  try {
    await window.__TAURI__.core.invoke("finish_capture",{image});
  } catch (error) {
    statusLine.textContent = String(error);
    busy = false;
    attach.disabled = !crop || !crop[2] || !crop[3];
  }
}
attach.onclick = () => {
  if (busy || attach.disabled) return;
  const [x,y,w,h] = crop;
  const out = document.createElement("canvas");
  out.width = w;
  out.height = h;
  out.getContext("2d").drawImage(source,x,y,w,h,0,0,w,h);
  finish(out.toDataURL("image/png").split(",")[1]);
};
byId("choose").onclick = choose;
byId("cancel").onclick = () => finish("cancel");
byId("system").onclick = () => finish("system");
window.onkeydown = e => {if(e.key==="Escape") finish("cancel");};
