// The invite page's button: puts the invite on the clipboard, so it's there to paste after the install, then goes on.
document.querySelector("[data-get]")?.addEventListener("click", async (e) => {
  e.preventDefault();
  const { href } = e.currentTarget;
  try { await navigator.clipboard.writeText(location.origin + location.pathname); } catch { /* The code is on the page too. */ }
  location.href = href;
});
// Who the invite was sent to stays with it on the way to the Android list (app.js reads it there).
document.querySelector("[data-android]")?.setAttribute("href", document.querySelector("[data-android]").getAttribute("href") + location.hash);
