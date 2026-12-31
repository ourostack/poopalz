// An app's look, chosen once. One small file beside the app's shared description names a theme and, where the app has a
// look of its own, the colours, corners and heading font it changes. This writes web's CSS, Android's Kotlin and Apple's
// Swift from it, and says whether each platform's pictures show it. The page is standard/hx/look.md.
//
// Apps run the released copy, `ouro-look.mts`, which holds every theme's values and needs only Node, so this imports
// nothing but node: modules.
import { mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { inflateSync } from "node:zlib";

type Modes<T> = { light: T; dark: T };

export interface LookThemes {
  /** The core release that holds them. */
  release: string;
  /** Every colour a look may change, by its token's name. */
  colors: readonly string[];
  themes: Record<string, {
    /** What the theme's stylesheet sets on the web. */
    css: Modes<Record<string, string>>;
    /** What a picture is read for: the page's colour and the main button's. `action` is the button's where it isn't the primary. */
    seen: Modes<{ background: string; primary: string; action?: string }>;
  }>;
}

/** The build fills this in (src/look-release.mts). */
const BUILT: LookThemes = {
 "release": "main at b6e23c7",
 "colors": [
  "background",
  "foreground",
  "card",
  "card-foreground",
  "popover",
  "popover-foreground",
  "primary",
  "primary-foreground",
  "secondary",
  "secondary-foreground",
  "muted",
  "muted-foreground",
  "accent",
  "accent-foreground",
  "destructive",
  "destructive-foreground",
  "border",
  "input",
  "ring",
  "success",
  "success-foreground",
  "warning",
  "warning-foreground",
  "chart-1",
  "chart-2",
  "chart-3",
  "chart-4",
  "chart-5",
  "avatar-1",
  "avatar-2",
  "avatar-3",
  "avatar-4",
  "avatar-5",
  "avatar-6",
  "avatar-7",
  "avatar-8",
  "sidebar",
  "sidebar-foreground",
  "sidebar-primary",
  "sidebar-primary-foreground",
  "sidebar-accent",
  "sidebar-accent-foreground",
  "sidebar-border",
  "sidebar-ring"
 ],
 "themes": {
  "pearl": {
   "css": {
    "light": {
     "--radius": "1.125rem",
     "--background": "#ffffff",
     "--foreground": "#1d1d1f",
     "--card": "#ffffff",
     "--card-foreground": "#1d1d1f",
     "--popover": "#ffffff",
     "--popover-foreground": "#1d1d1f",
     "--primary": "#0066cc",
     "--primary-foreground": "#ffffff",
     "--secondary": "#f2f2f5",
     "--secondary-foreground": "#1d1d1f",
     "--muted": "#f5f5f7",
     "--muted-foreground": "#6a6a6f",
     "--accent": "#ededf0",
     "--accent-foreground": "#1d1d1f",
     "--destructive": "#c8001e",
     "--border": "#e3e3e8",
     "--input": "#d2d2d7",
     "--ring": "#0071e3",
     "--chart-1": "#0066cc",
     "--chart-2": "#248a3d",
     "--chart-3": "#b07c00",
     "--chart-4": "#c8001e",
     "--chart-5": "#6a6a6f",
     "--sidebar": "#f5f5f7",
     "--sidebar-foreground": "#1d1d1f",
     "--sidebar-primary": "#0066cc",
     "--sidebar-primary-foreground": "#ffffff",
     "--sidebar-accent": "#e8e8ed",
     "--sidebar-accent-foreground": "#1d1d1f",
     "--sidebar-border": "#e3e3e8",
     "--sidebar-ring": "#0071e3",
     "--font-heading": "-apple-system, BlinkMacSystemFont, \"SF Pro Display\", \"Geist\", ui-sans-serif, system-ui, sans-serif",
     "--shadow-xs": "0 1px 1px rgb(0 0 0 / 0.04)",
     "--shadow-sm": "0 1px 2px rgb(0 0 0 / 0.05), 0 2px 6px rgb(0 0 0 / 0.04)",
     "--shadow-md": "0 2px 6px rgb(0 0 0 / 0.05), 0 8px 24px rgb(0 0 0 / 0.07)",
     "--shadow-lg": "0 4px 12px rgb(0 0 0 / 0.06), 0 18px 44px rgb(0 0 0 / 0.11)",
     "--shadow-xl": "0 8px 24px rgb(0 0 0 / 0.08), 0 32px 80px rgb(0 0 0 / 0.18)",
     "--ouro-backdrop-color": "#1d1d1f"
    },
    "dark": {
     "--background": "#000000",
     "--foreground": "#f5f5f7",
     "--card": "#1c1c1e",
     "--card-foreground": "#f5f5f7",
     "--popover": "#1c1c1e",
     "--popover-foreground": "#f5f5f7",
     "--primary": "#2997ff",
     "--primary-foreground": "#00172e",
     "--secondary": "#2c2c2e",
     "--secondary-foreground": "#f5f5f7",
     "--muted": "#1c1c1e",
     "--muted-foreground": "#a1a1a6",
     "--accent": "#2c2c2e",
     "--accent-foreground": "#f5f5f7",
     "--destructive": "#ff6961",
     "--border": "#2c2c2e",
     "--input": "#48484a",
     "--ring": "#2997ff",
     "--chart-1": "#2997ff",
     "--chart-2": "#30d158",
     "--chart-3": "#ffd60a",
     "--chart-4": "#ff6961",
     "--chart-5": "#a1a1a6",
     "--sidebar": "#0a0a0b",
     "--sidebar-foreground": "#f5f5f7",
     "--sidebar-primary": "#2997ff",
     "--sidebar-primary-foreground": "#00172e",
     "--sidebar-accent": "#2c2c2e",
     "--sidebar-accent-foreground": "#f5f5f7",
     "--sidebar-border": "#2c2c2e",
     "--sidebar-ring": "#2997ff",
     "--shadow-xs": "0 1px 1px rgb(0 0 0 / 0.4)",
     "--shadow-sm": "0 1px 2px rgb(0 0 0 / 0.4), 0 2px 6px rgb(0 0 0 / 0.3)",
     "--shadow-md": "0 2px 6px rgb(0 0 0 / 0.4), 0 8px 24px rgb(0 0 0 / 0.4)",
     "--shadow-lg": "0 4px 12px rgb(0 0 0 / 0.45), 0 18px 44px rgb(0 0 0 / 0.55)",
     "--shadow-xl": "0 8px 24px rgb(0 0 0 / 0.5), 0 32px 80px rgb(0 0 0 / 0.65)",
     "--ouro-backdrop-color": "#000000"
    }
   },
   "seen": {
    "light": {
     "background": "#ffffff",
     "primary": "#0066cc"
    },
    "dark": {
     "background": "#000000",
     "primary": "#2997ff"
    }
   }
  },
  "abyss": {
   "css": {
    "light": {
     "--radius": "1rem",
     "--background": "oklch(0.975 0.016 200)",
     "--foreground": "oklch(0.22 0.04 230)",
     "--card": "oklch(0.995 0.006 200)",
     "--card-foreground": "oklch(0.22 0.04 230)",
     "--popover": "oklch(0.995 0.006 200)",
     "--popover-foreground": "oklch(0.22 0.04 230)",
     "--primary": "oklch(0.5 0.1 210)",
     "--primary-foreground": "oklch(0.99 0.01 200)",
     "--secondary": "oklch(0.94 0.024 200)",
     "--secondary-foreground": "oklch(0.24 0.045 225)",
     "--muted": "oklch(0.945 0.022 200)",
     "--muted-foreground": "oklch(0.42 0.04 220)",
     "--accent": "oklch(0.92 0.05 190)",
     "--accent-foreground": "oklch(0.25 0.05 220)",
     "--destructive": "oklch(0.54 0.2 25)",
     "--border": "oklch(0.89 0.03 205)",
     "--input": "oklch(0.86 0.035 205)",
     "--ring": "oklch(0.58 0.12 205)",
     "--chart-1": "oklch(0.55 0.11 210)",
     "--chart-2": "oklch(0.66 0.12 175)",
     "--chart-3": "oklch(0.82 0.14 170)",
     "--chart-4": "oklch(0.6 0.15 300)",
     "--chart-5": "oklch(0.42 0.06 230)",
     "--sidebar": "oklch(0.96 0.02 200)",
     "--sidebar-foreground": "oklch(0.22 0.04 230)",
     "--sidebar-primary": "oklch(0.5 0.1 210)",
     "--sidebar-primary-foreground": "oklch(0.99 0.01 200)",
     "--sidebar-accent": "oklch(0.92 0.05 190)",
     "--sidebar-accent-foreground": "oklch(0.25 0.05 220)",
     "--sidebar-border": "oklch(0.89 0.03 205)",
     "--sidebar-ring": "oklch(0.58 0.12 205)",
     "--font-heading": "\"Space Grotesk\", ui-sans-serif, system-ui, sans-serif",
     "--shadow-xs": "0 1px 2px oklch(0.3 0.06 220 / 0.08)",
     "--shadow-sm": "0 1px 2px oklch(0.3 0.06 220 / 0.08), 0 2px 6px oklch(0.3 0.06 220 / 0.08)",
     "--shadow-md": "0 4px 14px -4px oklch(0.3 0.08 220 / 0.18)",
     "--shadow-lg": "0 18px 40px -12px oklch(0.3 0.1 215 / 0.28)",
     "--shadow-xl": "0 32px 72px -18px oklch(0.3 0.1 215 / 0.36)",
     "--ouro-backdrop-color": "oklch(0.2 0.05 225)"
    },
    "dark": {
     "--background": "oklch(0.115 0.018 230)",
     "--foreground": "oklch(0.95 0.02 195)",
     "--card": "oklch(0.15 0.03 225)",
     "--card-foreground": "oklch(0.95 0.02 195)",
     "--popover": "oklch(0.15 0.03 225)",
     "--popover-foreground": "oklch(0.95 0.02 195)",
     "--primary": "oklch(0.84 0.13 195)",
     "--primary-foreground": "oklch(0.16 0.04 235)",
     "--secondary": "oklch(0.2 0.04 220)",
     "--secondary-foreground": "oklch(0.95 0.02 195)",
     "--muted": "oklch(0.19 0.035 222)",
     "--muted-foreground": "oklch(0.82 0.035 200)",
     "--accent": "oklch(0.27 0.06 205)",
     "--accent-foreground": "oklch(0.95 0.02 195)",
     "--destructive": "oklch(0.72 0.17 20)",
     "--border": "oklch(0.27 0.05 210 / 0.7)",
     "--input": "oklch(0.33 0.05 220)",
     "--ring": "oklch(0.84 0.13 195)",
     "--chart-1": "oklch(0.84 0.13 195)",
     "--chart-2": "oklch(0.8 0.15 165)",
     "--chart-3": "oklch(0.86 0.17 160)",
     "--chart-4": "oklch(0.72 0.15 300)",
     "--chart-5": "oklch(0.55 0.05 220)",
     "--sidebar": "oklch(0.13 0.025 228)",
     "--sidebar-foreground": "oklch(0.95 0.02 195)",
     "--sidebar-primary": "oklch(0.84 0.13 195)",
     "--sidebar-primary-foreground": "oklch(0.16 0.04 235)",
     "--sidebar-accent": "oklch(0.27 0.06 205)",
     "--sidebar-accent-foreground": "oklch(0.95 0.02 195)",
     "--sidebar-border": "oklch(0.27 0.05 210 / 0.7)",
     "--sidebar-ring": "oklch(0.84 0.13 195)",
     "--shadow-xs": "0 0 0 1px oklch(0.84 0.13 195 / 0.08), 0 0 10px oklch(0.84 0.13 195 / 0.14)",
     "--shadow-sm": "0 0 0 1px oklch(0.84 0.13 195 / 0.1), 0 0 14px oklch(0.84 0.13 195 / 0.22)",
     "--shadow-md": "0 0 0 1px oklch(0.84 0.13 195 / 0.12), 0 0 22px -4px oklch(0.84 0.13 195 / 0.28)",
     "--shadow-lg": "0 0 0 1px oklch(0.84 0.13 195 / 0.1), 0 18px 44px -14px oklch(0.84 0.13 195 / 0.3)",
     "--shadow-xl": "0 0 0 1px oklch(0.84 0.13 195 / 0.12), 0 32px 80px -20px oklch(0.84 0.13 195 / 0.38)",
     "--ouro-backdrop-color": "oklch(0.06 0.02 235)"
    }
   },
   "seen": {
    "light": {
     "background": "#ebfafb",
     "primary": "#007283"
    },
    "dark": {
     "background": "#01060a",
     "primary": "#40e5e5"
    }
   }
  },
  "brass": {
   "css": {
    "light": {
     "--radius": "0.25rem",
     "--background": "oklch(0.972 0.014 85)",
     "--foreground": "oklch(0.25 0.035 50)",
     "--card": "oklch(0.99 0.01 85)",
     "--card-foreground": "oklch(0.25 0.035 50)",
     "--popover": "oklch(0.99 0.01 85)",
     "--popover-foreground": "oklch(0.25 0.035 50)",
     "--primary": "oklch(0.4 0.07 45)",
     "--primary-foreground": "oklch(0.975 0.016 85)",
     "--secondary": "oklch(0.935 0.022 80)",
     "--secondary-foreground": "oklch(0.27 0.04 50)",
     "--muted": "oklch(0.94 0.02 80)",
     "--muted-foreground": "oklch(0.42 0.04 55)",
     "--accent": "oklch(0.91 0.05 85)",
     "--accent-foreground": "oklch(0.28 0.045 50)",
     "--destructive": "oklch(0.5 0.17 28)",
     "--border": "oklch(0.86 0.03 75)",
     "--input": "oklch(0.82 0.035 75)",
     "--ring": "oklch(0.6 0.12 75)",
     "--chart-1": "oklch(0.45 0.07 45)",
     "--chart-2": "oklch(0.55 0.08 145)",
     "--chart-3": "oklch(0.72 0.13 80)",
     "--chart-4": "oklch(0.55 0.14 30)",
     "--chart-5": "oklch(0.38 0.04 50)",
     "--sidebar": "oklch(0.955 0.018 82)",
     "--sidebar-foreground": "oklch(0.25 0.035 50)",
     "--sidebar-primary": "oklch(0.4 0.07 45)",
     "--sidebar-primary-foreground": "oklch(0.975 0.016 85)",
     "--sidebar-accent": "oklch(0.91 0.05 85)",
     "--sidebar-accent-foreground": "oklch(0.28 0.045 50)",
     "--sidebar-border": "oklch(0.86 0.03 75)",
     "--sidebar-ring": "oklch(0.6 0.12 75)",
     "--font-heading": "\"Cormorant Garamond\", Georgia, \"Times New Roman\", serif",
     "--shadow-xs": "0 1px 1px oklch(0.25 0.035 50 / 0.08)",
     "--shadow-sm": "0 1px 0 oklch(0.25 0.035 50 / 0.06), 0 1px 3px oklch(0.25 0.035 50 / 0.1)",
     "--shadow-md": "0 2px 0 oklch(0.25 0.035 50 / 0.05), 0 6px 14px -4px oklch(0.25 0.035 50 / 0.16)",
     "--shadow-lg": "0 2px 0 oklch(0.25 0.035 50 / 0.05), 0 16px 34px -10px oklch(0.25 0.035 50 / 0.26)",
     "--shadow-xl": "0 3px 0 oklch(0.25 0.035 50 / 0.06), 0 28px 60px -16px oklch(0.25 0.035 50 / 0.36)",
     "--ouro-backdrop-color": "oklch(0.2 0.03 50)"
    },
    "dark": {
     "--background": "oklch(0.2 0.022 50)",
     "--foreground": "oklch(0.93 0.03 85)",
     "--card": "oklch(0.24 0.026 50)",
     "--card-foreground": "oklch(0.93 0.03 85)",
     "--popover": "oklch(0.24 0.026 50)",
     "--popover-foreground": "oklch(0.93 0.03 85)",
     "--primary": "oklch(0.79 0.12 80)",
     "--primary-foreground": "oklch(0.2 0.03 50)",
     "--secondary": "oklch(0.28 0.03 52)",
     "--secondary-foreground": "oklch(0.93 0.03 85)",
     "--muted": "oklch(0.27 0.028 52)",
     "--muted-foreground": "oklch(0.82 0.035 80)",
     "--accent": "oklch(0.32 0.05 70)",
     "--accent-foreground": "oklch(0.93 0.03 85)",
     "--destructive": "oklch(0.7 0.15 30)",
     "--border": "oklch(0.34 0.035 55)",
     "--input": "oklch(0.38 0.04 58)",
     "--ring": "oklch(0.79 0.12 80)",
     "--chart-1": "oklch(0.79 0.12 80)",
     "--chart-2": "oklch(0.72 0.09 145)",
     "--chart-3": "oklch(0.82 0.13 82)",
     "--chart-4": "oklch(0.7 0.14 35)",
     "--chart-5": "oklch(0.6 0.04 60)",
     "--sidebar": "oklch(0.22 0.024 50)",
     "--sidebar-foreground": "oklch(0.93 0.03 85)",
     "--sidebar-primary": "oklch(0.79 0.12 80)",
     "--sidebar-primary-foreground": "oklch(0.2 0.03 50)",
     "--sidebar-accent": "oklch(0.32 0.05 70)",
     "--sidebar-accent-foreground": "oklch(0.93 0.03 85)",
     "--sidebar-border": "oklch(0.34 0.035 55)",
     "--sidebar-ring": "oklch(0.79 0.12 80)",
     "--shadow-xs": "0 1px 1px oklch(0 0 0 / 0.3)",
     "--shadow-sm": "0 1px 0 oklch(0.79 0.12 80 / 0.06), 0 1px 3px oklch(0 0 0 / 0.35)",
     "--shadow-md": "0 1px 0 oklch(0.79 0.12 80 / 0.08), 0 6px 14px -4px oklch(0 0 0 / 0.45)",
     "--shadow-lg": "0 1px 0 oklch(0.79 0.12 80 / 0.1), 0 16px 34px -10px oklch(0 0 0 / 0.55)",
     "--shadow-xl": "0 1px 0 oklch(0.79 0.12 80 / 0.12), 0 28px 60px -16px oklch(0 0 0 / 0.65)",
     "--ouro-backdrop-color": "oklch(0.1 0.02 50)"
    }
   },
   "seen": {
    "light": {
     "background": "#faf5eb",
     "primary": "#673b26"
    },
    "dark": {
     "background": "#1e130d",
     "primary": "#e3b25a"
    }
   }
  },
  "chart": {
   "css": {
    "light": {
     "--radius": "0.125rem",
     "--background": "oklch(0.955 0.028 85)",
     "--foreground": "oklch(0.25 0.045 262)",
     "--card": "oklch(0.972 0.022 86)",
     "--card-foreground": "oklch(0.25 0.045 262)",
     "--popover": "oklch(0.972 0.022 86)",
     "--popover-foreground": "oklch(0.25 0.045 262)",
     "--primary": "oklch(0.33 0.075 262)",
     "--primary-foreground": "oklch(0.965 0.024 86)",
     "--secondary": "oklch(0.92 0.034 82)",
     "--secondary-foreground": "oklch(0.27 0.05 262)",
     "--muted": "oklch(0.925 0.032 82)",
     "--muted-foreground": "oklch(0.45 0.045 60)",
     "--accent": "oklch(0.89 0.05 78)",
     "--accent-foreground": "oklch(0.27 0.05 262)",
     "--destructive": "oklch(0.5 0.16 28)",
     "--success": "oklch(0.49 0.12 150)",
     "--warning": "oklch(0.52 0.14 50)",
     "--border": "oklch(0.8 0.04 75)",
     "--input": "oklch(0.74 0.045 72)",
     "--ring": "oklch(0.45 0.1 262)",
     "--chart-1": "oklch(0.38 0.08 262)",
     "--chart-2": "oklch(0.52 0.08 160)",
     "--chart-3": "oklch(0.7 0.12 70)",
     "--chart-4": "oklch(0.55 0.15 30)",
     "--chart-5": "oklch(0.45 0.04 60)",
     "--sidebar": "oklch(0.94 0.03 84)",
     "--sidebar-foreground": "oklch(0.25 0.045 262)",
     "--sidebar-primary": "oklch(0.33 0.075 262)",
     "--sidebar-primary-foreground": "oklch(0.965 0.024 86)",
     "--sidebar-accent": "oklch(0.89 0.05 78)",
     "--sidebar-accent-foreground": "oklch(0.27 0.05 262)",
     "--sidebar-border": "oklch(0.8 0.04 75)",
     "--sidebar-ring": "oklch(0.45 0.1 262)",
     "--font-heading": "\"Chart Fell\", Georgia, \"Times New Roman\", serif",
     "--shadow-xs": "1px 1px 0 oklch(0.25 0.045 262 / 0.18)",
     "--shadow-sm": "2px 2px 0 oklch(0.25 0.045 262 / 0.2)",
     "--shadow-md": "3px 3px 0 oklch(0.25 0.045 262 / 0.22)",
     "--shadow-lg": "4px 4px 0 oklch(0.25 0.045 262 / 0.24)",
     "--shadow-xl": "6px 6px 0 oklch(0.25 0.045 262 / 0.28)",
     "--ouro-backdrop-color": "oklch(0.25 0.045 262)"
    },
    "dark": {
     "--background": "oklch(0.21 0.035 262)",
     "--foreground": "oklch(0.93 0.035 85)",
     "--card": "oklch(0.25 0.04 262)",
     "--card-foreground": "oklch(0.93 0.035 85)",
     "--popover": "oklch(0.25 0.04 262)",
     "--popover-foreground": "oklch(0.93 0.035 85)",
     "--primary": "oklch(0.87 0.07 85)",
     "--primary-foreground": "oklch(0.22 0.04 262)",
     "--secondary": "oklch(0.29 0.045 262)",
     "--secondary-foreground": "oklch(0.93 0.035 85)",
     "--muted": "oklch(0.28 0.042 262)",
     "--muted-foreground": "oklch(0.79 0.04 82)",
     "--accent": "oklch(0.33 0.055 262)",
     "--accent-foreground": "oklch(0.93 0.035 85)",
     "--destructive": "oklch(0.72 0.15 30)",
     "--success": "#4ade80",
     "--warning": "#fbbf24",
     "--border": "oklch(0.4 0.045 262)",
     "--input": "oklch(0.45 0.045 262)",
     "--ring": "oklch(0.87 0.07 85)",
     "--chart-1": "oklch(0.87 0.07 85)",
     "--chart-2": "oklch(0.72 0.09 160)",
     "--chart-3": "oklch(0.8 0.12 72)",
     "--chart-4": "oklch(0.72 0.14 32)",
     "--chart-5": "oklch(0.6 0.04 262)",
     "--sidebar": "oklch(0.23 0.038 262)",
     "--sidebar-foreground": "oklch(0.93 0.035 85)",
     "--sidebar-primary": "oklch(0.87 0.07 85)",
     "--sidebar-primary-foreground": "oklch(0.22 0.04 262)",
     "--sidebar-accent": "oklch(0.33 0.055 262)",
     "--sidebar-accent-foreground": "oklch(0.93 0.035 85)",
     "--sidebar-border": "oklch(0.4 0.045 262)",
     "--sidebar-ring": "oklch(0.87 0.07 85)",
     "--shadow-xs": "1px 1px 0 oklch(0.06 0.02 262 / 0.5)",
     "--shadow-sm": "2px 2px 0 oklch(0.06 0.02 262 / 0.55)",
     "--shadow-md": "3px 3px 0 oklch(0.06 0.02 262 / 0.6)",
     "--shadow-lg": "4px 4px 0 oklch(0.06 0.02 262 / 0.65)",
     "--shadow-xl": "6px 6px 0 oklch(0.06 0.02 262 / 0.7)",
     "--ouro-backdrop-color": "oklch(0.08 0.02 262)"
    }
   },
   "seen": {
    "light": {
     "background": "#f9efdb",
     "primary": "#1f345c"
    },
    "dark": {
     "background": "#0f1828",
     "primary": "#e9d1a0"
    }
   }
  },
  "cookbook": {
   "css": {
    "light": {
     "--font-sj-display": "\"Fraunces\", Georgia, \"Times New Roman\", serif",
     "--font-sj-body": "\"Source Serif 4\", Georgia, \"Times New Roman\", serif",
     "--font-sj-ui": "\"IBM Plex Sans Condensed\", \"Avenir Next Condensed\", ui-sans-serif, system-ui, sans-serif",
     "--sj-bone": "#fbfaf4",
     "--sj-bone-lift": "#fffefa",
     "--sj-vellum": "#e8e9df",
     "--sj-charcoal": "#28231d",
     "--sj-charcoal-soft": "#635d54",
     "--sj-brass": "#9b6834",
     "--sj-action": "#28231d",
     "--sj-action-deep": "#1f1b17",
     "--sj-on-action": "var(--sj-bone)",
     "--sj-action-hover": "var(--sj-action-deep)",
     "--sj-action-disabled": "#6b655c",
     "--sj-on-action-disabled": "var(--sj-bone)",
     "--sj-tomato": "#a24a38",
     "--sj-herb": "#596a4f",
     "--sj-ink": "var(--sj-charcoal)",
     "--sj-ink-soft": "var(--sj-charcoal-soft)",
     "--sj-paper": "var(--sj-bone)",
     "--sj-page": "var(--sj-bone)",
     "--sj-panel": "color-mix(in srgb, var(--sj-bone-lift) 88%, transparent)",
     "--sj-panel-solid": "var(--sj-bone-lift)",
     "--sj-field": "color-mix(in srgb, var(--sj-bone-lift) 94%, var(--sj-vellum))",
     "--sj-flour": "var(--sj-vellum)",
     "--sj-border": "color-mix(in srgb, var(--sj-charcoal) 18%, transparent)",
     "--sj-border-strong": "color-mix(in srgb, var(--sj-charcoal) 32%, transparent)",
     "--sj-on-photo": "var(--sj-bone)",
     "--sj-on-photo-muted": "color-mix(in srgb, var(--sj-bone) 76%, transparent)",
     "--sj-on-photo-soft": "color-mix(in srgb, var(--sj-bone) 62%, transparent)",
     "--sj-on-photo-warm": "color-mix(in srgb, var(--sj-bone) 78%, var(--sj-brass))",
     "--sj-photo-charcoal": "#211f1b",
     "--sj-photo-shade": "color-mix(in srgb, var(--sj-photo-charcoal) 82%, transparent)",
     "--sj-photo-shade-soft": "color-mix(in srgb, var(--sj-photo-charcoal) 42%, transparent)",
     "--sj-photo-glass": "color-mix(in srgb, var(--sj-bone) 10%, transparent)",
     "--sj-photo-line": "color-mix(in srgb, var(--sj-bone) 24%, transparent)",
     "--sj-photo-action": "#d6a46a",
     "--sj-photo-action-hover": "#e2b57f",
     "--sj-on-photo-action": "var(--sj-photo-charcoal)",
     "--sj-shadow": "0 24px 80px color-mix(in srgb, var(--sj-charcoal) 14%, transparent)",
     "--sj-shadow-soft": "0 12px 36px color-mix(in srgb, var(--sj-charcoal) 8%, transparent)",
     "--sj-radius-control": "0.375rem",
     "--sj-radius-small": "0.25rem",
     "--sj-radius-surface": "0.5rem",
     "--sj-radius-photo": "0.5rem",
     "--sj-radius-hero": "0.5rem",
     "--warning": "#b05109",
     "--warning-foreground": "#ffffff",
     "--ouro-spring-duration": "750ms",
     "--ouro-ease-spring": "linear(0, 0.0663, 0.2105, 0.3763, 0.5332, 0.6669, 0.7733, 0.8533, 0.9107, 0.9499, 0.9754, 0.9911, 1, 1.0044, 1.0061, 1.0062, 1.0055, 1.0045, 1.0035, 1.0026, 1.0018, 1.0012, 1.0008, 1, 1)",
     "--ouro-duration-fast": "150ms",
     "--ouro-duration-base": "200ms",
     "--ouro-duration-slow": "300ms",
     "--ouro-press-scale": "0.97",
     "--ouro-backdrop-color": "#18181b",
     "--ouro-backdrop-max": "0.4",
     "--ouro-layer": "50",
     "--ouro-ease-out": "cubic-bezier(0.23, 1, 0.32, 1)",
     "--ouro-ease-in-out": "cubic-bezier(0.77, 0, 0.175, 1)",
     "--ouro-ease-drawer": "cubic-bezier(0.32, 0.72, 0, 1)",
     "--ouro-duration-press": "160ms",
     "--ouro-duration-sheet": "500ms",
     "--ouro-duration-draw": "240ms",
     "--ouro-shadow-sheet-bottom": "0 -1px 0 color-mix(in oklab, var(--border) 60%, transparent), 0 -8px 32px rgb(0 0 0 / 0.12)",
     "--ouro-shadow-sheet-top": "0 1px 0 color-mix(in oklab, var(--border) 60%, transparent), 0 8px 32px rgb(0 0 0 / 0.12)",
     "--ouro-shadow-sheet-left": "8px 0 32px rgb(0 0 0 / 0.12)",
     "--ouro-shadow-sheet-right": "-8px 0 32px rgb(0 0 0 / 0.12)",
     "--background": "var(--sj-paper)",
     "--foreground": "var(--sj-ink)",
     "--card": "var(--sj-panel-solid)",
     "--card-foreground": "var(--sj-ink)",
     "--popover": "var(--sj-panel-solid)",
     "--popover-foreground": "var(--sj-ink)",
     "--primary": "var(--sj-brass)",
     "--primary-foreground": "var(--sj-paper)",
     "--ouro-action": "var(--sj-action)",
     "--ouro-action-foreground": "var(--sj-on-action)",
     "--ouro-action-hover": "var(--sj-action-hover)",
     "--ouro-action-active": "var(--sj-action-hover)",
     "--ouro-action-disabled": "var(--sj-action-disabled)",
     "--ouro-action-disabled-foreground": "var(--sj-on-action-disabled)",
     "--ouro-action-disabled-opacity": "1",
     "--secondary": "var(--sj-flour)",
     "--secondary-foreground": "var(--sj-ink)",
     "--muted": "var(--sj-flour)",
     "--muted-foreground": "var(--sj-ink-soft)",
     "--accent": "var(--sj-flour)",
     "--accent-foreground": "var(--sj-ink)",
     "--destructive": "var(--sj-tomato)",
     "--destructive-foreground": "var(--sj-paper)",
     "--success": "var(--sj-herb)",
     "--success-foreground": "var(--sj-paper)",
     "--border": "var(--sj-border)",
     "--input": "var(--sj-border-strong)",
     "--ring": "var(--sj-brass)",
     "--radius": "var(--sj-radius-control)",
     "--font-heading": "var(--font-sj-display)",
     "--chart-1": "var(--sj-brass)",
     "--chart-2": "var(--sj-herb)",
     "--chart-3": "var(--sj-brass)",
     "--chart-4": "var(--sj-tomato)",
     "--chart-5": "var(--sj-ink-soft)",
     "--sidebar": "var(--sj-page)",
     "--sidebar-foreground": "var(--sj-ink)",
     "--sidebar-primary": "var(--sj-brass)",
     "--sidebar-primary-foreground": "var(--sj-paper)",
     "--sidebar-accent": "var(--sj-flour)",
     "--sidebar-accent-foreground": "var(--sj-ink)",
     "--sidebar-border": "var(--sj-border)",
     "--sidebar-ring": "var(--sj-brass)",
     "--shadow-xs": "0 1px 2px color-mix(in srgb, var(--sj-charcoal) 8%, transparent)",
     "--shadow-sm": "0 1px 3px color-mix(in srgb, var(--sj-charcoal) 10%, transparent)",
     "--shadow-md": "var(--sj-shadow-soft)",
     "--shadow-lg": "var(--sj-shadow-soft)",
     "--shadow-xl": "var(--sj-shadow)",
     "--ouro-control-radius": "9999px",
     "--ouro-control-corner-shape": "superellipse(1.05)",
     "--ouro-cover-from": "var(--sj-vellum)",
     "--ouro-cover-to": "color-mix(in srgb, var(--sj-brass) 32%, transparent)"
    },
    "dark": {
     "--sj-bone": "#f2eee6",
     "--sj-bone-lift": "#282522",
     "--sj-vellum": "#34302b",
     "--sj-charcoal": "#1f1d1a",
     "--sj-charcoal-soft": "#c8c0b4",
     "--sj-brass": "#c4945c",
     "--sj-action": "#b9854b",
     "--sj-action-deep": "#95683a",
     "--sj-on-action": "var(--sj-charcoal)",
     "--sj-action-hover": "#cc9a62",
     "--sj-action-disabled": "#463d33",
     "--sj-on-action-disabled": "var(--sj-charcoal-soft)",
     "--sj-tomato": "#e58263",
     "--sj-herb": "#a4b578",
     "--sj-ink": "var(--sj-bone)",
     "--sj-ink-soft": "var(--sj-charcoal-soft)",
     "--sj-paper": "var(--sj-charcoal)",
     "--sj-page": "#1e1c19",
     "--sj-panel": "color-mix(in srgb, var(--sj-bone-lift) 84%, transparent)",
     "--sj-panel-solid": "var(--sj-bone-lift)",
     "--sj-field": "color-mix(in srgb, var(--sj-charcoal) 82%, var(--sj-vellum))",
     "--sj-flour": "var(--sj-vellum)",
     "--sj-border": "color-mix(in srgb, var(--sj-bone) 16%, transparent)",
     "--sj-border-strong": "color-mix(in srgb, var(--sj-bone) 28%, transparent)",
     "--sj-on-photo": "#f1e6d3",
     "--sj-on-photo-muted": "color-mix(in srgb, var(--sj-on-photo) 76%, transparent)",
     "--sj-on-photo-soft": "color-mix(in srgb, var(--sj-on-photo) 62%, transparent)",
     "--sj-on-photo-warm": "color-mix(in srgb, var(--sj-on-photo) 78%, var(--sj-brass))",
     "--sj-photo-charcoal": "#1d1915",
     "--sj-photo-shade": "color-mix(in srgb, var(--sj-photo-charcoal) 84%, transparent)",
     "--sj-photo-shade-soft": "color-mix(in srgb, var(--sj-photo-charcoal) 46%, transparent)",
     "--sj-photo-glass": "color-mix(in srgb, var(--sj-on-photo) 10%, transparent)",
     "--sj-photo-line": "color-mix(in srgb, var(--sj-on-photo) 22%, transparent)",
     "--sj-shadow": "0 28px 90px color-mix(in srgb, var(--sj-photo-charcoal) 56%, transparent)",
     "--sj-shadow-soft": "0 16px 44px color-mix(in srgb, var(--sj-photo-charcoal) 42%, transparent)",
     "--warning": "#fbbf24",
     "--warning-foreground": "#000000",
     "--ouro-backdrop-color": "#000000",
     "--background": "var(--sj-paper)",
     "--foreground": "var(--sj-ink)",
     "--card": "var(--sj-panel-solid)",
     "--card-foreground": "var(--sj-ink)",
     "--popover": "var(--sj-panel-solid)",
     "--popover-foreground": "var(--sj-ink)",
     "--primary": "var(--sj-brass)",
     "--primary-foreground": "var(--sj-paper)",
     "--ouro-action": "var(--sj-action)",
     "--ouro-action-foreground": "var(--sj-on-action)",
     "--ouro-action-hover": "var(--sj-action-hover)",
     "--ouro-action-active": "var(--sj-action-hover)",
     "--ouro-action-disabled": "var(--sj-action-disabled)",
     "--ouro-action-disabled-foreground": "var(--sj-on-action-disabled)",
     "--ouro-action-disabled-opacity": "1",
     "--secondary": "var(--sj-flour)",
     "--secondary-foreground": "var(--sj-ink)",
     "--muted": "var(--sj-flour)",
     "--muted-foreground": "var(--sj-ink-soft)",
     "--accent": "var(--sj-flour)",
     "--accent-foreground": "var(--sj-ink)",
     "--destructive": "var(--sj-tomato)",
     "--destructive-foreground": "var(--sj-paper)",
     "--success": "var(--sj-herb)",
     "--success-foreground": "var(--sj-paper)",
     "--border": "var(--sj-border)",
     "--input": "var(--sj-border-strong)",
     "--ring": "var(--sj-brass)",
     "--radius": "var(--sj-radius-control)",
     "--font-heading": "var(--font-sj-display)",
     "--chart-1": "var(--sj-brass)",
     "--chart-2": "var(--sj-herb)",
     "--chart-3": "var(--sj-brass)",
     "--chart-4": "var(--sj-tomato)",
     "--chart-5": "var(--sj-ink-soft)",
     "--sidebar": "var(--sj-page)",
     "--sidebar-foreground": "var(--sj-ink)",
     "--sidebar-primary": "var(--sj-brass)",
     "--sidebar-primary-foreground": "var(--sj-paper)",
     "--sidebar-accent": "var(--sj-flour)",
     "--sidebar-accent-foreground": "var(--sj-ink)",
     "--sidebar-border": "var(--sj-border)",
     "--sidebar-ring": "var(--sj-brass)",
     "--shadow-xs": "0 1px 2px color-mix(in srgb, var(--sj-charcoal) 8%, transparent)",
     "--shadow-sm": "0 1px 3px color-mix(in srgb, var(--sj-charcoal) 10%, transparent)",
     "--shadow-md": "var(--sj-shadow-soft)",
     "--shadow-lg": "var(--sj-shadow-soft)",
     "--shadow-xl": "var(--sj-shadow)",
     "--ouro-control-radius": "9999px",
     "--ouro-control-corner-shape": "superellipse(1.05)",
     "--ouro-cover-from": "var(--sj-vellum)",
     "--ouro-cover-to": "color-mix(in srgb, var(--sj-brass) 32%, transparent)"
    }
   },
   "seen": {
    "light": {
     "background": "#fbfaf4",
     "primary": "#9b6834",
     "action": "#28231d"
    },
    "dark": {
     "background": "#1f1d1a",
     "primary": "#c4945c",
     "action": "#b9854b"
    }
   }
  },
  "coral": {
   "css": {
    "light": {
     "--radius": "1.25rem",
     "--background": "oklch(0.975 0.018 75)",
     "--foreground": "oklch(0.27 0.04 30)",
     "--card": "oklch(0.992 0.01 75)",
     "--card-foreground": "oklch(0.27 0.04 30)",
     "--popover": "oklch(0.992 0.01 75)",
     "--popover-foreground": "oklch(0.27 0.04 30)",
     "--primary": "oklch(0.54 0.17 32)",
     "--primary-foreground": "oklch(0.99 0.008 75)",
     "--secondary": "oklch(0.94 0.026 70)",
     "--secondary-foreground": "oklch(0.29 0.045 30)",
     "--muted": "oklch(0.945 0.024 70)",
     "--muted-foreground": "oklch(0.49 0.05 35)",
     "--accent": "oklch(0.93 0.045 45)",
     "--accent-foreground": "oklch(0.3 0.06 30)",
     "--destructive": "oklch(0.5 0.19 22)",
     "--border": "oklch(0.9 0.03 60)",
     "--input": "oklch(0.86 0.035 55)",
     "--ring": "oklch(0.64 0.16 32)",
     "--chart-1": "oklch(0.6 0.17 32)",
     "--chart-2": "oklch(0.6 0.1 165)",
     "--chart-3": "oklch(0.79 0.14 78)",
     "--chart-4": "oklch(0.6 0.12 300)",
     "--chart-5": "oklch(0.45 0.05 40)",
     "--sidebar": "oklch(0.96 0.022 72)",
     "--sidebar-foreground": "oklch(0.27 0.04 30)",
     "--sidebar-primary": "oklch(0.54 0.17 32)",
     "--sidebar-primary-foreground": "oklch(0.99 0.008 75)",
     "--sidebar-accent": "oklch(0.93 0.045 45)",
     "--sidebar-accent-foreground": "oklch(0.3 0.06 30)",
     "--sidebar-border": "oklch(0.9 0.03 60)",
     "--sidebar-ring": "oklch(0.64 0.16 32)",
     "--font-heading": "\"Nunito\", ui-rounded, ui-sans-serif, system-ui, sans-serif",
     "--shadow-xs": "0 1px 2px oklch(0.45 0.08 35 / 0.08)",
     "--shadow-sm": "0 2px 6px -1px oklch(0.45 0.08 35 / 0.12)",
     "--shadow-md": "0 6px 16px -4px oklch(0.45 0.08 35 / 0.16)",
     "--shadow-lg": "0 16px 36px -10px oklch(0.45 0.1 35 / 0.24)",
     "--shadow-xl": "0 28px 64px -16px oklch(0.45 0.1 35 / 0.32)",
     "--ouro-backdrop-color": "oklch(0.25 0.05 30)"
    },
    "dark": {
     "--background": "oklch(0.21 0.035 168)",
     "--foreground": "oklch(0.95 0.02 90)",
     "--card": "oklch(0.25 0.04 166)",
     "--card-foreground": "oklch(0.95 0.02 90)",
     "--popover": "oklch(0.25 0.04 166)",
     "--popover-foreground": "oklch(0.95 0.02 90)",
     "--primary": "oklch(0.77 0.14 35)",
     "--primary-foreground": "oklch(0.2 0.04 168)",
     "--secondary": "oklch(0.29 0.042 166)",
     "--secondary-foreground": "oklch(0.95 0.02 90)",
     "--muted": "oklch(0.28 0.04 166)",
     "--muted-foreground": "oklch(0.79 0.04 120)",
     "--accent": "oklch(0.33 0.055 160)",
     "--accent-foreground": "oklch(0.95 0.02 90)",
     "--destructive": "oklch(0.73 0.16 22)",
     "--border": "oklch(0.36 0.045 165)",
     "--input": "oklch(0.41 0.045 165)",
     "--ring": "oklch(0.77 0.14 35)",
     "--chart-1": "oklch(0.77 0.14 35)",
     "--chart-2": "oklch(0.76 0.11 165)",
     "--chart-3": "oklch(0.83 0.14 80)",
     "--chart-4": "oklch(0.74 0.12 300)",
     "--chart-5": "oklch(0.6 0.04 140)",
     "--sidebar": "oklch(0.23 0.038 167)",
     "--sidebar-foreground": "oklch(0.95 0.02 90)",
     "--sidebar-primary": "oklch(0.77 0.14 35)",
     "--sidebar-primary-foreground": "oklch(0.2 0.04 168)",
     "--sidebar-accent": "oklch(0.33 0.055 160)",
     "--sidebar-accent-foreground": "oklch(0.95 0.02 90)",
     "--sidebar-border": "oklch(0.36 0.045 165)",
     "--sidebar-ring": "oklch(0.77 0.14 35)",
     "--shadow-xs": "0 1px 2px oklch(0 0 0 / 0.3)",
     "--shadow-sm": "0 2px 6px -1px oklch(0 0 0 / 0.35)",
     "--shadow-md": "0 6px 16px -4px oklch(0 0 0 / 0.4)",
     "--shadow-lg": "0 16px 36px -10px oklch(0 0 0 / 0.5)",
     "--shadow-xl": "0 28px 64px -16px oklch(0 0 0 / 0.6)",
     "--ouro-backdrop-color": "oklch(0.1 0.03 168)"
    }
   },
   "seen": {
    "light": {
     "background": "#fef5ea",
     "primary": "#bd3b26"
    },
    "dark": {
     "background": "#051d15",
     "primary": "#ff9176"
    }
   }
  }
 }
};

export interface Look {
  theme: string;
  light: Record<string, string>;
  dark: Record<string, string>;
  /** Corners, in pixels on the web, points on Apple and dp on Android. */
  radius?: number;
  controlRadius?: number;
  /** The heading's font families, most preferred first. */
  heading?: string[];
}

const KEYS = ["theme", "light", "dark", "radius", "control-radius", "font-heading"];
const isColors = (x: unknown): x is Record<string, unknown> => typeof x === "object" && x !== null && !Array.isArray(x);

/** Reads a look, or throws with everything that's wrong with it. */
export function readLook(text: string, built: LookThemes = BUILT): Look {
  const file = JSON.parse(text) as Record<string, unknown>;
  const wrong: string[] = [];
  const names = Object.keys(built.themes);
  if (!names.includes(file.theme as string)) wrong.push(`"theme" is ${JSON.stringify(file.theme)}. Fix: ${names.join(", ")}.`);
  for (const key of Object.keys(file)) if (!KEYS.includes(key) && key !== "$schema") wrong.push(`"${key}" isn't part of a look. Fix: ${KEYS.join(", ")}.`);
  const colors = (mode: "light" | "dark") => {
    const given = file[mode] ?? {};
    if (!isColors(given)) {
      wrong.push(`"${mode}" isn't a list of colours by name.`);
      return {};
    }
    for (const [name, value] of Object.entries(given)) {
      if (!built.colors.includes(name)) wrong.push(`${mode} "${name}" isn't a colour. Fix: ${built.colors.join(", ")}.`);
      if (typeof value !== "string" || !/^#[\da-f]{6}$/i.test(value)) wrong.push(`${mode} "${name}" is ${JSON.stringify(value)}. Fix: write it as #rrggbb.`);
    }
    return given as Record<string, string>;
  };
  const [light, dark] = [colors("light"), colors("dark")];
  if ((light.primary || light["primary-foreground"]) && built.themes[file.theme as string]?.seen.light.action) wrong.push(`${file.theme}'s main button has a colour that isn't its "primary", so a look can't change it. Fix: start from another theme.`);
  // A colour changed in one mode alone would leave the theme's own beside it in the other.
  for (const [mode, has, other] of [["dark", dark, light], ["light", light, dark]] as const) {
    for (const name of Object.keys(other)) if (!(name in has)) wrong.push(`"${name}" has no ${mode} colour. Fix: give it one in both.`);
  }
  for (const key of ["radius", "control-radius"]) {
    const value = file[key];
    if (value !== undefined && !(typeof value === "number" && value >= 0)) wrong.push(`"${key}" is ${JSON.stringify(value)}. Fix: a number from 0.`);
  }
  const heading = file["font-heading"];
  if (heading !== undefined && !(Array.isArray(heading) && heading.length > 0 && heading.every((f) => typeof f === "string" && /^[\w -]+$/.test(f)))) {
    wrong.push(`"font-heading" is ${JSON.stringify(heading)}. Fix: a list of font names, the one to try first at the front.`);
  }
  if (wrong.length) throw new Error(wrong.join("\n"));
  return {
    theme: file.theme as string,
    light,
    dark,
    ...(file.radius === undefined ? {} : { radius: file.radius as number }),
    ...(file["control-radius"] === undefined ? {} : { controlRadius: file["control-radius"] as number }),
    ...(heading === undefined ? {} : { heading: heading as string[] }),
  };
}

const made = (built: LookThemes) => `Made from the app's look by Ouro UI core ${built.release}'s ouro-look.mts. Don't edit it: change the look and run that again.`;
const camel = (name: string) => name.replace(/-(\w)/g, (_, c: string) => c.toUpperCase());
const capital = (name: string) => name.charAt(0).toUpperCase() + name.slice(1);
const decimal = (x: number) => (Number.isInteger(x) ? `${x}.0` : String(Math.round(x * 10000) / 10000));
const changes = (look: Look) => Object.keys(look.light).length > 0;

/** The web's stylesheet: shadcn's variables, as `ouro-theme` sets them, for any theme or an app's own look. */
export function webLook(look: Look, built: LookThemes = BUILT): string {
  const { css } = built.themes[look.theme]!;
  const own = (mode: "light" | "dark") => Object.fromEntries(Object.entries(look[mode]).map(([name, value]) => [`--${name}`, value.toLowerCase()]));
  const generic = /^(?:-apple-system|BlinkMacSystemFont|(?:ui-)?(?:sans-serif|serif|monospace|rounded)|system-ui|cursive)$/;
  const shape = {
    ...(look.radius === undefined ? {} : { "--radius": `${look.radius / 16}rem` }),
    ...(look.controlRadius === undefined ? {} : {
      "--ouro-control-radius": `${look.controlRadius}px`,
      // A capsule's corner, as Cookbook draws it. No control is 200 pixels tall.
      "--ouro-control-corner-shape": look.controlRadius >= 100 ? "superellipse(1.05)" : "var(--ouro-corner-shape)",
    }),
    ...(look.heading === undefined ? {} : { "--font-heading": look.heading.map((f) => (generic.test(f) ? f : `"${f}"`)).join(", ") }),
  };
  const block = (selector: string, values: Record<string, string>) => `${selector} {\n${Object.entries(values).map(([name, value]) => `  ${name}: ${value};\n`).join("")}}\n`;
  // Fontsource's variable fonts, which `shadcn init` installs, are called "Geist Variable" and so on.
  const fontsource = (value: string) => value.replace(/"([^"]+)"/g, (all, name: string) => (name.endsWith(" Variable") ? all : `"${name} Variable", ${all}`));
  // A theme may set its corners and fonts in both modes, so the app's go in both.
  const values = (mode: "light" | "dark") => Object.fromEntries(Object.entries({ ...css[mode], ...own(mode), ...shape }).map(([name, value]) => [name, name.startsWith("--font-") ? fontsource(value) : value]));
  return `/* ${made(built)} */

@theme inline {
  --font-heading: var(--font-heading);
}

/* Each selector is doubled so that the look wins over the starter colours \`shadcn init\` leaves in the app's own stylesheet. */
${block(":root:root", values("light"))}
${block(".dark.dark", values("dark"))}`;
}

/** `OuroTheme.app`, for `.ouroTheme(.app)`. */
export function swiftLook(look: Look, built: LookThemes = BUILT): string {
  const colour = (hex: string) => {
    const [r, g, b] = [1, 3, 5].map((at) => decimal(parseInt(hex.slice(at, at + 2), 16) / 255));
    return `Color(.sRGB, red: ${r}, green: ${g}, blue: ${b}, opacity: 1.0) /* ${hex.toLowerCase()} */`;
  };
  const colors = (mode: "light" | "dark") =>
    changes(look) ? `OuroColors(\n${built.colors.map((c) => `                ${camel(c)}: ${look[mode][c] ? colour(look[mode][c]!) : `base.${mode}.${camel(c)}`}`).join(",\n")}\n            )` : `base.${mode}`;
  const plain = !changes(look) && look.radius === undefined && look.controlRadius === undefined && look.heading === undefined;
  return `// ${made(built)}
import OuroHX
import SwiftUI

extension OuroTheme {
    /// The app's look.
    static let app: OuroTheme = ${plain ? `OuroTokens.theme(.${look.theme})` : `{
        let base = OuroTokens.theme(.${look.theme})
        return OuroTheme(
            name: base.name,
            light: ${colors("light")},
            dark: ${colors("dark")},
            radius: ${look.radius === undefined ? "base.radius" : decimal(look.radius)},
            extras: base.extras,
            heading: ${look.heading === undefined ? "base.heading" : JSON.stringify(look.heading)},
            controlRadius: ${look.controlRadius === undefined ? "base.controlRadius" : decimal(look.controlRadius)}
        )
    }()`}
}
`;
}

/** `AppLook`, for `OuroTheme(AppLook) { … }`. */
export function kotlinLook(look: Look, packageName: string, built: LookThemes = BUILT): string {
  const colors = (mode: "light" | "dark") =>
    `${mode} = it.${mode}.copy(\n${Object.entries(look[mode]).map(([name, hex]) => `            ${camel(name)} = Color(0xFF${hex.slice(1).toUpperCase()}),\n`).join("")}        )`;
  const parts = [...(changes(look) ? [colors("light"), colors("dark")] : []), ...(look.radius === undefined ? [] : [`radius = ${decimal(look.radius).replace(/\.0$/, "")}.dp`])];
  const imports = [...(changes(look) ? ["androidx.compose.ui.graphics.Color"] : []), ...(look.radius === undefined ? [] : ["androidx.compose.ui.unit.dp"]), "bot.ouro.ui.hx.tokens.OuroTheme", "bot.ouro.ui.hx.tokens.OuroThemeName", "bot.ouro.ui.hx.tokens.OuroTokens"];
  return `// ${made(built)}
package ${packageName}

${imports.map((name) => `import ${name}`).join("\n")}

/** The app's look. Every platform's is made from the same file. */
val AppLook: OuroTheme = OuroTokens.theme(OuroThemeName.${capital(look.theme)})${parts.length ? `.let {
    it.copy(
${parts.map((part) => `        ${part},\n`).join("")}    )
}` : ""}
`;
}

/** How often each colour is in a PNG, by its 0xRRGGBB. See-through is left out. */
export function colorsIn(png: Uint8Array): { size: number; counts: Map<number, number> } {
  const bytes = Buffer.from(png);
  if (bytes.readUInt32BE(0) !== 0x89504e47) throw new Error("isn't a PNG");
  const [width, height, depth, type, interlace] = [bytes.readUInt32BE(16), bytes.readUInt32BE(20), bytes[24]!, bytes[25]!, bytes[28]!];
  const channels = { 2: 3, 3: 1, 6: 4 }[type];
  if (depth !== 8 || !channels || interlace) throw new Error("is a kind of PNG this doesn't read. Fix: save it with 8 bits a colour and no interlacing, as screenshots are");
  const data: Buffer[] = [];
  let palette: Buffer | undefined;
  for (let at = 8; at < bytes.length; ) {
    const length = bytes.readUInt32BE(at);
    const kind = bytes.toString("latin1", at + 4, at + 8);
    if (kind === "IDAT") data.push(bytes.subarray(at + 8, at + 8 + length));
    if (kind === "PLTE") palette = bytes.subarray(at + 8, at + 8 + length);
    at += length + 12;
  }
  const raw = inflateSync(Buffer.concat(data));
  const row = width * channels;
  const counts = new Map<number, number>();
  let above = Buffer.alloc(row);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (row + 1)]!;
    const line = raw.subarray(y * (row + 1) + 1, (y + 1) * (row + 1));
    for (let x = 0; x < row; x++) {
      const left = x < channels ? 0 : line[x - channels]!;
      const up = above[x]!;
      const corner = x < channels ? 0 : above[x - channels]!;
      if (filter === 1) line[x]! += left;
      else if (filter === 2) line[x]! += up;
      else if (filter === 3) line[x]! += (left + up) >> 1;
      else if (filter === 4) {
        const [byLeft, byUp, byCorner] = [Math.abs(up - corner), Math.abs(left - corner), Math.abs(left + up - 2 * corner)];
        line[x]! += byLeft <= byUp && byLeft <= byCorner ? left : byUp <= byCorner ? up : corner;
      }
    }
    for (let x = 0; x < row; x += channels) {
      if (channels === 4 && line[x + 3] !== 255) continue;
      const at = type === 3 ? line[x]! * 3 : x;
      const from = type === 3 ? palette! : line;
      const color = (from[at]! << 16) | (from[at + 1]! << 8) | from[at + 2]!;
      counts.set(color, (counts.get(color) ?? 0) + 1);
    }
    above = line;
  }
  return { size: width * height, counts };
}

