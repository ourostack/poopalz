// How both sites are built. Each site's astro.config.mjs gives only its address. It sits beside components.json, where
// Ouro Current looks for squircleCorners().
import { fileURLToPath } from "node:url";
import react from "@astrojs/react";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "astro/config";
import { squircleCorners } from "./shared/lib/ouro/squircle-corners.ts";
import { curlyQuotes } from "./shared/curly.mjs";
import { systemDark } from "./shared/system-dark.mjs";

export const site = (address) => defineConfig({
  site: address,
  // Ouro HX's components are drawn when the site is built. None is given a client directive, so no page loads React.
  integrations: [react(), curlyQuotes()],
  // Keeps the space between words that sit in different elements.
  compressHTML: true,
  // The sites' Content-Security-Policy refuses inline styles.
  build: { inlineStylesheets: "never" },
  devToolbar: { enabled: false },
  vite: {
    resolve: { alias: { "@": fileURLToPath(new URL("./shared", import.meta.url)) } },
    build: { assetsInlineLimit: 0, cssTarget: ["chrome111", "edge111", "firefox114", "safari16.4", "ios16.4"] },
    css: { postcss: { plugins: [systemDark(), squircleCorners()] } },
    plugins: [tailwindcss()],
  },
});
