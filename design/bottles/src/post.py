"""Turns render.mjs output (supersampled premultiplied RGBA) into the app's PNGs, the water span
table and the contact sheet.

Usage (from this folder, after `node render.mjs`): python3 post.py
"""
import json
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE / "out"
REPO = HERE.parents[2]
XCASSETS = REPO / "ios/FORM/Resources/Assets.xcassets/Bottles"
DESIGN = HERE.parent

META = json.loads((OUT / "meta.json").read_text())
C = META["canvas"]
W, H, SS = C["width"], C["height"], C["ss"]
THUMB = (288, 480)  # 96 x 160 pt @3x
THUMB_MARGIN = 14
STYLES = ["squareBottle", "slimGlass", "glassBottle", "tumbler", "sport", "flask", "carafe", "kidCup"]


def load(name):
    raw = np.frombuffer((OUT / name).read_bytes(), dtype=np.uint8)
    a = raw.reshape(H * SS, W * SS, 4)[::-1].astype(np.float64) / 255.0  # GL rows are bottom-up
    return a.reshape(H, SS, W, SS, 4).mean(axis=(1, 3))  # box-downsample, still premultiplied


def unpremultiply(p):
    a = p[..., 3:4]
    rgb = np.where(a > 1e-4, p[..., :3] / np.maximum(a, 1e-4), 0)
    return np.concatenate([np.clip(rgb, 0, 1), a], axis=-1)


