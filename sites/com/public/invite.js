// The pal invite page (/p/<code>): shows the invite or the broken-link note. It runs as soon as the parser reaches it,
// before the beta box below is laid out, so showing either one never pushes the page down (app.js runs deferred).
(() => {
  const m = location.pathname.match(/^\/p\/([A-Za-z0-9_-]{1,64})\/?$/);
  const code = m ? m[1] : null;
  if (!code) {
    document.querySelector("[data-no-code]").hidden = false;
    const art = document.querySelector(".hero.invite .hero-art img");
    if (art) {
      // A new image, not a new src: an image keeps the old picture's shape until the new one loads, and the page would jump.
      const oh = Object.assign(new Image(348, 300), { src: "/img/pose-oh.svg", alt: "" });
      art.parentElement.classList.add("solo");
      art.replaceWith(oh);
    }
    return;
  }
  document.querySelector("[data-invite-code]").textContent = code;
  document.querySelector("[data-has-code]").hidden = false;
  // The app isn't here yet: put the invite on the clipboard, so it's there to paste after the install. The button is
  // further down the page than this script.
  addEventListener("DOMContentLoaded", () => {
    const get = document.querySelector("[data-get]");
    get.href = `/get?invite=${code}&go=1`;
    get.addEventListener("click", async (e) => {
      e.preventDefault();
      try { await navigator.clipboard.writeText(location.origin + location.pathname); } catch { /* The code is on the page too. */ }
      location.href = get.href;
    });
  });
  document.querySelector("[data-copy]")?.addEventListener("click", async (e) => {
    try { await navigator.clipboard.writeText(location.href); e.target.textContent = "Copied"; } catch { e.target.textContent = "Couldn't copy"; }
  });
})();
