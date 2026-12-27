# Poopalz original art

This is Ari's own Poopalz art, drawn by Ari and Oren in 2016 and redesigned in 2019, turned into clean vectors for the app and the sites. Every pal shape (body, eyes, mouth, stick arms, hands, legs and the high-five lines) and every wordmark letter is his path data, copied unchanged from his files. What changed is styling and layout only.

- `source/`: his files, unmodified. `PooPalz logo.svg` (2016 Sketch export), `app icon.png` (2016, used only as a reference) and the JSON inside `PooPalz (re)design.sketch` (2019): `document.json`, `meta.json` and the "Logo" and "iPhone Mockups" pages. The Sketch file's embedded bitmaps (stock photos, a phone mockup and a Getty-watermarked icon) are deliberately left out.
- `svg/`: the assets. `png/`: PNGs rendered from those SVGs.
- `palette.json`: his colours, each with the layer it comes from.
- `tools/sketch-export.mjs`: reads Sketch JSON and writes SVG for any layer or artboard (no Sketch app, no network). `node tools/sketch-export.mjs "source/PooPalz (re)design.sketch-json" --list --page Logo` lists layers.
- `tools/build.mjs`: builds `svg/` and `palette.json`. Add `--catalog` to copy the art and colours into `Poopalz/Resources/Assets.xcassets`.
- `tools/render.mjs`: renders `png/` (needs Playwright, Google Chrome and ImageMagick).

Rebuild: `node brand/original/tools/build.mjs && node brand/original/tools/render.mjs && node brand/original/tools/build.mjs --catalog`.

The SVGs use no filters, masks, `<use>`, CSS, text or bitmaps, so the app's asset catalog (CoreSVG) draws them the same way browsers do.

## Assets

| Asset | Source file / layer | What was modernized |
|---|---|---|
| `svg/pal.svg` | `PooPalz logo.svg` › `logo-full-copy` › `poop-1` (body `path-1`, eyes, mouth `path-8`, legs, `armhand-copy-3`) | Stands upright (his file tilts it -10° to lean into the high-five). His hanging right arm, mirrored for the left. Styling below. |
| `svg/pal-wave.svg` | same pal, his exact arms (left raised, right hanging) and his `Group-2` high-five lines | Upright; his three lines moved beside the raised hand. |
| `svg/pal-cheer.svg` | same pal; his raised arm `armhand-copy`, mirrored for the right | No new drawing: both of his arms up. |
| `svg/pal-sleepy.svg` | same pal, both arms hanging | Smallest change from his pal: eyes closed (two curved lids) and three "z" strokes in his brown. |
| `svg/pals-high-five.svg` | `PooPalz logo.svg` › `logo-high-five` (both pals and the lines, his placement and tilt) | Styling only. |
| `svg/wordmark.svg` | `PooPalz logo.svg` › `P----Palz`, `oo`, `logo-high-five` | Tagline removed; pals restyled. Letters unchanged (Avenir, already outlined). |
| `svg/wordmark-tagline.svg` | same, plus `Because-sharing-is-c` | Pals restyled. |
| `svg/wordmark-on-dark.svg` | same as `wordmark.svg` | Letters and limbs in cream; a cream outline round each pal so brown reads on dark brown (`#441400`). |
| `svg/app-icon.svg`, `png/AppIcon-1024.png`, `png/apple-touch-icon-180.png` | Sketch "Logo" › `1024 copy 2` › `icon` (his 2016 icon: two pals high-fiving on cream) | Full-bleed 1024 square, with no rounded corners baked in. Pals at 3.0x instead of 3.33x so faces clear the iOS corner mask. The PNGs have no alpha channel. |
| `svg/launch.svg` | Sketch "iPhone Mockups" › `1a - launchscreen` | A 390x844 frame. As in his artboard, the pals are 1.42x the screen width, centred, and run off both edges. |
| `svg/favicon.svg` | Sketch "Logo" › `1024 copy` (his single face: body, eyes and mouth, no limbs) | Tight square frame. Reads as a face at 16px. |
| `svg/og-pals.svg`, `png/og-pals-1200x630.png` | `wordmark-tagline.svg` | Centred on cream at 1200x630. |
| `svg/add-button.svg` | Sketch "iPhone Mockups" › `1f - no friends` › `add friends` (quarter circle "+") | Exported as-is. Drop shadow removed. |
| `svg/circle-plus.svg` | Sketch "iPhone Mockups" › `2b''' - added you` › `add` (ring and "+") | Exported as-is, on a brown disc so the cream ring shows on any background. |
| `svg/circle-hands.svg` | 2016 asset `Circle + Hands` (quarter "+" with 👇 and 👉) | Quarter "+" from Sketch. The two Apple emoji hands are replaced by his pal's own arm and hand (`arm-1-copy`: `Path-6` and `Path-16`), one pointing down and one pointing left. |
| `svg/chevron.svg` | Sketch `Top Bar` › `Chevron`; 2016 `Chevron` / `ChevronBrown` | Redrawn as one stroke, about half as wide as tall like his. |
| `svg/magnifier.svg` | Sketch `SearchBar` › `Icon`; 2016 `Magnifying Glass` | Redrawn as strokes. |
| `svg/close.svg` | 2016 `XButton` | Redrawn as strokes. |
| `svg/wheel-ring.svg` | Sketch "iPhone Mockups" › `2a - welcome back copy 7` › `wheel` › `Segments circle` (2019 colours, 12 slices); layout from the 2016 `Segments circle` (13 slices) | 13 slices in the wheel's order, clockwise, with the first centred at the top as in 2016. Colours: his 2019 ramp, exact, with 🧱 and 🌊 halfway between their neighbours, and without 🍕's. 🚨 isn't on the wheel: it's brewing, not a poo yet. Gaps between slices are transparent. No emoji. Each slice has `data-type="<PooType>"`. |

