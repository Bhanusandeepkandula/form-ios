"""FORM food and logging illustrations, drawn as code.

Run: python3 design/illustrations/food/art.py
Writes sources to design/illustrations/{food,logging}/*.svg, copies them into the
Food/ and Logging/ imagesets and validates every file (Xcode-safe subset, < 25 KB).

Style sheet (brief 2.4, Food & objects)
- 240 x 240 viewBox, dish spans ~80 % (x 24..216), resting on a baseline near y 200.
- 3/4 top view: circles become ellipses at ry = 0.66 rx.
- Flat colour. Form comes from a flat darker "side face" (like a thick clay object), never from gradients.
- One gradient per file: the soft white highlight `hl`, always top-left (light from top-left).
- Contact shadow: two stacked flat ink ellipses at low opacity, offset down-right.
- One vessel family: paper ceramic plate, paper ceramic bowl, steel katori, glass. Same proportions everywhere.
- Ink (#0B0A1F) only for small accents that help at 44 pt (seeds, char, viewfinder corners).
"""
import math
import os
import random
import re
import shutil
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
SRC = {"food": os.path.join(ROOT, "design/illustrations/food"), "logging": os.path.join(ROOT, "design/illustrations/logging")}
XCA = {"food": os.path.join(ROOT, "ios/FORM/Resources/Assets.xcassets/Food"),
       "logging": os.path.join(ROOT, "ios/FORM/Resources/Assets.xcassets/Logging")}

INK = "#0B0A1F"
PAPER = "#F6F4EE"
# vessel colours
RIM, SIDE, WELL = "#FFFFFF", "#D8D1C0", "#EFEBE2"
STEEL_RIM, STEEL_SIDE, STEEL_IN = "#EEF1F4", "#AEB6C2", "#CDD3DB"
LEAF, LEAF_D = "#3E9B3A", "#2C7A2A"
CORIANDER = "#3DAA45"


def f(v):
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def attrs(kw):
    out = []
    for k, v in kw.items():
        if v is None:
            continue
        k = k.rstrip("_").replace("_", "-")
        out.append(f'{k}="{f(v) if isinstance(v, float) else v}"')
    return " ".join(out)


def E(cx, cy, rx, ry, fill, **kw):
    return f'<ellipse cx="{f(cx)}" cy="{f(cy)}" rx="{f(rx)}" ry="{f(ry)}" fill="{fill}" {attrs(kw)}/>'.replace(" />", "/>")


def C(cx, cy, r, fill, **kw):
    return f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(r)}" fill="{fill}" {attrs(kw)}/>'.replace(" />", "/>")


def P(d, fill, **kw):
    return f'<path d="{d}" fill="{fill}" {attrs(kw)}/>'.replace(" />", "/>")


def R(x, y, w, h, rx, fill, **kw):
    return f'<rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" rx="{f(rx)}" fill="{fill}" {attrs(kw)}/>'.replace(" />", "/>")


def G(children, transform=None, **kw):
    t = f' transform="{transform}"' if transform else ""
    a = attrs(kw)
    return f"<g{t}{' ' + a if a else ''}>" + "".join(children) + "</g>"


def stroke(d, color, w, **kw):
    return P(d, "none", stroke=color, stroke_width=w, stroke_linecap="round", stroke_linejoin="round", **kw)


def rot(deg, cx, cy):
    return f"rotate({f(deg)} {f(cx)} {f(cy)})"


def smooth(pts):
    """Closed smooth path through midpoints of a polygon."""
    n = len(pts)
    mid = lambda a, b: ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    m0 = mid(pts[-1], pts[0])
    d = f"M{f(m0[0])} {f(m0[1])}"
    for i in range(n):
        m = mid(pts[i], pts[(i + 1) % n])
        d += f"Q{f(pts[i][0])} {f(pts[i][1])} {f(m[0])} {f(m[1])}"
    return d + "Z"


def blob(cx, cy, rx, ry, seed, n=12, amp=0.08, rot_=0.0):
    rnd = random.Random(seed)
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n + rot_
        k = 1 + rnd.uniform(-amp, amp)
        pts.append((cx + math.cos(a) * rx * k, cy + math.sin(a) * ry * k))
    return smooth(pts)


def scatter(seed, n, cx, cy, rx, ry):
    """n points inside an ellipse, deterministic."""
    rnd = random.Random(seed)
    out = []
    while len(out) < n:
        x, y = rnd.uniform(-1, 1), rnd.uniform(-1, 1)
        if x * x + y * y <= 1:
            out.append((cx + x * rx, cy + y * ry, rnd.random()))
    return out


# ---------- shared pieces ----------

def hl(cx, cy, rx, ry, op=1.0):
    return E(cx, cy, rx, ry, "url(#hl)", opacity=op if op < 1 else None)


def shadow(cx, cy, rx, ry):
    return E(cx + 5, cy + 3, rx, ry, INK, opacity=0.06) + E(cx + 3, cy + 1, rx * 0.86, ry * 0.8, INK, opacity=0.07)


def plate(cx=120, cy=134, rx=100, ry=66):
    return "".join([
        shadow(cx, cy + 10, rx * 0.98, ry * 0.92),
        E(cx, cy + 7, rx, ry, SIDE),
        E(cx, cy, rx, ry, RIM),
        E(cx, cy + 3, rx * 0.74, ry * 0.72, WELL),
        E(cx, cy + 4.5, rx * 0.72, ry * 0.69, "#F6F3EC"),
    ])


def bowl(cx=120, cy=118, rx=86, ry=54, depth=62, side=SIDE, rim=RIM, inner=WELL, band=None):
    """Ceramic bowl: rim ellipse at cy, visible wall depth/2 below the rim. Draw food after it."""
    bottom = cy + ry + depth * 0.5
    body = (f"M{f(cx - rx)} {f(cy)}C{f(cx - rx)} {f(bottom - ry * 0.2)} {f(cx - rx * 0.5)} {f(bottom)} {f(cx)} {f(bottom)}"
            f"C{f(cx + rx * 0.5)} {f(bottom)} {f(cx + rx)} {f(bottom - ry * 0.2)} {f(cx + rx)} {f(cy)}Z")
    parts = [shadow(cx, bottom - 6, rx * 0.74, ry * 0.32), P(body, side)]
    if band:
        parts.append(E(cx, cy + depth * 0.18, rx * 0.99, ry, band))
    parts += [hl(cx - rx * 0.55, cy + ry * 0.75, rx * 0.3, depth * 0.3, 0.9),
              E(cx, cy, rx, ry, rim), E(cx, cy + 1.5, rx - 7, ry - 5.5, inner)]
    return "".join(parts)


def katori(cx=120, cy=118, rx=86, ry=54, depth=56):
    return bowl(cx, cy, rx, ry, depth, side=STEEL_SIDE, rim=STEEL_RIM, inner=STEEL_IN)


def surface(cx, cy, rx, ry, fill, lift=5):
    """Food surface sitting inside a bowl opening of (rx, ry)."""
    return E(cx, cy + lift, rx - 11, ry - 10, fill)


def leaf(cx, cy, length, width, angle, fill=CORIANDER, vein=None):
    d = (f"M{f(-length / 2)} 0Q0 {f(-width)} {f(length / 2)} 0Q0 {f(width)} {f(-length / 2)} 0Z")
    kids = [P(d, fill)]
    if vein:
        kids.append(stroke(f"M{f(-length / 2 + 2)} 0L{f(length / 2 - 3)} 0", vein, 1.2))
    return G(kids, f"translate({f(cx)} {f(cy)}) rotate({f(angle)})")


def coriander(seed, n, cx, cy, rx, ry):
    return "".join(leaf(x, y, 9, 4.5, r * 360, CORIANDER) for x, y, r in scatter(seed, n, cx, cy, rx, ry))


def curry_leaf(cx, cy, angle, s=1.0):
    return leaf(cx, cy, 22 * s, 8 * s, angle, "#2E7D32", "#1B5E20")


def chilli(cx, cy, angle, s=1.0):
    d = f"M{f(-14 * s)} 0Q0 {f(-6 * s)} {f(14 * s)} {f(-2 * s)}Q{f(4 * s)} {f(5 * s)} {f(-14 * s)} 0Z"
    return G([P(d, "#C62A1E"), stroke(f"M{f(14 * s)} {f(-2 * s)}l{f(4 * s)} {f(-3 * s)}", "#2E7D32", 2.2 * s)],
             f"translate({f(cx)} {f(cy)}) rotate({f(angle)})")


