"""FORM Scenes: editorial ink illustrations. python3 scenes.py <outdir> [names...] writes one SVG per scene."""
import math, os, random, sys
from ink import *

WHITE = "#FFFFFF"

def ring(cx, cy, rx, ry, n=10, jitter=0.0, seed=0, start=0.0):
    rnd = random.Random(seed)
    return [(cx + rx * (1 + jitter * (rnd.random() - .5)) * math.cos(start + 2 * math.pi * i / n),
             cy + ry * (1 + jitter * (rnd.random() - .5)) * math.sin(start + 2 * math.pi * i / n)) for i in range(n)]

def backdrop(w, h, seed, fill=PAPER):
    """Organic paper shape so the ink reads on white sheets and on any canvas colour."""
    return blob(ring(w / 2, h / 2 + 4, w * 0.44, h * 0.41, n=8, jitter=0.16, seed=seed), fill)

def ground(x0, x1, y, seed):
    return brush([(x0, y), ((x0 + x1) / 2, y - 3), (x1, y)], 4.5, INK, taper=0.15, seed=seed)

def disc(cx, cy, r, fill, seed=0):
    return inked(ring(cx, cy, r, r, n=10), fill, w=3.6, seed=seed)

def hand(x, y, r, skin, seed=0):
    return circle(x, y, r, skin) + outline(ring(x, y, r, r, n=8), w=2.8, seed=seed)

def torso(cx, ty, w, h, fill, seed=0, lean=0):
    return inked([(cx - w / 2 + lean, ty + 12), (cx - w / 2 + 8 + lean, ty + 1), (cx + lean, ty - 2), (cx + w / 2 - 8 + lean, ty + 1),
                  (cx + w / 2 + lean, ty + 12), (cx + w / 2 - 3, ty + h), (cx - w / 2 + 3, ty + h)], fill, seed=seed)

def shorts(cx, ty, w, h=26):
    return blob([(cx - w / 2, ty), (cx + w / 2, ty), (cx + w / 2 + 5, ty + h), (cx + 7, ty + h + 2), (cx, ty + h * 0.55),
                 (cx - 7, ty + h + 2), (cx - w / 2 - 5, ty + h)], INK)

def shoe(x, y, s, upper, flip=False, seed=10):
    """Side-view sneaker, toe to the right (left when flip). (x, y) = heel at the ground."""
    k = -1 if flip else 1
    P = lambda px, py: (x + k * px * s, y + py * s)
    o = inked([P(0, -8), P(1, -34), P(10, -40), P(22, -32), P(34, -35), P(44, -46), P(54, -36), P(74, -26), P(94, -18), P(101, -8)], upper, w=3.4, seed=seed)
    o += blob([P(-3, -11), P(50, -10), P(103, -11), P(106, -3), P(98, 2), P(0, 2), P(-5, -3)], WHITE)
    o += outline([P(-3, -11), P(50, -10), P(103, -11), P(106, -3), P(98, 2), P(0, 2), P(-5, -3)], w=3.2, seed=seed + 1)
    for i in range(3):
        o += brush([P(46 + i * 10, -40 + i * 5), P(52 + i * 10, -30 + i * 5)], 3, INK, taper=0.5, seed=seed + 2 + i)
    return o

def zee(x, y, s, seed=0):
    return brush([(x, y), (x + s, y), (x, y + s), (x + s, y + s)], s * 0.22, INK, taper=0.6, seed=seed)

def confetti(items):
    out = ""
    for i, (x, y, a, c) in enumerate(items):
        t = math.radians(a)
        out += brush([(x - 6 * math.cos(t), y - 6 * math.sin(t)), (x + 6 * math.cos(t), y + 6 * math.sin(t))], 6, c, taper=1, cap=True, seed=90 + i)
    return out

# ---------------------------------------------------------------- onboarding (360 x 300)

