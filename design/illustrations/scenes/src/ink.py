"""Editorial ink kit for FORM scenes. Every mark is a filled path (Xcode-safe SVG subset)."""
import math, random

INK, PAPER = "#0B0A1F", "#F6F4EE"
COBALT, VOLT, EMBER, PINK, MINT, SKY = "#3124F6", "#EEFF3A", "#FF6A2B", "#FF5FA2", "#3DDC97", "#7DE3FF"
SKINS = ["#F6C7A4", "#D9925F", "#8D5A3B", "#5B3A29"]
BLUSH, LILAC, LEMON = "#FFD9E6", "#E3DCFF", "#FFF59A"

def _f(v):
    s = f"{v:.1f}"
    s = s[:-2] if s.endswith(".0") else s
    return "0" if s == "-0" else s

def _spline(pts, n):
    """Catmull-Rom through pts, n samples."""
    if len(pts) == 2:
        (x0, y0), (x1, y1) = pts
        return [(x0 + (x1 - x0) * i / (n - 1), y0 + (y1 - y0) * i / (n - 1)) for i in range(n)]
    P = [pts[0]] + list(pts) + [pts[-1]]
    segs = len(pts) - 1
    out = []
    for i in range(n):
        t = i / (n - 1) * segs
        k = min(int(t), segs - 1)
        u = t - k
        p0, p1, p2, p3 = P[k], P[k + 1], P[k + 2], P[k + 3]
        out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * u + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * u * u
                                + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * u ** 3) for j in (0, 1)))
    return out

def _length(pts):
    return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))

def _poly(points):
    """Absolute M then relative l: compact closed polygon path data."""
    x0, y0 = points[0]
    d = [f"M{_f(x0)} {_f(y0)}l"]
    px, py = round(x0, 1), round(y0, 1)
    for x, y in points[1:]:
        x, y = round(x, 1), round(y, 1)
        d.append(f"{_f(x - px)} {_f(y - py)}")
        px, py = x, y
    return " ".join(d).replace(" -", "-") + "z"