def seeds(seed, n, cx, cy, rx, ry, color=INK, r=1.6):
    return "".join(C(x, y, r * (0.7 + 0.5 * k), color) for x, y, k in scatter(seed, n, cx, cy, rx, ry))


def grains(seed, n, cx, cy, rx, ry, colors, length=7, width=2.6):
    rnd = random.Random(seed)
    out = []
    for x, y, k in scatter(seed, n, cx, cy, rx, ry):
        out.append(E(x, y, length / 2, width / 2, colors[int(k * len(colors)) % len(colors)],
                     transform=rot(rnd.uniform(0, 180), x, y)))
    return "".join(out)


def lemon(cx, cy, angle=0, s=1.0):
    return G([P(f"M{f(-16 * s)} 0A{f(16 * s)} {f(16 * s)} 0 0 0 {f(16 * s)} 0Z", "#E8C21A"),
              P(f"M{f(-13 * s)} 0A{f(13 * s)} {f(13 * s)} 0 0 0 {f(13 * s)} 0Z", "#FFF1A6"),
              stroke(f"M0 0L0 {f(11 * s)}M0 0L{f(-8 * s)} {f(8 * s)}M0 0L{f(8 * s)} {f(8 * s)}", "#F2D550", 1.4 * s)],
             f"translate({f(cx)} {f(cy)}) rotate({f(angle)})")


def onion_rings(cx, cy, s=1.0):
    return "".join(E(cx + dx * s, cy + dy * s, 11 * s, 7 * s, "none", stroke="#C9578E", stroke_width=2.4 * s)
                   for dx, dy in [(0, 0), (9, 5)]) + E(cx, cy, 6 * s, 3.6 * s, "none", stroke="#E7A3C4", stroke_width=1.6 * s)


def svg(body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240" width="240" height="240">'
            '<defs><radialGradient id="hl" cx="0.4" cy="0.35" r="0.6">'
            '<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.75"/>'
            '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient></defs>'
            + body + "</svg>\n")


# ---------- glasses and vessels ----------

def tumbler(cx, base, top_w, bot_w, h, liquid=None, level=0.75, glass="#DDF4FB", edge="#9CCFE2", rim_ry=None, foam=None):
    """Clear glass with optional liquid. base = y of the bottom."""
    ty = base - h
    rt, rb = top_w / 2, bot_w / 2
    rry = rim_ry or rt * 0.3
    bry = rb * 0.3
    parts = [shadow(cx, base, rb * 1.25, bry * 1.3)]
    body = f"M{f(cx - rt)} {f(ty)}L{f(cx - rb)} {f(base)}A{f(rb)} {f(bry)} 0 0 0 {f(cx + rb)} {f(base)}L{f(cx + rt)} {f(ty)}Z"
    parts.append(P(body, glass, opacity=0.9))
    if liquid:
        ly = base - h * level
        rl = rb + (rt - rb) * level
        lbody = f"M{f(cx - rl)} {f(ly)}L{f(cx - rb + 2)} {f(base - 2)}A{f(rb - 2)} {f(bry)} 0 0 0 {f(cx + rb - 2)} {f(base - 2)}L{f(cx + rl)} {f(ly)}Z"
        parts.append(P(lbody, liquid[0]))
        parts.append(E(cx, ly, rl - 1.5, rl * 0.3, liquid[1]))
        if foam:
            parts.append(E(cx, ly - 1, rl - 3, rl * 0.25, foam))
    parts.append(E(cx, ty, rt, rry, "none", stroke=edge, stroke_width=3))
    parts.append(P(f"M{f(cx - rt)} {f(ty)}L{f(cx - rb)} {f(base)}A{f(rb)} {f(bry)} 0 0 0 {f(cx + rb)} {f(base)}L{f(cx + rt)} {f(ty)}",
                   "none", stroke=edge, stroke_width=3, stroke_linejoin="round"))
    # glass shine: a long highlight stripe on the left
    parts.append(P(f"M{f(cx - rt + 9)} {f(ty + 12)}L{f(cx - rb + 8)} {f(base - 10)}", "none", stroke="#FFFFFF",
                   stroke_width=5, stroke_linecap="round", opacity=0.85))
    return "".join(parts)


# ---------- dishes ----------

def roti():
    out = [plate()]
    for i, (dy, c, d) in enumerate([(14, "#D9A055", "#B97A35"), (6, "#E3AE63", "#C58A40"), (-2, "#EDBD72", "#C98D44")]):
        out.append(E(120, 128 + dy + 5, 74, 46, d))
        out.append(P(blob(120, 128 + dy, 74, 46, 10 + i, 16, 0.03), c))
    rnd = random.Random(3)
    for x, y, k in scatter(4, 16, 120, 126, 58, 34):
        out.append(E(x, y, 3 + 4 * k, 2 + 2 * k, "#9C5A22", opacity=0.55 + 0.3 * k, transform=rot(rnd.uniform(-30, 30), x, y)))
    out.append(hl(96, 112, 46, 24, 0.9))
    out.append(P(blob(146, 124, 10, 5, 7, 8, 0.2), "#FFE7A0", opacity=0.8))  # ghee glint
    return out


def drumstick(cx, cy, angle, seed, s=1.0):
    meat = "M-28 2C-30 -18 -10 -27 6 -20C16 -16 24 -10 34 -6L36 6C26 10 16 18 4 22C-12 27 -27 20 -28 2Z"
    return G([
        R(30, -4.5, 24, 9, 4.5, "#F1E4CC"), C(56, -5, 6, "#F1E4CC"), C(56, 5, 6, "#F1E4CC"),
        G([P(meat, "#A33B16")], "translate(1 5)"),
        P(meat, "#D0611F"),
        hl(-10, -8, 18, 10),
        P(blob(-4, -2, 14, 8, seed, 8, 0.2), "#B84A17", opacity=0.7),
        seeds(seed, 7, -4, 0, 20, 12, "#6E2208", 1.3),
    ], f"translate({f(cx)} {f(cy)}) rotate({angle}) scale({s})")


def chicken():
    out = [plate()]
    out += [drumstick(96, 138, -30, 3), drumstick(140, 120, 16, 4)]
    out += [lemon(168, 158, -12, 0.9), onion_rings(76, 160, 0.9), coriander(9, 6, 124, 150, 30, 10)]
    return out


def egg():
    out = [plate()]
    for cx, cy, s in [(96, 130, 13), (148, 138, 14)]:
        out.append(P(blob(cx, cy + 3, 40, 27, s, 12, 0.12), "#E9E2D2"))
        out.append(P(blob(cx, cy, 40, 27, s, 12, 0.12), "#FFFFFF"))
        out.append(E(cx + 3, cy + 3, 14, 10, "#E88A10"))
        out.append(E(cx + 2, cy + 1, 14, 10, "#FFB321"))
        out.append(E(cx - 2, cy - 2, 6, 3.6, "#FFE29A"))
    out.append(seeds(5, 14, 122, 132, 60, 30, INK, 1.2))
    out.append(coriander(6, 5, 122, 136, 56, 26))
    return out


def dosa():
    out = [plate(cy=138)]
    rnd = random.Random(5)
    lace = "".join(E(rnd.uniform(-80, 70), rnd.uniform(-12, 10), rnd.uniform(3, 7), rnd.uniform(1.5, 3), "#B5641A",
                     opacity=0.55) for _ in range(16))
    out.append(G([
        P("M-104 6L88 -4Q100 8 88 22L-104 18Z", "#A95A16"),
        P("M-104 -8L88 -22Q104 0 88 14L-104 10Z", "#E0922E"),
        P("M-100 -6L84 -19Q92 -14 94 -8L-100 0Z", "#F3BC5C"),
        lace,
        E(92, -4, 8, 18, "#F6D89C"), P("M92 -22Q104 -4 92 14", "none", stroke="#A95A16", stroke_width=3),
        P(blob(92, -2, 5, 10, 3, 8, 0.1), "#E7A64A"),
    ], "translate(116 134) rotate(-14)"))
    out.append(hl(80, 120, 42, 12, 0.8))
    out.append(katori(62, 172, 26, 16, 14))
    out.append(E(62, 174, 18, 10, "#F6F1DE"))
    out.append(seeds(21, 4, 62, 174, 11, 5, INK, 1.1))
    out.append(curry_leaf(66, 172, 20, 0.5))
    out.append(katori(176, 174, 28, 17, 15))
    out.append(E(176, 176, 20, 11, "#D97E2A"))
    out.append(E(171, 174, 7, 3.5, "#F2B64F"))
    out.append(leaf(182, 177, 9, 4, 30))
    return out