def onboard_welcome():
    sk = SKINS[1]
    s = backdrop(360, 300, 1)
    s += disc(252, 92, 52, VOLT, seed=20)
    s += ground(46, 318, 266, 21)
    s += brush([(102, 128), (128, 127)], 4, INK, seed=22) + brush([(90, 150), (122, 149)], 4, INK, seed=23) + brush([(102, 172), (126, 171)], 4, INK, seed=24)
    s += limb([(162, 124), (146, 150), (136, 176)], 9, sk, seed=30)
    s += limb([(170, 192), (150, 222), (134, 250)], 11, sk, seed=31)
    s += shoe(114, 262, 0.42, EMBER, seed=32)
    s += torso(178, 110, 44, 70, COBALT, seed=33)
    s += shorts(178, 172, 40)
    s += limb([(188, 196), (204, 224), (212, 250)], 11, sk, seed=34)
    s += shoe(204, 264, 0.42, EMBER, seed=35)
    s += limb([(194, 120), (218, 104), (228, 76)], 9, sk, seed=36)
    s += hand(229, 68, 8, sk, seed=37)
    s += marks(229, 68, 16, 26, [-160, -120, -75, -30], seed=38)
    s += head(178, 90, 17, sk, hair="bun", turn=0.6)
    s += sparkle(86, 84, 11) + sparkle(314, 196, 7) + sparkle(66, 226, 6, COBALT)
    return svg(360, 300, s)

def onboard_health():
    sk = SKINS[2]
    s = backdrop(360, 300, 2)
    s += ground(70, 290, 268, 40)
    s += limb([(168, 214), (164, 254)], 12, INK, seed=41) + limb([(194, 214), (198, 254)], 12, INK, seed=42)
    s += shoe(176, 266, 0.36, SKY, flip=True, seed=43) + shoe(188, 266, 0.36, SKY, seed=44)
    s += torso(181, 104, 66, 116, MINT, seed=45)
    s += head(181, 82, 18, sk, hair="curly")
    heart = [(181, 142), (198, 118), (228, 112), (250, 132), (246, 166), (216, 200), (181, 228), (146, 200), (116, 166), (112, 132), (134, 112), (164, 118)]
    s += inked(heart, PINK, w=4.4, seed=46)
    s += brush([(128, 168), (156, 168), (166, 150), (180, 192), (194, 160), (204, 168), (234, 168)], 5, WHITE, taper=0.5, seed=47)
    s += limb([(150, 112), (122, 140), (132, 178)], 10, sk, seed=48) + hand(138, 182, 8, sk, 49)
    s += limb([(212, 112), (240, 140), (230, 178)], 10, sk, seed=50) + hand(224, 182, 8, sk, 51)
    s += sparkle(96, 92, 10) + sparkle(276, 74, 8, COBALT) + sparkle(290, 214, 6)
    s += marks(181, 120, 92, 104, [-150, -120, -60, -30], seed=52)
    return svg(360, 300, s)

def onboard_body():
    sk = SKINS[0]
    s = backdrop(360, 300, 3)
    s += ground(60, 300, 266, 60)
    s += inked([(94, 46), (124, 46), (124, 262), (94, 262)], WHITE, w=3.6, seed=61)
    for i in range(14):
        y = 60 + i * 14.5
        s += brush([(124, y), (124 - (14 if i % 2 == 0 else 8), y)], 3, INK, taper=0.6, seed=62 + i)
    s += blob_pts_poly([(128, 60), (146, 50), (146, 70)], EMBER)
    s += limb([(196, 172), (192, 254)], 15, INK, seed=80) + limb([(216, 172), (220, 254)], 15, INK, seed=81)
    s += shoe(200, 266, 0.36, COBALT, flip=True, seed=82) + shoe(212, 266, 0.36, COBALT, seed=83)
    s += head(206, 76, 17, sk, hair="long", turn=-0.6)
    s += torso(206, 98, 52, 80, PINK, seed=84)
    s += limb([(230, 106), (238, 142), (238, 172)], 9, sk, seed=85) + hand(238, 176, 7, sk, 86)
    s += limb([(184, 106), (160, 86), (138, 64)], 9, sk, seed=87) + hand(134, 61, 7, sk, 88)
    s += sparkle(286, 96, 10) + sparkle(264, 214, 6, COBALT)
    return svg(360, 300, s)