def to_img(straight):
    """8-bit RGBA. Colour precision is thrown away where it can't be seen (faint pixels), which
    keeps the soft glass PNGs small without a quantiser."""
    px = np.round(straight * 255).astype(np.int32)
    a = px[..., 3:4]
    step = np.where(a < 48, 16, np.where(a < 128, 6, np.where(a < 220, 2, 1)))
    px[..., :3] = np.minimum((px[..., :3] // step) * step + step // 2, 255)
    px[..., :3] = np.where(a == 0, 0, px[..., :3])
    return Image.fromarray(px.astype(np.uint8), "RGBA")


def resize_premult(p, size):
    chans = [Image.fromarray(p[..., i].astype(np.float32), "F").resize(size, Image.LANCZOS) for i in range(4)]
    out = np.stack([np.asarray(c, dtype=np.float64) for c in chans], axis=-1)
    out[..., 3] = np.clip(out[..., 3], 0, 1)
    out[..., :3] = np.clip(out[..., :3], 0, out[..., 3:4])
    return out


def thumb(p):
    ys, xs = np.nonzero(p[..., 3] > 2 / 255)
    crop = p[ys.min(): ys.max() + 1, xs.min(): xs.max() + 1]
    ch, cw = crop.shape[:2]
    tw, th = THUMB
    s = min((tw - 2 * THUMB_MARGIN) / cw, (th - 2 * THUMB_MARGIN) / ch)
    size = (max(1, round(cw * s)), max(1, round(ch * s)))
    small = resize_premult(crop, size)
    canvas = np.zeros((th, tw, 4))
    x0, y0 = (tw - size[0]) // 2, (th - size[1]) // 2
    canvas[y0: y0 + size[1], x0: x0 + size[0]] = small
    return canvas


def imageset(name, img):
    d = XCASSETS / f"{name}.imageset"
    d.mkdir(parents=True, exist_ok=True)
    for old in d.glob("*.png"):
        old.unlink()
    img.save(d / f"{name}.png", optimize=True)
    (d / "Contents.json").write_text(json.dumps({
        "images": [
            {"idiom": "universal", "scale": "1x"},
            {"idiom": "universal", "scale": "2x"},
            {"filename": f"{name}.png", "idiom": "universal", "scale": "3x"},
        ],
        "info": {"author": "xcode", "version": 1},
    }, indent=2) + "\n")


def over(bg_rgb, straight):
    a = straight[..., 3:4]
    return straight[..., :3] * a + bg_rgb * (1 - a)


def main():
    XCASSETS.mkdir(parents=True, exist_ok=True)
    (XCASSETS / "Contents.json").write_text(json.dumps(
        {"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}}, indent=2) + "\n")
    spans = {}
    heroes = {}
    for style in STYLES:
        if not (OUT / f"{style}-glass.rgba").exists():
            continue
        g = load(f"{style}-glass.rgba")
        m = load(f"{style}-mask.rgba")[..., 3]
        glass = unpremultiply(g)
        mask = np.zeros((H, W, 4))
        mask[..., :3] = 1
        mask[..., 3] = m
        th = unpremultiply(thumb(g))
        imageset(f"{style}-glass", to_img(glass))
        imageset(f"{style}-mask", to_img(mask))
        imageset(f"{style}-thumb", to_img(th))
        ys, xs = np.nonzero(m > 0.5)
        gy, gx = np.nonzero(g[..., 3] > 2 / 255)
        spans[style] = {
            "waterTop": round(ys.min() / H, 4), "waterBottom": round((ys.max() + 1) / H, 4),
            "waterMinX": round(xs.min() / W, 4), "waterMaxX": round((xs.max() + 1) / W, 4),
            "bottleTop": round(gy.min() / H, 4), "bottleBottom": round((gy.max() + 1) / H, 4),
            "bottleMinX": round(gx.min() / W, 4), "bottleMaxX": round((gx.max() + 1) / W, 4),
            "pxPerMm@1x": round(META[style]["pxPerMm"] / 3, 4),
        }
        heroes[style] = (glass, m, th)
    (OUT / "spans.json").write_text(json.dumps(spans, indent=2))
    contact_sheet(heroes)
    sizes = {p.name: p.stat().st_size for p in XCASSETS.rglob("*.png")}
    print(json.dumps(spans, indent=1))
    print("largest", max(sizes.values()) // 1024, "KB; total", sum(sizes.values()) // 1024, "KB")


def contact_sheet(heroes):
    cobalt = np.array([0x31, 0x24, 0xF6]) / 255
    white = np.ones(3)
    water = np.array([0.80, 0.86, 1.0])
    cell_w, cell_h = 330, 660  # heroes at half size
    rows = 4
    names = [s for s in STYLES if s in heroes]
    sheet = np.zeros((rows * cell_h, len(names) * cell_w, 3))
    for i, s in enumerate(names):
        glass, m, th = heroes[s]
        ys, _ = np.nonzero(m > 0.5)
        top, bot = ys.min(), ys.max()
        level = bot - 0.6 * (bot - top)
        yy = np.arange(H)[:, None] + (np.arange(W)[None, :] - W / 2) * 0.12  # a little tilt
        wa = (m * np.clip(yy - level + 0.5, 0, 1) * 0.42)[..., None]
        line = (m * np.clip(1 - np.abs(yy - level) / 2.5, 0, 1) * 0.5)[..., None]
        bases = [
            np.broadcast_to(cobalt, (H, W, 3)),
            np.broadcast_to(cobalt, (H, W, 3)) * (1 - wa) + water * wa,
            np.broadcast_to(white, (H, W, 3)),
            None,
        ]
        bases[1] = bases[1] * (1 - line) + line
        for r in range(3):
            img = over(bases[r], glass)
            small = np.asarray(Image.fromarray(np.round(img * 255).astype(np.uint8)).resize((cell_w, cell_h), Image.LANCZOS))
            sheet[r * cell_h:(r + 1) * cell_h, i * cell_w:(i + 1) * cell_w] = small / 255
        tile = np.broadcast_to(cobalt * 0.82 + 0.18, (cell_h, cell_w, 3)).copy()
        t = over(np.broadcast_to(cobalt * 0.82 + 0.18, (480, 288, 3)), th)
        tile[(cell_h - 480) // 2:(cell_h - 480) // 2 + 480, (cell_w - 288) // 2:(cell_w - 288) // 2 + 288] = t
        sheet[3 * cell_h:4 * cell_h, i * cell_w:(i + 1) * cell_w] = tile
    Image.fromarray(np.round(sheet * 255).astype(np.uint8)).save(DESIGN / "contact-sheet.png", optimize=True)


if __name__ == "__main__":
    main()