const hexOf = (color: number) => `#${color.toString(16).padStart(6, "0")}`;

/** Whether two colours are the same. A phone's screenshot can be a step or two out. */
const same = (a: number, b: number) => [16, 8, 0].every((shift) => Math.abs(((a >> shift) & 255) - ((b >> shift) & 255)) <= 3);
const number = (hex: string) => parseInt(hex.slice(1), 16);

/** Where pictures of the app don't show its look. Each is mostly page, and one in light and one in dark has a main button at rest: a held or hovered one is another shade. */
export function unseen(look: Look, pictures: { name: string; png: Uint8Array }[], built: LookThemes = BUILT): string[] {
  const wrong: string[] = [];
  const shown = { light: [] as string[], dark: [] as string[] };
  const buttons = new Set<string>();
  const colors = (mode: "light" | "dark") => ({ ...built.themes[look.theme]!.seen[mode], ...look[mode] });
  const button = (mode: "light" | "dark") => [colors(mode).action, colors(mode).primary].filter((c) => c !== undefined);
  for (const { name, png } of pictures) {
    let read: ReturnType<typeof colorsIn>;
    try {
      read = colorsIn(png);
    } catch (error) {
      wrong.push(`${name} ${(error as Error).message}.`);
      continue;
    }
    const most = [...read.counts].sort((a, b) => b[1] - a[1]).map(([color]) => color);
    // An app may look the same in both, so a picture can count for both.
    const modes = (["light", "dark"] as const).filter((mode) => same(most[0] ?? 0, number(colors(mode).background)));
    if (!modes.length) {
      wrong.push(`${name}: its page is ${hexOf(most[0] ?? 0)}. The look's is ${colors("light").background} in light and ${colors("dark").background} in dark.`);
      continue;
    }
    for (const mode of modes) {
      const drawn = [...read.counts].reduce((sum, [color, count]) => sum + (button(mode).some((hex) => same(color, number(hex))) ? count : 0), 0);
      if (drawn >= read.size * 0.0005) buttons.add(mode);
      shown[mode].push(`${name}: after the page, what it has most of is ${most.slice(1, 4).map(hexOf).join(", ")}.`);
    }
  }
  for (const mode of ["light", "dark"] as const) {
    if (shown[mode].length && !buttons.has(mode)) wrong.push(`The main button's colour in ${mode}, ${button(mode).join(" or ")}, isn't in any of these:`, ...shown[mode]);
    if (!shown[mode].length && !wrong.length) wrong.push(`None of the pictures is ${mode}. Fix: give one of each.`);
  }
  return wrong;
}