def onboard_goal():
    sk = SKINS[3]
    s = backdrop(360, 300, 4)
    s += inked([(96, 270), (180, 214), (262, 192), (318, 210), (352, 270)], MINT, seed=100)
    for i in range(5):
        x = 112 + i * 22; y = 262 - i * 13
        s += brush([(x, y), (x + 12, y - 7)], 3.6, INK, taper=0.5, seed=101 + i)
    s += brush([(292, 196), (292, 70)], 5, INK, taper=0.8, seed=110)
    s += inked([(294, 72), (342, 80), (328, 94), (342, 108), (294, 106)], VOLT, seed=111)
    s += limb([(240, 166), (234, 198)], 10, sk, seed=112) + limb([(256, 166), (262, 196)], 10, sk, seed=113)
    s += shoe(226, 206, 0.34, EMBER, flip=True, seed=114) + shoe(256, 202, 0.34, EMBER, seed=115)
    s += torso(248, 102, 44, 56, COBALT, seed=116)
    s += shorts(248, 152, 40, 18)
    s += limb([(266, 112), (282, 116), (292, 104)], 9, sk, seed=117) + hand(292, 102, 7, sk, 118)
    s += limb([(230, 110), (214, 92), (212, 66)], 9, sk, seed=119) + hand(212, 60, 8, sk, 120)
    s += head(248, 82, 16, sk, hair="short", turn=0.4)
    s += marks(212, 60, 14, 22, [-150, -100, -50], seed=121)
    s += sparkle(82, 96, 10) + sparkle(160, 60, 7, COBALT) + sparkle(332, 150, 6)
    return svg(360, 300, s)

def onboard_reminders():
    s = backdrop(360, 300, 5)
    s += disc(140, 62, 9, VOLT, seed=130)
    bell = [(140, 70), (170, 86), (180, 140), (198, 182), (82, 182), (100, 140), (110, 86)]
    s += circle(140, 196, 12, INK)
    s += inked(bell, VOLT, w=4.4, seed=131)
    s += brush([(76, 184), (140, 188), (204, 184)], 9, INK, taper=0.6, seed=132)
    s += marks(140, 130, 78, 96, [-170, -150, -30, -10, 160], seed=133)
    card = [(214, 92), (322, 92), (330, 100), (330, 146), (322, 154), (214, 154), (206, 146), (206, 100)]
    s += blob(card, WHITE) + outline(card, w=3.4, seed=134)
    s += disc(232, 112, 10, COBALT, seed=135)
    s += brush([(252, 108), (312, 108)], 5, INK, taper=0.7, seed=136) + brush([(252, 122), (292, 122)], 4, INK, taper=0.7, seed=137, opacity=0.45)
    s += brush([(222, 138), (316, 138)], 4, INK, taper=0.7, seed=138, opacity=0.45)
    s += sparkle(284, 196, 10) + sparkle(64, 120, 7, COBALT) + sparkle(250, 62, 6)
    return svg(360, 300, s)

def onboard_theme():
    sk = SKINS[1]
    s = backdrop(360, 300, 6)
    pal = [(96, 150), (128, 92), (200, 72), (268, 96), (292, 150), (262, 206), (214, 220), (196, 192), (162, 196), (148, 226), (110, 214)]
    s += inked(pal, WHITE, w=4.4, seed=140)
    for i, (x, y, c) in enumerate([(132, 126, COBALT), (176, 104, EMBER), (224, 106, MINT), (258, 134, PINK), (252, 178, INK), (132, 176, VOLT)]):
        s += disc(x, y, 16, c, seed=141 + i)
    s += brush([(206, 182), (240, 220), (282, 258)], 12, INK, taper=0.55, seed=150)
    s += inked([(196, 166), (212, 170), (214, 186), (204, 194), (192, 186)], PINK, w=3, seed=151)
    s += sparkle(78, 82, 10) + sparkle(312, 92, 7, COBALT) + sparkle(84, 242, 6)
    return svg(360, 300, s)

