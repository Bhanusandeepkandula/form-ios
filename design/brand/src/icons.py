"""FORM app icon generator: concepts, six theme icons, layered SVGs, render jobs.
Run: python3 icons.py <outdir>  then  node render.js <outdir>/jobs.json"""
import json, os, sys

# Theme icon colours (brief 2.1): field, glyph main, glyph accent, dark-mode accent
THEMES = {
    "Cobalt":   dict(field="#3124F6", main="#FFFFFF", accent="#EEFF3A", dark="#EEFF3A"),
    "Daylight": dict(field="#EEF3FF", main="#0B0A1F", accent="#1A5FE0", dark="#8AB4FF"),
    "Ember":    dict(field="#FF5A1F", main="#0B0A1F", accent="#FFFFFF", dark="#FF8A5B"),
    "Jade":     dict(field="#16C47F", main="#0B0A1F", accent="#FFFFFF", dark="#5BE3A9"),
    "Berry":    dict(field="#C2106A", main="#FFFFFF", accent="#2E0619", dark="#FF8EC0"),
    "Midnight": dict(field="#111114", main="#FFFFFF", accent="#EEFF3A", dark="#EEFF3A"),
}

def cap(x, y, w, h, role, extra=""):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{min(w, h) / 2:g}" fill="{{{role}}}"{extra}/>'

# Concept A: capsule F. Stem and top arm fuse; the middle arm floats free, like a bar that just rose.
GLYPH_A = [cap(282, 232, 176, 560, "M"), cap(282, 232, 470, 176, "M"), cap(500, 470, 252, 166, "A")]

# Concept B: stacked FO / RM monogram, heavy geometric letters.
def glyph_b():
    a, b, s, w = 212, 524, 288, 96
    f = [f'<rect x="{a}" y="{a}" width="{w}" height="{s}" rx="20" fill="{{M}}"/>',
         f'<rect x="{a}" y="{a}" width="{s}" height="{w}" rx="20" fill="{{M}}"/>',
         f'<rect x="{a}" y="{a + 142}" width="{220}" height="{88}" rx="20" fill="{{M}}"/>']
    o = [f'<path fill-rule="evenodd" fill="{{A}}" d="M{b + 100} {a}h88a100 100 0 0 1 100 100v88a100 100 0 0 1 -100 100h-88a100 100 0 0 1 -100 -100v-88a100 100 0 0 1 100 -100z'
         f'M{b + 116} {a + 96}h56a20 20 0 0 1 20 20v56a20 20 0 0 1 -20 20h-56a20 20 0 0 1 -20 -20v-56a20 20 0 0 1 20 -20z"/>']
    r = [f'<path fill-rule="evenodd" fill="{{M}}" d="M{a} {b + 20}a20 20 0 0 1 20 -20h170a98 98 0 0 1 0 196h-94v92h-96z'
         f'M{a + 96} {b + 74}h82a24 24 0 0 1 0 48h-82z"/>',
         f'<path fill="{{M}}" d="M{a + 150} {b + 180}h104l52 108h-104z"/>']
    m = [f'<path fill="{{M}}" d="M{b} {b + s}v-{s - 20}a20 20 0 0 1 20 -20h70l54 110l54 -110h70a20 20 0 0 1 20 20v{s - 20}h-92v-140l-38 80h-28l-38 -80v140z"/>']
    return f + o + r + m
GLYPH_B = glyph_b()

# Concept C: stride. A leaning capsule body with a sun-dot head and a short motion bar behind.
GLYPH_C = [cap(420, 330, 180, 470, "M", ' transform="rotate(22 510 565)"'),
           '<circle cx="668" cy="262" r="96" fill="{A}"/>',
           cap(170, 470, 170, 120, "M", ' transform="rotate(22 255 530)"')]

CONCEPTS = {"A": ("Capsule F", GLYPH_A), "B": ("Stacked FO/RM", GLYPH_B), "C": ("Stride", GLYPH_C)}

def shade(hexc, amt):
    """Mix toward white (amt>0) or black (amt<0)."""
    c = [int(hexc[i:i + 2], 16) for i in (1, 3, 5)]
    t = 255 if amt > 0 else 0
    return "#" + "".join(f"{round(v + (t - v) * abs(amt)):02X}" for v in c)

