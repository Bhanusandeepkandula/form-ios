#!/usr/bin/env python3
"""Measures every theme pair in ios/FORM/Platform/Shared/ThemeTokens.swift on BOTH canvas gradient stops
(WCAG 2.x). Keep T in step with ThemeID.spec. Prints the minimum secondary (4.5:1) and track (3:1)
opacities and flags any pair under its target with !!. Run: python3 scripts/measure_themes.py"""
import math
def rgb(h): return [((h>>16)&255)/255,((h>>8)&255)/255,(h&255)/255]
def blend(fg,a,bg): return [f*a+b*(1-a) for f,b in zip(fg,bg)]
def lum(c):
    l=[x/12.92 if x<=0.03928 else ((x+0.055)/1.055)**2.4 for x in c]
    return 0.2126*l[0]+0.7152*l[1]+0.0722*l[2]
def cr(a,b):
    la,lb=lum(a),lum(b); return (max(la,lb)+0.05)/(min(la,lb)+0.05)
def minop(fg,bgs,target):
    for i in range(0,101):
        a=i/100
        if all(cr(blend(fg,a,b),b)>=target for b in bgs): return a
    return None
W,I=0xFFFFFF,0x0B0A1F
BS=(0xFF9A62,0x7DE3FF,0xC7B8FF)
# name: canvas(l,d), end(l,d), onL, sec(l,d), track(l,d), accent(l,d), onAccent(l,d), panelAccent(l,d), attention(l,d), night, nightAccent, series(l,d)
T={
'cobalt':((0x3124F6,0x2B1FD0),(0x2A16D2,0x170A52),W,(0.72,0.67),(0.52,0.54),(0xEEFF3A,0xEEFF3A),(I,I),(0x3124F6,0xEEFF3A),(0xFFC4A3,0xFFC4A3),0x100C52,0xC7B8FF,(BS,BS)),
'daylight':((0xEEF3FF,0x10204E),(0xF8F4FF,0x0A0F2A),I,(0.57,0.52),(0.45,0.42),(0x1A5FE0,0x8AB4FF),(W,I),(0x1A5FE0,0x8AB4FF),(0xBF3F0A,0xFFC4A3),0x0A1230,0x8AB4FF,((0xC2410C,0x0B7A50,0x5B21B6),BS)),
'sun':((0xFFD23F,0x8A3C00),(0xFFE070,0x6A0E1C),I,(0.6,0.73),(0.46,0.57),(0x3124F6,0xFFD23F),(W,I),(0x3124F6,0xFFD23F),(I,0xFFE1CF),0x24080A,0xFFD23F,((0xC2410C,0x0B7A50,0x5B21B6),(0xFFE08A,0x7DE3FF,0xD9CCFF))),
'ember':((0xFF5A1F,0x9E1424),(0xFF4F3A,0x480826),I,(0.77,0.73),(0.56,0.59),(I,0xFFE1CF),(W,I),(0xC2410C,0xFF8A5B),(I,0xFFE1CF),0x24040E,0xFF8A5B,((0xFFFFFF,0x5A1A00,0x2E0619),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'berry':((0xC2106A,0x9A0C5E),(0xA60D78,0x48105E),W,(0.85,0.74),(0.63,0.6),(0xA6FFD9,0xA6FFD9),(I,I),(0xC2106A,0xFF8EC0),(0xFFE08A,0xFFC4A3),0x22062A,0xFF8EC0,((0xFFC4A3,0x7DE3FF,0xFFE08A),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'jade':((0x16C47F,0x06684A),(0x2DD3A0,0x03292E),I,(0.66,0.78),(0.5,0.6),(I,0xB8FFDC),(W,I),(0x0B7A50,0x5BE3A9),(I,W),0x021E1C,0x5BE3A9,((0x5A1A00,0x03281A,0x5B21B6),(0xFFE08A,0x7DE3FF,0xC7B8FF))),
'lagoon':((0x0E6B73,0x0A5A68),(0x0B5866,0x0A1E46),W,(0.8,0.72),(0.55,0.55),(0xFFB59A,0xFFB59A),(I,I),(0x0E6B73,0x6FD8D2),(0xFFE08A,0xFFE08A),0x02142A,0x6FD8D2,((0xFFE08A,0x7DE3FF,0xC7B8FF),(0xFFE08A,0x7DE3FF,0xC7B8FF))),
'peach':((0xFFB38A,0x8A2438),(0xFF8FC0,0x2E0E32),I,(0.66,0.69),(0.5,0.54),(I,0xFFB08A),(W,I),(0xC2410C,0xFF9A62),(I,0xFFE08A),0x1E0820,0xFFB08A,((0x7A2A00,0x064A30,0x3B1080),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'mint':((0x6FEFB8,0x07584C),(0x7DD3FF,0x0A2A5C),I,(0.62,0.69),(0.48,0.54),(I,0x7DF0C0),(W,I),(0x0B7A50,0x5BE3A9),(I,0xFFC4A3),0x041C24,0x7DF0C0,((0x7A2A00,0x064A30,0x3B1080),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'lavender':((0xB8A3FF,0x3C1C8E),(0x9DC2FF,0x15125A),I,(0.67,0.59),(0.51,0.47),(I,0xC7B8FF),(W,I),(0x5B3DF5,0xC7B8FF),(I,0xFFC4A3),0x0E0C2E,0xC7B8FF,((0x7A2A00,0x064A30,0x3B1080),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'sky':((0x7FCBFF,0x0A4C60),(0xB3A3FF,0x0B2468),I,(0.67,0.64),(0.51,0.5),(I,0x8AB4FF),(W,I),(0x1A5FE0,0x8AB4FF),(I,0xFFC4A3),0x081830,0x8AB4FF,((0x7A2A00,0x064A30,0x3B1080),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'lemon':((0xFFE84A,0x8A5000),(0xFFB566,0x6A1440),I,(0.62,0.8),(0.48,0.61),(I,0xFFD23F),(W,I),(0xA34500,0xFFD23F),(I,0xFFE1CF),0x20080E,0xFFD23F,((0x7A2A00,0x064A30,0x3B1080),(0xFFE08A,0x7DE3FF,0xD9CCFF))),
'rose':((0xFF98C2,0x8A0E4C),(0xD7A0FF,0x3A1268),I,(0.65,0.68),(0.5,0.55),(I,0xFF8EC0),(W,I),(0xC2106A,0xFF8EC0),(I,0xFFE08A),0x1E0828,0xFF8EC0,((0x7A2A00,0x064A30,0x3B1080),(0xFFC4A3,0x7DE3FF,0xFFE08A))),
'sage':((0xB6E38A,0x145430),(0x74E0C2,0x0A3A3E),I,(0.61,0.66),(0.47,0.51),(I,0xB8E6A0),(W,I),(0x3F6B2A,0xA8D890),(I,0xFFC4A3),0x061C14,0xB8E6A0,((0x7A2A00,0x064A30,0x3B1080),(0xFFE08A,0x7DE3FF,0xC7B8FF))),
'sorbet':((0xFF9B7D,0x952F22),(0xFFD95E,0x34102E),I,(0.65,0.73),(0.5,0.57),(I,0xFF9A7A),(W,I),(0xC4321C,0xFF9A7A),(I,0xFFE08A),0x1E0A14,0xFF9A7A,((0x7A2A00,0x064A30,0x3B1080),(0xFFE08A,0x7DE3FF,0xD9CCFF))),
'midnight':((0x111114,0x000000),(0x15132A,0x0E0B26),W,(0.46,0.53),(0.34,0.43),(0xEEFF3A,0xEEFF3A),(I,I),(0x3124F6,0xEEFF3A),(0xFFC4A3,0xFFC4A3),0x000000,0xC7B8FF,(BS,BS)),
}
DP={'cobalt':0x12102F}
for n,(cv,end,onl,sec,tr,acc,onacc,pa,att,night,na,ser) in T.items():
    for m in (0,1):
        on=rgb(onl if m==0 else W); bgs=[rgb(cv[m]),rgb(end[m])]
        txt=min(cr(on,b) for b in bgs)
        ms=minop(on,bgs,4.5); mt=minop(on,bgs,3.0)
        a=min(cr(rgb(acc[m]),b) for b in bgs); oa=cr(rgb(onacc[m]),rgb(acc[m]))
        at=min(cr(rgb(att[m]),b) for b in bgs)
        s=[round(min(cr(rgb(x),b) for b in bgs),2) for x in ser[m]]
        panel=rgb(0xFFFFFF) if m==0 else rgb(DP.get(n,0x16161C))
        p=cr(rgb(pa[m]),panel); op=cr(rgb(W if m==0 else I),rgb(pa[m]))
        flag=lambda v,t: '' if v>=t else '!!'
        print(f"{n:9}{'LD'[m]} text {txt:5.2f}{flag(txt,4.5)} sec>= {ms} (have {sec[m]}){'!!' if ms>sec[m] else ''} track>= {mt} (have {tr[m]}){'!!' if mt>tr[m] else ''} accent {a:.2f}{flag(a,3)} onAcc {oa:.2f}{flag(oa,4.5)} attn {at:.2f}{flag(at,4.5)} series {s}{'!!' if min(s)<3 else ''} panelAcc {p:.2f}{flag(p,4.5)} onPanelAcc {op:.2f}{flag(op,4.5)}")
    nn=cr(rgb(na),rgb(night)); print(f"{'':10} night accent {nn:.2f}")