def onboard_ready():
    sk = SKINS[0]
    s = backdrop(360, 300, 7)
    s += ellipse(180, 268, 54, 7, INK, opacity=0.16)
    s += limb([(170, 186), (150, 206), (156, 232)], 11, sk, seed=160) + limb([(192, 186), (214, 204), (208, 230)], 11, sk, seed=161)
    s += shoe(168, 240, 0.36, COBALT, flip=True, seed=162) + shoe(198, 238, 0.36, COBALT, seed=163)
    s += torso(181, 120, 46, 60, VOLT, seed=164)
    s += shorts(181, 174, 42, 20)
    s += limb([(162, 128), (138, 98), (128, 62)], 9, sk, seed=165) + hand(127, 56, 8, sk, 166)
    s += limb([(200, 128), (224, 98), (234, 62)], 9, sk, seed=167) + hand(235, 56, 8, sk, 168)
    s += head(181, 98, 17, sk, hair="curly", hair_fill="#8D5A3B")
    s += brush([(172, 104), (181, 110), (190, 104)], 2.6, INK, taper=0.5, seed=169)
    s += confetti([(96, 70, 30, COBALT), (270, 64, -40, EMBER), (300, 140, 60, MINT), (70, 150, -20, PINK), (110, 220, 45, COBALT), (276, 214, -60, PINK), (180, 34, 10, MINT), (226, 152, 80, EMBER)])
    s += sparkle(150, 40, 8) + sparkle(312, 98, 9) + sparkle(56, 104, 7)
    return svg(360, 300, s)

# ---------------------------------------------------------------- coach (320 x 240)

def cloud(cx, cy, rx, ry, bumps=9):
    pts = []
    for i in range(bumps * 2):
        a = 2 * math.pi * i / (bumps * 2)
        k = 1.0 if i % 2 == 0 else 0.86
        pts.append((cx + rx * k * math.cos(a), cy + ry * k * math.sin(a)))
    return pts

def coach_hello():
    sk = SKINS[2]
    s = backdrop(320, 240, 8)
    bub = [(168, 34), (290, 34), (302, 46), (302, 108), (290, 120), (206, 120), (184, 140), (190, 120), (168, 120), (156, 108), (156, 46)]
    s += blob(bub, WHITE) + outline(bub, w=3.8, seed=170)
    s += sparkle(214, 78, 24, COBALT) + sparkle(252, 60, 12, COBALT) + sparkle(262, 96, 8, EMBER)
    s += ground(40, 200, 220, 171)
    s += limb([(98, 166), (96, 208)], 13, INK, seed=172) + limb([(116, 166), (120, 208)], 13, INK, seed=173)
    s += shoe(102, 218, 0.32, PINK, flip=True, seed=174) + shoe(114, 218, 0.32, PINK, seed=175)
    s += head(107, 74, 16, sk, hair="long", turn=0.6)
    s += torso(107, 94, 46, 76, SKY, seed=176)
    s += limb([(88, 102), (80, 134), (82, 162)], 8, sk, seed=177) + hand(83, 166, 6, sk, 178)
    s += limb([(126, 102), (146, 88), (152, 62)], 8, sk, seed=179) + hand(152, 56, 7, sk, 180)
    s += marks(152, 56, 13, 20, [-160, -110, -60], seed=181)
    return svg(320, 240, s)

def coach_thinking():
    sk = SKINS[3]
    s = backdrop(320, 240, 9)
    s += ground(40, 210, 222, 190)
    s += limb([(112, 168), (108, 210)], 13, INK, seed=191) + limb([(130, 168), (134, 210)], 13, INK, seed=192)
    s += shoe(116, 220, 0.32, VOLT, flip=True, seed=193) + shoe(128, 220, 0.32, VOLT, seed=194)
    s += torso(121, 96, 50, 76, MINT, seed=195)
    s += limb([(100, 108), (108, 144), (146, 142)], 8, sk, seed=196)
    s += limb([(142, 106), (152, 140), (134, 104)], 8, sk, seed=197)
    s += head(121, 76, 17, sk, hair="cap", hair_fill=COBALT, turn=0.4)
    s += hand(133, 98, 7, sk, 198)
    cl = cloud(240, 66, 58, 38)
    s += blob(cl, WHITE) + outline(cl, w=3.4, seed=199)
    s += disc(184, 116, 7, WHITE, seed=200) + disc(166, 132, 5, WHITE, seed=201)
    s += circle(220, 66, 6, INK) + circle(240, 66, 6, INK) + circle(260, 66, 6, INK)
    s += sparkle(48, 70, 8) + sparkle(290, 160, 7, COBALT)
    return svg(320, 240, s)

