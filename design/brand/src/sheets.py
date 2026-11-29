"""Builds the concept board and icon sheet HTML from rendered PNGs. Usage: python3 sheets.py <icondir>"""
import os, sys
d = sys.argv[1]
FONT = "font-family:'Inter',-apple-system,sans-serif"

def icon(src, px, label=None, fg="#fff"):
    lab = f'<div style="font-size:{max(10, px // 6)}px;color:{fg};margin-top:6px;text-align:center">{label}</div>' if label else ""
    return (f'<div style="display:flex;flex-direction:column;align-items:center;width:{max(px, 64)}px">'
            f'<img src="{src}" style="width:{px}px;height:{px}px;border-radius:{px * 0.2237:.1f}px;display:block;'
            f'box-shadow:0 {px // 30 + 1}px {px // 12 + 2}px rgba(0,0,0,.18)">{lab}</div>')

def page(body, w, bg="#F2F1EC"):
    return (f'<!doctype html><html><body style="margin:0;width:{w}px;background:{bg};{FONT};color:#0B0A1F">'
            f'{body}</body></html>')

# Concept board: each concept at 1024 (shown 220), 180, 60, 29 on a wallpaper, in Cobalt and Ember.
notes = {
    "A": ("Capsule F", "Picked. One bold glyph built from the app's own capsule bars. The free-floating middle bar is the progress bar that just rose. Survives 29 px, two colours carry every theme."),
    "B": ("Stacked FO/RM", "Strong word mark but four letters turn to texture below 60 px, and a stacked monogram sits too close to the developer family's own letter stacks."),
    "C": ("Stride", "Friendly motion figure, but abstract: at 29 px it reads as a slash and a dot, not as FORM."),
}
rows = ""
for k, (name, note) in notes.items():
    sizes = "".join(icon(f"concept-{k}.png", s, f"{s}") for s in (180, 60, 29))
    rows += (f'<div style="display:flex;gap:28px;align-items:center;padding:28px;border-bottom:1px dashed #0B0A1F33">'
             f'{icon(f"concept-{k}.png", 220)}{icon(f"concept-{k}-ember.png", 120)}'
             f'<div style="display:flex;gap:22px;align-items:flex-end;padding:22px;border-radius:24px;'
             f'background:linear-gradient(160deg,#2B2F4A,#6E5A8C 60%,#D88C6A)">{sizes}</div>'
             f'<div style="width:330px"><div style="font-size:26px;font-weight:700">{k}. {name}</div>'
             f'<div style="font-size:15px;line-height:1.45;margin-top:8px;color:#5A5975">{note}</div></div></div>')
open(os.path.join(d, "concepts.html"), "w").write(page(f'<div style="padding:24px 28px 0;font-size:34px;font-weight:700">FORM icon concepts</div>{rows}', 1280))

# Icon sheet: six theme icons on a light and a dark home screen, plus dark and tinted variants.
themes = ["Cobalt", "Daylight", "Ember", "Jade", "Berry", "Midnight"]
def screen(bg, fg, variant=""):
    cells = "".join(icon(f"{t}{variant}.png" if not variant else f"{t}{variant}.png", 120, t, fg) for t in themes)
    return f'<div style="display:flex;gap:34px;padding:40px;border-radius:44px;background:{bg}">{cells}</div>'
def onbg(variant, bg, label, tint=None):
    imgs = ""
    for t in themes:
        im = f'<img src="{t}{variant}.png" style="width:120px;height:120px;display:block">'
        imgs += (f'<div style="display:flex;flex-direction:column;align-items:center;width:120px"><div style="width:120px;height:120px;border-radius:27px;'
                 f'background:linear-gradient(180deg,#3A3A42,#121214);overflow:hidden">{im}</div><div style="font-size:16px;color:#fff;margin-top:6px">{t}</div></div>')
    return f'<div style="display:flex;gap:34px;padding:40px;border-radius:44px;background:{bg}">{imgs}</div>'
body = ('<div style="padding:36px;display:flex;flex-direction:column;gap:24px">'
        '<div style="font-size:34px;font-weight:700">FORM app icons, six themes</div>'
        + screen("linear-gradient(160deg,#F7E9DA,#D9E4F7 55%,#EAD9F2)", "#0B0A1F")
        + screen("linear-gradient(160deg,#17172B,#2A1F3D 55%,#0C1A24)", "#FFFFFF")
        + '<div style="font-size:20px;font-weight:600;margin-top:8px">iOS 18 dark and tinted variants</div>'
        + onbg("-dark", "#0E0E12", "Dark")
        + '<div style="font-size:15px;color:#5A5975">Top: dark (glyph on the system backdrop). Bottom: tinted source (grayscale; iOS maps luminance to the chosen tint).</div>' + onbg("-tinted", "#0E0E12", "Tinted")
        + '</div>')
open(os.path.join(d, "icon-sheet.html"), "w").write(page(body, 1060))