def dal():
    out = [katori(cy=112, depth=66)]
    out.append(surface(120, 112, 86, 54, "#F0AE2C"))
    out.append(hl(100, 104, 38, 16, 0.6))
    out += [P(blob(90, 116, 8, 4, 1, 8, 0.2), "#FFE48A"), P(blob(150, 124, 7, 3.5, 2, 8, 0.2), "#FFE48A")]
    out.append(seeds(31, 18, 122, 118, 58, 28, "#6A3B12", 1.4))
    out += [curry_leaf(104, 120, -20), curry_leaf(118, 112, 40, 0.9), chilli(146, 108, 10)]
    out.append(coriander(8, 5, 124, 124, 40, 18))
    return out


def biryani():
    out = [plate()]
    out.append(P(blob(120, 128, 82, 44, 2, 14, 0.06), "#E7D8B6"))
    out.append(P(blob(120, 116, 74, 48, 3, 14, 0.07), "#F7EEDA"))
    out.append(grains(40, 70, 120, 118, 66, 40, ["#FFFFFF", "#FFFFFF", "#F6C343", "#EE9A2E", "#FFFDF4"]))
    out.append(hl(94, 98, 40, 20, 0.7))
    # meat-neutral on purpose: veg pulao and chicken biryani share this art
    for x, y in [(98, 104), (140, 110), (122, 128), (86, 124)]:
        out.append(P(f"M{x - 8} {y}Q{x} {y - 11} {x + 8} {y}Q{x} {y - 4} {x - 8} {y}Z", "#F4D7A0", stroke="#C8904A", stroke_width=1.2))
    for x, y, k in scatter(12, 6, 120, 116, 50, 24):
        out.append(C(x, y, 3.6, "#5DBB4A"))
    for x, y, k in scatter(13, 5, 120, 118, 50, 24):
        out.append(R(x - 3, y - 3, 6, 6, 1.5, "#FF8A2B"))
    rnd = random.Random(8)
    for x, y, k in scatter(9, 9, 120, 122, 58, 30):
        out.append(stroke(f"M{f(x)} {f(y)}q4 -5 8 0", "#8A4413", 2.4))
    out.append(leaf(112, 100, 13, 6, 30, "#2E9E4F", "#1E7A3A"))
    out.append(leaf(152, 134, 13, 6, -40, "#2E9E4F", "#1E7A3A"))
    out.append(lemon(186, 156, -20, 0.75))
    out.append(onion_rings(60, 160, 0.8))
    return out


def rice_mound(cx, cy, rx, ry, seed, base="#FBF8F0", shade="#E6DFCC"):
    return (P(blob(cx, cy + 6, rx, ry * 0.9, seed, 14, 0.05), shade) + P(blob(cx, cy, rx * 0.97, ry, seed + 1, 14, 0.06), base)
            + grains(seed, int(rx * ry / 55), cx, cy, rx * 0.85, ry * 0.8, ["#FFFFFF", "#EFE8D6", "#FFFFFF"], 7, 2.4))


def fish():
    out = [plate()]
    body = "M-62 0C-40 -30 20 -34 50 -12L74 -30Q70 0 74 30L50 12C20 34 -40 30 -62 0Z"
    out.append(G([
        G([P(body, "#9E3412")], "translate(0 6)"),
        P(body, "#D2541E"),
        P("M-62 0C-40 -30 20 -34 50 -12L52 -6C20 -24 -30 -24 -58 2Z", "#E9793A"),
        stroke("M-22 -16l10 30M0 -18l10 34M22 -16l9 28", "#8E2A0C", 3),
        C(-44, -6, 4.5, "#FFFFFF"), C(-44, -6, 2.4, INK),
        hl(-20, -12, 30, 10),
    ], "translate(116 128) rotate(-10)"))
    out += [lemon(172, 160, -8, 0.9), onion_rings(70, 160, 0.9), coriander(19, 5, 110, 150, 30, 8)]
    return out


def rice():
    out = [bowl(cy=128, depth=58)]
    out.append(rice_mound(120, 112, 70, 40, 21))
    out.append(hl(96, 98, 34, 16, 0.8))
    out.append(curry_leaf(140, 104, -30, 0.8))
    return out


def curry():
    out = [bowl(cy=116, depth=62, band="#FF6A2B")]
    out.append(surface(120, 116, 86, 54, "#C9461A"))
    out.append(hl(100, 108, 40, 16, 0.5))
    for i, (x, y) in enumerate([(98, 116), (126, 110), (146, 126), (112, 132), (84, 128)]):
        out.append(P(blob(x, y + 3, 11, 8, 50 + i, 8, 0.15), "#8F2E0E"))
        out.append(P(blob(x, y, 11, 8, 50 + i, 8, 0.15), "#E08A4B"))
    out.append(P("M96 104Q120 96 140 106Q124 112 108 108", "none", stroke="#FFF4E0", stroke_width=4, stroke_linecap="round"))
    out.append(coriander(12, 8, 120, 120, 44, 18))
    return out


def oats():
    out = [bowl(cy=116, depth=62)]
    out.append(surface(120, 116, 86, 54, "#E5CF9E"))
    rnd = random.Random(2)
    for x, y, k in scatter(3, 30, 120, 122, 60, 28):
        out.append(E(x, y, 4, 2.4, "#F3E3BD" if k > 0.5 else "#CDB37E", transform=rot(rnd.uniform(0, 180), x, y)))
    for x, y in [(98, 116), (114, 108), (102, 130)]:
        out += [C(x, y, 10, "#F4E3A1"), C(x, y, 10, "none", stroke="#E3C66A", stroke_width=1.6), seeds(x, 4, x, y, 3, 3, "#8A6A2A", 0.9)]
    for x, y, k in scatter(6, 7, 146, 120, 16, 12):
        out += [C(x, y, 5, "#3446B8"), C(x - 1.5, y - 1.5, 1.6, "#8E9BEA")]
    out.append(stroke("M86 104Q110 96 124 118T164 110", "#E39B19", 3.2, opacity=0.9))
    out.append(hl(100, 104, 36, 14, 0.6))
    return out


def banana_leaf(cx, cy, rx, ry, angle=-8):
    return G([P(blob(0, 0, rx, ry, 4, 10, 0.03), LEAF_D), P(blob(0, -4, rx, ry, 4, 10, 0.03), LEAF),
              stroke(f"M{-rx + 8} -4L{rx - 8} -4", "#7CC36A", 2.4),
              stroke(f"M-60 -4l-16 -26M-20 -4l-16 -30M20 -4l-16 -30M60 -4l-16 -26M-60 -4l-16 24M-20 -4l-16 28M20 -4l-16 28M60 -4l-16 24", "#5BAE4C", 1.4, opacity=0.7)],
             f"translate({cx} {cy}) rotate({angle})")


def idli():
    out = [plate(), banana_leaf(120, 130, 88, 44)]
    for x, y in [(92, 118), (136, 112), (118, 140)]:
        out += [E(x, y + 6, 26, 15, "#E4DDCC"), E(x, y, 26, 16, "#FFFFFF"), E(x - 6, y - 4, 12, 6, "#FFFFFF"),
                hl(x - 8, y - 4, 14, 8), seeds(x * 3, 5, x, y, 16, 9, "#E8E1D2", 1)]
    out.append(katori(60, 174, 26, 16, 14))
    out.append(E(60, 176, 18, 10, "#F6F1DE"))
    out.append(seeds(22, 4, 60, 176, 11, 5, INK, 1.1))
    out.append(katori(178, 172, 28, 17, 15))
    out.append(E(178, 174, 20, 11, "#D97E2A"))
    out.append(leaf(183, 175, 9, 4, 30))
    return out


def chickpeas(seed, n, cx, cy, rx, ry, color="#D6A35A", shade="#A8732F", r=6):
    out = []
    for x, y, k in sorted(scatter(seed, n, cx, cy, rx, ry), key=lambda p: p[1]):
        out += [C(x + 0.8, y + 1.4, r, shade), C(x, y, r, color), C(x - r * 0.35, y - r * 0.35, r * 0.35, "#F2D49A")]
    return "".join(out)