# ---------------------------------------------------------------- empty states (320 x 240)

def empty_steps():
    s = backdrop(320, 240, 10)
    s += ground(36, 290, 202, 210)
    s += shoe(150, 186, 0.95, EMBER, seed=211)
    s += shoe(58, 200, 1.0, COBALT, seed=212)
    for i, (x, y, a) in enumerate([(204, 128, 20), (222, 106, 30), (246, 98, 20), (262, 76, 30), (284, 70, 20)]):
        s += f'<g transform="rotate({a} {x} {y})" opacity="{round(0.8 - i * 0.14, 2)}">{ellipse(x, y, 5.5, 8.5, INK)}{ellipse(x, y + 12, 4, 4, INK)}</g>'
    s += sparkle(84, 84, 9) + sparkle(270, 156, 6, COBALT)
    return svg(320, 240, s)

def empty_exercise():
    s = backdrop(320, 240, 11)
    s += ground(36, 290, 204, 220)
    s += inked([(150, 168), (262, 168), (262, 202), (150, 202)], PINK, seed=221)
    s += ellipse(262, 185, 14, 17, PINK) + outline(ring(262, 185, 14, 17, n=10), w=3.4, seed=222)
    s += brush([(262, 185), (268, 180), (264, 174), (256, 182), (262, 194), (272, 188)], 2.8, INK, taper=0.6, seed=223)
    s += brush([(76, 150), (176, 150)], 8, INK, taper=1, cap=True, seed=224)
    for i, (x, c) in enumerate([(74, COBALT), (88, COBALT), (164, COBALT), (178, COBALT)]):
        h = 34 if i in (0, 3) else 46
        s += inked([(x - 6, 150 - h / 2), (x + 6, 150 - h / 2), (x + 6, 150 + h / 2), (x - 6, 150 + h / 2)], c, w=3, seed=225 + i)
    s += zee(196, 92, 14, 230) + zee(218, 68, 10, 231) + zee(234, 50, 7, 232)
    s += sparkle(62, 82, 8) + sparkle(286, 120, 6, COBALT)
    return svg(320, 240, s)

def crescent(cx, cy, r, off, n=14):
    """Crescent from an outer arc and an inner arc; off moves the bite."""
    a0, a1 = -2.3, 2.3
    outer = [(cx + r * math.cos(math.pi + a0 + (a1 - a0) * i / n), cy + r * math.sin(math.pi + a0 + (a1 - a0) * i / n)) for i in range(n + 1)]
    inner = [(cx + off + r * 0.86 * math.cos(math.pi + a1 - (a1 - a0) * i / n), cy - 4 + r * 0.86 * math.sin(math.pi + a1 - (a1 - a0) * i / n)) for i in range(n + 1)]
    return outer + inner[1:-1]

def empty_sleep():
    s = backdrop(320, 240, 12)
    pil = [(70, 176), (100, 150), (220, 146), (262, 168), (250, 200), (90, 204)]
    s += inked(pil, WHITE, w=4, seed=240)
    s += brush([(104, 168), (150, 176), (206, 166)], 3, INK, taper=0.4, seed=241, opacity=0.4)
    moon = crescent(160, 112, 44, 26)
    s += f'<g transform="rotate(-18 160 112)">{blob(moon, VOLT)}{outline([(x + 3, y - 2) for x, y in moon], w=3.6, seed=242)}</g>'
    s += zee(224, 76, 16, 243) + zee(250, 52, 11, 244) + zee(270, 34, 7, 245)
    s += sparkle(78, 74, 9) + sparkle(276, 124, 6, COBALT) + sparkle(110, 50, 5)
    return svg(320, 240, s)

