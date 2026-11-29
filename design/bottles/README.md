# Water bottles (photoreal glass)

Rendered glass bottles for the Water page and the My Bottles picker, one set per
`WaterBottleStyle` (`ios/FORM/Water/WaterBottles.swift`). The designs are FORM's own; the realism
target was GO Club's bottles (clear thick glass, studio streaks, darker edges, ribbed matte caps).

![contact sheet](contact-sheet.png)

`contact-sheet.png` rows: empty on Cobalt `#3124F6`, 60 % water on Cobalt (a preview of how the app
should layer it), on white, and the picker thumbs on a tile tint.

## Assets

`ios/FORM/Resources/Assets.xcassets/Bottles/` (namespaced folder, so the names are
`Bottles/<style>-glass` etc.). Each imageset has a single 3x PNG.

| Asset | Pixels | Points | What it is |
| --- | --- | --- | --- |
| `<style>-glass` | 660 x 1320 | 220 x 440 | Glass + cap + handle, transparent background. Mostly clear in the body (about 6 % dimming), dark/bright edges and streaks. Draw it **on top of** the water. |
| `<style>-mask` | 660 x 1320 | 220 x 440 | White silhouette of the inner water volume, same canvas as `-glass`. Use it as the water's mask. |
| `<style>-thumb` | 288 x 480 | 96 x 160 | The empty bottle for the picker, cropped to the bottle and centred with a 14 px margin (its own framing, not the hero canvas). |

Styles: `squareBottle`, `slimGlass`, `glassBottle`, `tumbler`, `sport`, `flask`, `carafe`, `kidCup`.

### Hero canvas

All eight heroes share one canvas: **660 x 1320 px (220 x 440 pt @3x)**. Each bottle (everything:
caps, straw, handles, loops) is scaled to fit inside the canvas minus a 24 px margin and centred both
ways, so wide bottles (tumbler, carafe, kid cup) touch the side margins and sit shorter. The camera
is orthographic, looking slightly down (5 degrees) so bases and lips read as thin ellipses.

To layer in SwiftUI: frame `-glass` and `-mask` identically (`.resizable().scaledToFit()` in the same
1:2 frame), draw the water shape clipped by `-mask` (`.mask { Image("Bottles/<style>-mask")... }`),
then `-glass` over it.

### Water span (fractions of the hero canvas, origin top-left)

`waterTop` is the fill line (100 %: just under the cap or a little below the rim) and `waterBottom`
the lowest point of the inner floor (0 %). `waterMinX/MaxX` is the widest inner extent. The bottle
columns are the visible bounds of the whole render. `pt/mm` converts the model's millimetres to points.

| Style | waterTop | waterBottom | waterMinX | waterMaxX | bottleTop | bottleBottom | bottleMinX | bottleMaxX | pt/mm |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `squareBottle` | 0.1606 | 0.9417 | 0.0606 | 0.9394 | 0.0227 | 0.9773 | 0.0364 | 0.9636 | 1.821 |
| `slimGlass` | 0.0871 | 0.8841 | 0.0682 | 0.9318 | 0.0288 | 0.9712 | 0.0364 | 0.9636 | 2.663 |
| `glassBottle` | 0.1258 | 0.9477 | 0.2076 | 0.7924 | 0.0182 | 0.9818 | 0.1879 | 0.8121 | 1.560 |
| `tumbler` | 0.2758 | 0.9053 | 0.0742 | 0.7030 | 0.0583 | 0.9417 | 0.0364 | 0.9636 | 1.470 |
| `sport` | 0.2152 | 0.9515 | 0.1864 | 0.7788 | 0.0182 | 0.9818 | 0.1652 | 0.8348 | 1.745 |
| `flask` | 0.2902 | 0.9492 | 0.2061 | 0.7939 | 0.0182 | 0.9818 | 0.1848 | 0.8152 | 1.648 |
| `carafe` | 0.2720 | 0.8750 | 0.0576 | 0.9424 | 0.0962 | 0.9038 | 0.0364 | 0.9636 | 1.645 |
| `kidCup` | 0.4250 | 0.7424 | 0.2682 | 0.7318 | 0.2235 | 0.7765 | 0.0364 | 0.9636 | 1.728 |

The same numbers are written to `src/out/spans.json` on every run. Heights are linear in the image,
not in volume: the carafe's bulb and the tumbler's narrow foot hold less per point near the bottom.

## How it is made (`src/`)

- `scene.js`: the models and shading, run in the browser. Bodies are swept profiles (circles, or
  superellipses for the square bottle) with a real wall: an outer surface and an inner surface, a
  thick solid base, ribbed cap cylinders, tube handles and loops. Glass is a custom premultiplied
  shader: Fresnel reflection of an analytic studio (two front softboxes with crisp hot lines, two
  back rim strips, an overhead light, a low horizon that lights the floors) plus absorption that
  grows with the path length through the glass, so edges darken and the body stays clear. Layers
  are drawn far to near (outer back, inner far, inner near, outer front). Caps are matte black
  plastic; the sport lid's latch is volt `#EEFF3A`.
- `render.mjs`: serves `scene.js` and three.js to headless Chromium (Playwright, SwiftShader WebGL),
  renders each style at 2x supersampling, and saves raw premultiplied pixels to `src/out/`.
- `post.py`: downsamples, un-premultiplies, writes the imagesets (dropping colour precision only in
  faint pixels to keep every PNG under 400 KB), the spans table and `contact-sheet.png`.
- `preview.py <style>`: one hero on Cobalt, white and near-black, for iterating.

Re-run:

```sh
cd design/bottles/src
npm install                 # three@0.170.0 (node_modules is git-ignored)
node render.mjs             # or: node render.mjs tumbler carafe
python3 post.py             # needs numpy + Pillow
```

If a profile changes, update the span table above from `src/out/spans.json`.
