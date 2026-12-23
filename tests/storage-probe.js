(() => {
  if (location.origin !== "https://chatgpt.com" || document.readyState === "loading") return false;
  const key = "classicchat-qa-__ID__";
  const write = __WRITE__;
  const state = key + (write ? "-write" : "-read");
  // Non-authenticating marker in the disposable profile. No cookie contents
  // are passed back to the native test, only the combined boolean result.
  const marker = "__Host-" + key + "=shared";
  if (write && window[state] === undefined) {
    document.cookie = marker + "; Max-Age=1800; Path=/; Secure; SameSite=Lax";
    localStorage.setItem(key, "shared");
  }
  if (!document.cookie.split(/;\s*/).includes(marker)) return false;
  if (localStorage.getItem(key) !== "shared") return false;
  if (window[state] !== undefined) return window[state];
  window[state] = false;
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