def brush(pts, w, fill=INK, taper=0.25, cap=False, seed=1, opacity=None):
    """Variable-width ink stroke as a filled path. taper: width fraction at the ends (1 = even)."""
    rnd = random.Random(seed)
    n = max(6, int(_length(pts) / 4.5))
    c = _spline(pts, n)
    L, R = [], []
    for i, (x, y) in enumerate(c):
        a, b = c[max(i - 1, 0)], c[min(i + 1, n - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        m = math.hypot(dx, dy) or 1
        nx, ny = -dy / m, dx / m
        t = i / (n - 1)
        k = taper + (1 - taper) * math.sin(math.pi * t) ** 0.6
        hw = w * k * (0.92 + 0.16 * rnd.random()) / 2 if 0 < i < n - 1 else w * k / 2
        L.append((x + nx * hw, y + ny * hw)); R.append((x - nx * hw, y - ny * hw))
    pts_out = L[:]
    if cap:
        (x, y), (lx, ly) = c[-1], L[-1]
        a0 = math.atan2(ly - y, lx - x); r = math.dist((x, y), (lx, ly))
        pts_out += [(x + r * math.cos(a0 - math.pi * s / 5), y + r * math.sin(a0 - math.pi * s / 5)) for s in range(1, 5)]
    pts_out += R[::-1]
    if cap:
        (x, y), (rx, ry) = c[0], R[0]
        a0 = math.atan2(ry - y, rx - x); r = math.dist((x, y), (rx, ry))
        pts_out += [(x + r * math.cos(a0 - math.pi * s / 5), y + r * math.sin(a0 - math.pi * s / 5)) for s in range(1, 5)]
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return f'<path fill="{fill}"{op} d="{_poly(pts_out)}"/>'

def limb(pts, w, fill, line=3.2, seed=2):
    """Outlined limb: ink stroke under a fill stroke, round ends."""
    return brush(pts, w + 2 * line, INK, taper=1, cap=True, seed=seed) + brush(pts, w, fill, taper=1, cap=True, seed=seed + 7)

def blob(pts, fill, opacity=None):
    """Smooth closed shape through pts (Catmull-Rom to cubic Bezier)."""
    n = len(pts)
    d = [f"M{_f(pts[0][0])} {_f(pts[0][1])}"]
    for i in range(n):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % n], pts[(i + 2) % n]
        c1 = (p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6)
        c2 = (p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6)
        d.append(f"C{_f(c1[0])} {_f(c1[1])} {_f(c2[0])} {_f(c2[1])} {_f(p2[0])} {_f(p2[1])}")
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return f'<path fill="{fill}"{op} d="{"".join(d).replace(" -", "-")}z"/>'

def inked(pts, fill, w=4.2, shift=(3, -2), gap=0.18, seed=3):
    """Spot fill with a slightly mis-registered ink outline that leaves a gap, like print."""
    sx, sy = shift
    ring = [(x + sx, y + sy) for x, y in pts]
    k = max(1, int(len(ring) * gap))
    outline = ring[k:] + ring[:1]
    return blob(pts, fill) + brush(outline, w, INK, taper=0.35, seed=seed)

def outline(pts, w=4, seed=4, closed=True):
    return brush(pts + ([pts[0]] if closed else []), w, INK, taper=0.5, seed=seed)

def circle(cx, cy, r, fill, opacity=None):
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return f'<circle cx="{_f(cx)}" cy="{_f(cy)}" r="{_f(r)}" fill="{fill}"{op}/>'

def ellipse(cx, cy, rx, ry, fill, opacity=None):
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return f'<ellipse cx="{_f(cx)}" cy="{_f(cy)}" rx="{_f(rx)}" ry="{_f(ry)}" fill="{fill}"{op}/>'

def sparkle(cx, cy, r, fill=INK):
    """Four-point star."""
    k = r * 0.22
    return blob_pts_poly([(cx, cy - r), (cx + k, cy - k), (cx + r, cy), (cx + k, cy + k), (cx, cy + r), (cx - k, cy + k), (cx - r, cy), (cx - k, cy - k)], fill)

def blob_pts_poly(pts, fill):
    return f'<path fill="{fill}" d="{_poly(pts)}"/>'

def marks(cx, cy, r0, r1, angles, w=3.6, seed=5):
    """Short motion marks radiating from a point (angles in degrees)."""
    out = []
    for i, a in enumerate(angles):
        t = math.radians(a)
        out.append(brush([(cx + r0 * math.cos(t), cy + r0 * math.sin(t)), (cx + r1 * math.cos(t), cy + r1 * math.sin(t))], w, INK, taper=0.4, seed=seed + i))
    return "".join(out)

def dots(pts, r=2.2, fill=INK):
    return "".join(circle(x, y, r, fill) for x, y in pts)

def head(cx, cy, r, skin, hair="short", hair_fill=INK, turn=0, face=True):
    """Simple head: skin disc, ink hair shape, optional dot eyes. turn shifts features (-1 left, 1 right)."""
    s = ""
    if hair == "long":
        s += blob([(cx - r * 1.15, cy - r * 0.2), (cx - r * 0.7, cy - r * 1.15), (cx + r * 0.7, cy - r * 1.15), (cx + r * 1.15, cy - r * 0.2),
                   (cx + r * 1.1, cy + r * 1.5), (cx - r * 1.1, cy + r * 1.5)], hair_fill)
    if hair == "bun":
        s += circle(cx - turn * r * 0.5, cy - r * 1.15, r * 0.45, hair_fill)
    s += circle(cx, cy, r, skin)
    s += outline([(cx + r * math.cos(a), cy + r * math.sin(a)) for a in [i * math.pi / 6 for i in range(12)]], w=3, seed=int(cx))
    caps = {
        "short": [(cx - r * 1.04, cy + r * 0.05), (cx - r * 0.85, cy - r * 0.75), (cx, cy - r * 1.12), (cx + r * 0.85, cy - r * 0.75), (cx + r * 1.04, cy - r * 0.05), (cx + r * 0.3 * turn, cy - r * 0.45)],
        "long": [(cx - r * 1.05, cy + r * 0.2), (cx - r * 0.85, cy - r * 0.8), (cx, cy - r * 1.12), (cx + r * 0.85, cy - r * 0.8), (cx + r * 1.05, cy + r * 0.2), (cx + r * 0.2 * turn, cy - r * 0.5)],
        "bun": [(cx - r * 1.04, cy), (cx - r * 0.8, cy - r * 0.8), (cx, cy - r * 1.1), (cx + r * 0.8, cy - r * 0.8), (cx + r * 1.04, cy), (cx + r * 0.2 * turn, cy - r * 0.5)],
        "curly": [(cx - r * 1.2, cy + r * 0.1), (cx - r * 1.15, cy - r * 0.8), (cx - r * 0.4, cy - r * 1.3), (cx + r * 0.45, cy - r * 1.3), (cx + r * 1.15, cy - r * 0.8), (cx + r * 1.2, cy + r * 0.1), (cx + r * 0.2 * turn, cy - r * 0.35)],
        "bald": None,
        "cap": [(cx - r * 1.05, cy - r * 0.1), (cx - r * 0.8, cy - r * 0.9), (cx, cy - r * 1.12), (cx + r * 0.8, cy - r * 0.9), (cx + r * 1.05, cy - r * 0.1)],
    }
    if caps.get(hair):
        s += blob(caps[hair], hair_fill)
    if hair == "cap":
        s += brush([(cx + r * 0.6 * (turn or 1), cy - r * 0.15), (cx + r * 1.7 * (turn or 1), cy - r * 0.05)], r * 0.32, hair_fill, taper=1, cap=True)
    if face:
        ex = cx + r * 0.32 * turn
        s += circle(ex - r * 0.3, cy + r * 0.12, r * 0.09, INK) + circle(ex + r * 0.3, cy + r * 0.12, r * 0.09, INK)
    return s

def svg(w, h, body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{body}</svg>\n'
