#!/usr/bin/env python3
"""Builds FORM's app icons: every sticker on every background, plus the sticker art the in-app
icon builder draws its live preview from.

Stickers. Strength and Small steps are lifted from the committed Classic Cobalt icons, so the
art, its white die-cut outline and its placement match the Classic set exactly:
  * the tinted icon is the sticker in grey on black, which gives the silhouette and the
    anti-aliased edge (outline grey = coverage);
  * the light icon gives the colours inside the silhouette.
The eight objects come from Objects/<name>.imageset (@3x), scaled up to the same footprint and
given the same white die-cut outline (as SplashView's StickerImage draws it). The people and
foods are rendered from design/illustrations/<scenes|food>/<name>.svg with headless Chrome
(google-chrome on PATH), without the scenes' pale backdrop blob; loose sparkles and confetti
are dropped so the die-cut hugs the one subject.

Each icon is a sticker, with a soft drop shadow, on its background plus the Classic top glow.

Writes, under ios/FORM/Resources/Assets.xcassets:
  * The original 28 names stay as they were: AppIcon-<Background> is Strength and
    AppIcon-Habits-<Background> is Small steps. The 12 Classic ones are committed art and never
    rewritten; the 16 gradient ones get light, dark and tinted 1024 images.
  * Every other combination is AppIcon-<Sticker>-<Background>.appiconset (light 1024 only,
    palette-quantised to keep the app small), Strength included as AppIcon-<Background>.
  * IconSticker/<Sticker>.imageset: the sticker alone on a transparent 512 px icon canvas.
Then checks that every alternate icon is listed in ios/project.yml.

Run from the repo root: python3 scripts/make_app_icons.py   (needs Pillow and numpy)
Keep STICKERS and BACKGROUNDS in step with ios/FORM/DesignSystem/AppIconCatalog.swift.
"""
import json, os, re, sys
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XC = os.path.join(ROOT, "ios/FORM/Resources/Assets.xcassets")
S = 1024
THUMB = 512  # sticker art for the in-app preview (hero 140 pt at 3x)

# (asset prefix, art name, source). The prefix makes AppIcon-<prefix><Background>.
STICKERS = [
    ("", "Strength", "icon:AppIcon"),
    ("Habits-", "SmallSteps", "icon:AppIcon-Habits-Cobalt"),
    ("Sneaker-", "Sneaker", "obj:sneaker"),
    ("Bottle-", "Bottle", "obj:water-bottle"),
    ("Flame-", "Flame", "obj:flame"),
    ("Moon-", "Moon", "obj:moon-pillow"),
    ("Trophy-", "Trophy", "obj:trophy"),
    ("Pin-", "Pin", "obj:map-pin"),
    ("Plane-", "Plane", "obj:paper-plane"),
    ("Chat-", "Chat", "obj:sparkle-chat"),
    ("Ready-", "Ready", "svg:scenes/onboard-ready"),
    ("Heart-", "Heart", "svg:scenes/onboard-health"),
    ("Coach-", "Coach", "svg:scenes/coach-hello"),
    ("Thinker-", "Thinker", "svg:scenes/coach-thinking"),
    ("Apple-", "Apple", "svg:food/apple"),
    ("Banana-", "Banana", "svg:food/banana"),
    ("Burger-", "Burger", "svg:food/burger"),
    ("Chai-", "Chai", "svg:food/chai"),
    ("Shake-", "Shake", "svg:food/protein-shake"),
    ("Smoothie-", "Smoothie", "svg:food/smoothie"),
]

# The Classic solids, as sampled from the committed Classic icons (top and bottom of the field).
CLASSIC = {
    "Cobalt":   (["#3B2CF7", "#291ED1"], 90),
    "Daylight": (["#99C2F7", "#6B88D8"], 90),
    "Ember":    (["#F76C25", "#D84C1A"], 90),
    "Jade":     (["#1AED99", "#12A66B"], 90),
    "Berry":    (["#EA1380", "#A40D5A"], 90),
    "Midnight": (["#2D2D37", "#202027"], 90),
}

# The light-theme canvases (canvas -> canvasEnd in ThemeTokens.swift). Sky is "Azure" here, as
# the Subtle set already has a Sky.
BRIGHT = {
    "Peach":    (["#FFB38A", "#FF8FC0"], 90),
    "Mint":     (["#6FEFB8", "#7DD3FF"], 90),
    "Lavender": (["#B8A3FF", "#9DC2FF"], 90),
    "Azure":    (["#7FCBFF", "#B3A3FF"], 90),
    "Lemon":    (["#FFE84A", "#FFB566"], 90),
    "Rose":     (["#FF98C2", "#D7A0FF"], 90),
    "Sage":     (["#B6E38A", "#74E0C2"], 90),
    "Sorbet":   (["#FF9B7D", "#FFD95E"], 90),
}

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

LIGHT_ONLY = """{
  "images" : [
    { "filename" : "Icon-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
"""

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


