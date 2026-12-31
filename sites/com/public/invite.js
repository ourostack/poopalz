// The invite page's button: puts the invite on the clipboard, so it's there to paste after the install, then goes on.
document.querySelector("[data-get]")?.addEventListener("click", async (e) => {
  e.preventDefault();
  const { href } = e.currentTarget;
  try { await navigator.clipboard.writeText(location.origin + location.pathname); } catch { /* The code is on the page too. */ }
  location.href = href;
});
// The link can end in who it was sent to. It goes along to the Android list, while there is one (app.js reads it there),
// and leaves this address, so passing the page on won't share it.
if (location.hash) {
  const android = document.querySelector("[data-android]");
  android?.setAttribute("href", android.getAttribute("href") + location.hash);
  history.replaceState(null, "", location.pathname + location.search);
}