def glyph_svg(glyph, main, accent, ids=True):
    m = "url(#gm)" if ids else main
    a = "url(#ga)" if ids else accent
    return "".join(g.replace("{M}", m).replace("{A}", a) for g in glyph)

def defs(t):
    f, m, a = t["field"], t["main"], t["accent"]
    light = sum(int(f[i:i + 2], 16) for i in (1, 3, 5)) > 600
    return (f'<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{shade(f, 0.10 if not light else 0.5)}"/>'
            f'<stop offset="0.55" stop-color="{f}"/><stop offset="1" stop-color="{shade(f, -0.16 if not light else -0.05)}"/></linearGradient>'
            f'<radialGradient id="glow" cx="0.28" cy="0.18" r="0.75"><stop offset="0" stop-color="#FFFFFF" stop-opacity="{0.14 if not light else 0.6}"/>'
            f'<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>'
            f'<linearGradient id="gm" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{shade(m, 0.18) if m != "#FFFFFF" else m}"/><stop offset="1" stop-color="{shade(m, -0.08)}"/></linearGradient>'
            f'<linearGradient id="ga" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{shade(a, 0.3)}"/><stop offset="1" stop-color="{shade(a, -0.06)}"/></linearGradient>'
            f'<linearGradient id="hl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.20"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>'
            '<filter id="sh" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="18"/></filter>')

SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">{}</svg>\n'

def layer_background(t):
    return SVG.format(f'<defs>{defs(t)}</defs><rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/>')

def layer_glyph(glyph, t):
    return SVG.format(f'<defs>{defs(t)}</defs>{glyph_svg(glyph, t["main"], t["accent"])}')

def layer_highlight():
    return SVG.format('<defs><linearGradient id="hl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.20"/>'
                      '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient></defs>'
                      '<ellipse cx="512" cy="-40" rx="640" ry="330" fill="url(#hl)"/>')

def full(glyph, t):
    shadow = glyph_svg(glyph, "#000000", "#000000", ids=False)
    return SVG.format(f'<defs>{defs(t)}</defs><rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glow)"/>'
                      f'<g transform="translate(0 26)" opacity="0.26" filter="url(#sh)">{shadow}</g>'
                      f'{glyph_svg(glyph, t["main"], t["accent"])}'
                      '<ellipse cx="512" cy="-40" rx="640" ry="330" fill="url(#hl)"/>')

def dark(glyph, t):
    # iOS 18 dark: glyph only on transparent; the system draws the dark backdrop.
    return SVG.format(f'<defs><linearGradient id="gm" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4E4EC"/></linearGradient>'
                      f'<linearGradient id="ga" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{shade(t["dark"], 0.25)}"/><stop offset="1" stop-color="{t["dark"]}"/></linearGradient></defs>'
                      f'{glyph_svg(glyph, "", "")}')

def tinted(glyph):
    # iOS 18 tinted: grayscale glyph on transparent; luminance becomes the tint.
    return SVG.format(f'{glyph_svg(glyph, "#FFFFFF", "#A6A6A6", ids=False)}')

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    jobs = []
    def put(name, svg, size=1024, transparent=False):
        p = os.path.join(out, name + ".svg")
        open(p, "w").write(svg)
        jobs.append(dict(src=p, out=os.path.join(out, name + ".png"), w=size, transparent=transparent))
    for key, (_, g) in CONCEPTS.items():
        put(f"concept-{key}", full(g, THEMES["Cobalt"]))
        put(f"concept-{key}-ember", full(g, THEMES["Ember"]))
    chosen = os.environ.get("ICON", "A")
    g = CONCEPTS[chosen][1]
    for name, t in THEMES.items():
        put(f"{name}", full(g, t))
        put(f"{name}-dark", dark(g, t), transparent=True)
        put(f"{name}-tinted", tinted(g), transparent=True)
        put(f"{name}-layer-1-background", layer_background(t))
        put(f"{name}-layer-2-glyph", layer_glyph(g, t), transparent=True)
    put("layer-3-highlight", layer_highlight(), transparent=True)
    json.dump(jobs, open(os.path.join(out, "jobs.json"), "w"), indent=1)
