# Poopalz pal rig

Ari and Oren's pal (see `../original/`) cut into parts that turn at joints, so new poses come from angles, not new drawings. The guide is live at <https://poopalz.com/brand>, including a pal you can pose and download.

- `rig.js`: the rig. Parts, joints, poses, faces, and functions that write SVG. Runs in Node and in the browser (the guide imports a copy).
- `build.mjs`: writes `svg/`, copies the rig and SVGs into `sites/com/public/brand/`, and writes the app's `Pose*` images. In dark mode the app's pals have caramel limbs, because his near-black ones vanish on dark brown. `--png` also writes `png/` at 3x. The [shared pages](../../pages/README.md) show the app's `Pose*` images too, as `App.Pal`. Android makes its own drawables from them as it builds, and can't draw a dotted line, so the note's trail in "send" is solid there.
- `svg/`, `png/`: the files to use.

Rebuild: `node brand/rig/build.mjs --png`. `sites/com` tests fail if the served copies or the app's images drift from this folder.

## Files

| File | Use |
|---|---|
| `pal-stand.svg` | His pal as drawn. Empty states. |
| `pal-wave.svg` | Hello, onboarding. |
| `pal-cheer.svg` | Streaks, firsts. |
| `pal-sleepy.svg` | Quiet days, nothing logged. |
| `pal-point.svg` | Tips, "tap here". Mirror it to point left. |
| `pal-send.svg` | Send confirmation. |
| `pal-proud.svg` | Goals met, saved. |
| `pal-oh.svg` | Errors and surprises. |
| `pals-high-five.svg` | A pal reacted. |
| `face-{happy,grin,wink,laugh,sleepy,surprised,proud}.svg` | The standing pal with each face. |

Single pals share one 348 x 300 frame, so swapping poses never shifts the pal. Like `../original/svg/`, the files use no filters, masks, `<use>`, CSS, text or bitmaps, so the iOS asset catalog draws them as browsers do.

## What is his and what changed

- **His, unchanged:** body, cream rim, body gradient, eyes, pupils, mouth, legs, hand shape, the sleepy lid and z's, the high-five lines.
- **Arms:** his arm is one bent stick. Here it is two sticks of his widths (6.0 upper, 6.6 forearm) with round ends, joined at an elbow, and his hand on the end. The standing pose matches his drawing to within about a stroke width.
- **Faces:** the happy squint and the wink are his sleepy lid turned over. Grin and laugh are his mouth, taller. Proud adds a body-coloured lid over his eyes. The "oh" mouth is the one new shape.
- **Props:** the little note in "send" is new: cream paper and a brown line, like his glyphs.

## Joints

Arms are built as the pal's left arm and mirrored for the right, so angles mean the same on both sides. `raise` is degrees out from hanging straight down (90 is sideways, 180 is up). `bend` turns the forearm at the elbow. `wrist` turns the hand, and `hand` (1 or -1) says which way the hand curves. Legs turn at the hip. `tilt`, `hop` and `squash` move the whole pal about its feet.

In SVG every turn uses `rotate(angle cx cy)` about the joint, so nothing swings from the corner.
