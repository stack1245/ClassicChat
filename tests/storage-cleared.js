(() => {
  if (location.origin !== "https://chatgpt.com" || document.readyState === "loading") return false;
  const key = "classicchat-qa-__ID__";
  const prefix = "__Host-" + key + "=";
  if (document.cookie.split(/;\s*/).some(pair => pair.startsWith(prefix))) return false;
  if (localStorage.getItem(key) !== null) return false;
  const state = key + "-cleared";
  if (window[state] !== undefined) return window[state];
  window[state] = false;
  const request = indexedDB.open(key);
  request.onupgradeneeded = () => {
    // Only an absent database would require creation. Leave it absent.
    request.transaction.onabort = () => { window[state] = true; };
    request.transaction.abort();
  };
  request.onsuccess = () => request.result.close();
  return false;
})()
