#!/usr/bin/env python3
"""Builds FORM's gradient app icons and every in-app icon preview.

The two stickers (Strength, Small steps) are lifted from the committed Classic Cobalt icons, so
the art, its white die-cut outline and its placement match the Classic set exactly:
  * the tinted icon is the sticker in grey on black, which gives the silhouette and the
    anti-aliased edge (outline grey = coverage);
  * the light icon gives the colours inside the silhouette.
Each gradient icon is that sticker, with a soft drop shadow, on its gradient field plus the same
top glow as the Classic icons. Dark variants use a deepened field; tinted variants reuse the
sticker's tinted image.

Writes, under ios/FORM/Resources/Assets.xcassets:
  AppIcon-<Name>.appiconset and AppIcon-Habits-<Name>.appiconset (light, dark, tinted 1024)
  IconPreview/<Name>.imageset and IconPreview/Habits-<Name>.imageset (420 px, Classic included)
Then checks that every alternate icon is listed in ios/project.yml.

Run from the repo root: python3 scripts/make_app_icons.py   (needs Pillow and numpy)
Keep GRADIENTS in step with AppIconChoice.all in ios/FORM/DesignSystem/AppIconCatalog.swift.
"""
import json, os, re, sys
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XC = os.path.join(ROOT, "ios/FORM/Resources/Assets.xcassets")
S = 1024
PREVIEW = 420  # 140 pt hero preview at 3x; grid tiles downscale it.
CLASSIC = ["Cobalt", "Daylight", "Ember", "Jade", "Berry", "Midnight"]

# name: (stops top-leading to bottom-trailing, angle). Angle 90 is top to bottom, 135 is diagonal.
GRADIENTS = {
    # Gradients: loud, two or three hues.
    "Sunset":   (["#FF9A3C", "#FF5468", "#F23A93"], 135),
    "Aurora":   (["#3DE0A0", "#2E8BFF", "#7A4DFF"], 135),
    "Neon":     (["#D4FF3A", "#5BF29A", "#1ED8E6"], 135),
    "Candy":    (["#FF8AD0", "#C46BFF", "#7C5CFF"], 135),
    # Subtle: soft pastels and one near-monochrome.
    "Sand":     (["#F7EDDC", "#E6D2B3"], 90),
    "Sky":      (["#EAF5FF", "#BFDCFA"], 90),
    "Lilac":    (["#F2EDFF", "#D3C6FA"], 90),
    "Graphite": (["#5A5D68", "#2A2B32"], 90),
}