def snack():
    out = [bowl(cx=120, cy=120, rx=80, ry=50, depth=56, band="#3DDC97")]
    out.append(surface(120, 120, 80, 50, "#C98E44"))
    out.append(chickpeas(5, 26, 120, 122, 54, 24))
    out.append(seeds(7, 14, 120, 124, 50, 22, "#FFFFFF", 1.8))
    out += [curry_leaf(104, 112, -30, 0.8), curry_leaf(140, 128, 40, 0.8), lemon(150, 108, 20, 0.6)]
    out.append(hl(100, 108, 34, 14, 0.6))
    return out


def beans(seed, n, cx, cy, rx, ry):
    rnd = random.Random(seed)
    out = []
    for x, y, k in sorted(scatter(seed, n, cx, cy, rx, ry), key=lambda p: p[1]):
        a = rnd.uniform(0, 180)
        out += [R(x - 7, y - 3, 14, 6.5, 3.2, "#2F8A35", transform=rot(a, x, y + 1.5)),
                R(x - 7, y - 4, 14, 6.5, 3.2, "#5DBB4A", transform=rot(a, x, y))]
    return "".join(out)


def greens():
    out = [plate()]
    out.append(P(blob(120, 132, 70, 38, 3, 14, 0.07), "#2E7D32"))
    out.append(P(blob(120, 126, 66, 36, 4, 14, 0.08), "#3E9B3A"))
    out.append(beans(5, 40, 120, 124, 56, 28))
    out.append(seeds(6, 22, 120, 124, 54, 26, "#FFFFFF", 2))
    out.append(seeds(8, 14, 120, 124, 54, 26, INK, 1.2))
    out += [curry_leaf(96, 112, -20, 0.8), chilli(150, 116, 30, 0.8)]
    out.append(hl(96, 110, 34, 14, 0.6))
    return out


def curd():
    out = [bowl(cy=118, depth=62, band="#7DE3FF")]
    out.append(surface(120, 118, 86, 54, "#FFFDF8"))
    out.append(P("M92 118Q104 104 124 110Q146 116 136 128Q124 136 108 128", "none", stroke="#ECE6D8", stroke_width=3, stroke_linecap="round"))
    for x, y, k in scatter(4, 9, 132, 120, 22, 12):
        out += [E(x, y, 3.4, 4, "#B3123F"), E(x - 0.8, y - 1, 1.2, 1.4, "#FF8AA8")]
    out += [seeds(9, 8, 104, 122, 16, 10, INK, 1.2), curry_leaf(100, 116, -30, 0.7), leaf(150, 112, 14, 6, 20, "#3DAA45", "#2A8A38")]
    return out


def sambar():
    out = [katori(cy=112, depth=66)]
    out.append(surface(120, 112, 86, 54, "#C9621E"))
    out.append(hl(100, 104, 38, 16, 0.45))
    for x, y, a in [(100, 116, 20), (140, 110, -30)]:
        out.append(G([R(-14, -5, 28, 10, 5, "#4E8A2B"), E(14, 0, 3, 5, "#C9D98A"), stroke("M-10 -2L10 -2", "#3A6E1E", 1.2)], f"translate({x} {y}) rotate({a})"))
    for x, y in [(122, 124), (88, 128), (154, 124)]:
        out += [E(x, y + 2, 7, 5, "#B23A66"), E(x, y, 7, 5, "#E07AA0")]
    out += [R(116, 102, 10, 10, 2, "#F2A33A", transform=rot(20, 121, 107)), R(132, 126, 10, 10, 2, "#F2A33A")]
    out += [curry_leaf(108, 104, -20, 0.8), chilli(150, 132, -10, 0.8), seeds(3, 10, 120, 116, 50, 22, INK, 1.2)]
    return out


def upma():
    out = [plate()]
    out.append(P(blob(120, 132, 70, 38, 7, 14, 0.06), "#DCC892"))
    out.append(P(blob(120, 122, 66, 38, 8, 14, 0.06), "#F3E6BF"))
    out.append(seeds(9, 40, 120, 122, 58, 30, "#E2D09E", 1.6))
    for x, y, k in scatter(10, 8, 120, 122, 52, 26):
        out.append(C(x, y, 4, "#5DBB4A"))
    for x, y, k in scatter(11, 7, 120, 124, 52, 26):
        out.append(R(x - 3, y - 3, 6, 6, 1.5, "#FF8A2B"))
    for x, y in [(104, 114), (140, 126)]:
        out.append(P(f"M{x - 7} {y}Q{x} {y - 9} {x + 7} {y}Q{x} {y - 3} {x - 7} {y}Z", "#F4D7A0", stroke="#D8AE6A", stroke_width=1.2))
    out += [seeds(12, 12, 120, 122, 54, 28, INK, 1.2), curry_leaf(128, 108, 30, 0.8), lemon(176, 160, -14, 0.8)]
    out.append(hl(98, 108, 34, 14, 0.7))
    return out


def poha():
    out = [plate()]
    out.append(P(blob(120, 132, 72, 38, 2, 14, 0.06), "#D9A92A"))
    out.append(P(blob(120, 124, 68, 38, 3, 14, 0.06), "#F7D447"))
    rnd = random.Random(4)
    for x, y, k in scatter(5, 44, 120, 124, 60, 30):
        out.append(E(x, y, 4.5, 2.6, "#FBE27A" if k > 0.4 else "#E8B92A", transform=rot(rnd.uniform(0, 180), x, y)))
    out.append(chickpeas(6, 9, 120, 124, 50, 24, "#C2783A", "#8A4E1E", 4.5))
    for x, y, k in scatter(7, 12, 120, 118, 50, 22):
        out.append(stroke(f"M{f(x)} {f(y)}l6 {f(2 - 4 * k)}", "#E08A1E", 2.2))
    for x, y, k in scatter(8, 6, 120, 126, 46, 22):
        out += [E(x, y, 3.2, 3.8, "#C8174A")]
    out += [coriander(9, 8, 120, 124, 50, 24), lemon(178, 160, -14, 0.8)]
    out.append(hl(96, 108, 34, 14, 0.6))
    return out


def paratha():
    out = [plate()]
    for i, dy in enumerate([12, 4, -4]):
        out.append(P(blob(120, 126 + dy + 5, 70, 42, 30 + i, 9, 0.06, 0.3), "#B06A26"))
        out.append(P(blob(120, 126 + dy, 70, 42, 30 + i, 9, 0.06, 0.3), "#E4A550"))
    out.append(stroke("M74 118Q120 96 166 116M80 132Q120 112 162 130M90 144Q122 128 156 142", "#C3792F", 2.4, opacity=0.7))
    for x, y, k in scatter(13, 12, 120, 122, 52, 28):
        out.append(E(x, y, 4, 2.5, "#8E4A16", opacity=0.6))
    out.append(hl(96, 108, 40, 18, 0.9))
    out += [P("M110 104L130 100L138 108L118 113Z", "#FFE9A6"), P("M118 113L138 108L138 116L118 121Z", "#F0CC6A"),
            P("M110 104L118 113L118 121L110 112Z", "#E4BD58")]
    out.append(katori(184, 172, 24, 15, 13))
    out.append(E(184, 174, 16, 9, "#B8361A"))
    out.append(seeds(5, 5, 184, 174, 10, 5, "#F2C14A", 1.4))
    return out


def paneer():
    out = [plate()]
    out.append(stroke("M44 168L196 96", "#B9A27E", 4))
    out.append(C(196, 96, 4, "#B9A27E"))
    items = [(70, 156, "p"), (92, 145, "c"), (112, 136, "p"), (132, 126, "o"), (152, 117, "p"), (172, 107, "c")]
    for x, y, kind in items:
        if kind == "p":
            out += [P(f"M{x - 13} {y - 6}L{x + 9} {y - 13}L{x + 15} {y - 2}L{x - 7} {y + 5}Z", "#FFF1D6"),
                    P(f"M{x - 13} {y - 6}L{x - 7} {y + 5}L{x - 7} {y + 15}L{x - 13} {y + 4}Z", "#E39A4A"),
                    P(f"M{x - 7} {y + 5}L{x + 15} {y - 2}L{x + 15} {y + 8}L{x - 7} {y + 15}Z", "#F2B567"),
                    E(x + 2, y - 4, 5, 2.5, "#8A3A0E", opacity=0.5), E(x + 6, y + 6, 4, 2, "#8A3A0E", opacity=0.5)]
        elif kind == "c":
            out += [P(blob(x, y + 2, 11, 9, x, 6, 0.1), "#2E7D32"), P(blob(x, y, 11, 9, x, 6, 0.1), "#5DBB4A")]
        else:
            out += [P(blob(x, y + 2, 11, 9, x, 6, 0.1), "#B23A66"), P(blob(x, y, 11, 9, x, 6, 0.1), "#E68AB0")]
    out += [hl(100, 128, 40, 12, 0.7), lemon(70, 112, 10, 0.8), onion_rings(172, 156, 0.85), coriander(4, 6, 120, 150, 40, 10)]
    return out


