// The pal invite page (/p/<code>): shows the invite or the broken-link note. It runs as soon as the parser reaches it,
// before the beta box below is laid out, so showing either one never pushes the page down (app.js runs deferred).
(() => {
  const m = location.pathname.match(/^\/p\/([A-Za-z0-9_-]{1,64})\/?$/);
  const code = m ? m[1] : null;
  if (!code) {
    document.querySelector("[data-no-code]").hidden = false;
    return;
  }
  document.querySelector("[data-invite-code]").textContent = code;
  document.querySelector("[data-has-code]").hidden = false;
  document.querySelector("[data-copy]")?.addEventListener("click", async (e) => {
    try { await navigator.clipboard.writeText(location.href); e.target.textContent = "Copied"; } catch { e.target.textContent = "Couldn't copy"; }
  });
})();
