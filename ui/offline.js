(() => {
  const path = location.hash.slice(1);
  if (/^\/(?:auth\/logout|(?:g\/[\w-]+\/)?c\/[\w-]+)$/.test(path)) {
    document.querySelector('a').href = 'https://chatgpt.com' + path;
  }
})();