def celebrate():
    s = backdrop(320, 240, 13)
    s += inked([(124, 196), (196, 196), (204, 214), (116, 214)], INK, w=3, seed=250)
    s += brush([(160, 150), (160, 196)], 14, INK, taper=1, seed=251)
    s += brush([(124, 70), (98, 72), (96, 100), (126, 116)], 7, INK, taper=0.8, seed=252)
    s += brush([(196, 70), (222, 72), (224, 100), (194, 116)], 7, INK, taper=0.8, seed=253)
    cup = [(118, 52), (202, 52), (198, 104), (180, 140), (160, 152), (140, 140), (122, 104)]
    s += inked(cup, VOLT, w=4.4, seed=254)
    s += sparkle(160, 92, 16, INK)
    s += confetti([(70, 60, 30, COBALT), (254, 48, -40, EMBER), (268, 128, 60, MINT), (58, 140, -20, PINK), (90, 190, 45, COBALT), (240, 186, -60, PINK), (210, 24, 10, MINT), (112, 26, 80, EMBER)])
    s += marks(160, 100, 84, 98, [-160, -20, 160, 20], seed=255)
    return svg(320, 240, s)

# ---------------------------------------------------------------- tips (320 x 240)

def drop(cx, cy, r):
    return [(cx, cy - r * 1.7), (cx + r * 0.7, cy - r * 0.4), (cx + r, cy + r * 0.3), (cx, cy + r), (cx - r, cy + r * 0.3), (cx - r * 0.7, cy - r * 0.4)]

def tip_water():
    sk = SKINS[1]
    s = backdrop(320, 240, 14)
    glass = [(112, 64), (204, 64), (194, 208), (122, 208)]
    s += blob_pts_poly(glass, WHITE)
    s += blob_pts_poly([(116, 112), (200, 112), (194, 208), (122, 208)], SKY)
    s += brush([(118, 112), (158, 108), (198, 112)], 3.2, INK, taper=0.4, seed=260)
    for i in range(4):
        s += brush([glass[i], glass[(i + 1) % 4]], 4.2, INK, taper=0.55, seed=261 + i * 13)
    s += brush([(132, 126), (136, 190)], 6, WHITE, taper=0.5, seed=262)
    s += limb([(236, 168), (290, 196)], 30, COBALT, seed=268)
    palm = [(178, 132), (214, 124), (244, 140), (248, 188), (222, 204), (178, 196), (170, 178), (176, 164), (170, 148)]
    s += inked(palm, sk, w=3.6, seed=263)
    for i in range(3):
        s += brush([(176, 150 + i * 16), (204, 148 + i * 16)], 3.2, INK, taper=0.4, seed=264 + i)
    for i, (x, y, r) in enumerate([(90, 84, 9), (76, 126, 6), (238, 84, 7)]):
        s += inked(drop(x, y, r), SKY, w=3, seed=270 + i)
    s += marks(158, 58, 14, 26, [-150, -110, -70, -30], seed=275)
    return svg(320, 240, s)

def tip_steps():
    sk = SKINS[3]
    s = backdrop(320, 240, 15)
    s += ground(30, 296, 206, 280)
    s += limb([(140, 64), (108, 118), (78, 176)], 15, sk, seed=281)
    s += shoe(54, 196, 0.6, VOLT, seed=282)
    s += limb([(166, 64), (196, 118), (216, 178)], 15, sk, seed=283)
    s += shoe(198, 200, 0.6, VOLT, seed=284)
    s += blob([(124, 26), (182, 26), (190, 70), (162, 74), (153, 58), (144, 74), (116, 70)], INK)
    for i, y in enumerate((96, 120, 144)):
        s += brush([(28, y), (54, y)], 4, INK, seed=285 + i)
    for i, x in enumerate((252, 266, 280)):
        s += circle(x, 190 - i * 4, 3, INK, opacity=round(0.8 - i * 0.25, 2))
    s += sparkle(262, 64, 10) + sparkle(236, 120, 6, COBALT)
    return svg(320, 240, s)

