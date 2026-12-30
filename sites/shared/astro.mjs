// How both sites are built. Each site's astro.config.mjs gives only its address.
import { fileURLToPath } from "node:url";
import react from "@astrojs/react";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "astro/config";
import { squircleCorners } from "./lib/ouro/squircle-corners.ts";
import { systemDark } from "./system-dark.mjs";

export const site = (address) => defineConfig({
  site: address,
  // Ouro HX's components are drawn when the site is built. None is given a client directive, so no page loads React.
  integrations: [react()],
  // Keeps the space between words that sit in different elements.
  compressHTML: true,
  // The sites' Content-Security-Policy refuses inline styles.
  build: { inlineStylesheets: "never" },
  devToolbar: { enabled: false },
  vite: {
    resolve: { alias: { "@": fileURLToPath(new URL(".", import.meta.url)) } },
    build: { assetsInlineLimit: 0, cssTarget: ["chrome111", "edge111", "firefox114", "safari16.4", "ios16.4"] },
    css: { postcss: { plugins: [squircleCorners(), systemDark()] } },
    plugins: [tailwindcss()],
  },
});