const USAGE = `Usage:
  node ouro-look.mts write <look.json> [--web look.css] [--swift Look.swift] [--kotlin Look.kt --package com.example.app]
  node ouro-look.mts seen <look.json> <picture.png>...`;

function run([command, file, ...rest]: string[]): void {
  if (!file || (command !== "write" && command !== "seen") || rest.length === 0) throw new Error(USAGE);
  let look: Look;
  try {
    look = readLook(readFileSync(file, "utf8"));
  } catch (error) {
    throw new Error(`${file}:\n${(error as Error).message}`);
  }
  if (command === "seen") {
    const wrong = unseen(look, rest.map((name) => ({ name, png: readFileSync(name) })));
    if (wrong.length) throw new Error(`These don't show the look in ${file}:\n${wrong.join("\n")}\nFix: have this platform draw with what "write" makes from it.`);
    console.log(`All ${rest.length} pictures show the look in ${file}.`);
    return;
  }
  const to = new Map<string, string>();
  for (let i = 0; i < rest.length; i += 2) {
    if (!["--web", "--swift", "--kotlin", "--package"].includes(rest[i]!) || !rest[i + 1]) throw new Error(USAGE);
    to.set(rest[i]!, rest[i + 1]!);
  }
  if (to.has("--kotlin") !== to.has("--package")) throw new Error(USAGE);
  const write = (flag: string, make: () => string) => {
    const path = to.get(flag);
    if (!path) return;
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, make());
    console.log(path);
  };
  write("--web", () => webLook(look));
  write("--swift", () => swiftLook(look));
  write("--kotlin", () => kotlinLook(look, to.get("--package")!));
  if (to.has("--kotlin") && (look.heading || look.controlRadius !== undefined || look.theme !== "pearl")) {
    console.error(`Android draws headings in the system's font and controls with the look's radius for now, whatever else the look says.${look.theme === "cookbook" ? " Its main button is Cookbook's primary, not the darker colour web and Apple give it." : ""}`);
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    run(process.argv.slice(2));
  } catch (error) {
    console.error((error as Error).message);
    process.exitCode = 1;
  }
}