def gravy_bowl(color, band, items, seed):
    out = [bowl(cy=116, depth=62, band=band), surface(120, 116, 86, 54, color), items,
           hl(100, 106, 40, 16, 0.45)]
    return out


def chole():
    items = chickpeas(3, 22, 120, 122, 56, 24, "#D9A562", "#8A5424", 6)
    out = gravy_bowl("#93461B", "#3DDC97", items, 1)
    out += [onion_rings(144, 112, 0.7), chilli(98, 112, -20, 0.8), coriander(5, 8, 120, 122, 44, 18)]
    return out


def rajma():
    out = gravy_bowl("#A33A1E", "#FF5FA2", "", 2)
    rnd = random.Random(6)
    for x, y, k in sorted(scatter(6, 20, 120, 122, 56, 24), key=lambda p: p[1]):
        a = rnd.uniform(0, 180)
        out += [E(x + 1, y + 1.4, 7.5, 4.6, "#4A0E0E", transform=rot(a, x, y)), E(x, y, 7.5, 4.6, "#8E1C1C", transform=rot(a, x, y)),
                E(x - 2, y - 1.5, 2.6, 1.3, "#D46A5A", transform=rot(a, x, y))]
    out += [stroke("M98 112Q116 104 132 112Q120 118 108 114", "#FFF4E0", 3.5), coriander(5, 8, 120, 122, 44, 18)]
    return out


def khichdi():
    out = [bowl(cy=116, depth=62, band="#7DE3FF")]
    out.append(surface(120, 116, 86, 54, "#EBC960"))
    out.append(grains(4, 44, 120, 122, 58, 26, ["#F7E39A", "#D9B145", "#FFF3C4"], 6, 2.4))
    out += [P(blob(118, 116, 16, 8, 3, 9, 0.2), "#F9C531"), P(blob(116, 114, 12, 5.5, 3, 9, 0.2), "#FFE58A")]
    out += [seeds(9, 14, 120, 122, 52, 24, "#6A3B12", 1.3), curry_leaf(146, 118, 30, 0.8), coriander(7, 5, 120, 126, 44, 18)]
    out.append(hl(96, 106, 34, 14, 0.6))
    return out


def pongal():
    out = [plate(), banana_leaf(120, 132, 84, 42, 6)]
    out.append(P(blob(120, 132, 52, 30, 5, 14, 0.04), "#D8C27A"))
    out.append(P(blob(120, 122, 50, 32, 6, 14, 0.05), "#F6E8B8"))
    out.append(grains(7, 30, 120, 122, 42, 24, ["#FFF7DA", "#E9D394"], 6, 2.4))
    out += [P(blob(116, 112, 12, 6, 2, 9, 0.2), "#FFE58A")]
    for x, y in [(98, 118), (138, 116), (126, 132)]:
        out.append(P(f"M{x - 7} {y}Q{x} {y - 9} {x + 7} {y}Q{x} {y - 3} {x - 7} {y}Z", "#F4D7A0", stroke="#C8904A", stroke_width=1.2))
    out += [seeds(9, 12, 120, 122, 40, 22, INK, 1.8), curry_leaf(146, 110, 40, 0.8)]
    out.append(hl(102, 108, 28, 12, 0.8))
    out.append(katori(184, 174, 24, 15, 13))
    out.append(E(184, 176, 16, 9, "#F6F1DE"))
    return out


def vada():
    out = [plate()]
    for x, y in [(90, 124), (142, 118), (118, 146)]:
        out += [E(x, y + 7, 30, 19, "#8A4512"), E(x, y, 30, 19, "#C9772A"), E(x - 4, y - 4, 22, 12, "#DE9440"),
                E(x, y + 1, 9, 5.5, "#7A3A0E"), E(x, y + 2.5, 8, 4, "#F6F3EC"), hl(x - 10, y - 6, 12, 6),
                seeds(x, 6, x, y, 22, 12, "#9C5418", 1.4)]
    out.append(katori(184, 168, 24, 15, 13))
    out.append(E(184, 170, 16, 9, "#F6F1DE"))
    out.append(seeds(23, 4, 184, 170, 10, 5, INK, 1.1))
    out.append(curry_leaf(60, 160, -20, 0.7))
    return out


def folded_roti(x, y, a, seed):
    return G([P("M-40 -4L36 -4A44 34 0 0 1 -40 30Z", "#B97A35", transform="translate(0 5)"),
              P("M-40 -4L36 -4A44 34 0 0 1 -40 30Z", "#E8B266"),
              stroke("M-40 -4L36 -4", "#C98D44", 2.2),
              seeds(seed, 7, -10, 10, 22, 10, "#9C5A22", 2.2), hl(-22, 4, 18, 8)],
             f"translate({x} {y}) rotate({a})")


def chapati_curry():
    out = [plate()]
    out += [folded_roti(82, 120, -18, 2), folded_roti(96, 146, -4, 3)]
    out.append(katori(160, 126, 44, 28, 30))
    out.append(E(160, 129, 33, 19, "#C9461A"))
    for i, (x, y) in enumerate([(150, 126), (166, 132), (170, 122)]):
        out += [P(blob(x, y + 2, 7, 5, 9 + i, 7, 0.15), "#8F2E0E"), P(blob(x, y, 7, 5, 9 + i, 7, 0.15), "#E08A4B")]
    out += [coriander(3, 5, 160, 128, 22, 10), onion_rings(176, 168, 0.7)]
    return out


def salad():
    out = [bowl(cy=120, depth=58, band="#3DDC97")]
    out.append(surface(120, 120, 86, 54, "#2E7D32"))
    for i, (x, y) in enumerate([(92, 112), (126, 104), (150, 118), (104, 128), (136, 130)]):
        out.append(P(blob(x, y, 20, 13, 70 + i, 12, 0.22), "#7BC74D" if i % 2 else "#5DAE3A"))
    for x, y in [(110, 116), (152, 130), (88, 126)]:
        out += [C(x, y, 9, "#D92E1E"), P(f"M{x - 9} {y}A9 9 0 0 0 {x + 9} {y}Z", "#F0563C"), C(x - 2, y + 2, 2, "#FFD9A0")]
    for x, y in [(134, 112), (100, 102)]:
        out += [E(x, y, 10, 7, "#3E8A2E"), E(x, y, 8, 5.4, "#D6F0B0"), seeds(x, 4, x, y, 4, 2.5, "#9CCB6E", 0.9)]
    out += [stroke("M120 124l14 -6M124 132l12 -2", "#FF8A2B", 3.4), onion_rings(80, 112, 0.6)]
    out.append(hl(98, 104, 34, 12, 0.6))
    return out


def apple_shape(cx, cy, s=1.0, color="#E23B2E", dark="#A81E1E"):
    body = "M0 -30C14 -40 40 -34 40 -6C40 22 22 40 4 34C2 33 -2 33 -4 34C-22 40 -40 22 -40 -6C-40 -34 -14 -40 0 -30Z"
    return G([P(body, dark, transform="translate(2 4)"), P(body, color), hl(-16, -14, 18, 16),
              stroke("M0 -30Q2 -40 6 -46", "#6B3E14", 3.2), leaf(16, -42, 22, 8, -20, "#3E9B3A", "#2C7A2A")],
             f"translate({f(cx)} {f(cy)}) scale({s})")


def banana_shape(cx, cy, a, s=1.0):
    body = "M-50 -8Q0 34 50 -14Q52 -6 46 0Q0 44 -48 0Z"
    return G([P(body, "#D9A21A", transform="translate(0 5)"), P(body, "#F7CF3B"),
              P("M-50 -8Q0 34 50 -14Q40 4 0 14Q-30 12 -50 -8Z", "#FFE27A"),
              P("M50 -14L56 -20L58 -16L52 -8Z", "#6B4A1E"), C(-48, -3, 3, "#4A3214")],
             f"translate({f(cx)} {f(cy)}) rotate({a}) scale({s})")