CONTENTS = """{
  "images" : [
    { "filename" : "Icon-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "dark" } ], "filename" : "Icon-Dark-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" },
    { "appearances" : [ { "appearance" : "luminosity", "value" : "tinted" } ], "filename" : "Icon-Tinted-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""


def hexrgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], dtype=float)


def iconset(name):
    return os.path.join(XC, ("AppIcon" if name == "AppIcon" else name) + ".appiconset")


def lift_sticker(source_set):
    """RGBA sticker (no shadow) from a Classic icon set, in place on a 1024 canvas."""
    light = Image.open(os.path.join(source_set, "Icon-1024.png")).convert("RGB")
    tinted = Image.open(os.path.join(source_set, "Icon-Tinted-1024.png")).convert("L")
    # Outside = the dark region connected to the corners. The white outline closes the sticker.
    mask = tinted.point(lambda v: 255 if v >= 128 else 0)
    outside = mask.copy()
    for corner in [(0, 0), (S - 1, 0), (0, S - 1), (S - 1, S - 1)]:
        ImageDraw.floodfill(outside, corner, 128)
    outside = np.asarray(outside) == 128
    # Gaps the outline encloses (between an arm and the body, under a step) still show the old
    # Cobalt field. The art has no blue, so blue pixels are field: treat them as outside too.
    rgb8 = np.asarray(light, dtype=int)
    blue = rgb8[..., 2] - np.maximum(rgb8[..., 0], rgb8[..., 1]) > 70
    outside = outside | blue
    inside = ~outside
    # A thin band around the silhouette edge, where pixels are mixed with the old field.
    edge_out = np.asarray(Image.fromarray((outside * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(7))) > 0
    edge_in = np.asarray(Image.fromarray((inside * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(7))) > 0
    band = edge_out & edge_in
    grey = np.asarray(tinted, dtype=float) / 255
    alpha = np.where(inside, 1.0, 0.0)
    alpha = np.where(band, grey, alpha)          # outline is white, so its grey is its coverage
    rgb = np.asarray(light, dtype=float)
    rgb = np.where(band[..., None], 255.0, rgb)  # the edge is always the white outline
    out = np.dstack([rgb, alpha * 255]).clip(0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA"), Image.open(os.path.join(source_set, "Icon-Tinted-1024.png")).convert("RGB")


def field(stops, angle, deepen=0.0):
    """Gradient field with the Classic icons' soft top glow. `deepen` mixes toward black (dark)."""
    cols = [hexrgb(c) for c in stops]
    yy, xx = np.mgrid[0:S, 0:S] / (S - 1)
    t = yy if angle == 90 else (xx + yy) / 2
    t = t.clip(0, 1)
    seg = len(cols) - 1
    idx = np.minimum((t * seg).astype(int), seg - 1)
    local = t * seg - idx
    a = np.stack([cols[i] for i in range(seg)])[idx]
    b = np.stack([cols[i + 1] for i in range(seg)])[idx]
    img = a + (b - a) * local[..., None]
    if deepen:
        grey = img.mean(axis=2, keepdims=True)
        img = (img * 0.85 + grey * 0.15) * (1 - deepen)
    base = Image.fromarray(img.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse([150, -350, 874, 350], fill=(255, 255, 255, 40 if deepen else 70))
    return Image.alpha_composite(base, glow.filter(ImageFilter.GaussianBlur(120)))


def shadow(sticker, stops, deepen=0.0):
    """Soft drop shadow in a deep shade of the field, like the Classic icons."""
    c = hexrgb(stops[-1]) * 0.25 * (1 - deepen)
    a = sticker.split()[3].point(lambda v: int(v * 0.45))
    sh = Image.new("RGBA", (S, S), tuple(int(x) for x in c) + (0,))
    sh.putalpha(a)
    sh = sh.filter(ImageFilter.GaussianBlur(22))
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(sh, (0, 24))  # 24 px lower, as on the Classic icons
    return out


def compose(sticker, stops, angle, deepen=0.0):
    img = field(stops, angle, deepen)
    img.alpha_composite(shadow(sticker, stops, deepen))
    img.alpha_composite(sticker)
    return img.convert("RGB")  # light icons must be opaque


def write_preview(name, image):
    folder = os.path.join(XC, "IconPreview", name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    for f in os.listdir(folder):
        if f.endswith(".png"):
            os.remove(os.path.join(folder, f))
    image.resize((PREVIEW, PREVIEW), Image.LANCZOS).save(os.path.join(folder, name + ".png"), optimize=True)
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f)


def main():
    stickers = {
        "": lift_sticker(iconset("AppIcon")),                   # Strength
        "Habits-": lift_sticker(iconset("AppIcon-Habits-Cobalt")),  # Small steps
    }
    alternates = []
    for name, (stops, angle) in GRADIENTS.items():
        for prefix, (sticker, tinted) in stickers.items():
            set_name = f"AppIcon-{prefix}{name}"
            folder = iconset(set_name)
            os.makedirs(folder, exist_ok=True)
            light = compose(sticker, stops, angle)
            light.save(os.path.join(folder, "Icon-1024.png"), optimize=True)
            compose(sticker, stops, angle, deepen=0.55).save(os.path.join(folder, "Icon-Dark-1024.png"), optimize=True)
            tinted.save(os.path.join(folder, "Icon-Tinted-1024.png"), optimize=True)
            with open(os.path.join(folder, "Contents.json"), "w") as f:
                f.write(CONTENTS)
            write_preview(prefix + name, light)
            alternates.append(set_name)
    # Classic previews, sharper than before, straight from the committed icons.
    for theme in CLASSIC:
        for prefix in ("", "Habits-"):
            set_name = "AppIcon" if (theme == "Cobalt" and not prefix) else f"AppIcon-{prefix}{theme}"
            write_preview(prefix + theme, Image.open(os.path.join(iconset(set_name), "Icon-1024.png")).convert("RGB"))

    listed = re.search(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES: "([^"]*)"',
                       open(os.path.join(ROOT, "ios/project.yml")).read()).group(1).split()
    missing = [a for a in alternates if a not in listed]
    print(f"{len(alternates)} gradient icons, {len(CLASSIC) * 2} classic previews written")
    if missing:
        print("not in project.yml ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES:", " ".join(missing))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