def tip_sleep():
    sk = SKINS[0]
    s = backdrop(320, 240, 16)
    s += brush([(40, 196), (160, 200), (290, 196)], 5, INK, taper=0.15, seed=290)
    s += inked([(48, 150), (70, 128), (120, 126), (136, 150), (118, 170), (60, 170)], WHITE, w=3.6, seed=291)
    s += circle(102, 134, 18, sk) + outline(ring(102, 134, 18, 18, n=10), w=3, seed=292)
    s += blob([(84, 128), (96, 114), (116, 116), (122, 132), (104, 124)], "#5B3A29")
    s += brush([(98, 138), (104, 142), (110, 138)], 2.4, INK, taper=0.5, seed=293)
    blanket = [(112, 156), (140, 132), (200, 130), (240, 140), (276, 138), (290, 160), (282, 194), (110, 194)]
    s += inked(blanket, COBALT, w=4, seed=294)
    s += brush([(150, 160), (200, 170), (250, 160)], 3, WHITE, taper=0.4, seed=295, opacity=0.5)
    moon = crescent(250, 62, 24, 14)
    s += blob(moon, VOLT) + outline([(x + 2, y - 2) for x, y in moon], w=3, seed=296)
    s += zee(150, 88, 14, 297) + zee(172, 68, 10, 298) + zee(188, 52, 7, 299)
    s += sparkle(64, 70, 8) + sparkle(292, 110, 6)
    return svg(320, 240, s)

def tip_food():
    s = backdrop(320, 240, 17)
    s += ellipse(160, 206, 90, 10, INK, opacity=0.14)
    s += ellipse(160, 120, 86, 24, "#2E7D4F")
    leaves = [(110, 112, MINT), (138, 100, "#7BD88F"), (176, 98, MINT), (204, 110, "#7BD88F"), (126, 128, "#7BD88F"), (196, 128, MINT), (160, 116, MINT)]
    for i, (x, y, c) in enumerate(leaves):
        s += inked(ring(x, y, 22, 13, n=7, jitter=0.25, seed=300 + i, start=0.4), c, w=2.8, seed=300 + i)
    s += disc(148, 106, 10, EMBER, seed=310) + disc(186, 120, 9, EMBER, seed=311)
    s += disc(124, 98, 13, WHITE, seed=312) + circle(124, 98, 6, VOLT)
    bowl = [(70, 120), (160, 128), (250, 120), (238, 164), (204, 194), (116, 194), (82, 164)]
    s += inked(bowl, PINK, w=4.4, seed=313)
    s += brush([(92, 150), (160, 158), (228, 150)], 4, WHITE, taper=0.3, seed=314, opacity=0.6)
    s += brush([(244, 186), (282, 70)], 7, INK, taper=0.9, seed=315)
    for i, dx in enumerate((-8, 0, 8)):
        s += brush([(282 + dx, 52), (282 + dx * 0.6, 76)], 3.4, INK, taper=0.6, seed=316 + i)
    s += sparkle(62, 72, 9) + sparkle(244, 46, 6, COBALT)
    return svg(320, 240, s)

SCENES = {
    "onboard-welcome": onboard_welcome, "onboard-health": onboard_health, "onboard-body": onboard_body, "onboard-goal": onboard_goal,
    "onboard-reminders": onboard_reminders, "onboard-theme": onboard_theme, "onboard-ready": onboard_ready,
    "coach-hello": coach_hello, "coach-thinking": coach_thinking,
    "empty-steps": empty_steps, "empty-exercise": empty_exercise, "empty-sleep": empty_sleep, "celebrate": celebrate,
    "tip-water": tip_water, "tip-steps": tip_steps, "tip-sleep": tip_sleep, "tip-food": tip_food,
}

if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    for name in sys.argv[2:] or list(SCENES):
        open(os.path.join(out, name + ".svg"), "w").write(SCENES[name]())