def fruit():
    out = [bowl(cx=120, cy=132, rx=88, ry=52, depth=56, band="#FF6A2B")]
    out.append(surface(120, 132, 88, 52, "#D8D1C0", 3))
    out.append(banana_shape(114, 100, -10, 0.9))
    for x, y, k in sorted(scatter(4, 12, 152, 116, 16, 10), key=lambda p: p[1]):
        out += [C(x, y + 1.5, 6.5, "#5A2A7A"), C(x, y, 6.5, "#8E4AB5"), C(x - 2, y - 2, 2, "#C9A2E0")]
    out += [C(88, 124, 24, "#E07A10"), C(86, 120, 24, "#FF9A1F"), hl(78, 112, 12, 10), seeds(2, 6, 86, 120, 16, 16, "#E88A16", 1)]
    out.append(apple_shape(132, 128, 0.62))
    return out


def banana():
    return [shadow(120, 168, 70, 14), banana_shape(124, 132, -8, 1.45), banana_shape(116, 118, -16, 1.35)]


def apple():
    return [shadow(120, 178, 46, 12), apple_shape(120, 130, 1.55)]


def milk():
    return [tumbler(120, 206, 92, 74, 150, ("#FBF7EC", "#FFFFFF"), 0.8, glass="#E7F3F8", edge="#9CC3D6"),
            E(120, 86, 44, 12, "#FFFFFF")]


def chai():
    out = [shadow(120, 196, 80, 14), E(120, 192, 74, 20, "#D8D1C0"), E(120, 188, 74, 20, RIM), E(120, 190, 52, 13, WELL)]
    out.append(tumbler(120, 186, 84, 62, 104, ("#B9763A", "#D8A066"), 0.82, foam="#E9C08E"))
    out.append(stroke("M86 114L92 172M154 114L148 172", "#B8DCEA", 2.4, opacity=0.8))
    out.append(stroke("M106 62q-8 -10 0 -20M126 60q-8 -10 0 -22", "#CFC8B6", 3.6, opacity=0.8))
    return out


def coffee():
    out = [shadow(120, 196, 84, 16)]
    out.append(bowl(120, 156, 84, 30, 36, side=STEEL_SIDE, rim=STEEL_RIM, inner=STEEL_IN))
    out.append(E(120, 158, 66, 22, "#9EA7B4"))
    tb, tt, h = 176, 74, 110
    out += [P(f"M{120 - 38} {tt}L{120 - 30} {tb}A30 10 0 0 0 {120 + 30} {tb}L{120 + 38} {tt}Z", STEEL_SIDE),
            hl(104, 120, 14, 40), E(120, tt, 38, 11, STEEL_RIM), E(120, tt + 1, 33, 8.5, "#C69B6A"), E(116, tt, 18, 4.5, "#E6C9A0"),
            stroke("M84 96L90 168", "#FFFFFF", 4, opacity=0.6)]
    out.append(stroke("M110 52q-8 -10 0 -20M130 50q-8 -10 0 -22", "#CFC8B6", 3.6, opacity=0.8))
    return out


def straw(x1, y1, x2, y2, color="#FFFFFF", stripe="#FF5FA2"):
    return stroke(f"M{x1} {y1}L{x2} {y2}", color, 7) + stroke(f"M{x1} {y1}L{x2} {y2}", stripe, 7, stroke_dasharray="6 6")


def smoothie():
    out = [straw(132, 120, 156, 34, "#FFFFFF", "#3DDC97")]
    out.append(tumbler(120, 206, 92, 72, 140, ("#F2588F", "#FF8AB4"), 0.86))
    out += [P("M150 70A16 16 0 0 1 178 76L164 86Z", "#E23B4E"), seeds(1, 5, 162, 76, 7, 4, "#FFE08A", 1)]
    return out


def yogurt_bowl():
    out = [bowl(cy=118, depth=62, band="#FF5FA2")]
    out.append(surface(120, 118, 86, 54, "#FFFDF8"))
    for x, y, k in scatter(3, 16, 98, 118, 22, 18):
        out.append(P(blob(x, y, 5, 4, int(k * 99), 6, 0.3), "#C68A3E" if k > 0.5 else "#9E6428"))
    for x, y in [(132, 108), (148, 118), (138, 128)]:
        out += [C(x, y, 9, "#F4E3A1"), C(x, y, 9, "none", stroke="#E3C66A", stroke_width=1.4)]
    for x, y, k in scatter(5, 6, 120, 132, 14, 6):
        out += [C(x, y, 4.6, "#3446B8"), C(x - 1.4, y - 1.4, 1.4, "#8E9BEA")]
    out += [P("M112 102Q118 92 126 98Q124 108 112 102Z", "#E23B4E"), leaf(150, 132, 14, 6, -20, "#3DAA45", "#2A8A38")]
    return out


def sandwich():
    out = [plate()]

    def half(x, y, flip):
        t1, t2, t3, h = (-46, -2), (26, -30), (36, 8), 28
        lerp = lambda a, b, k: (a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k)
        layers = [(0, 0.22, "#F1D3A0"), (0.22, 0.38, "#4CAF50"), (0.38, 0.52, "#E23B2E"), (0.52, 0.64, "#FFC93C"),
                  (0.64, 1, "#F1D3A0")]
        g = [P(f"M{t1[0]} {t1[1] + h}L{t3[0]} {t3[1] + h}L{t3[0] + 3} {t3[1] + h + 4}L{t1[0] + 3} {t1[1] + h + 4}Z", "#C7853E")]
        for k0, k1, col in layers:
            g.append(P(f"M{t1[0]} {f(t1[1] + h * k0)}L{t3[0]} {f(t3[1] + h * k0)}L{t3[0]} {f(t3[1] + h * k1)}L{t1[0]} {f(t1[1] + h * k1)}Z", col))
        g.append(stroke(f"M{t1[0]} {f(t1[1] + h * 0.3)}Q{-28} {f(t1[1] + h * 0.42)} {-18} {f(t1[1] + h * 0.3 - 3)}T{10} {f(t3[1] + h * 0.3 - 4)}T{t3[0]} {f(t3[1] + h * 0.3)}", "#4CAF50", 5))
        g.append(P(f"M{t1[0]} {t1[1]}L{t2[0]} {t2[1]}L{t3[0]} {t3[1]}Z", "#C7853E"))
        g.append(P(f"M{t1[0] + 7} {t1[1] - 1}L{t2[0] + 1} {t2[1] + 6}L{t3[0] - 4} {t3[1] - 3}Z", "#EFC17E"))
        g.append(stroke(f"M{t1[0]} {t1[1] + h * 0.22}L{t3[0]} {t3[1] + h * 0.22}M{t1[0]} {t1[1] + h * 0.64}L{t3[0]} {t3[1] + h * 0.64}", "#FFF3DA", 1.6, opacity=0.8))
        return G(g, f"translate({x} {y}) scale({-1 if flip else 1} 1)")
    out += [half(100, 112, False), half(144, 132, True), hl(86, 104, 20, 10, 0.7)]
    return out


def pasta():
    out = [plate()]
    out.append(P(blob(120, 128, 70, 40, 3, 14, 0.06), "#D9A94A"))
    rnd = random.Random(9)
    for i in range(14):
        r = 18 + i * 3.6
        a = rnd.uniform(0, 6.28)
        x0, y0 = 120 + math.cos(a) * r, 124 + math.sin(a) * r * 0.55
        x1, y1 = 120 + math.cos(a + 2.2) * r, 124 + math.sin(a + 2.2) * r * 0.55
        out.append(P(f"M{f(x0)} {f(y0)}A{f(r)} {f(r * 0.55)} 0 0 1 {f(x1)} {f(y1)}", "none", stroke="#F6D57E" if i % 2 else "#EBC064",
                     stroke_width=4.5, stroke_linecap="round"))
    out += [P(blob(122, 118, 30, 18, 4, 10, 0.15), "#B92A16"), P(blob(122, 116, 26, 15, 5, 10, 0.15), "#E0442A"),
            hl(112, 110, 12, 6), leaf(132, 110, 16, 7, -30, "#2E9E4F", "#1E7A3A"), leaf(118, 106, 14, 6, 20, "#2E9E4F", "#1E7A3A"),
            seeds(4, 10, 120, 126, 48, 24, "#FFF7D6", 1.6)]
    return out


