# FORM glow recipes (v4)

Soft, heavily blurred colour glows that sit on the theme canvas behind hero content, in the spirit of the orange and blue glows behind GO Club's streak header (study only, nothing copied). They are a canvas device: never on white sheets, panels or pastel cards (brief §2.1).

Implementation: `design/GlowStyles.swift.txt`, a drop-in replacement for `GlowBackground` in `ios/FORM/DesignSystem/Components/Cards.swift`. `GlowBackground(.streak)` and `GlowBackground(.dusk)` keep compiling. New: `.coolMorning`, `.sunset`, `.mint`, `.berry` and an `intensity:` argument (`.subtle` default, `.vivid`).

Previews: `design/illustrations/glows-preview.png` (subtle) and `design/illustrations/glows-vivid-preview.png` (vivid), each on cobalt, berry, midnight and jade canvases.

## How a glow is built

Each glow is two blobs. A blob is a circle filled with a radial gradient from `colour @ opacity` in the centre to clear at `radius`, then blurred. Positions are unit points of the container (0,0 top-leading, 1,1 bottom-trailing); radius is a fraction of the container width, so it adapts to every width, including iPhone Duo. The two blobs sit in opposite or adjacent corners so their peaks never overlap.

## Recipes

| Style | Blob 1 | Blob 2 | Belongs on |
|---|---|---|---|
| `.streak` (streakWarm) | ember `#FF6A2B` 40 % at (0.05, 0.12), r 0.60 w, blur 50 | volt `#EEFF3A` 22 % at (0.92, 0.02), r 0.45 w, blur 40 | You: streak header and streak calendar card. Celebration moments. |
| `.coolMorning` | sky `#7DE3FF` 34 % at (0.88, 0.00), r 0.65 w, blur 50 | white 16 % at (0.12, 0.08), r 0.45 w, blur 40 | Steps and Water tracker heroes (behind the capsule chart), onboarding welcome. |
| `.sunset` | ember `#FF6A2B` 40 % at (0.00, 1.00), r 0.65 w, blur 50 | pink `#FF5FA2` 36 % at (1.00, 0.08), r 0.55 w, blur 50 | Goal reached / celebrate screen, invite and share card backdrops. |
| `.mint` | mint `#3DDC97` 42 % at (1.00, 0.92), r 0.65 w, blur 50 | sky `#7DE3FF` 30 % at (0.08, 0.08), r 0.50 w, blur 40 | Water goal hit, recovery / readiness header. |
| `.berry` | pink `#FF5FA2` 36 % at (0.08, 0.04), r 0.60 w, blur 50 | lilac `#C7B8FF` 30 % at (0.92, 0.88), r 0.55 w, blur 50 | Coach header and empty state. |
| `.dusk` (unchanged) | white 12 % linear, top to vertical centre | | Sleep page night canvas (brief §2.1 b). |

Opacities above are the `.subtle` tier. `.vivid` doubles them (capped at 100 %).

## Contrast (measured, not estimated)

Each recipe was rendered in Chromium at 390 x 420 pt on every canvas and the darkest pixel was measured against the canvas text colour (white on cobalt, berry, midnight, night; ink `#0B0A1F` on ember, jade, daylight). Scripts: `design/illustrations/tools/glows.js` and `measure.py`.

Worst pixel anywhere in the hero, white-text canvases:

| Style | cobalt | berry | midnight | night |
|---|---|---|---|---|
| streak subtle / vivid | 6.53 / 4.79 | 4.92 / 3.94 | 11.89 / 6.30 | 11.84 / 6.37 |
| coolMorning | 5.43 / 3.44 | 5.09 / 3.53 | 10.02 / 4.70 | 9.62 / 4.64 |
| sunset | 6.77 / 5.18 | 4.95 / 3.98 | 11.95 / 6.39 | 11.88 / 6.44 |
| mint | 5.63 / 3.36 | 5.22 / 3.52 | 9.26 / 4.02 | 9.08 / 4.03 |
| berry | 5.95 / 4.31 | 4.92 / 3.94 | 11.89 / 6.65 | 11.24 / 6.43 |

Ink-text canvases (ember, jade, daylight) stay at 5.9 or better in subtle; glows lighten those canvases, which only raises ink contrast.

Rules that follow:
- `.subtle`: any on-canvas text may sit anywhere over it (every pixel is 4.5:1 or better on every theme).
- `.vivid`: only large text (hero numerals, 24 pt+ or 19 pt+ bold), chart bars and glyphs may sit over the glow peaks (3:1 or better everywhere). Body and secondary text must sit outside the coloured corners, or use `.subtle`.
- Secondary text keeps the per-theme minimum opacities in brief §2.1; those were measured on the flat canvas, so over a vivid glow use the primary on-canvas colour for any text near a peak.
- Under Reduce Transparency the blur is removed and the tier falls back to `.subtle`; every single-blob peak opacity was chosen to stay at 4.5:1 unblurred on the hardest canvas (berry): volt 22 % (limit 23), ember 40 % (41), sky 34 % (35), white 16 % (19), pink 36 % (38), mint 42 % (45), lilac 30 % (31).
- Under Increase Contrast glows run at half strength.
- The existing v3/v4 `.streak` recipe (volt 55 % from the top) measures 2.79:1 for white text on cobalt at its peak and 2.53:1 on berry. It fails 4.5:1 and 3:1, so replacing it is a contrast fix, not only a look change.

## Usage

```swift
ZStack(alignment: .top) {
    Palette.canvas.ignoresSafeArea()
    GlowBackground(.streak, intensity: .vivid)   // hero numerals only over the peak
        .frame(height: 420)
        .ignoresSafeArea(edges: .top)
    content
}
```
Put the glow in the canvas layer behind content and give it the hero's height, so it never reaches under a white sheet. The blur extends past the frame; clip the container (`.clipped()`) when the glow sits inside a card-shaped canvas tile such as the streak calendar.
