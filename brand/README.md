# Poopalz brand

Original art for Poopalz. The two pals are **Dot** (deep cocoa, curl flips right, round eyes) and **Bean** (caramel, rounder, curl flips left, happy eyes). They're drawn in code so every pose stays on-model.

- `src/pals.mjs`: the pal drawing, the poses, the app icon and the palette.
- `src/wordmark.mjs`: the PooPalz wordmark (Gluten 800 outlined to paths, the pals as the two O's).
- `pals/`, `wordmark/`, `app-icon/`: generated SVGs (and the 1024 icon PNG). Don't hand-edit; change the source and rebuild.

Rebuild: `cd brand && npm install && npm run build`. Then copy `pals/*.svg` into the matching `Poopalz/Resources/Assets.xcassets/*.imageset/`. The icon PNG is rendered from `app-icon/AppIcon.svg` at 1024x1024 and flattened to remove alpha.

Palette: Cream `#FFF4E2`, Cocoa `#3A2216` (text and lines), Brown `#7A4726` (accent, Dot), Caramel `#E0A15A`, Sunny `#FFC94A` (high-five bursts), Blush `#F2917A`, Sage `#6F8F68`.

Gluten is by the Gluten Project Authors (Etcetera Type Co), under the SIL Open Font License (`fonts/Gluten-OFL.txt`).