def pizza():
    out = [shadow(120, 160, 98, 40), E(120, 140, 100, 58, "#B9702A"), E(120, 132, 100, 58, "#E7A458"), E(120, 133, 86, 49, "#D23A1E"),
           E(120, 132, 82, 46, "#FFD55C")]
    for x, y, k in scatter(3, 9, 120, 132, 64, 34):
        out += [E(x + 0.6, y + 1.2, 10, 6.5, "#8E1E10"), E(x, y, 10, 6.5, "#C8321E"), E(x - 3, y - 2, 3, 1.6, "#F07A5A")]
    for x, y, k in scatter(4, 6, 120, 132, 64, 34):
        out.append(leaf(x, y, 12, 5, k * 180, "#2E9E4F", "#1E7A3A"))
    out.append(stroke("M120 132L120 80M120 132L120 180M120 132L40 112M120 132L200 152M120 132L52 166M120 132L188 98", "#E6B24A", 2, opacity=0.7))
    out.append(hl(90, 112, 46, 20, 0.8))
    return out


def burger():
    out = [shadow(120, 196, 80, 14)]
    out += [P("M44 168Q44 196 120 196Q196 196 196 168Z", "#C9782E"), R(44, 160, 152, 14, 7, "#E9A65A")]
    out += [R(38, 140, 164, 24, 12, "#5A2E16"), R(40, 136, 160, 18, 9, "#7A4224"), seeds(3, 10, 120, 146, 70, 4, "#4A230F", 2)]
    out.append(P("M40 134L200 134L196 142L176 140L170 156L160 141L60 141L48 150Z", "#FFC93C"))
    out.append(stroke("M36 130Q46 122 56 130T76 130T96 130T116 130T136 130T156 130T176 130T196 130T206 128", "#4CAF50", 8))
    out.append(R(52, 120, 136, 10, 5, "#E23B2E"))
    out += [P("M40 120Q40 52 120 52Q200 52 200 120Z", "#C9782E"), P("M44 118Q46 58 120 58Q194 58 196 118Z", "#E9A65A"),
            hl(92, 80, 40, 18)]
    for x, y, k in scatter(5, 14, 120, 88, 56, 22):
        out.append(E(x, y, 3.4, 1.8, "#FFF4D6", transform=rot(k * 180, x, y)))
    return out


def noodles():
    out = [bowl(cy=126, depth=58, band="#FF6A2B")]
    out.append(surface(120, 126, 86, 54, "#E9B95A"))
    rnd = random.Random(2)
    for i in range(12):
        y = 112 + i * 3.4
        out.append(stroke(f"M{f(56 + rnd.uniform(0, 12))} {f(y)}q12 -8 24 0t24 0t24 0t24 0t24 0", "#F6D57E" if i % 2 else "#DDA846", 3.4))
    out += [stroke("M84 108L60 128", "#5DBB4A", 6), R(136, 112, 16, 8, 3, "#FF8A2B"), R(100, 128, 14, 7, 3, "#E23B2E"),
            stroke("M140 132l12 -4", "#5DBB4A", 6)]
    out += [stroke("M150 110L210 34", "#9E6428", 6), stroke("M162 114L216 46", "#C68A3E", 6)]
    out.append(hl(96, 112, 34, 12, 0.6))
    return out


def soup():
    out = [bowl(cy=118, depth=62, band="#FF6A2B")]
    out.append(surface(120, 118, 86, 54, "#E0472A"))
    out.append(P("M94 120Q100 106 120 108Q140 112 134 124Q126 132 112 126Q104 120 114 116", "none", stroke="#FFF1DC", stroke_width=3.4,
                 stroke_linecap="round"))
    for x, y in [(144, 110), (150, 126), (92, 128)]:
        out += [R(x - 5, y - 5, 10, 10, 2, "#B97A35"), R(x - 5, y - 7, 10, 10, 2, "#EBC071")]
    out += [leaf(108, 104, 16, 7, 20, "#2E9E4F", "#1E7A3A"), seeds(4, 8, 120, 120, 40, 16, INK, 1)]
    out += [stroke("M168 112L214 70", "#AEB6C2", 7), E(156, 120, 16, 9, "#C9D0D9", transform=rot(-38, 156, 120))]
    out.append(hl(100, 106, 36, 14, 0.5))
    return out


def sweets():
    out = [plate()]
    for x, y in [(92, 118), (126, 110), (108, 142)]:
        out += [C(x + 2, y + 4, 22, "#C9701A"), C(x, y, 22, "#F59A2A"), seeds(x, 22, x, y, 18, 18, "#FFC86A", 1.4),
                seeds(x + 1, 10, x, y, 18, 18, "#D97A1A", 1.2), hl(x - 8, y - 9, 12, 9)]
    for x, y in [(160, 136), (172, 112)]:
        out += [P(f"M{x - 22} {y}L{x} {y - 12}L{x + 22} {y}L{x} {y + 12}Z", "#E9DDC8"),
                P(f"M{x - 22} {y}L{x} {y + 12}L{x + 22} {y}L{x + 22} {y + 5}L{x} {y + 17}L{x - 22} {y + 5}Z", "#CDBFA6"),
                P(f"M{x - 18} {y}L{x} {y - 10}L{x + 18} {y}L{x} {y + 10}Z", "#F7F2E8")]
    out += [seeds(2, 5, 92, 98, 14, 4, "#5DBB4A", 1.6)]
    return out


def nuts():
    out = [bowl(cy=126, depth=56, band="#FF6A2B")]
    out.append(surface(120, 126, 86, 54, "#B9874E"))
    rnd = random.Random(3)
    for x, y, k in sorted(scatter(4, 30, 120, 118, 60, 26), key=lambda p: p[1]):
        a = rnd.uniform(0, 180)
        if k < 0.4:
            out += [P(f"M-9 0Q0 -7 9 0Q0 7 -9 0Z", "#8E5326", transform=f"translate({f(x)} {f(y)}) rotate({f(a)})"),
                    stroke("M-5 -1L5 -1", "#6B3A16", 1, transform=f"translate({f(x)} {f(y)}) rotate({f(a)})")]
        elif k < 0.75:
            out.append(stroke(f"M{f(x - 6)} {f(y)}q6 8 12 0", "#F2DDB2", 6.5))
        else:
            out += [E(x, y, 7, 5, "#C9A06A"), E(x, y, 4, 3, "#8EB84A")]
    out.append(hl(98, 108, 34, 12, 0.6))
    return out


def protein_shake():
    out = [shadow(120, 210, 52, 10)]
    out += [P("M78 76L84 200Q84 208 120 208Q156 208 156 200L162 76Z", "#DDF4FB", opacity=0.9),
            P("M81 112L85 198Q86 204 120 204Q154 204 155 198L159 112Z", "#8A5A3C"),
            E(120, 112, 39, 7, "#B07D55"),
            stroke("M150 132l-8 0M150 152l-8 0M150 172l-8 0", "#FFFFFF", 2.4, opacity=0.8),
            P("M78 76L84 200Q84 208 120 208Q156 208 156 200L162 76", "none", stroke="#9CCFE2", stroke_width=3),
            stroke("M90 88L94 192", "#FFFFFF", 5, opacity=0.85)]
    out += [R(74, 52, 92, 28, 8, "#0B0A1F"), R(78, 54, 84, 8, 4, "#2B2A40"), R(88, 32, 34, 24, 8, "#EEFF3A"), R(92, 34, 12, 6, 3, "#FBFFB8"),
            stroke("M128 44q22 -14 24 12", "#0B0A1F", 5)]
    return out


FOOD = {"roti": roti, "chicken": chicken, "egg": egg, "dosa": dosa, "dal": dal, "fish": fish, "rice": rice, "curry": curry,
        "oats": oats, "idli": idli, "snack": snack, "greens": greens, "curd": curd,
        "sambar": sambar, "upma": upma, "poha": poha, "paratha": paratha, "biryani": biryani, "paneer": paneer, "chole": chole,
        "rajma": rajma, "khichdi": khichdi, "pongal": pongal, "vada": vada, "chapati-curry": chapati_curry, "salad": salad,
        "fruit": fruit, "banana": banana, "apple": apple, "milk": milk, "chai": chai, "coffee": coffee, "smoothie": smoothie,
        "yogurt-bowl": yogurt_bowl, "sandwich": sandwich, "pasta": pasta, "pizza": pizza, "burger": burger, "noodles": noodles,
        "soup": soup, "sweets": sweets, "nuts": nuts, "protein-shake": protein_shake}


# ---------- logging ----------

def water(cx, base, w_top, w_bot, h, level=0.72):
    return tumbler(cx, base, w_top, w_bot, h, ("#5CC8F0", "#9BE3FA"), level)


BASE = 212  # shared baseline so the water set shows relative size


