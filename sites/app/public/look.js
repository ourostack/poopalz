// Before the page is drawn, so it never flashes the other look.
const dark = matchMedia("(prefers-color-scheme: dark)");
const look = () => document.documentElement.classList.toggle("dark", dark.matches);
look();
dark.addEventListener("change", look);
