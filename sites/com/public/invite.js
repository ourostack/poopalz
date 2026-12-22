// The invite page's button: puts the invite on the clipboard, so it's there to paste after the install, then goes on.
document.querySelector("[data-get]")?.addEventListener("click", async (e) => {
  e.preventDefault();
  const { href } = e.currentTarget;
  try { await navigator.clipboard.writeText(location.origin + location.pathname); } catch { /* The code is on the page too. */ }
  location.href = href;
});
