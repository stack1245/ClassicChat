(() => {
  if (location.origin !== "https://chatgpt.com" || document.readyState === "loading") return false;
  const key = "classicchat-qa-__ID__";
  const write = __WRITE__;
  const state = key + (write ? "-write" : "-read");
  if (window[state] !== undefined) return window[state];
  window[state] = false;
  if (write) localStorage.setItem(key, "shared");
  if (localStorage.getItem(key) !== "shared") return false;
  const request = indexedDB.open(key, 1);
  request.onupgradeneeded = () => {
    if (!write) return request.transaction.abort();
    request.result.createObjectStore("probe");
  };
  request.onsuccess = () => {
    const db = request.result;
    const tx = db.transaction("probe", write ? "readwrite" : "readonly");
    const store = tx.objectStore("probe");
    if (write) store.put("shared", key);
    const read = store.get(key);
    tx.oncomplete = () => {
      window[state] = read.result === "shared";
    };
    db.close();
  };
  return false;
})()