All four glyphs (chevron, magnifier, close, circle-plus) share one weight: a 2.4 stroke on a 28 grid with round caps, in his brown `#71421d`.

### Pal styling, all pals

- Body: his own fill gradient from the Sketch "body" layer (`#9b6c47` › `#693f19` › `#7c522e`), at his angle. The 2016 logo's 30% cream inner rim is kept, done as a clipped stroke.
- Eyes and mouth: his Sketch inner shadows (blurred filters) become a soft radial shade inside each white shape. This looks the same but is crisper at small sizes and works in CoreSVG. His pupils keep their gradient and outline.
- Limbs: his paths, in a warm near-black `#1f140c` instead of pure `#000`.

## Asset catalog

`build.mjs --catalog` writes these assets:

- `PalWave`, `PalsHighFive`, `PalSleepy` and `PalCheer` (vector SVG, "preserves-vector-representation").
- `LaunchArt`: the launch pals without the background, 272x154 pt, so both pals show whole on every iPhone (iOS draws a launch image at its point size and never scales it down).
- `Wordmark`.
- `AppIcon`: the 1024 PNG.
- Colours: `AccentColor` `#71421d`, `LaunchBackground` `#fcf5eb`, `Cream` `#fcf5eb`, `Cocoa` `#441400`, `Caramel` `#9b6c47`, `Row1`–`Row5` (his 2019 friend rows: `#4eac63`, `#6b8166`, `#61afae`, `#51554d` and `#9c9b00`) and `WheelCentre` `#61afae`.

For the launch art to show, `Info.plist` needs `UIImageName: LaunchArt` under `UILaunchScreen`, next to `UIColorName: LaunchBackground`. The app icon needs no plist change.

## Apple emoji pixels

The 2016 app baked Apple's emoji artwork into four PNGs. Shipping Apple's emoji images breaks App Review 4.5.6, so none of those pixels ship:

- **`Segments circle`**: the 13 type glyphs (🚨 💨 👶 👌 💦 ☕ 🍕 🍺 😷 🐘 🔥 💥 💩) were Apple emoji. Redrawn as `wheel-ring.svg`: only the coloured ring, with no glyphs. The app draws each type's emoji as system-font text.
- **`Add Friends Button` / `Circle + Hands`**: the 👇 and 👉 hands were Apple emoji. Redrawn as `circle-hands.svg`: his quarter "+" with his pal's own arm and hand.
- **`Poop Emoji`**: Apple's 💩. Not used at all. Every pal here is Ari's vector drawing.
- **`edit profile box`**: a small Apple 💩 in a cream box. The box is a plain rounded rectangle that the app can draw. The 💩 can be text.

The Sketch file's text layers that hold emoji (for example the hidden "💩" layer on every "Logo" artboard) are skipped by the exporter and never rendered into any asset. No file here contains an `<image>`, a `data:` URI or any bitmap other than PNGs rendered from these SVGs.