def render_svg(ref):
    """RGBA render (1024 px) of design/illustrations/<ref>.svg, minus a scene's backdrop blob."""
    import subprocess, tempfile
    svg = open(os.path.join(ROOT, "design/illustrations", ref + ".svg"), encoding="utf-8").read()
    svg = re.sub(r'<path fill="#F6F4EE"[^>]*/>', "", svg, count=1)
    svg = re.sub(r'width="\d+" height="\d+"', 'width="100%" height="100%"', svg, count=1)
    with tempfile.TemporaryDirectory() as tmp:
        html, png = os.path.join(tmp, "a.html"), os.path.join(tmp, "a.png")
        with open(html, "w") as f:
            f.write(f'<html><body style="margin:0;background:transparent;width:{S}px;height:{S}px">{svg}</body></html>')
        subprocess.run(["google-chrome", "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
                        "--default-background-color=00000000", f"--window-size={S},{S}",
                        f"--screenshot={png}", "file://" + html], check=True, capture_output=True)
        return Image.open(png).convert("RGBA")


def main_subject(art):
    """Keeps the art's large connected parts (grown by a few px so a figure's limbs join) and
    drops small loose bits such as sparkles and confetti."""
    small = art.split()[3].resize((256, 256)).point(lambda v: 255 if v > 24 else 0)
    small = small.filter(ImageFilter.MaxFilter(5))
    parts, seen = [], small.copy()
    px = seen.load()
    for y in range(256):
        for x in range(256):
            if px[x, y] == 255:
                before = np.asarray(seen) == 128
                ImageDraw.floodfill(seen, (x, y), 128)
                parts.append((np.asarray(seen) == 128) & ~before)
    biggest = max(p.sum() for p in parts)
    keep = sum(p for p in parts if p.sum() >= biggest * 0.15) > 0
    keep = Image.fromarray((keep * 255).astype(np.uint8)).resize(art.size)
    out = art.copy()
    out.putalpha(ImageChops.multiply(art.split()[3], keep))
    return out


def object_sticker(name=None, art=None):
    """RGBA sticker from an Objects imageset (or given art): scaled to the people stickers'
    footprint (about 640 px across) with a white die-cut outline, on a 1024 canvas."""
    if art is None:
        art = Image.open(os.path.join(XC, "Objects", name + ".imageset", name + "@3x.png")).convert("RGBA")
    art = art.crop(art.getbbox())
    scale = 600 / max(art.size)
    art = art.resize((round(art.width * scale), round(art.height * scale)), Image.LANCZOS)
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    canvas.paste(art, ((S - art.width) // 2, (S - art.height) // 2 - 10))
    # Outline: the silhouette grown by ~26 px with round corners, then softened for anti-aliasing.
    a = canvas.split()[3].point(lambda v: 255 if v > 24 else 0)
    grown = a.filter(ImageFilter.GaussianBlur(14)).point(lambda v: 255 if v > 8 else 0)
    grown = grown.filter(ImageFilter.GaussianBlur(1.2))
    out = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    out.putalpha(grown)
    out.alpha_composite(canvas)
    return out


def quantised(img):
    """Palette PNG (256 colours, dithered): about a quarter of the size of a full-colour one."""
    return img.quantize(256, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.FLOYDSTEINBERG)


def write_sticker_art(name, sticker):
    folder = os.path.join(XC, "IconSticker", name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    small = sticker.resize((THUMB, THUMB), Image.LANCZOS)
    small.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(
        os.path.join(folder, name + ".png"), optimize=True)
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f)


def main():
    backgrounds = {**CLASSIC, **GRADIENTS, **BRIGHT}
    ns = os.path.join(XC, "IconSticker")
    os.makedirs(ns, exist_ok=True)
    with open(os.path.join(ns, "Contents.json"), "w") as f:
        f.write('{\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "provides-namespace" : true }\n}\n')
    alternates = []
    for prefix, art, source in STICKERS:
        kind, ref = source.split(":")
        if kind == "icon":
            sticker, tinted = lift_sticker(iconset(ref))
        elif kind == "svg":
            sticker, tinted = object_sticker(art=main_subject(render_svg(ref))), None
        else:
            sticker, tinted = object_sticker(ref), None
        write_sticker_art(art, sticker)
        for name, (stops, angle) in backgrounds.items():
            set_name = f"AppIcon-{prefix}{name}"
            if set_name == "AppIcon-Cobalt":
                continue  # the primary icon, "AppIcon"
            alternates.append(set_name)
            if tinted is not None and name in CLASSIC:
                continue  # committed Classic art
            folder = iconset(set_name)
            os.makedirs(folder, exist_ok=True)
            light = compose(sticker, stops, angle)
            if tinted is not None and name in GRADIENTS:
                light.save(os.path.join(folder, "Icon-1024.png"), optimize=True)
                compose(sticker, stops, angle, deepen=0.55).save(os.path.join(folder, "Icon-Dark-1024.png"), optimize=True)
                tinted.save(os.path.join(folder, "Icon-Tinted-1024.png"), optimize=True)
                contents = CONTENTS
            else:
                quantised(light).save(os.path.join(folder, "Icon-1024.png"), optimize=True)
                contents = LIGHT_ONLY
            with open(os.path.join(folder, "Contents.json"), "w") as f:
                f.write(contents)

    listed = re.search(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES: "([^"]*)"',
                       open(os.path.join(ROOT, "ios/project.yml")).read()).group(1).split()
    missing = [a for a in alternates if a not in listed]
    print(f"{len(alternates)} alternate icons, {len(STICKERS)} sticker images")
    if missing:
        print("not in project.yml ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES:", " ".join(missing))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