def water_cup():
    out = [water(112, BASE, 76, 60, 82, 0.7)]
    out.append(P(f"M150 {BASE - 66}C178 {BASE - 66} 178 {BASE - 24} 146 {BASE - 26}", "none", stroke="#9CCFE2", stroke_width=7, stroke_linecap="round"))
    return out


def water_glass():
    return [water(120, BASE, 84, 66, 124)]


def bottle(cx, base, w, h, neck_w, cap, level, ribs=True):
    x, top = cx - w / 2, base - h
    parts = [shadow(cx, base, w * 0.62, 9),
             P(f"M{f(cx - neck_w / 2)} {f(top)}L{f(cx - neck_w / 2)} {f(top + 14)}Q{f(x)} {f(top + 22)} {f(x)} {f(top + 44)}L{f(x)} {f(base - 14)}"
               f"Q{f(x)} {f(base)} {f(x + 14)} {f(base)}L{f(x + w - 14)} {f(base)}Q{f(x + w)} {f(base)} {f(x + w)} {f(base - 14)}L{f(x + w)} {f(top + 44)}"
               f"Q{f(x + w)} {f(top + 22)} {f(cx + neck_w / 2)} {f(top + 14)}L{f(cx + neck_w / 2)} {f(top)}Z", "#DDF4FB", stroke="#9CCFE2", stroke_width=3,
               stroke_linejoin="round")]
    ly = base - (h - 30) * level
    parts += [R(x + 3, ly, w - 6, base - ly - 3, 12, "#5CC8F0"), E(cx, ly + 2, w / 2 - 4, 5, "#9BE3FA")]
    if ribs:
        parts.append(stroke(f"M{f(x + 8)} {f(base - 40)}L{f(x + w - 8)} {f(base - 40)}", "#3FA9D6", 2, opacity=0.6))
    parts += [stroke(f"M{f(x + 10)} {f(top + 48)}L{f(x + 10)} {f(base - 18)}", "#FFFFFF", 5, opacity=0.85),
              R(cx - neck_w / 2 - 3, top - 22, neck_w + 6, 24, 5, cap), R(cx - neck_w / 2, top - 20, 8, 20, 3, "#FFFFFF", opacity=0.25)]
    for i in range(5):
        parts.append(stroke(f"M{f(cx - neck_w / 2 + 8 + i * (neck_w - 10) / 4)} {f(top - 18)}l0 16", "#2B2A40", 1.6))
    return "".join(parts)


def water_bottle():
    return [bottle(120, BASE, 72, 150, 36, INK, 0.72)]


def water_flask():
    x, w = 120 - 44, 88
    out = [bottle(120, BASE, w, 176, 50, "#3DDC97", 0.72, ribs=False)]
    top = BASE - 176
    out.append(P(f"M{140} {top - 16}Q{176} {top - 18} {174} {top + 6}", "none", stroke="#2BB57A", stroke_width=7, stroke_linecap="round"))
    out.append(stroke(f"M{x + w - 10} {BASE - 120}L{x + w - 10} {BASE - 30}", "#FFFFFF", 3, opacity=0.5, stroke_dasharray="2 10"))
    return out


def water_empty():
    out = [tumbler(120, BASE, 84, 66, 124)]
    out.append(stroke(f"M84 {BASE - 30}L156 {BASE - 30}", "#9CCFE2", 2.4, stroke_dasharray="5 6"))
    out.append(P(f"M120 {BASE - 82}C130 {BASE - 66} 132 {BASE - 58} 120 {BASE - 52}C108 {BASE - 58} 110 {BASE - 66} 120 {BASE - 82}Z", "#7DE3FF"))
    return out


def scaled(parts, s, dx, dy):
    return G(parts, f"translate({dx} {dy}) scale({s})")


def scan_plate():
    out = [scaled(biryani(), 0.76, 29, 30)]
    corner = "M0 22L0 10Q0 0 10 0L22 0"
    for x, y, a in [(30, 32, 0), (210, 32, 90), (210, 206, 180), (30, 206, 270)]:
        out.append(G([stroke(corner, INK, 7)], f"translate({x} {y}) rotate({a})"))
    out += [R(36, 114, 168, 10, 5, "#3DDC97", opacity=0.35), R(36, 117, 168, 4, 2, "#3DDC97")]
    return out


def search_bowl():
    out = [scaled(curry(), 0.8, 14, 34)]
    out += [stroke("M170 160L204 196", INK, 14), C(146, 132, 38, "#7DE3FF", opacity=0.35), C(146, 132, 38, "none", stroke=INK, stroke_width=9),
            stroke("M124 118Q130 104 144 102", "#FFFFFF", 5)]
    return out


def meal_logged():
    out = [scaled(dal(), 0.82, 10, 20)]
    out += [C(176, 170, 30, "#2BB57A"), C(174, 166, 30, "#3DDC97"), stroke("M160 166L170 176L190 156", INK, 7)]
    return out


def empty_plate():
    out = [plate(cy=132)]
    out += [stroke("M22 108L22 176", "#AEB6C2", 7), stroke("M14 88L14 110Q14 116 22 116Q30 116 30 110L30 88M22 88L22 108", "#AEB6C2", 4.4)]
    out += [stroke("M218 112L218 176", "#AEB6C2", 7), P("M212 116L212 96Q212 72 224 70L224 116Z", "#C9D0D9")]
    out += [C(150, 150, 2.4, "#E2C79A"), C(156, 146, 1.6, "#E2C79A"), C(92, 120, 1.8, "#E2C79A")]
    out.append(hl(88, 112, 40, 18, 0.7))
    return out


LOGGING = {"scan-plate": scan_plate, "search-bowl": search_bowl, "meal-logged": meal_logged, "empty-plate": empty_plate,
           "water-cup": water_cup, "water-glass": water_glass, "water-bottle": water_bottle, "water-flask": water_flask,
           "water-empty": water_empty}


# ---------- build and validate ----------

ALLOWED = {"svg", "defs", "g", "path", "rect", "circle", "ellipse", "polygon", "line", "linearGradient", "radialGradient", "stop"}
FORBIDDEN_ATTR = re.compile(r"\b(class|style|href|xlink:href|filter|mask|clip-path)=")


def validate(path):
    errors = []
    size = os.path.getsize(path)
    if size >= 25 * 1024:
        errors.append(f"{size} bytes")
    text = open(path).read()
    try:
        root = ET.fromstring(text)
    except ET.ParseError as e:
        return [f"XML: {e}"]
    if root.get("viewBox") != "0 0 240 240":
        errors.append("viewBox")
    for el in root.iter():
        tag = el.tag.split("}")[-1]
        if tag not in ALLOWED:
            errors.append(f"element <{tag}>")
    if FORBIDDEN_ATTR.search(text):
        errors.append("forbidden attribute")
    ids = re.findall(r'url\(#([\w-]+)\)', text)
    for i in set(ids):
        if f'id="{i}"' not in text:
            errors.append(f"missing #{i}")
    return errors


CONTENTS = """{
  "images" : [
    {
      "filename" : "%s.svg",
      "idiom" : "universal"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  },
  "properties" : {
    "preserves-vector-representation" : true
  }
}
"""


def build(only=None):
    bad = 0
    for group, table in (("food", FOOD), ("logging", LOGGING)):
        os.makedirs(SRC[group], exist_ok=True)
        os.makedirs(XCA[group], exist_ok=True)
        with open(os.path.join(XCA[group], "Contents.json"), "w") as fh:
            fh.write('{"info":{"author":"xcode","version":1},"properties":{"provides-namespace":true}}\n')
        for name, fn in table.items():
            if only and name not in only:
                continue
            src = os.path.join(SRC[group], f"{name}.svg")
            with open(src, "w") as fh:
                fh.write(svg("".join(fn())))
            errs = validate(src)
            if errs:
                bad += 1
                print(f"FAIL {group}/{name}: {errs}")
            iset = os.path.join(XCA[group], f"{name}.imageset")
            os.makedirs(iset, exist_ok=True)
            for old in os.listdir(iset):
                os.remove(os.path.join(iset, old))
            shutil.copy(src, os.path.join(iset, f"{name}.svg"))
            with open(os.path.join(iset, "Contents.json"), "w") as fh:
                fh.write(CONTENTS % name)
    total = len(FOOD) + len(LOGGING)
    print(f"{total - bad}/{total} valid")
    return bad


if __name__ == "__main__":
    sys.exit(1 if build(sys.argv[1:] or None) else 0)
