#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
마주피움 도트 에셋 생성기
------------------------------------------------------------------
  python tools/gen_assets.py                 없는 파일만 만듦 (직접 고친 PNG 는 보존)
  python tools/gen_assets.py --force         전부 다시 만듦 (직접 고친 PNG 도 덮어씀!)
  python tools/gen_assets.py --force pieces  경로에 'pieces' 가 들어간 파일만 다시 만듦
  python tools/gen_assets.py --sheets        concepts/ 미리보기 시트만 다시 만듦
필요: pip install pillow
------------------------------------------------------------------
"""
import os, sys, math, random
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "assets"))
CONCEPTS = os.path.normpath(os.path.join(HERE, "..", "concepts"))
ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
FORCE = "--force" in sys.argv
SHEETS_ONLY = "--sheets" in sys.argv
written, skipped = [], []

PIECE_SIDE = 18   # 말 한 변(도트 px) = Config.board.discR(26) * 0.7 ≈ 18
DISC_R = 26       # 원판 반지름(도트 px) = Config.board.discR
CLIFF = 8         # 정원 섬 아래 흙 두께

# =================================================================
# 공용
# =================================================================
def hexc(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

def mix(c1, c2, t):
    return tuple(int(round(c1[i] + (c2[i] - c1[i]) * t)) for i in range(3)) + (255,)

def rnd_(seed): return random.Random(seed)

def save(img, rel):
    if SHEETS_ONLY: return
    path = os.path.join(ROOT, rel)
    exists = os.path.exists(path)
    if exists and not FORCE:
        skipped.append(rel); return
    if exists and FORCE and ARGS and not any(a in rel for a in ARGS):
        skipped.append(rel); return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    written.append(rel)

def R(v): return int(math.floor(v + 0.5))

class Grid:
    def __init__(s, w, h):
        s.w, s.h = w, h
        s.px = [[None] * w for _ in range(h)]
    def get(s, x, y):
        return s.px[y][x] if 0 <= x < s.w and 0 <= y < s.h else None
    def set(s, x, y, c):
        if 0 <= x < s.w and 0 <= y < s.h: s.px[y][x] = c
    def filled(s, x, y):
        c = s.get(x, y); return c is not None and c[3] > 0
    def outline(s, col, diag=False):
        nb = [(1,0),(-1,0),(0,1),(0,-1)] + ([(1,1),(1,-1),(-1,1),(-1,-1)] if diag else [])
        add = [(x, y) for y in range(s.h) for x in range(s.w)
               if not s.filled(x, y) and any(s.filled(x+dx, y+dy) for dx, dy in nb)]
        for x, y in add: s.set(x, y, col)
    def image(s):
        im = Image.new("RGBA", (s.w, s.h), (0, 0, 0, 0))
        for y in range(s.h):
            for x in range(s.w):
                if s.px[y][x]: im.putpixel((x, y), s.px[y][x])
        return im
    def blit(s, o, ox, oy):
        for y in range(o.h):
            for x in range(o.w):
                c = o.px[y][x]
                if c and c[3] > 0: s.set(x + ox, y + oy, c)
    def hflip(s):
        g = Grid(s.w, s.h)
        for y in range(s.h):
            for x in range(s.w): g.px[y][x] = s.px[y][s.w - 1 - x]
        return g

def dot(g, x, y, c): g.set(R(x), R(y), c)

def disc(g, cx, cy, r, c, only_filled=False):
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            if (x - cx) ** 2 + (y - cy) ** 2 <= r * r + 0.3:
                if not only_filled or g.filled(x, y): g.set(x, y, c)

def line(g, x0, y0, x1, y1, c):
    n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
    for i in range(n + 1):
        t = i / n
        dot(g, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, c)

def rect(g, x, y, w, h, c):
    for yy in range(y, y + h):
        for xx in range(x, x + w): g.set(xx, yy, c)

# =================================================================
# 팔레트 (모든 에셋이 이 팔레트를 공유 → 일관성)
# =================================================================
PAL = {
    "outline": hexc("#1a1420"),
    # 풀
    "g0": hexc("#16301f"), "g1": hexc("#1f4128"), "g2": hexc("#2b5732"), "g3": hexc("#3a703b"),
    "g4": hexc("#4f8a45"), "g5": hexc("#6ea653"), "g6": hexc("#98c763"),
    # 흙
    "s0": hexc("#24160e"), "s1": hexc("#3b2416"), "s2": hexc("#55331f"), "s3": hexc("#6e4529"),
    "s4": hexc("#8a5a35"), "s5": hexc("#a8774a"),
    # 나무
    "w0": hexc("#2a1810"), "w1": hexc("#5c3a22"), "w2": hexc("#7e5432"), "w3": hexc("#a3713f"),
    "w4": hexc("#c9965a"), "w5": hexc("#e2b878"),
    # 돌/회색
    "k0": hexc("#2b2f33"), "k1": hexc("#555c62"), "k2": hexc("#868d90"), "k3": hexc("#b4b9b4"),
    "k4": hexc("#dcdfd6"),
    # 밤 배경
    "n0": hexc("#0b120f"), "n1": hexc("#101a15"), "n2": hexc("#15221b"), "n3": hexc("#1c2d23"),
    # 하늘
    "sky0": hexc("#4d8fd0"), "sky1": hexc("#78b4e6"), "sky2": hexc("#a8d4f0"), "sky3": hexc("#d6ecf2"),
    "sky4": hexc("#f4ecd0"),
    # UI
    "u0": hexc("#0b0f14"), "u1": hexc("#141b23"), "u2": hexc("#1f2833"), "u3": hexc("#2e3a48"),
    "u4": hexc("#455569"), "u5": hexc("#6c8199"),
    "white": hexc("#ffffff"), "cream": hexc("#f3ead2"),
}

def ramp(base_hex, **ov):
    b = hexc(base_hex)
    r = {
        "line":  mix(b, (34, 14, 40), 0.70),
        "dark":  mix(b, (110, 30, 80), 0.36),
        "mid":   b,
        "light": mix(b, (255, 255, 248), 0.30),
        "hi":    mix(b, (255, 252, 240), 0.58),
    }
    for k, v in ov.items(): r[k] = hexc(v) if isinstance(v, str) else v
    return r

GREEN = {"line": PAL["g0"], "dark": PAL["g2"], "mid": PAL["g3"], "light": PAL["g5"], "hi": PAL["g6"]}

# =================================================================
# 꽃
# =================================================================
def profile(kind, t):
    if t < 0 or t > 1: return -1
    if kind == "round": return math.sqrt(max(0.0, 1 - (2 * t - 1) ** 2))
    if kind == "oval":
        tt = t ** 0.72; return math.sqrt(max(0.0, 1 - (2 * tt - 1) ** 2))
    if kind == "point":
        a = min(1.0, t / 0.42) ** 0.55
        b = 1.0 if t < 0.42 else max(0.0, (1 - t) / 0.58) ** 0.9
        return a * b
    if kind == "strap":
        return min(1.0, t / 0.18) ** 0.5 * math.sqrt(max(0.0, 1 - max(0.0, (t - 0.72) / 0.28) ** 2))
    if kind == "heart":
        return (t ** 0.3) * math.sqrt(max(0.0, 1 - max(0.0, (t - 0.55) / 0.45) ** 2.2))
    return 0

# ---- 꽃 가운데(수술 등) ----
def C_apricot(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs; n = 10 if s > 0.7 else 5
        for k in range(n):
            a = math.radians(-90 + 360 * k / n + 18); r1 = 6.2 * s
            line(g, cx, cy, cx + math.cos(a) * r1 * 0.8, cy + math.sin(a) * r1 * 0.8, hexc("#fff1e8"))
            dot(g, cx + math.cos(a) * r1, cy + math.sin(a) * r1, hexc("#ffcf3f") if k % 2 == 0 else hexc("#e99a2a"))
        disc(g, cx, cy, max(0.8, 2.0 * s), hexc("#c4506a"))
        if s > 0.7: dot(g, cx - 0.6, cy - 0.6, hexc("#e8899b"))

def C_forsythia(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, max(0.8, 2.0 * s), hexc("#e2a000"))
        if s > 0.7:
            for a in (-90, 30, 150):
                dot(g, cx + math.cos(math.radians(a)) * 1.6, cy + math.sin(math.radians(a)) * 1.6, hexc("#fff2a8"))
            dot(g, cx, cy, hexc("#9a6a00"))

def C_pasque(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, max(1.0, 4.2 * s), hexc("#f2c230"))
        for y in range(g.h):
            for x in range(g.w):
                d = (x - cx) ** 2 + (y - cy) ** 2
                if d <= (4.2 * s) ** 2 and (x * 3 + y * 5) % 4 == 0: g.set(x, y, hexc("#c98a12"))
        disc(g, cx - 1.2 * s, cy - 1.2 * s, max(0.5, 1.0 * s), hexc("#fff09a"))
        disc(g, cx, cy, max(0.5, 1.0 * s), hexc("#5b6b2a"))

def C_azalea(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        disc(g, cx, cy, max(0.8, 1.6 * sc * hs), hexc("#ffd8de"))

def C_trumpet(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, 6.4 * s, hexc("#e0521f"))
        disc(g, cx, cy, 4.2 * s, hexc("#c13a1a"))
        for k in range(5):
            a = math.radians(-90 + 72 * k)
            line(g, cx + math.cos(a) * 2 * s, cy + math.sin(a) * 2 * s,
                 cx + math.cos(a) * 7.8 * s, cy + math.sin(a) * 7.8 * s, hexc("#a8260f"))
        disc(g, cx, cy, max(0.6, 1.5 * s), hexc("#ffd24a"))

def C_bleeding(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, max(0.8, 2.0 * s), hexc("#fff7f7"))
        if s > 0.7: dot(g, cx, cy, hexc("#ffd03c"))

def C_forgetmenot(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        if s > 0.4:
            disc(g, cx, cy, 1.2, hexc("#ffe066"))
            dot(g, cx - 0.4, cy - 0.4, hexc("#fffbe0"))
        else:
            dot(g, cx, cy, hexc("#ffe066"))

def C_dayflower(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        for a, r in ((-150, 4.5), (-30, 4.5), (-90, 5.5), (-110, 3), (-70, 3)):
            ar = math.radians(a)
            line(g, cx, cy + 1 * s, cx + math.cos(ar) * r * s * 0.8, cy + math.sin(ar) * r * s * 0.8, hexc("#e8f0ff"))
            dot(g, cx + math.cos(ar) * r * s, cy + math.sin(ar) * r * s, hexc("#ffd23f"))
        disc(g, cx, cy + 1 * s, max(0.6, 1.3 * s), hexc("#ffcc2e"))

def C_gentian(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, 4.4 * s, hexc("#3d388f"))
        disc(g, cx, cy, 2.6 * s, hexc("#2c2873"))
        if s > 0.7:
            for k in range(5):
                a = math.radians(-90 + 72 * k + 36)
                dot(g, cx + math.cos(a) * 3.4, cy + math.sin(a) * 3.4, hexc("#8fd0a0"))
        dot(g, cx, cy, hexc("#e6e6ff"))

def C_magnolia(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, max(0.8, 2.6 * s), hexc("#d4cb7e"))
        if s > 0.7:
            for (dx, dy) in ((-1, -1), (1, 0), (0, 1), (-1, 1)):
                dot(g, cx + dx, cy + dy, hexc("#9c9548"))
            dot(g, cx - 0.5, cy - 1.5, hexc("#f2ecb8"))

def C_rose(g, heads, sc, rnd):
    for cx, cy, hs in heads:
        s = sc * hs
        disc(g, cx, cy, max(0.8, 3.0 * s), hexc("#1a1419"))
        if s > 0.7:
            # 안쪽으로 말려 들어가는 꽃잎 나선
            for k in range(26):
                th = k * 0.42; r = 0.3 + 0.11 * k
                dot(g, cx + math.cos(th) * r, cy + math.sin(th) * r, hexc("#5e3a4e") if k % 3 else hexc("#7a4a62"))
            dot(g, cx, cy, hexc("#0b080b"))

# ---- 후처리 ----
def P_hairs(g, lab, info, petals, heads, sc, rnd):
    silver = hexc("#e4d4e2"); dim = hexc("#b5879f")
    for (x, y) in list(info.keys()):
        if any(not g.filled(x + dx, y + dy) for dx, dy in ((1,0),(-1,0),(0,1),(0,-1))):
            if rnd.random() < 0.45: g.set(x, y, silver)
        elif rnd.random() < 0.05: g.set(x, y, dim)

def P_azalea_spots(g, lab, info, petals, heads, sc, rnd):
    for (x, y), (t, vn) in info.items():
        p = petals[lab[y][x]]
        if abs(math.degrees(p["a"]) + 90) < 1 and 0.22 < t < 0.6 and abs(vn) < 0.7 and (x * 7 + y * 13) % 4 == 0:
            g.set(x, y, hexc("#a3182f"))

def P_azalea_stamens(g, lab, info, petals, heads, sc, rnd):
    cx, cy, hs = heads[0]; s = sc * hs
    if s < 0.7: return
    for a, L in ((-128, 11), (-110, 12.5), (-90, 13), (-70, 12.5), (-52, 11)):
        ar = math.radians(a)
        x1, y1 = cx + math.cos(ar) * L * s, cy + math.sin(ar) * L * s
        line(g, cx + math.cos(ar) * 2, cy + math.sin(ar) * 2, x1, y1, hexc("#ffd6dc"))
        dot(g, x1, y1, hexc("#8a1830"))

def C_clover(g, heads, sc, rnd):
    """네잎클로버: 잎맥(연한 선) + 가운데 점 + 아래로 뻗은 짧은 줄기"""
    cx, cy, hs = heads[0]; k = sc * hs
    if k < 0.45: return
    for a in (-135, -45, 45, 135):
        ar = math.radians(a)
        line(g, cx + math.cos(ar) * 1.5 * k, cy + math.sin(ar) * 1.5 * k, cx + math.cos(ar) * 8.5 * k, cy + math.sin(ar) * 8.5 * k, hexc("#d6f5b8"))
    dot(g, cx, cy, hexc("#f2ffe0"))
    for i in range(1, int(7 * k) + 1):
        dot(g, cx + 1.2 * k * (i / 7.0), cy + 6 * k + i, hexc("#3d8a3a"))

def ring_list(*args): return list(args)

SPECIES = [
    dict(id=1, key="01_salgu", name="살구꽃", base="#FFC49B",
         rings=[dict(n=5, L=13.5, W=13, prof="oval", off=0.5, rot=-90, notch=0.14, hi=True)],
         center=C_apricot),
    dict(id=2, key="02_gaenari", name="개나리", base="#FFD400",
         ramps=dict(main=ramp("#FFD400", line="#6b3a12", dark="#e0901a")),
         rings=[dict(n=4, L=14.5, W=7.5, prof="strap", off=1.0, rot=-45, hi=True)],
         center=C_forsythia),
    dict(id=3, key="03_halmi", name="할미꽃", base="#7A2848",
         rings=[dict(n=6, L=12.5, W=9.5, prof="oval", off=0.5, rot=-90)],
         center=C_pasque, pre=P_hairs),
    dict(id=4, key="04_cheoljjuk", name="철쭉", base="#f14451",
         rings=[dict(n=5, L=14, W=13, prof="oval", off=0.5, rot=-90, notch=0.1)],
         center=C_azalea, pre=P_azalea_spots, post=P_azalea_stamens),
    dict(id=5, key="05_neungso", name="능소화", base="#FF6F20",
         rings=[dict(n=5, L=13.5, W=13.5, prof="round", off=0.3, rot=-90, notch=0.08)],
         center=C_trumpet),
    dict(id=6, key="06_geumnang", name="금낭화", base="#FF9AA2",
         ramps=dict(white=ramp("#fff2f2", line="#c96a7a", dark="#f2cfd5", light="#ffffff", hi="#ffffff")),
         rings=[dict(n=4, L=13.5, W=12.5, prof="heart", off=0.5, rot=-45, notch=0.32, hi=True),
                dict(n=4, L=6.0, W=4.5, prof="oval", off=0.5, rot=0, layer=1, ramp="white")],
         center=C_bleeding),
    dict(id=7, key="07_mulmang", name="물망초", base="#4FC3F7",
         heads=[(0, 0, 0.56, 0)] + [(8.6 * math.cos(math.radians(-90 + 72 * k)),
                                     8.6 * math.sin(math.radians(-90 + 72 * k)), 0.5, 36 * k) for k in range(5)],
         under=[dict(n=5, L=15, W=6, prof="point", off=0, rot=-54, ramp="green", layer=-10)],
         rings=[dict(n=5, L=12, W=11.5, prof="round", off=0.4, rot=-90, hi=True)],
         center=C_forgetmenot),
    dict(id=8, key="08_dalgaebi", name="달개비", base="#5f9df0",
         ramps=dict(white=ramp("#f4f6ff", line="#7a88aa", dark="#ccd4ea", light="#ffffff", hi="#ffffff")),
         under=[dict(angles=[90], L=12, W=12, prof="round", off=-1, ramp="green", layer=-10)],
         rings=[dict(angles=[-138, -42], L=12.5, W=12.5, prof="round", off=0.3, hi=True),
                dict(angles=[90], L=6.5, W=6.0, prof="round", off=0.3, layer=1, ramp="white")],
         center=C_dayflower),
    dict(id=9, key="09_yongdam", name="용담", base="#6f70e9",
         ramps=dict(pleat=ramp("#a7adff")),
         rings=[dict(n=5, L=9.5, W=6.5, prof="point", off=0.5, rot=-54, layer=-1, ramp="pleat"),
                dict(n=5, L=14.5, W=10.5, prof="point", off=0.5, rot=-90, hi=True)],
         center=C_gentian),
    dict(id=10, key="10_baekmok", name="백목련", base="#F2EFE9",
         ramps=dict(main=ramp("#F2EFE9", line="#6e6258", dark="#cbbfb3", light="#fbf8f2", hi="#ffffff")),
         rings=[dict(n=3, L=14.5, W=11, prof="oval", off=0.3, rot=-90),
                dict(n=3, L=12, W=10, prof="oval", off=0.3, rot=-30, layer=1, hi=True)],
         center=C_magnolia),
    dict(id=11, key="11_heukjang", name="흑장미", base="#2B262D",
         ramps=dict(main=ramp("#2B262D", line="#09070a", dark="#19141b", light="#4a3a4c", hi="#7a4a62")),
         rings=[dict(n=5, L=14.5, W=13, prof="round", off=0.3, rot=-90),
                dict(n=5, L=10.5, W=10, prof="round", off=0.3, rot=-54, layer=1),
                dict(n=4, L=6.5, W=6.5, prof="round", off=1.6, rot=-45, layer=2, hi=True)],
         center=C_rose),
    dict(id=12, key="12_clover", name="토끼풀", base="#6CC24A",
         ramps=dict(main=ramp("#6CC24A", line="#1f5a22", dark="#3f9a38", light="#9be070", hi="#d6f5b8")),
         nosepal=True,
         rings=[dict(n=4, L=12.5, W=12.5, prof="heart", off=0.9, rot=-135, hi=True)],
         center=C_clover),
]
for sp in SPECIES:
    rp = {"main": ramp(sp["base"]), "green": GREEN}
    rp.update(sp.get("ramps", {}))
    sp["_r"] = rp

def render_flower(sp, size=32, scale=1.0, bud=None, seed=1):
    """sp: SPECIES 항목, scale: 크기 배율(아이콘=0.5), bud: None=활짝 / 0~1 = 봉오리 단계"""
    rnd = rnd_(seed * 97 + sp["id"])
    g = Grid(size, size)
    c0 = (size - 1) / 2.0
    RP = sp["_r"]
    petals = []
    heads = sp.get("heads", [(0, 0, 1.0, 0)])

    def add_ring(ring, hx, hy, hs, hrot, layer_add, is_under):
        n = ring.get("n")
        angles = ring.get("angles") or [ring.get("rot", -90) + 360.0 * k / n for k in range(n)]
        Lm = Wm = 1.0
        if bud is not None and not is_under:
            Lm = 0.28 + 0.62 * bud; Wm = 0.40 + 0.50 * bud
        for a in angles:
            petals.append(dict(
                cx=c0 + hx * scale, cy=c0 + hy * scale, a=math.radians(a + hrot),
                L=ring["L"] * hs * scale * Lm, W=ring["W"] * hs * scale * Wm,
                prof=ring.get("prof", "round"), off=ring.get("off", 0.5) * hs * scale,
                notch=ring.get("notch", 0), layer=ring.get("layer", 0) + layer_add,
                ramp=ring.get("ramp", "main"), hi=ring.get("hi", False)))

    under = list(sp.get("under", []))
    if bud is not None and not sp.get("nosepal"):   # 봉오리: 초록 꽃받침
        under.append(dict(n=5, L=8.0 * (1 - 0.3 * bud), W=5.0, prof="point", off=0, rot=-54,
                          ramp="green", layer=-20))
    for ring in under: add_ring(ring, 0, 0, 1.0, 0, 0, True)
    for hi_, (hx, hy, hs, hrot) in enumerate(heads):
        for ring in sp["rings"]: add_ring(ring, hx, hy, hs, hrot, hi_ * 0.1, False)

    lab = [[-1] * size for _ in range(size)]
    info = {}
    for y in range(size):
        for x in range(size):
            best = None
            for i, p in enumerate(petals):
                if p["L"] <= 0.5: continue
                dx, dy = x - p["cx"], y - p["cy"]
                ca, sa = math.cos(p["a"]), math.sin(p["a"])
                u = dx * ca + dy * sa; v = -dx * sa + dy * ca
                t = (u - p["off"]) / p["L"]
                w = profile(p["prof"], t)
                if w < 0: continue
                half = w * p["W"] / 2 + 0.35
                if abs(v) > half: continue
                nt = p["notch"]
                if nt > 0 and t > 1 - nt and abs(v) < (t - (1 - nt)) / nt * p["W"] * 0.30 + 0.3: continue
                key = (p["layer"], -abs(v) / max(u, 0.5))
                if best is None or key > best[0]:
                    best = (key, i, t, v / max(half, 0.5))
            if best:
                lab[y][x] = best[1]; info[(x, y)] = (best[2], best[3])

    for (x, y), (t, vn) in info.items():
        p = petals[lab[y][x]]; r = RP[p["ramp"]]
        tt = t + (0.035 if (x + y) % 2 else -0.035)
        name = "dark"
        if tt >= 0.24: name = "mid"
        if tt >= 0.66: name = "light"
        if p["hi"] and abs(vn) < 0.25 and 0.34 < t < 0.82: name = "hi"
        g.set(x, y, r[name])

    # 꽃잎 사이 경계선
    newc = {}
    for (x, y) in info:
        i = lab[y][x]; p = petals[i]
        for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
            nx, ny = x + dx, y + dy
            if 0 <= nx < size and 0 <= ny < size:
                j = lab[ny][nx]
                if j >= 0 and j != i:
                    q = petals[j]
                    if q["layer"] > p["layer"] + 0.05:
                        newc[(x, y)] = RP[p["ramp"]]["line"]
                    elif abs(q["layer"] - p["layer"]) <= 0.05 and j > i:
                        newc[(x, y)] = RP[p["ramp"]]["dark"]
    for (x, y), c in newc.items(): g.set(x, y, c)

    hl = [(c0 + hx * scale, c0 + hy * scale, hs) for (hx, hy, hs, _) in heads]
    if sp.get("pre") and bud is None: sp["pre"](g, lab, info, petals, hl, scale, rnd)
    if bud is None or bud >= 0.6:
        sp["center"](g, hl, scale * (1 if bud is None else 0.75), rnd)

    # 바깥 외곽선 (닿은 꽃잎의 라인 색)
    add = []
    for y in range(size):
        for x in range(size):
            if g.filled(x, y): continue
            for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
                nx, ny = x + dx, y + dy
                if g.filled(nx, ny):
                    j = lab[ny][nx] if 0 <= nx < size and 0 <= ny < size else -1
                    add.append((x, y, RP[petals[j]["ramp"]]["line"] if j >= 0 else RP["main"]["line"]))
                    break
    for x, y, c in add: g.set(x, y, c)
    if sp.get("post") and bud is None: sp["post"](g, lab, info, petals, hl, scale, rnd)
    return g

def petal_particle(sp, variant):
    r = sp["_r"]["main"]
    pats = [[".mm.", "mlmm", ".mm."], [".mm", "mlm", "mm."], ["mm.", "mlm", ".mm"]]
    pat = pats[variant]
    g = Grid(len(pat[0]), len(pat))
    for y, row in enumerate(pat):
        for x, ch in enumerate(row):
            if ch == "m": g.set(x, y, r["mid"])
            elif ch == "l": g.set(x, y, r["light"])
    return g

def gen_flowers():
    for sp in SPECIES:
        base = "flowers/" + sp["key"] + "/"
        save(render_flower(sp).image(), base + "bloom.png")
        for k, b in enumerate((0.0, 0.35, 0.7)):
            save(render_flower(sp, bud=b).image(), base + "grow_%d.png" % k)
        save(render_flower(sp, size=16, scale=0.5).image(), base + "icon.png")
        save(render_flower(sp, size=24, scale=0.72).image(), base + "small.png")   # 꽃 선택 화면용 작은 꽃
        for v in range(3):
            save(petal_particle(sp, v).image(), base + "petal_%d.png" % v)

# =================================================================
# 말 (륄로 삼각형 = 60° 부채꼴 3장 겹치기)
# =================================================================
def sector_set(S, style):
    """말 부채꼴 한 장. 몸통(fill)/테두리(line)는 직접 손본 pieces/petal/{fill,line}.png 를 기준(마스터)으로 삼아
    모든 스타일이 같은 모양(테두리 1도트, 삐져나온 곳 없음)을 쓰고, 음영(shade)만 스타일마다 다르게 만든다.
    마스터가 없으면 같은 규칙으로 직접 만든다 (몸통 = 부채꼴, 테두리 = 줄마다 가장 바깥 한 칸)."""
    mf = os.path.join(ROOT, "pieces", "petal", "fill.png")
    ml = os.path.join(ROOT, "pieces", "petal", "line.png")
    if os.path.exists(mf) and os.path.exists(ml):
        fill = Image.open(mf).convert("RGBA"); ln = Image.open(ml).convert("RGBA")
        W, H = fill.size
    else:
        W = S + 1
        H = 2 * int(math.ceil(S * math.sin(math.radians(31)))) + 1
        fill = Image.new("RGBA", (W, H), (0, 0, 0, 0)); ln = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        for y in range(H):
            for x in range(W):
                dy = y + 0.5 - H / 2.0
                if math.hypot(x, dy) <= S - 0.6 and abs(math.degrees(math.atan2(dy, x))) <= 31:
                    fill.putpixel((x, y), (255, 255, 255, 255))
        for y in range(H):
            xs = [x for x in range(W) if fill.getpixel((x, y))[3]]
            if xs: ln.putpixel((max(xs), y), (255, 255, 255, 255))
    cy = H / 2.0
    shade = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rnd = rnd_(11)
    for y in range(H):
        xs = [x for x in range(W) if fill.getpixel((x, y))[3]]
        if not xs: continue
        right = max(xs)
        for x in xs:
            d = right - x                      # 0 = 테두리 줄
            dy = y + 0.5 - cy
            r = math.hypot(x, dy); ang = math.degrees(math.atan2(dy, x))
            if d == 0: continue
            if d <= 2:
                shade.putpixel((x, y), (255, 255, 255, 85)); continue
            if style == "petal":
                if abs(dy) < 0.6 and S * 0.28 < r < S * 0.78:
                    shade.putpixel((x, y), (0, 0, 0, 60))
                elif r > S * 0.62 and abs(ang) < 14 and (x + y) % 2 == 0:
                    shade.putpixel((x, y), (255, 255, 255, 60))
            elif style == "stone":
                v = rnd.random()
                if v < 0.09: shade.putpixel((x, y), (0, 0, 0, 55))
                elif v < 0.14: shade.putpixel((x, y), (255, 255, 255, 55))
            elif style == "seed":
                if int(r) % 4 == 0: shade.putpixel((x, y), (0, 0, 0, 45))
    return fill, shade, ln

PIECE_STYLES = ["plain", "petal", "stone", "seed"]

def gen_pieces():
    for st in PIECE_STYLES:
        f, s, l = sector_set(PIECE_SIDE, st)
        if st != "petal":          # petal 의 fill/line 은 직접 손본 마스터라 덮어쓰지 않음
            save(f, "pieces/%s/fill.png" % st)
            save(l, "pieces/%s/line.png" % st)
        save(s, "pieces/%s/shade.png" % st)

# =================================================================
# 핀
# =================================================================
def gen_pin():
    """핀: 머리(위) + 바늘(아래). 바늘 끝 = needle.png 의 맨 아래 가운데 → 이 점이 보드에 박힘"""
    size = 11; c = 5
    head = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    line_ = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shine = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c)
            if d <= 4.0:
                k = (x - c) + (y - c)
                v = 255 if k < -2 else (222 if k < 2 else 176)
                head.putpixel((x, y), (v, v, v, 255))
            elif d <= 5.1:
                line_.putpixel((x, y), (255, 255, 255, 255))
    for (x, y) in ((3, 3), (4, 3), (3, 4)): shine.putpixel((x, y), (255, 255, 255, 235))
    save(head, "pin/head.png"); save(line_, "pin/head_line.png"); save(shine, "pin/shine.png")
    nd = Grid(3, 10)
    for y in range(10):
        nd.set(1, y, mix(hexc("#f2f5f8"), hexc("#7d8996"), y / 9))
        if y < 7: nd.set(0, y, hexc("#5b6570")); nd.set(2, y, hexc("#3a424b"))
    nd.set(1, 9, hexc("#2a3038"))
    save(nd.image(), "pin/needle.png")
    sh = Image.new("RGBA", (9, 3), (0, 0, 0, 0))
    for y in range(3):
        for x in range(9):
            if ((x - 4) / 4.5) ** 2 + ((y - 1) / 1.5) ** 2 <= 1: sh.putpixel((x, y), (0, 0, 0, 95))
    save(sh, "pin/shadow.png")
    # 꽂힌 자리의 작은 구멍
    hl = Grid(5, 3)
    rect(hl, 1, 0, 3, 3, hexc("#1d2a22")); hl.set(0, 1, hexc("#1d2a22")); hl.set(4, 1, hexc("#1d2a22"))
    hl.set(2, 1, hexc("#0c120e"))
    save(hl.image(), "pin/hole.png")

# =================================================================
# 효과
# =================================================================
def gen_fx():
    W, Y, B = hexc("#ffffff"), hexc("#fff4b0"), hexc("#bfe3ff")
    frames = [
        ["...", ".W.", "..."],
        [".Y.", "YWY", ".Y."],
        ["...Y...", "...Y...", ".Y.W.Y.", "YYWWWYY", ".Y.W.Y.", "...Y...", "...Y..."],
        ["..B..", "..Y..", "BYWYB", "..Y..", "..B.."],
    ]
    for i, fr in enumerate(frames):
        g = Grid(7, 7); ox = (7 - len(fr[0])) // 2; oy = (7 - len(fr)) // 2
        for y, row in enumerate(fr):
            for x, ch in enumerate(row):
                if ch != ".": g.set(x + ox, y + oy, {"W": W, "Y": Y, "B": B}[ch])
        save(g.image(), "fx/sparkle_%d.png" % i)
    for i in range(3):
        g = Grid(10, 7); rnd = rnd_(30 + i)
        for k in range(4 + i * 2):
            cx = 5 + rnd.uniform(-1.5 - i, 1.5 + i); cy = 4 + rnd.uniform(-1, 1) - i * 0.5
            disc(g, cx, cy, 1.6 - i * 0.35, [PAL["s4"], PAL["s5"], PAL["s3"]][k % 3])
        save(g.image(), "fx/dust_%d.png" % i)
    ring = Grid(15, 15)
    for y in range(15):
        for x in range(15):
            d = math.hypot(x - 7, y - 7)
            if 5.6 <= d <= 7.0: ring.set(x, y, (255, 255, 255, 255))
    save(ring.image(), "fx/ring.png")

# =================================================================
# 보드(정원)
# =================================================================
def grass_tile(seed):
    rnd = rnd_(seed); g = Grid(16, 16)
    rect(g, 0, 0, 16, 16, PAL["g4"])
    for y in range(16):
        for x in range(16):
            v = rnd.random()
            if v < 0.22: g.set(x, y, PAL["g3"])
            elif v < 0.27: g.set(x, y, PAL["g5"])
    for _ in range(5):
        x = rnd.randrange(16); y = rnd.randrange(3, 16); h = rnd.choice((2, 3))
        g.set(x, y, PAL["g3"])
        for k in range(1, h + 1): g.set(x, (y - k) % 16, PAL["g5"] if k < h else PAL["g6"])
    return g

def tuft(seed, sway):
    rnd = rnd_(seed); g = Grid(9, 8)
    blades = rnd.randint(3, 5)
    for b in range(blades):
        x0 = 4 + rnd.randint(-2, 2); h = rnd.randint(3, 6); lean = rnd.choice((-1, 0, 1))
        for k in range(h):
            x = x0 + (lean * k) // 3 + (sway if k >= h - 2 else 0)
            y = 7 - k
            c = PAL["g3"] if k == 0 else (PAL["g6"] if k == h - 1 else PAL["g5"])
            g.set(x, y, c)
    for x in range(9):
        if g.filled(x, 7): g.set(x, 7, PAL["g2"])
    return g

def gen_board():
    for i in range(4): save(grass_tile(100 + i).image(), "board/grass_%d.png" % i)
    for i in range(4):
        save(tuft(200 + i, 0).image(), "board/tuft_%d_a.png" % i)
        save(tuft(200 + i, 1).image(), "board/tuft_%d_b.png" % i)
    # 정원 섬 아래 흙 절벽 (16 x 12, 위 = 땅 표면 바로 아래)
    rnd = rnd_(300); g = Grid(16, 12)
    for y in range(12):
        for x in range(16):
            c = PAL["s3"] if y < 4 else (PAL["s2"] if y < 8 else PAL["s1"])
            if rnd.random() < 0.12: c = PAL["s2"] if y < 4 else PAL["s1"]
            g.set(x, y, c)
    for y in range(2):
        for x in range(16):
            if y == 0 or rnd.random() < 0.55: g.set(x, y, PAL["g2"] if y == 0 else PAL["g1"])
    for _ in range(4):
        x, y = rnd.randrange(16), rnd.randrange(3, 11)
        g.set(x, y, PAL["s4"]); g.set(x, y + 1, PAL["s1"])
    save(g.image(), "board/cliff.png")
    # 배경 (밤 정원)
    rnd = rnd_(400); g = Grid(32, 32)
    rect(g, 0, 0, 32, 32, PAL["n1"])
    for y in range(32):
        for x in range(32):
            v = rnd.random()
            if v < 0.16: g.set(x, y, PAL["n0"])
            elif v < 0.22: g.set(x, y, PAL["n2"])
    for _ in range(6):
        x, y = rnd.randrange(32), rnd.randrange(2, 32)
        g.set(x, y, PAL["n3"]); g.set(x, y - 1, PAL["n2"])
    save(g.image(), "board/bg.png")
    ff = Image.new("RGBA", (5, 5), (0, 0, 0, 0))
    for (x, y, a) in ((2, 2, 255), (1, 2, 150), (3, 2, 150), (2, 1, 150), (2, 3, 150),
                      (1, 1, 50), (3, 1, 50), (1, 3, 50), (3, 3, 50)):
        ff.putpixel((x, y), (246, 255, 176, a) if a == 255 else (190, 236, 100, a))
    save(ff, "board/firefly.png")
    lk = Grid(7, 9)
    for (x, y) in ((2,0),(3,0),(4,0),(1,1),(5,1),(1,2),(5,2),(1,3),(5,3)): lk.set(x, y, PAL["k3"])
    rect(lk, 0, 4, 7, 5, PAL["k2"]); rect(lk, 0, 8, 7, 1, PAL["k1"]); rect(lk, 0, 4, 7, 1, PAL["k3"])
    lk.set(3, 5, PAL["k0"]); lk.set(3, 6, PAL["k0"])
    save(lk.image(), "board/lock.png")

# =================================================================
# 꽃 선택 화면 (화단)
# =================================================================
def gen_garden():
    # 하늘: 4 x 150 세로 그라디언트 (가로로 반복)
    sk = Grid(4, 150)
    stops = [(0, PAL["sky0"]), (45, PAL["sky1"]), (85, PAL["sky2"]), (115, PAL["sky3"]), (149, PAL["sky4"])]
    for y in range(150):
        for i in range(len(stops) - 1):
            y0, c0 = stops[i]; y1, c1 = stops[i + 1]
            if y0 <= y <= y1:
                t = (y - y0) / (y1 - y0); band = int(t * 4)
                for x in range(4):
                    tt = (band + (1 if ((x + y) % 2 == 0 and (t * 4) % 1 > 0.5) else 0)) / 4
                    sk.set(x, y, mix(c0, c1, min(1, tt)))
                break
    save(sk.image(), "garden/sky.png")
    for i, (w, h, blobs) in enumerate(((34, 13, [(8, 8, 5), (16, 6, 6), (25, 8, 5), (12, 9, 4), (21, 9, 4)]),
                                       (24, 10, [(7, 6, 4), (13, 5, 4.5), (18, 6.5, 3.5)]))):
        g = Grid(w, h)
        for (cx, cy, r) in blobs: disc(g, cx, cy, r, PAL["white"])
        for y in range(h):
            for x in range(w):
                if g.filled(x, y) and not g.filled(x, y + 2): g.set(x, y, hexc("#d6e6f1"))
        save(g.image(), "garden/cloud_%d.png" % i)
    # 언덕 (64 x 30, 가로 반복)
    g = Grid(64, 30)
    for x in range(64):
        far = 10 + 5 * math.sin(x / 64 * 2 * math.pi * 2) + 2 * math.sin(x / 64 * 2 * math.pi * 5)
        near = 19 + 4 * math.sin(x / 64 * 2 * math.pi + 1.3) + 1.5 * math.sin(x / 64 * 2 * math.pi * 3)
        for y in range(30):
            if y >= near: g.set(x, y, PAL["g5"] if y < near + 1 else PAL["g4"])
            elif y >= far: g.set(x, y, hexc("#a9cf86") if y < far + 1 else hexc("#8dbb74"))
    for x in (6, 23, 41, 55):
        far = 10 + 5 * math.sin(x / 64 * 2 * math.pi * 2) + 2 * math.sin(x / 64 * 2 * math.pi * 5)
        disc(g, x, far - 1.5, 2.2, hexc("#5f9a5a")); g.set(x, R(far + 1), hexc("#4a6b3a"))
    save(g.image(), "garden/hills.png")

    # 화분(나무 화단) 앞판: 왼/가운데/오른 16 x 18
    def planter(part):
        rnd = rnd_({"l": 1, "m": 2, "r": 3}[part]); g = Grid(16, 18)
        for y in range(18):
            for x in range(16):
                if y == 0: c = PAL["w5"]
                elif y == 1: c = PAL["w4"]
                elif y == 2: c = PAL["w2"]
                elif y >= 16: c = PAL["w1"] if y == 16 else PAL["w0"]
                else:
                    py = (y - 3) % 5
                    c = PAL["w4"] if py == 0 else (PAL["w2"] if py == 4 else PAL["w3"])
                    if py in (1, 2, 3) and rnd.random() < 0.07: c = PAL["w2"]
                g.set(x, y, c)
        if part in ("l", "r"):
            xs = range(0, 3) if part == "l" else range(13, 16)
            for x in xs:
                for y in range(1, 17):
                    edge = (x == 0) if part == "l" else (x == 15)
                    g.set(x, y, PAL["w0"] if edge else (PAL["w4"] if (x == 1 if part == "l" else x == 13) else PAL["w2"]))
            nx = 1 if part == "l" else 14
            g.set(nx, 5, PAL["k4"]); g.set(nx, 12, PAL["k4"])
        for x in range(16): g.set(x, 17, PAL["w0"])
        return g
    for p in ("l", "m", "r"): save(planter(p).image(), "garden/planter_%s.png" % p)
    # 화분 흙 (16 x 5, 앞판 위로 살짝 솟은 흙)
    rnd = rnd_(9); g = Grid(16, 5)
    for x in range(16):
        top = 1 + (1 if rnd.random() < 0.4 else 0)
        for y in range(top, 5): g.set(x, y, PAL["s2"] if y < 3 else PAL["s1"])
        g.set(x, top, PAL["s3"])
    save(g.image(), "garden/planter_soil.png")
    g = Grid(12, 5)
    for y in range(5):
        for x in range(12):
            d = ((x - 5.5) / 6) ** 2 + ((y - 2) / 2.5) ** 2
            if d <= 1: g.set(x, y, PAL["s0"] if d < 0.55 else PAL["s3"])
    save(g.image(), "garden/hole.png")
    # 줄기, 잎, 뿌리
    g = Grid(3, 4)
    for y in range(4): g.set(0, y, PAL["g5"]); g.set(1, y, PAL["g4"]); g.set(2, y, PAL["g2"])
    save(g.image(), "garden/stem.png")
    lf = Grid(9, 5)
    for x in range(9):
        w = math.sin(math.pi * x / 8) * 2.2
        for y in range(5):
            if abs(y - 2) <= w: lf.set(x, y, PAL["g5"] if y < 2 else PAL["g4"])
    for x in range(1, 8): lf.set(x, 2, PAL["g3"])
    lf.outline(PAL["g1"])
    save(lf.image(), "garden/leaf_r.png"); save(lf.hflip().image(), "garden/leaf_l.png")
    rt = Grid(11, 8); rnd = rnd_(5)
    for k in range(5):
        x = 5.0; dx = rnd.uniform(-0.8, 0.8)
        for y in range(1, 8):
            x += dx + rnd.uniform(-0.4, 0.4)
            if rnd.random() < 0.85: dot(rt, x, y, hexc("#d9b48a") if k % 2 else hexc("#b88d62"))
    disc(rt, 5, 1, 2.2, PAL["s3"]); dot(rt, 4, 0, PAL["s4"])
    save(rt.image(), "garden/roots.png")
    # 밭 흙 (16 x 16, 이랑)
    rnd = rnd_(21); g = Grid(16, 16)
    for y in range(16):
        for x in range(16):
            py = y % 8
            c = PAL["s4"] if py == 0 else (PAL["s3"] if py in (1, 2, 3, 4) else (PAL["s2"] if py == 5 else PAL["s1"]))
            if rnd.random() < 0.08: c = PAL["s2"]
            g.set(x, y, c)
    for _ in range(3):
        x, y = rnd.randrange(16), rnd.randrange(16)
        g.set(x, y, PAL["k2"]); g.set(x, (y + 1) % 16, PAL["s1"])
    save(g.image(), "garden/soil.png")
    rnd = rnd_(22); g = Grid(16, 7)
    for x in range(16):
        d = 2 + rnd.choice((0, 1, 1, 2))
        for y in range(d): g.set(x, y, PAL["g5"] if y == 0 else PAL["g4"])
        g.set(x, d, PAL["g2"])
        if rnd.random() < 0.3: g.set(x, d + 1, PAL["g3"])
    save(g.image(), "garden/soil_top.png")
    # 팻말 (48 x 30): 판 48x17 + 기둥
    g = Grid(48, 30)
    rect(g, 21, 15, 6, 15, PAL["w2"]); rect(g, 21, 15, 1, 15, PAL["w3"]); rect(g, 26, 15, 1, 15, PAL["w1"])
    for y in range(17):
        for x in range(48):
            py = y % 8
            g.set(x, y, PAL["w4"] if py == 0 else (PAL["w2"] if py == 7 else PAL["w3"]))
    g.set(2, 3, PAL["k4"]); g.set(45, 3, PAL["k4"]); g.set(2, 12, PAL["k4"]); g.set(45, 12, PAL["k4"])
    g.outline(PAL["w0"])
    save(g.image(), "garden/sign.png")
    # 이름표 (20 x 9) — 화단 앞판에 한 줄로 붙음
    g = Grid(20, 9)
    rect(g, 1, 1, 18, 7, PAL["cream"]); rect(g, 1, 7, 18, 1, hexc("#d9cba8"))
    rect(g, 1, 1, 18, 1, hexc("#fffaf0"))
    for x in range(20):
        for y in range(9):
            if (x in (0, 19) or y in (0, 8)) and not ((x in (0, 19)) and (y in (0, 8))): g.set(x, y, hexc("#6b5a44"))
    g.set(9, 0, PAL["k3"]); g.set(10, 0, PAL["k2"])
    save(g.image(), "garden/tag.png")
    # 물뿌리개 (18 x 14)
    g = Grid(18, 14)
    tin, tin_d, tin_l = hexc("#7fa7b8"), hexc("#557a8c"), hexc("#b8d6e0")
    for y in range(5, 13):
        for x in range(4, 13): g.set(x, y, tin if x > 5 else tin_l)
        g.set(12, y, tin_d)
    for x in range(4, 13): g.set(x, 12, tin_d)
    for k in range(6): g.set(13 + k // 2 + (k % 2), 8 - k // 2 - (k % 2), tin)   # 주둥이
    rect(g, 16, 3, 2, 2, tin_d)
    for (x, y) in ((5, 4), (6, 3), (7, 2), (8, 2), (9, 2), (10, 3), (11, 4)): g.set(x, y, tin_d)  # 손잡이
    rect(g, 3, 6, 1, 4, tin_d)
    g.outline(hexc("#22343d"))
    save(g.image(), "garden/watering_can.png")
    # 모종삽 (8 x 17) — 흙에 꽂힌 모습
    g = Grid(8, 17)
    rect(g, 3, 0, 2, 7, PAL["w3"]); rect(g, 3, 0, 1, 7, PAL["w4"])
    rect(g, 3, 7, 2, 2, PAL["k2"])
    for y in range(9, 16):
        w = 3 - abs(y - 11) // 2 if y < 14 else 1
        for x in range(4 - w, 4 + w): g.set(x, y, PAL["k3"] if x < 4 else PAL["k2"])
    g.outline(PAL["k0"])
    save(g.image(), "garden/trowel.png")
    # 조약돌 (6 x 4)
    g = Grid(6, 4)
    rect(g, 1, 1, 4, 2, PAL["k2"]); rect(g, 1, 1, 2, 1, PAL["k3"]); g.outline(PAL["k1"])
    save(g.image(), "garden/pebble.png")
    # 가운데 말뚝 (6 x 14)
    g = Grid(6, 14)
    rect(g, 1, 2, 4, 12, PAL["w3"]); rect(g, 1, 2, 1, 12, PAL["w4"]); rect(g, 4, 2, 1, 12, PAL["w1"])
    g.set(2, 1, PAL["w4"]); g.set(3, 1, PAL["w3"]); g.set(2, 0, PAL["w4"])
    g.outline(PAL["w0"])
    save(g.image(), "garden/stake.png")
    # 나비 (회색조 → 색 입힘) 2 프레임 9 x 7
    for f, pat in enumerate((["ww...ww", "wWw.wWw", "wWWbWWw", ".wwbww.", "..wbw..", ".ww.ww."],
                             [".......", ".w...w.", ".wWbWw.", "..wbw..", "..wbw..", "......."])):
        g = Grid(9, 7)
        for y, row in enumerate(pat):
            for x, ch in enumerate(row):
                if ch == "w": g.set(x + 1, y, (255, 255, 255, 255))
                elif ch == "W": g.set(x + 1, y, (205, 205, 205, 255))
                elif ch == "b": g.set(x + 1, y, (40, 34, 48, 255))
        save(g.image(), "garden/butterfly_%d.png" % f)

# =================================================================
# UI (9-slice)
# =================================================================
def gen_basket():
    """꽃 선택 화면의 바구니 (44x40, 위 10도트는 손잡이). 입구 타원 중심 y=15.
    단순한 3~4톤 엮음 무늬, 짙은 갈색 외곽선(꽃 그림과 같은 느낌), 살짝 비대칭인 손잡이 하나.
    basket_back = 전체 그림 / basket_front = 입구 앞 테두리 + 몸통 (꽃 줄기 아래를 가림)"""
    W_, H_ = 44, 40
    cx, cy, rx, ry = 21.5, 15.0, 20.5, 4.5
    OL = (74, 40, 18, 255)
    DK, MD, LT, HL = (156, 90, 38, 255), (204, 138, 60, 255), (232, 182, 96, 255), (250, 222, 152, 255)
    IN1, IN2 = (120, 66, 28, 255), (92, 50, 20, 255)
    full = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    def put(x, y, c):
        if 0 <= x < W_ and 0 <= y < H_: full.putpixel((x, y), c)
    # 손잡이: 왼쪽 테두리에서 올라가 오른쪽으로 내려오는 고리, 꼭대기가 살짝 왼쪽
    hand = set()
    for i in range(0, 401):
        t = i / 400.0
        x = 7 + 29 * t
        y = cy - 1 - 13.5 * math.sin(math.pi * t) ** 0.8 * (1.0 + 0.10 * math.cos(math.pi * t))
        hand.add((int(round(x)), int(round(y)))); hand.add((int(round(x)), int(round(y)) + 1))
    for (x, y) in hand:
        if y >= cy: continue
        c = LT if (x + y) % 5 else HL           # 꼬인 줄기처럼 군데군데 밝은 점
        if (x, y - 1) in hand: c = MD            # 아래쪽 줄은 한 톤 어둡게
        put(x, y, c)
    # 몸통: 아래로 좁아지는 둥근 통
    y0, y1 = int(cy), H_ - 2
    for y in range(y0, y1 + 1):
        t = (y - cy) / (y1 - cy)
        hw = rx - 0.5 - 4.0 * t ** 1.6
        if y >= y1 - 1: hw -= (2 if y == y1 else 1)
        for x in range(W_):
            if abs(x + 0.5 - cx) > hw: continue
            r = (y - y0) // 2
            cell = (x + (r % 2) * 2) // 4
            c = LT if (cell + r) % 2 == 0 else MD
            if (y - y0) % 2 == 1 and (x + r) % 4 == 0: c = DK      # 엮음 마디
            side = (x + 0.5 - cx) / hw
            if side > 0.55: c = {LT: MD, MD: DK}.get(c, c)          # 오른쪽 그늘
            if side < -0.6 and c == LT: c = HL                      # 왼쪽 빛
            if t > 0.85: c = {LT: MD, MD: DK, HL: LT}.get(c, c)     # 바닥 그늘
            put(x, y, c)
    # 입구: 테두리(밝은 띠) + 속(어둡게)
    for y in range(H_):
        for x in range(W_):
            nx, ny = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
            d = nx * nx + ny * ny
            if d > 1.0: continue
            di = (nx / 0.86) ** 2 + (ny / 0.62) ** 2
            if di <= 1.0:
                put(x, y, IN2 if ny < -0.1 else IN1)
            else:
                put(x, y, HL if ny < 0 else (LT if d < 0.9 else MD))
    # 외곽선
    src = full.copy()
    for y in range(H_):
        for x in range(W_):
            if src.getpixel((x, y))[3]: continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx_, ny_ = x + dx, y + dy
                if 0 <= nx_ < W_ and 0 <= ny_ < H_ and src.getpixel((nx_, ny_))[3]:
                    full.putpixel((x, y), OL); break
    # 앞면 = 입구 속 타원의 아래 곡선보다 아래
    front = Image.new("RGBA", (W_, H_), (0, 0, 0, 0))
    for y in range(H_):
        for x in range(W_):
            nx = (x + 0.5 - cx) / (rx * 0.86)
            cut = cy + ry * 0.62 * math.sqrt(max(0.0, 1 - nx * nx)) if abs(nx) < 1 else cy
            if y + 0.5 > cut: front.putpixel((x, y), full.getpixel((x, y)))
    save(full, "garden/basket_back.png")
    save(front, "garden/basket_front.png")

def gen_ui():
    def button(body, hi, sh, ol=PAL["u0"], pressed=False):
        g = Grid(12, 12)
        for y in range(12):
            for x in range(12):
                corner = (x in (0, 11)) and (y in (0, 11))
                if corner: continue
                if x in (0, 11) or y in (0, 11): g.set(x, y, ol); continue
                if not pressed:
                    c = hi if y == 1 else (sh if y >= 9 else body)
                else:
                    c = sh if y == 1 else (hi if y == 10 else body)
                g.set(x, y, c)
        return g
    U = PAL
    sets = {
        "button":          (hexc("#262d3b"), hexc("#3a4559"), hexc("#1d2330")),
        "button_hover":    (hexc("#373f53"), hexc("#566480"), hexc("#262d3b")),
        "button_disabled": (hexc("#1b2129"), hexc("#232b35"), hexc("#151a20")),
        "button_green":    (hexc("#2f9a5f"), hexc("#62d38f"), hexc("#1f6b42")),
        "button_green_hover": (hexc("#3cb36f"), hexc("#86e6ab"), hexc("#257a4b")),
        "button_active":   (hexc("#3a6fc4"), hexc("#74a3ec"), hexc("#274e8f")),
    }
    OLB = hexc("#4a556c")     # 예전 버튼 테두리색
    for name, (b, h, s) in sets.items():
        save(button(b, h, s, ol=(OLB if name in ("button", "button_hover") else U["u0"])).image(), "ui/%s.png" % name)
    save(button(hexc("#1d2330"), hexc("#262d3b"), hexc("#171c27"), ol=OLB, pressed=True).image(), "ui/button_down.png")
    # 패널 18x18 (모서리 6)
    def panel(body, ring, ringhi, ol):
        g = Grid(18, 18)
        for y in range(18):
            for x in range(18):
                ex = min(x, 17 - x); ey = min(y, 17 - y)
                if ex + ey < 2: continue
                if ex == 0 or ey == 0 or ex + ey == 2: g.set(x, y, ol)
                elif ex == 1 or ey == 1 or ex + ey == 3: g.set(x, y, ring)
                elif ex == 2 or ey == 2 or ex + ey == 4: g.set(x, y, ringhi)
                else: g.set(x, y, body)
        return g
    save(panel(hexc("#181c25", 245), hexc("#38414f"), hexc("#2c3340"), hexc("#222833")).image(), "ui/panel.png")
    save(panel(PAL["cream"], hexc("#a3713f"), hexc("#d9cba8"), PAL["w0"]).image(), "ui/panel_paper.png")
    g = Grid(14, 12)
    for k in range(3):
        rect(g, 1, 1 + k * 4, 12, 2, PAL["white"]); rect(g, 2, 3 + k * 4, 12, 1, hexc("#00000060"))
    save(g.image(), "ui/hamburger.png")

# =================================================================
# 미리보기 / 시안 시트 (concepts/)
# =================================================================
def load(rel): return Image.open(os.path.join(ROOT, rel)).convert("RGBA")

def up(im, k): return im.resize((im.width * k, im.height * k), Image.NEAREST)

def tint(im, col):
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    px = im.load(); o = out.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a: o[x, y] = (r * col[0] // 255, g * col[1] // 255, b * col[2] // 255, a)
    return out

def paste_rot(dst, src, px, py, ox, oy, deg):
    """src 의 (ox,oy) 지점을 dst 의 (px,py) 에 맞추고 deg 만큼 회전 (화면 좌표, 시계 방향 +)"""
    pad = int(max(src.width, src.height) * 2) + 4
    big = Image.new("RGBA", (pad, pad), (0, 0, 0, 0))
    big.alpha_composite(src, (pad // 2 - int(ox), pad // 2 - int(oy)))
    rot = big.rotate(-deg, resample=Image.NEAREST, center=(pad // 2, pad // 2))
    dst.alpha_composite(rot, (int(round(px)) - pad // 2, int(round(py)) - pad // 2))

def border_color(sp):
    c = hexc(sp["base"])
    lum = (c[0] * 0.299 + c[1] * 0.587 + c[2] * 0.114) / 255
    if sp["id"] == 10: return (140, 133, 122)
    if lum < 0.35: return tuple(min(255, int(v + 90)) for v in c[:3])
    return tuple(int(v * 0.55) for v in c[:3])

def draw_piece(dst, cx, cy, angle_deg, sp, style):
    fill, shade, ln = load("pieces/%s/fill.png" % style), load("pieces/%s/shade.png" % style), load("pieces/%s/line.png" % style)
    S = fill.width - 1; oy = fill.height / 2.0; rv = S / math.sqrt(3)
    col = hexc(sp["base"]); bc = border_color(sp)
    layers = [(tint(fill, col)), shade, tint(ln, bc)]
    for lay in layers:
        for i in range(3):
            a = math.radians(angle_deg + i * 120)
            vx, vy = cx + math.cos(a) * rv, cy + math.sin(a) * rv
            paste_rot(dst, lay, vx, vy, 0, oy, math.degrees(a) + 180)

def make_sheets():
    os.makedirs(CONCEPTS, exist_ok=True)
    # 1) 꽃 시트
    cell = 40
    sheet = Image.new("RGBA", (cell * 5 + 8, cell * len(SPECIES) + 8), (24, 32, 28, 255))
    for i, sp in enumerate(SPECIES):
        base = "flowers/%s/" % sp["key"]
        for j, f in enumerate(["grow_0", "grow_1", "grow_2", "bloom", "icon"]):
            im = load(base + f + ".png")
            sheet.alpha_composite(im, (4 + j * cell + (cell - im.width) // 2, 4 + i * cell + (cell - im.height) // 2))
    up(sheet, 4).save(os.path.join(CONCEPTS, "flowers_sheet.png"))
    # 2) 말 스타일 시안
    styles = PIECE_STYLES
    picks = [SPECIES[k] for k in (0, 3, 6, 9, 10, 2)]
    im = Image.new("RGBA", (40 * len(picks) + 8, 40 * len(styles) + 8), hexc("#4f8a45"))
    for r_, st in enumerate(styles):
        for c_, sp in enumerate(picks):
            draw_piece(im, 4 + 20 + c_ * 40, 4 + 22 + r_ * 40, -90 if c_ % 2 == 0 else 90, sp, st)
    up(im, 5).save(os.path.join(CONCEPTS, "piece_styles.png"))

def make_board_mock(style="plain"):
    Rd = 36; W, H = 300, 200; cx, cy = 150, 96
    im = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    bg = load("board/bg.png")
    for y in range(0, H, 32):
        for x in range(0, W, 32): im.alpha_composite(bg, (x, y))
    s3 = math.sqrt(3) / 2
    def rot30(x, y): return x * s3 - y * 0.5, x * 0.5 + y * s3
    raw = [(0, 0), (1, 0), (0.5, s3), (-0.5, s3), (-1, 0), (-0.5, -s3), (0.5, -s3)]
    discs = [rot30(*p) for p in raw]
    tier2 = [(2,0),(1.5,s3),(1,2*s3),(0,2*s3),(-1,2*s3),(-1.5,s3),(-2,0),(-1.5,-s3),(-1,-2*s3),(0,-2*s3),(1,-2*s3),(1.5,-s3)]
    allc = discs + [rot30(*p) for p in tier2]
    def inside(x, y, dy=0):
        for (dx_, dy_) in discs:
            if (x - (cx + dx_ * Rd)) ** 2 + (y - dy - (cy + dy_ * Rd)) ** 2 <= Rd * Rd: return True
        return False
    grass = [load("board/grass_%d.png" % i) for i in range(4)]
    cliff = load("board/cliff.png")
    px = im.load()
    gp = [g.load() for g in grass]; cp = cliff.load()
    for y in range(H):
        for x in range(W):
            if inside(x, y):
                tx, ty = x // 16, y // 16
                k = (tx * 7 + ty * 13 + tx * ty) % 4
                px[x, y] = gp[k][x % 16, y % 16]
            else:
                for d in range(1, 12):
                    if inside(x, y, d):
                        px[x, y] = cp[x % 16, d]; break
    # 원 선
    line_c, sh_c = hexc("#a9b0a6"), PAL["g2"]
    marks = {}
    for y in range(H):
        for x in range(W):
            if not inside(x, y): continue
            for (ax, ay) in allc:
                d = math.hypot(x - (cx + ax * Rd), y - (cy + ay * Rd))
                if abs(d - Rd) < 0.5: marks[(x, y)] = 1; break
    for (x, y) in marks:
        if (x, y + 1) not in marks and inside(x, y + 1): px[x, y + 1] = sh_c
    for (x, y) in marks: px[x, y] = line_c
    rnd = rnd_(5)
    for _ in range(26):
        x, y = rnd.randrange(W), rnd.randrange(H)
        if inside(x, y) and inside(x, y - 8):
            im.alpha_composite(load("board/tuft_%d_a.png" % rnd.randrange(4)), (x - 4, y - 7))
    # 말 몇 개
    cells = []
    for di, (dx_, dy_) in enumerate(discs):
        for k in range(6):
            a = math.radians(k * 60)
            ccx = dx_ + math.cos(a) / math.sqrt(3); ccy = dy_ + math.sin(a) / math.sqrt(3)
            if not any(abs(ccx - c[0]) < 1e-3 and abs(ccy - c[1]) < 1e-3 for c in cells):
                cells.append((ccx, ccy, math.degrees(math.atan2(dy_ - ccy, dx_ - ccx))))
    rnd = rnd_(8)
    owners = [SPECIES[3], SPECIES[6]]
    for i, (ccx, ccy, cus) in enumerate(cells):
        if rnd.random() < 0.45:
            draw_piece(im, cx + ccx * Rd, cy + ccy * Rd, cus, owners[i % 2], style)
    bl = load("flowers/%s/bloom.png" % SPECIES[3]["key"])
    im.alpha_composite(up(bl, 2), (cx + int(discs[2][0] * Rd) - 32, cy + int(discs[2][1] * Rd) - 32))
    up(im, 4).save(os.path.join(CONCEPTS, "board_mock_%s.png" % style))

def asset_sheet():
    files = []
    for dp, _, fs in os.walk(ROOT):
        for f in sorted(fs):
            if f.endswith(".png"): files.append(os.path.relpath(os.path.join(dp, f), ROOT))
    files.sort()
    cols = 12; cw = 44
    rows = (len(files) + cols - 1) // cols
    sh = Image.new("RGBA", (cols * cw, rows * cw), hexc("#3a4652"))
    for i, f in enumerate(files):
        im = load(f)
        if im.width > 40 or im.height > 40:
            k = max(im.width, im.height) / 40.0
            im = im.resize((max(1, int(im.width / k)), max(1, int(im.height / k))), Image.NEAREST)
        x = (i % cols) * cw + (cw - im.width) // 2; y = (i // cols) * cw + (cw - im.height) // 2
        sh.alpha_composite(im, (x, y))
    up(sh, 3).save(os.path.join(CONCEPTS, "asset_sheet.png"))
    return files




# =================================================================
# 화단(꽃 선택) 화면 시안 — src/garden.lua 와 같은 배치로 그림 (300x200 도트, x4)
# =================================================================
def make_garden_mock():
    W_, H_ = 300, 200
    im = Image.new("RGBA", (W_, H_), (0, 0, 0, 255))
    def tile(rel, x, y, w, h, ox=0):
        src = load(rel)
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                if 0 <= xx < W_ and 0 <= yy < H_:
                    c = src.getpixel(((xx - x + ox) % src.width, (yy - y) % src.height))
                    if c[3]: im.putpixel((xx, yy), c if c[3] == 255 else im.getpixel((xx, yy)))
    def put(rel, x, y):
        im.alpha_composite(load(rel), (int(x), int(y)))
    def put_c(src, cx, cy):
        im.alpha_composite(src, (int(cx - src.width // 2), int(cy - src.height // 2)))
    py, soilY = 60, 88
    tile("garden/sky.png", 0, 0, W_, 150)
    put("garden/cloud_0.png", 30, 8); put("garden/cloud_1.png", 150, 20); put("garden/cloud_0.png", 240, 4)
    tile("garden/hills.png", 0, py - 18, W_, 30)
    for yy in range(py + 11, soilY):
        for xx in range(W_): im.putpixel((xx, yy), (79, 138, 69, 255))
    for k in range(10):
        put("board/tuft_%d_a.png" % (k % 4), (k * 37 + 11) % W_, soilY - 10 - (k % 2) * 3)
    n = len(SPECIES); sp = min(24, (W_ - 24) // n)
    tiles = max(2, math.ceil((sp * n + 10) / 16)); bedW = tiles * 16; bedX = (W_ - bedW) // 2
    x0 = bedX + (bedW - sp * n) / 2
    tile("garden/planter_soil.png", bedX, py - 4, bedW, 5)
    def slot(i):
        x = int(math.floor(x0 + sp * (i - 0.5))); st = 23 if i % 2 == 0 else 12
        return x, st, py - st - 9
    taken = {4, 7}
    for i in taken:
        x, _, _ = slot(i); put("garden/hole.png", x - 6, py - 3)
    for pas in (1, 2):
        for i, s in enumerate(SPECIES, 1):
            if ((i % 2 == 0) == (pas == 1)) and i not in taken:
                x, st, hy = slot(i)
                tile("garden/stem.png", x - 1, hy + 6, 3, py - hy - 6)
                mid = (hy + 6 + py) // 2
                if i % 3 != 2: put("garden/leaf_l.png", x - 9, mid)
                if i % 3 != 0: put("garden/leaf_r.png", x + 1, mid - 3)
                put_c(load("flowers/%s/bloom.png" % s["key"]), x, hy)
    for t in range(tiles):
        part = "l" if t == 0 else ("r" if t == tiles - 1 else "m")
        put("garden/planter_%s.png" % part, bedX + t * 16, py)
    for i in range(1, n + 1):
        x, _, _ = slot(i); put("garden/tag.png", x - 10, py + 5)
    tile("garden/soil.png", 0, soilY, W_, H_ - soilY)
    tile("garden/soil_top.png", 0, soilY - 2, W_, 7)
    cx = W_ // 2
    for sy in (soilY + 2, soilY + 18, soilY + 34): put("garden/stake.png", cx - 3, sy)
    put("garden/sign.png", 6, soilY + 6); put("garden/sign.png", W_ - 54, soilY + 6)
    for p, k in (("red", 3), ("blue", 6)):
        gx = int(W_ * (0.30 if p == "red" else 0.70)); gy = soilY + 50
        tile("garden/stem.png", gx - 1, gy - 20, 3, 20)
        put("garden/leaf_l.png", gx - 9, gy - 10); put("garden/leaf_r.png", gx + 1, gy - 13)
        put_c(load("flowers/%s/bloom.png" % SPECIES[k]["key"]), gx, gy - 31)
    put("garden/watering_can.png", 14, soilY + 70); put("garden/trowel.png", W_ - 26, soilY + 44)
    for (px_, py_) in ((40, 150), (120, 178), (196, 160), (262, 186), (150, 130)): put("garden/pebble.png", px_, py_)
    b = load("garden/butterfly_0.png")
    put_c(tint(b, hexc("#FF9AA2")), 80, 30); put_c(tint(b, hexc("#FFD400")), 210, 44)
    up(im, 4).save(os.path.join(CONCEPTS, "garden_mock.png"))





# =================================================================
# v2 보드: 하나로 그린 정원 (잔디 튜토리얼 방식: 바탕 → 큰 그림자 덩어리 → 잎 무늬 → 작은 꽃)
#   board/board.png  : 잔디 + 가장자리 + 아래 흙 (원 선 없음)
#   board/lines.png  : 37개 원 선 레이어 (따로 고칠 수 있게)
#   board/decor.png  : 작은 흰/노랑 꽃, 조약돌 레이어
#   board/light.png  : 비스듬한 빛줄기 (코드가 '더하기'로 은은하게 겹침)
#   board/sprout_k_[ab].png : 흔들리는 새싹 (코드가 자리 잡아 배치)
#   이미지 중심 = 보드 중심 = (EXT, EXT) 픽셀,  EXT = 2*DISC_R + 2
# =================================================================
BP = {
    "hi": hexc("#b5dc6a"), "light": hexc("#88c65a"), "base": hexc("#5fae55"), "mid": hexc("#3d905c"),
    "dark": hexc("#347064"), "deep": hexc("#2a4b52"), "edge": hexc("#1b2f38"),
    "flowerW": hexc("#fffbe8"), "flowerY": hexc("#ffd977"),
    "line": hexc("#c3cbc0"), "lineSh": hexc("#2c5a4e"),
    "soil1": hexc("#7a5434"), "soil2": hexc("#5e3f27"), "soil3": hexc("#43301f"), "soil4": hexc("#2d2016"),
}
LEVELS = ["deep", "dark", "mid", "base", "light", "hi"]

def value_noise(cell, seed, w=256, h=256):
    rnd = rnd_(seed); gw, gh = w // cell + 3, h // cell + 3
    grid = [[rnd.random() for _ in range(gw)] for _ in range(gh)]
    def f(x, y):
        gx, gy = x / cell, y / cell; x0, y0 = int(gx), int(gy); tx, ty = gx - x0, gy - y0
        tx = tx * tx * (3 - 2 * tx); ty = ty * ty * (3 - 2 * ty)
        a, b = grid[y0][x0], grid[y0][x0 + 1]; c, d = grid[y0 + 1][x0], grid[y0 + 1][x0 + 1]
        return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty
    return f

def hash01(x, y, s=0):
    v = math.sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453
    return v - math.floor(v)

def board_geometry(Rd):
    s3 = math.sqrt(3) / 2
    def rot30(x, y): return x * s3 - y * 0.5, x * 0.5 + y * s3
    raw = [(0, 0), (1, 0), (0.5, s3), (-0.5, s3), (-1, 0), (-0.5, -s3), (0.5, -s3)]
    discs = [rot30(*p) for p in raw]
    tier2 = [(2,0),(1.5,s3),(1,2*s3),(0,2*s3),(-1,2*s3),(-1.5,s3),(-2,0),(-1.5,-s3),(-1,-2*s3),(0,-2*s3),(1,-2*s3),(1.5,-s3)]
    allc = discs + [rot30(*p) for p in tier2]
    cells = []
    for (dx_, dy_) in discs:
        for k in range(6):
            a = math.radians(k * 60)
            cx_, cy_ = dx_ + math.cos(a) / math.sqrt(3), dy_ + math.sin(a) / math.sqrt(3)
            if not any(abs(cx_ - c[0]) < 1e-3 and abs(cy_ - c[1]) < 1e-3 for c in cells):
                cells.append((cx_, cy_, math.degrees(math.atan2(dy_ - cy_, dx_ - cx_))))
    return discs, allc, cells

def gen_board2():
    Rd, D = DISC_R, CLIFF
    EXT = 2 * Rd + 2
    W, H = EXT * 2 + 1, EXT * 2 + 1 + D
    discs, allc, _ = board_geometry(Rd)
    def inside(x, y, r=Rd):
        X, Y = x - EXT, y - EXT
        return any((X - a * Rd) ** 2 + (Y - b * Rd) ** 2 <= r * r for a, b in discs)
    mask = [[inside(x, y) for x in range(W)] for y in range(H)]
    inner = [[inside(x, y, Rd - 5) for x in range(W)] for y in range(H)]
    def M(x, y): return 0 <= x < W and 0 <= y < H and mask[y][x]
    n1, n2, n3 = value_noise(19, 5), value_noise(8, 6), value_noise(3, 7)
    lvl = [[0] * W for _ in range(H)]
    g = Grid(W, H)
    for y in range(H):
        for x in range(W):
            if not mask[y][x]: continue
            v = 0.58 * n1(x, y) + 0.30 * n2(x, y) + 0.12 * n3(x, y)
            v += 0.14 * (1 - (x + y) / (W + H)) - 0.04          # 왼쪽 위가 밝음 (빛)
            if not inner[y][x]: v -= 0.12                        # 가장자리는 어둡게
            v += (hash01(x, y) - 0.5) * 0.06                     # 잎사귀처럼 들쭉날쭉한 경계
            k = 0
            for th in (0.20, 0.31, 0.44, 0.58, 0.70):
                if v > th: k += 1
            lvl[y][x] = k
            g.set(x, y, BP[LEVELS[k]])
    # 잎 무늬: 한 단계 어두운 V자 잎 (그림자 질감), 밝은 곳엔 밝은 새싹
    stamps = [["#.#", ".#."], ["#...#", ".#.#.", "..#.."], ["#.#", "##."], [".#.#", "#.#."], ["#.#.#", ".#.#."], ["#..", ".##"]]
    rnd = rnd_(42)
    for _ in range(int(W * H * 0.10)):
        x, y = rnd.randrange(W), rnd.randrange(H)
        if not M(x, y): continue
        k = lvl[y][x]
        st = rnd.choice(stamps)
        if rnd.random() < 0.78 and k > 0:
            col = BP[LEVELS[k - 1]]
        elif k < 5 and k >= 2:
            col = BP[LEVELS[k + 1]]
        else:
            continue
        for yy, row in enumerate(st):
            for xx, ch in enumerate(row):
                if ch == "#" and M(x + xx, y + yy) and abs(lvl[y + yy][x + xx] - k) <= 1:
                    g.set(x + xx, y + yy, col)
    # 가장자리
    for y in range(H):
        for x in range(W):
            if mask[y][x] and (not M(x - 1, y) or not M(x + 1, y) or not M(x, y - 1) or not M(x, y + 1)):
                g.set(x, y, BP["edge"] if not M(x, y + 1) or not M(x - 1, y) or not M(x + 1, y) else BP["mid"])
    # 아래 흙 (잔디가 살짝 흘러내림)
    for y in range(H):
        for x in range(W):
            if mask[y][x]: continue
            for d in range(1, D + 1):
                if M(x, y - d):
                    if d == 1: c = BP["edge"]
                    elif d == 2 and hash01(x, y, 3) < 0.55: c = BP["deep"]
                    elif d <= 3: c = BP["soil1"]
                    elif d <= 5: c = BP["soil2"]
                    elif d <= 7: c = BP["soil3"]
                    else: c = BP["soil4"]
                    if 3 <= d <= 6 and hash01(x, y, 9) < 0.07: c = hexc("#9a7a5a")
                    g.set(x, y, c); break
    save(g.image(), "board/board.png")

    # 원 선 레이어
    ln = Grid(W, H)
    on = set()
    for y in range(H):
        for x in range(W):
            if not mask[y][x] or not inside(x, y, Rd - 0.6): continue
            X, Y = x - EXT, y - EXT
            for a, b in allc:
                if abs(math.hypot(X - a * Rd, Y - b * Rd) - Rd) < 0.5:
                    on.add((x, y)); break
    for (x, y) in on:
        if (x, y + 1) not in on and M(x, y + 1): ln.set(x, y + 1, BP["lineSh"])
    for (x, y) in on: ln.set(x, y, BP["line"])
    save(ln.image(), "board/lines.png")

    # 장식 레이어: 작은 꽃, 조약돌 (선 근처는 피함)
    dc = Grid(W, H); rnd = rnd_(77)
    def near_line(x, y, r=2.6):
        X, Y = x - EXT, y - EXT
        return any(abs(math.hypot(X - a * Rd, Y - b * Rd) - Rd) < r for a, b in allc)
    placed = 0; tries = 0
    while placed < 30 and tries < 3000:
        tries += 1
        x, y = rnd.randrange(2, W - 2), rnd.randrange(2, H - D - 2)
        if not (inside(x, y, Rd - 3)) or near_line(x, y): continue
        if rnd.random() < 0.8:
            petal = BP["flowerW"] if rnd.random() < 0.7 else hexc("#ffe3f0")
            for dx, dy in ((0, -1), (-1, 0), (1, 0), (0, 1)): dc.set(x + dx, y + dy, petal)
            dc.set(x, y, BP["flowerY"])
        else:
            dc.set(x, y, hexc("#a9aea4")); dc.set(x + 1, y, hexc("#8a8f86")); dc.set(x, y + 1, hexc("#5f665e"))
        placed += 1
    save(dc.image(), "board/decor.png")

    # 빛줄기 (흰색, 알파 그라디언트)
    lw, lh = 64, 100
    lb = Image.new("RGBA", (lw, lh), (0, 0, 0, 0))
    for y in range(lh):
        for x in range(lw):
            u = x - (lw - 1 - y * 0.42)          # 오른쪽 위 → 왼쪽 아래 비스듬히
            if -26 <= u <= 0:
                t = y / lh
                stripe = 0.75 + 0.25 * math.sin(u * 0.9)
                a = int(150 * (0.35 + 0.65 * t) * stripe * (1 - abs(u + 13) / 14))
                if a > 4: lb.putpixel((x, y), (255, 255, 230, max(0, min(255, a // 16 * 16))))
    rnd = rnd_(5)
    for _ in range(14):
        x, y = rnd.randrange(lw), rnd.randrange(lh)
        if lb.getpixel((x, y))[3] > 0: lb.putpixel((x, y), (255, 255, 240, 200))
    save(lb, "board/light.png")

    for k in range(3):
        for fr in ("a", "b"):
            sp = Grid(7, 6); rnd = rnd_(500 + k)
            for b_ in range(3 + k % 2):
                x0 = 3 + rnd.randint(-2, 2); h = rnd.randint(2, 4)
                for i in range(h):
                    sw = 1 if (fr == "b" and i >= h - 1) else 0
                    sp.set(x0 + sw, 5 - i, BP["hi"] if i == h - 1 else BP["light"])
                sp.set(x0, 5, BP["mid"])
            save(sp.image(), "board/sprout_%d_%s.png" % (k, fr))

# =================================================================
# 배경 장면: 하늘 + 큰 뭉게구름 + 먼 숲 + 들판 + 앞쪽 꽃밭
# =================================================================
def puffy(w, h, blobs, light=(0.55, -0.75), pal=None, seed=1):
    """원 여러 개로 만든 뭉게구름. 각 원을 반구로 보고 빛 방향으로 셀 셰이딩"""
    pal = pal or [hexc("#6f86b0"), hexc("#8ea9c8"), hexc("#b9cfdc"), hexc("#f2e7c4"), hexc("#fff6d6")]
    g = Grid(w, h)
    L = (light[0], light[1], 0.6); ln = math.sqrt(sum(v * v for v in L)); L = tuple(v / ln for v in L)
    for y in range(h):
        for x in range(w):
            best = None
            for (cx, cy, r) in blobs:
                d2 = (x - cx) ** 2 + (y - cy) ** 2
                if d2 <= r * r:
                    z = math.sqrt(r * r - d2)
                    top = cy - z      # 화면 위쪽에 있는 원이 앞
                    key = z + (cy < y) * 0
                    if best is None or (z / r) - (cy / h) * 0.6 > best[0]:
                        best = ((z / r) - (cy / h) * 0.6, cx, cy, r, z)
            if best:
                _, cx, cy, r, z = best
                n = ((x - cx) / r, (y - cy) / r, z / r)
                sh = n[0] * L[0] + n[1] * L[1] + n[2] * L[2]
                sh += (hash01(x, y, seed) - 0.5) * 0.12
                sh += -0.25 * (y / h)      # 아래쪽은 그늘
                k = 0
                for th in (0.05, 0.3, 0.55, 0.78):
                    if sh > th: k += 1
                g.set(x, y, pal[k])
    return g

def gen_scene():
    sk = Grid(4, 110)
    stops = [(0, hexc("#3a62d0")), (40, hexc("#5682e6")), (80, hexc("#86a8ee")), (109, hexc("#c3d0ec"))]
    for y in range(110):
        for i in range(len(stops) - 1):
            y0, c0 = stops[i]; y1, c1 = stops[i + 1]
            if y0 <= y <= y1:
                t = (y - y0) / (y1 - y0); band = int(t * 4)
                for x in range(4):
                    tt = (band + (1 if ((x + y) % 2 == 0 and (t * 4) % 1 > 0.5) else 0)) / 4
                    sk.set(x, y, mix(c0, c1, min(1, tt)))
                break
    save(sk.image(), "scene/sky.png")
    rnd = rnd_(8)
    blobs = []
    for i in range(46):
        t = rnd.random()
        y = 14 + t * 46
        spread = 8 + t * 40
        x = 56 + rnd.uniform(-spread, spread)
        r = 7 + t * 9 + rnd.uniform(-2, 3)
        blobs.append((x, y, r))
    blobs += [(56, 10, 10), (66, 14, 9), (46, 16, 8)]
    save(puffy(112, 78, blobs, seed=3).image(), "scene/cloud_big.png")
    for k, (w, h) in enumerate(((44, 18), (30, 13))):
        rnd = rnd_(20 + k); bl = []
        for i in range(10):
            x = rnd.uniform(6, w - 6); y = rnd.uniform(h * 0.45, h - 5); r = rnd.uniform(3, h * 0.4)
            bl.append((x, y, r))
        save(puffy(w, h, bl, seed=4 + k).image(), "scene/cloud_%d.png" % k)
    # 먼 숲 (80 x 22 가로 반복)
    g = Grid(80, 22)
    far, near = hexc("#3f6f63"), hexc("#2f5a3f")
    for x in range(80):
        hf = 8 + 3 * math.sin(x / 80 * 2 * math.pi * 3) + 2 * math.sin(x / 80 * 2 * math.pi * 7 + 1)
        hn = 13 + 3 * math.sin(x / 80 * 2 * math.pi * 2 + 2) + 1.5 * math.sin(x / 80 * 2 * math.pi * 9)
        for y in range(22):
            if y >= hn: g.set(x, y, near if y > hn + 1 else hexc("#5d8a43"))
            elif y >= hf: g.set(x, y, far if y > hf + 1 else hexc("#5f8f6e"))
    save(g.image(), "scene/treeline.png")
    # 들판 (80 x 48 가로 반복) : 햇빛 받은 노란 초록 → 아래로 짙어짐
    g = Grid(80, 96); rnd = rnd_(31)
    bands = [hexc("#b8c442"), hexc("#a2ba3c"), hexc("#86a737"), hexc("#6b9132"), hexc("#557a2e")]
    for y in range(96):
        for x in range(80):
            t = min(1.0, y / 60) * (len(bands) - 1)
            i = int(t); f = t - i
            k = i + (1 if (f > 0.5 and (x + y) % 2 == 0) or f > 0.8 else 0)
            g.set(x, y, bands[min(k, len(bands) - 1)])
    for _ in range(520):
        x, y = rnd.randrange(80), rnd.randrange(2, 96)
        k = min(len(bands) - 1, int(min(1.0, y / 60) * (len(bands) - 1)))
        L_ = rnd.choice((2, 3, 4))
        col = bands[max(0, k - 1)] if rnd.random() < 0.5 else bands[min(len(bands) - 1, k + 1)]
        for i in range(L_): g.set((x + i) % 80, y, col)
    cols = [hexc(sp["base"]) for sp in SPECIES] + [hexc("#fffbe8")] * 3
    for _ in range(110):
        x, y = rnd.randrange(80), rnd.randrange(14, 96)
        g.set(x, y, rnd.choice(cols))
    save(g.image(), "scene/meadow.png")
    # 앞쪽 꽃밭 (80 x 26, 2프레임 흔들림)
    for fr in ("a", "b"):
        g = Grid(80, 26); rnd = rnd_(44)
        for x in range(80):
            for y in range(14, 26): g.set(x, y, hexc("#2f5a2f") if y > 16 else hexc("#3f6f33"))
        for _ in range(120):
            x = rnd.randrange(80); h = rnd.randint(4, 12); lean = rnd.choice((-1, 0, 1))
            for i in range(h):
                xx = x + (lean * i) // 4 + (1 if fr == "b" and i > h - 3 else 0)
                col = hexc("#5c9440") if i < h - 2 else hexc("#8cc053")
                g.set(xx % 80, 25 - i, col if i > 0 else hexc("#2a4d2a"))
        for _ in range(48):
            x = rnd.randrange(1, 79); y = rnd.randrange(3, 14)
            c = hexc(rnd.choice(SPECIES)["base"]) if rnd.random() < 0.75 else hexc("#fffbe8")
            sw = 1 if fr == "b" else 0
            g.set(x + sw, y, c); g.set(x - 1 + sw, y, c); g.set(x + sw, y - 1, c); g.set(x + 1 + sw, y, c)
            g.set(x + sw, y + 1, c)
            g.set(x + sw, y, hexc("#ffd977") if c != hexc("#fffbe8") else hexc("#ffcf5a"))
            for yy in range(y + 2, 18): g.set(x, yy, hexc("#4f8a3a"))
        save(g.image(), "scene/flowerbed_%s.png" % fr)
    # 꽃가루 (3x3)
    pg = Grid(3, 3); pg.set(1, 1, hexc("#fffbe0")); pg.set(1, 0, hexc("#fff3b0", 140)); pg.set(0, 1, hexc("#fff3b0", 140))
    pg.set(2, 1, hexc("#fff3b0", 140)); pg.set(1, 2, hexc("#fff3b0", 140))
    save(pg.image(), "scene/pollen.png")

# =================================================================
# 게임 화면 시안 (v2): 배경 장면 + 보드 레이어 + 말 + 글자 자리
# =================================================================
def make_game_mock():
    W_, H_ = 240, 160; Rd = DISC_R; EXT = 2 * Rd + 2
    im = Image.new("RGBA", (W_, H_), (0, 0, 0, 255))
    def tile(rel, x, y, w, h, ox=0):
        src = load(rel)
        for yy in range(max(0, y), min(H_, y + h)):
            for xx in range(max(0, x), min(W_, x + w)):
                c = src.getpixel(((xx - x + ox) % src.width, (yy - y) % src.height))
                if c[3] == 255: im.putpixel((xx, yy), c)
                elif c[3]: im.alpha_composite(Image.new("RGBA", (1, 1), c), (xx, yy))
    hz = int(H_ * 0.46)
    tile("scene/sky.png", 0, 0, W_, hz)
    im.alpha_composite(load("scene/cloud_big.png"), (128, 4))
    im.alpha_composite(load("scene/cloud_0.png"), (14, 18)); im.alpha_composite(load("scene/cloud_1.png"), (96, 32))
    tile("scene/treeline.png", 0, hz - 20, W_, 22)
    tile("scene/meadow.png", 0, hz + 2, W_, H_ - hz - 2)
    tile("scene/flowerbed_a.png", 0, H_ - 26, W_, 26)
    cx, cy = W_ // 2, int(12 + (H_ - 12 - 20) * 0.5)
    b = load("board/board.png")
    shadow = Image.new("RGBA", b.size, (0, 0, 0, 0))
    sp = b.load(); shp = shadow.load()
    for y in range(b.height):
        for x in range(b.width):
            if sp[x, y][3]: shp[x, y] = (20, 40, 20, 70)
    im.alpha_composite(shadow, (cx - EXT + 4, cy - EXT + 6))
    im.alpha_composite(b, (cx - EXT, cy - EXT))
    im.alpha_composite(load("board/decor.png"), (cx - EXT, cy - EXT))
    im.alpha_composite(load("board/lines.png"), (cx - EXT, cy - EXT))
    lt = load("board/light.png")
    add = Image.new("RGBA", im.size, (0, 0, 0, 0)); add.alpha_composite(lt, (cx + 10, cy - EXT - 6))
    a_ = add.load(); ip = im.load()
    for y in range(H_):
        for x in range(W_):
            r_, g_, b_, a = a_[x, y]
            if a:
                c = ip[x, y]; k = a / 255 * 0.55
                ip[x, y] = (min(255, int(c[0] + r_ * k)), min(255, int(c[1] + g_ * k)), min(255, int(c[2] + b_ * k)), 255)
    _, _, cells = board_geometry(Rd)
    rnd = rnd_(8); owners = [SPECIES[3], SPECIES[9]]
    for i, (ccx, ccy, cus) in enumerate(cells):
        if rnd.random() < 0.45:
            draw_piece(im, cx + ccx * Rd + 0.5, cy + ccy * Rd + 0.5, cus, owners[i % 2], "plain")
    up(im, 5).save(os.path.join(CONCEPTS, "game_mock_v2.png"))


# =================================================================
# 들판 오브제 (꽃 선택 화면): 꽃을 '배경 도트처럼' 옆/비스듬한 모습으로 찍은 그림
#   assets/wild/<key>.png      꽃 한 송이(포기). 집어서 바구니로 가져갈 수 있는 것
#   assets/wild/branch_a/b.png 나뭇가지 (백목련·살구꽃이 달리는 가지)
#   assets/wild/vine.png       능소화 덩굴
#   assets/wild/bush_a/b.png   덤불 (개나리·철쭉·흑장미 뒤)
#   assets/scene/forest.png    중간 숲 (배경)
# =================================================================
WOOD = {"line": PAL["w0"], "dark": PAL["w1"], "mid": PAL["w2"], "light": PAL["w3"], "hi": PAL["w4"]}
LEAF = GREEN
LEAF_L = ramp("#7fb85a", line="#1f4128", dark="#3f7a3c", light="#a8d46a", hi="#c9e88a")
STEM_G = {"line": PAL["g0"], "dark": PAL["g3"], "mid": PAL["g4"], "light": PAL["g5"], "hi": PAL["g6"]}

class Painter:
    """모양(타원/굵기 있는 선/다각형)을 층 순서대로 겹쳐 3톤 음영 + 외곽선 도트로 찍는 간단한 도구"""
    def __init__(s, w, h, seed=1):
        s.w, s.h = w, h; s.sh = []; s.px = {}; s.rnd = rnd_(seed)
    def ell(s, cx, cy, rx, ry, ramp, layer=0, rot=0, hi=False, lt=(-0.6, -0.7)):
        s.sh.append(("e", (cx, cy, rx, ry, math.radians(rot)), ramp, layer, hi, lt))
    def cap(s, pts, t0, t1, ramp, layer=0, hi=False, lt=(-0.6, -0.7)):
        s.sh.append(("c", (pts, t0, t1), ramp, layer, hi, lt))
    def poly(s, pts, ramp, layer=0, hi=False):
        s.sh.append(("p", (pts,), ramp, layer, hi, (-0.3, -0.9)))
    def dot(s, x, y, col, layer=99):
        s.px[(int(x), int(y))] = (col, layer)
    def _cover(s, shp, x, y):
        kind, a = shp[0], shp[1]
        px, py = x + 0.5, y + 0.5
        lt = shp[5]
        if kind == "e":
            cx, cy, rx, ry, rot = a
            dx, dy = px - cx, py - cy
            ca, sa = math.cos(rot), math.sin(rot)
            u, v = dx * ca + dy * sa, -dx * sa + dy * ca
            if (u / rx) ** 2 + (v / ry) ** 2 > 1.0: return None
            m = max(rx, ry)
            return (dx * lt[0] + dy * lt[1]) / m
        if kind == "c":
            pts, t0, t1 = a
            best = None; tot = 0.0; segs = []
            for i in range(len(pts) - 1):
                (x0, y0), (x1, y1) = pts[i], pts[i + 1]
                L = math.hypot(x1 - x0, y1 - y0); segs.append((x0, y0, x1, y1, L, tot)); tot += L
            for (x0, y0, x1, y1, L, st) in segs:
                if L == 0: continue
                t = max(0.0, min(1.0, ((px - x0) * (x1 - x0) + (py - y0) * (y1 - y0)) / (L * L)))
                qx, qy = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
                d = math.hypot(px - qx, py - qy)
                th = (t0 + (t1 - t0) * ((st + L * t) / max(tot, 1e-6))) / 2
                if d <= th and (best is None or d / th < best[0]):
                    best = (d / th, (px - qx) / th, (py - qy) / th)
            if best is None: return None
            return (best[1] * lt[0] + best[2] * lt[1]) * 0.9
        if kind == "p":
            pts = a[0]; inside = False; n = len(pts)
            for i in range(n):
                x0, y0 = pts[i]; x1, y1 = pts[(i + 1) % n]
                if (y0 > py) != (y1 > py) and px < (x1 - x0) * (py - y0) / (y1 - y0) + x0: inside = not inside
            if not inside: return None
            ys = [p[1] for p in pts]; xs = [p[0] for p in pts]
            return -((py - min(ys)) / max(1e-6, max(ys) - min(ys)) - 0.45) * 1.1 + ((px - min(xs)) / max(1e-6, max(xs) - min(xs)) - 0.5) * lt[0]
    def render(s):
        W, H = s.w, s.h
        lab = {}
        for i, shp in enumerate(s.sh):
            layer = shp[3]
            for y in range(H):
                for x in range(W):
                    t = s._cover(shp, x, y)
                    if t is None: continue
                    cur = lab.get((x, y))
                    if cur is None or (layer, i) >= (s.sh[cur[0]][3], cur[0]): lab[(x, y)] = (i, t)
        g = Grid(W, H)
        for (x, y), (i, t) in lab.items():
            shp = s.sh[i]; r = shp[2]
            tt = t + (0.05 if (x + y) % 2 else -0.05)
            name = "mid"
            if tt > 0.36: name = "light"
            elif tt < -0.40: name = "dark"
            if shp[4] and tt > 0.78: name = "hi"
            g.set(x, y, r[name])
        edge = {}
        for (x, y), (i, t) in lab.items():
            li = s.sh[i][3]; r = s.sh[i][2]
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = lab.get((x + dx, y + dy))
                if n is None:
                    edge[(x + dx, y + dy)] = r["line"]
                elif n[0] != i:
                    lj = s.sh[n[0]][3]
                    if lj > li: edge[(x, y)] = r["dark"] if lj - li < 0.5 else r["line"]
        for (x, y), c in edge.items():
            if (x, y) in lab and lab[(x, y)] is not None: g.set(x, y, c)
            else: g.set(x, y, c)
        for (x, y), (c, layer) in s.px.items(): g.set(x, y, c)
        return g

def _sp(key):
    for sp in SPECIES:
        if sp["key"] == key: return sp["_r"]
    raise KeyError(key)

def blossom5(P, cx, cy, r, ramp, layer, sq=0.85, rot=-90, center="#e8b43a", hi=True):
    for k in range(5):
        a = math.radians(rot + 72 * k)
        P.ell(cx + math.cos(a) * r * 0.52, cy + math.sin(a) * r * 0.52 * sq, r * 0.56, r * 0.50 * sq, ramp, layer + k * 0.01, hi=hi)
    P.ell(cx, cy, r * 0.28, r * 0.26 * sq, {"line": ramp["line"], "dark": hexc(center), "mid": hexc(center), "light": mix(hexc(center), (255, 255, 240), 0.5), "hi": hexc("#fff6c8")}, layer + 0.2)

def wild_salgu():
    P = Painter(32, 30, 1); R = _sp("01_salgu")["main"]; dk = ramp("#e08aa0", line="#6e2a3c", dark="#c0607c", light="#f4a9bb", hi="#ffd0da")
    P.cap([(31, 28), (22, 21), (13, 14), (2, 7)], 3.2, 1.6, WOOD, 0)
    P.cap([(20, 20), (24, 13), (28, 9)], 1.8, 1.0, WOOD, 0)
    blossom5(P, 9, 8, 9, R, 5, 0.9, -80); blossom5(P, 20, 14, 10, R, 6, 0.85, -100); blossom5(P, 25, 23, 8, R, 7, 0.85, -70)
    P.ell(14, 3.5, 2, 2.4, dk, 4); P.ell(4, 15, 1.8, 2.2, dk, 4); P.ell(28, 9, 1.8, 2.2, dk, 4)
    return P.render()

def wild_gaenari():
    P = Painter(36, 32, 2); R = _sp("02_gaenari")["main"]
    P.cap([(2, 30), (6, 18), (14, 10), (24, 9), (34, 15)], 3.0, 1.5, WOOD, 0)
    P.cap([(12, 11), (16, 4)], 1.6, 1.0, WOOD, 0); P.cap([(24, 9), (27, 3)], 1.5, 1.0, WOOD, 0)
    for (x, y, rot) in ((16, 4, 20), (27, 3, -25), (6, 13, 30), (31, 13, -60)):
        P.ell(x, y - 2, 1.6, 4.2, LEAF, 1, rot=rot)
    for (x, y, s) in ((5, 22, 1.0), (10, 13, 1.0), (19, 9, 1.05), (29, 12, 0.95), (15, 4, 0.8), (26, 4, 0.8)):
        for a in (-45, 45, 135, 225):
            ar = math.radians(a)
            P.ell(x + math.cos(ar) * 2.8 * s, y + math.sin(ar) * 2.8 * s, 1.5 * s, 3.6 * s, R, 6, rot=a + 90, hi=True)
        P.ell(x, y, 1.3, 1.3, {"line": R["line"], "dark": hexc("#e0901a"), "mid": hexc("#e0901a"), "light": hexc("#f3b02a"), "hi": hexc("#ffd060")}, 7)
    return P.render()

def wild_halmi():
    P = Painter(28, 38, 3); R = _sp("03_halmi")["main"]
    hair = ramp("#d8d2c4", line="#5a4a56", dark="#b0a8a4", light="#ece6dc", hi="#ffffff")
    stem = ramp("#8fb070", line="#3a5a2a", dark="#6a9a50", light="#b4cc9a", hi="#e8f0d8")
    for k, (x, a) in enumerate(((6, -70), (10, -100), (15, -60), (19, -110), (22, -75))):
        P.ell(x, 35, 1.6, 6.5, LEAF_L if k % 2 else LEAF, 1, rot=a + 90)
    P.cap([(12, 37), (12, 26), (11, 16), (13, 9), (18, 8), (21, 12)], 2.0, 1.7, stem, 2)
    for (x, y) in ((11, 30), (12, 22), (11, 15)): P.dot(x - 2, y, hair["hi"], 3); P.dot(x + 2, y + 1, hair["hi"], 3)
    P.ell(21, 17.5, 8.2, 9.6, hair, 4, rot=8)                         # 은빛 솜털 테두리
    P.ell(21, 17, 6.2, 8.0, R, 5, rot=8, hi=True)
    P.ell(21, 24, 4.2, 2.2, ramp("#e8c14a", line="#6a4a10", dark="#c89a28", light="#f4d870", hi="#fff0a0"), 6)
    for k in range(6): P.dot(15 + k * 2, 11 + abs(k - 2) * 1 + 9 + (k % 2), hair["hi"], 8)
    return P.render()

def wild_cheoljjuk():
    P = Painter(32, 28, 4); R = _sp("04_cheoljjuk")["main"]
    for (x, y, rot) in ((6, 22, 20), (16, 24, 0), (26, 21, -20), (4, 12, 60), (28, 11, -60), (16, 7, 0)):
        P.ell(x, y, 3.4, 6.0, LEAF if rot % 40 else LEAF_L, 1, rot=rot)
    P.cap([(16, 27), (16, 18)], 2.2, 2.0, STEM_G, 0)
    for (x, y, r) in ((9, 11, 11), (21, 10, 11), (15, 19, 10)):
        blossom5(P, x, y, r, R, 5 + (y / 100.0), 0.88, -75, center="#7a1830", hi=True)
        for k in range(5): P.dot(x - 2 + k, y - 1 + (k % 2) * 2, hexc("#8a1c34"), 9)
    return P.render()

def wild_neungso():
    P = Painter(30, 40, 5); R = _sp("05_neungso")["main"]
    deep = ramp("#d94a10", line="#6e1d08", dark="#b83a0e", light="#ff9a50", hi="#ffd09a")
    P.cap([(0, 3), (10, 5), (20, 4), (29, 8)], 2.6, 1.8, WOOD, 0)
    for (x, y, rot) in ((6, 7, 120), (15, 7, 60), (25, 9, 70), (9, 3, -30)):
        P.ell(x, y, 2.0, 4.0, LEAF if x % 2 else LEAF_L, 1, rot=rot)
    for (x, y, s) in ((10, 8, 1.0), (21, 10, 0.9)):
        P.cap([(x, 5), (x, y)], 1.2, 1.2, STEM_G, 2)
        P.poly([(x - 1.8 * s, y), (x + 1.8 * s, y), (x + 5.8 * s, y + 17 * s), (x - 5.8 * s, y + 17 * s)], R, 3, hi=True)
        P.ell(x, y + 17 * s, 6.6 * s, 2.6 * s, deep, 4)
        P.ell(x, y + 17.5 * s, 4.4 * s, 1.5 * s, {"line": deep["line"], "dark": hexc("#8a2a0a"), "mid": hexc("#a8340c"), "light": hexc("#c4421a"), "hi": hexc("#e06a2a")}, 5)
        P.ell(x, y, 2.3 * s, 1.6 * s, LEAF, 4)
        for k in (-1, 1): P.ell(x + k * 5.6 * s, y + 16.5 * s, 2.0 * s, 2.4 * s, R, 4, rot=k * 20, hi=True)
    return P.render()

def wild_geumnang():
    P = Painter(36, 38, 6); R = _sp("06_geumnang")["main"]; W_ = _sp("06_geumnang")["white"]
    stem = ramp("#8fb85a", line="#3a5a2a", dark="#6a9a46", light="#a9d070", hi="#c9e898")
    for (x, a, s) in ((5, -30, 1), (11, 10, 1.1), (17, 35, 0.9), (8, -50, 0.9)):
        for k in range(3):
            P.ell(x + k * 2.2 - 2, 35 - k * 0.8, 3.0 * s, 4.6 * s, LEAF_L if k % 2 else LEAF, 1 + k * 0.01, rot=a + k * 25 - 20)
    P.cap([(7, 36), (7, 22), (10, 11), (18, 6), (27, 9), (33, 17)], 2.4, 1.5, stem, 2)
    for (x, y) in ((11, 11), (17, 7), (23, 7), (28, 11), (31, 16)):
        P.cap([(x, y - 1), (x, y + 2)], 1.0, 1.0, stem, 2)
        P.ell(x - 1.6, y + 5, 3.0, 4.2, R, 5, rot=12, hi=True); P.ell(x + 1.6, y + 5, 3.0, 4.2, R, 5, rot=-12, hi=True)
        P.ell(x, y + 8.8, 1.7, 2.6, W_, 6)
    return P.render()

def wild_mulmang():
    P = Painter(30, 28, 7); R = _sp("07_mulmang")["main"]
    for (x, a) in ((5, -40), (9, -15), (15, 10), (21, 35), (24, 55), (12, -60)):
        P.ell(x, 25, 2.0, 6.4, LEAF if a % 20 else LEAF_L, 1, rot=a)
    P.cap([(15, 27), (15, 14)], 1.6, 1.4, STEM_G, 2); P.cap([(15, 18), (8, 11)], 1.2, 1.0, STEM_G, 2); P.cap([(15, 17), (23, 10)], 1.2, 1.0, STEM_G, 2)
    for (x, y, r) in ((15, 9, 9), (8, 9, 8), (23, 8, 8), (12, 15, 7), (19, 14, 7)):
        blossom5(P, x, y, r, R, 5 + y / 100.0, 0.9, -90, center="#ffe066")
    return P.render()

def wild_dalgaebi():
    P = Painter(34, 34, 8); R = _sp("08_dalgaebi")["main"]; Wh = _sp("08_dalgaebi")["white"]
    for (x, a, L) in ((7, -28, 15), (12, -14, 17), (24, 22, 15), (28, 34, 12), (17, 4, 14)):
        P.ell(x, 30 - L * 0.5, 2.6, L, LEAF if a % 3 else LEAF_L, 1, rot=a)
    for (x, y, s) in ((10, 12, 1.0), (24, 8, 1.0), (19, 20, 0.95)):
        P.ell(x - 4.4 * s, y - 1.5 * s, 4.7 * s, 4.4 * s, R, 5, rot=-20, hi=True)
        P.ell(x + 4.4 * s, y - 1.5 * s, 4.7 * s, 4.4 * s, R, 5.01, rot=20, hi=True)
        P.ell(x, y + 3.6 * s, 2.5 * s, 2.2 * s, Wh, 4.9)
        for k in (-1, 0, 1): P.dot(x + k * 2 * s, y + 0.5 * s - abs(k), hexc("#ffd23f"), 9)
        P.dot(x, y + 1, hexc("#ffb81c"), 9)
    return P.render()

def wild_yongdam():
    P = Painter(26, 40, 9); R = _sp("09_yongdam")["main"]; Pl = _sp("09_yongdam")["pleat"]
    P.cap([(13, 39), (13, 14)], 2.0, 1.8, STEM_G, 1)
    for (y, s) in ((34, 1.0), (27, 1.0), (20, 0.9)):
        P.ell(13 - 5.5 * s, y, 2.2 * s, 5.2 * s, LEAF, 1, rot=-62); P.ell(13 + 5.5 * s, y - 1, 2.2 * s, 5.2 * s, LEAF_L, 1, rot=62)
    for (x, y, s) in ((13, 9, 1.1), (6, 17, 0.8), (20, 16, 0.8)):
        P.ell(x, y + 2, 4.3 * s, 8.0 * s, R, 5, hi=True)
        for k in range(5):
            a = math.radians(-90 + (k - 2) * 28)
            P.ell(x + math.sin(a + math.pi / 2) * 0 + (k - 2) * 1.9 * s, y - 5.2 * s - (2 - abs(k - 2)) * 0.6 * s, 1.4 * s, 3.0 * s, Pl, 6, rot=(k - 2) * 18)
        P.cap([(x - 2 * s, y - 2), (x - 2 * s, y + 8 * s)], 1.1, 1.1, Pl, 6)
    return P.render()

def wild_baekmok():
    P = Painter(34, 40, 10); R = dict(_sp("10_baekmok")["main"]); R["line"] = hexc("#9a8e80"); R["dark"] = hexc("#dccfbd")
    bud = ramp("#b8b09a", line="#4e4636", dark="#8e8672", light="#d4ccb8", hi="#ece6d4")
    cream = ramp("#efe4c0", line="#9a8e80", dark="#d6c89a", light="#f7eed2", hi="#fff8e0")
    P.cap([(17, 39), (17, 32)], 3.0, 2.6, WOOD, 0)
    P.ell(17, 32, 4.4, 2.4, ramp("#8a6a44", line="#2a1810", dark="#5c3a22", light="#a98458", hi="#c9a46e"), 1)
    P.ell(29, 27, 2.6, 6.0, bud, 2, rot=-12)                          # 곁의 봉오리
    P.ell(12, 21, 5.8, 11.5, R, 3, rot=-9, hi=True)                   # 왼쪽 꽃잎
    P.ell(22, 21, 5.8, 11.5, R, 3.01, rot=9, hi=True)                 # 오른쪽 꽃잎
    P.ell(17, 19.5, 6.4, 12.8, R, 4, hi=True)                         # 앞 꽃잎
    P.ell(17.5, 7.5, 2.6, 4.2, R, 4.2, rot=6, hi=True)                # 끝의 뾰족한 봉우리
    P.ell(17, 30, 5.6, 2.4, cream, 5)                                 # 밑동 크림색 그늘
    return P.render()

def wild_heukjang():
    P = Painter(32, 38, 11); R = _sp("11_heukjang")["main"]
    P.cap([(16, 37), (16, 22)], 2.2, 2.0, ramp("#3a6a40", line="#102016", dark="#24482b", mid="#2f5a36", light="#4a8450", hi="#6aa66a"), 0)
    P.ell(7, 31, 3.2, 6.0, LEAF, 1, rot=-62); P.ell(25, 28, 3.2, 6.0, LEAF, 1, rot=62); P.ell(9, 22, 2.6, 5.0, LEAF_L, 1, rot=-70)
    for (x, y) in ((12, 33), (21, 31)): P.poly([(x, y), (x + 2, y + 3), (x + 1, y - 1)], ramp("#8a2a2a", line="#400a0a"), 2)
    P.ell(16, 13, 10.5, 9.5, R, 3, hi=True)                         # 겉 꽃잎 덩어리
    P.ell(12, 10, 6.0, 6.0, R, 4, rot=20, hi=True); P.ell(21, 10, 6.0, 6.0, R, 4, rot=-20, hi=True)
    P.ell(16, 15, 7.0, 5.0, R, 5, hi=True)
    P.ell(16, 8.5, 4.2, 3.6, R, 6, hi=True); P.ell(16, 8.5, 1.8, 1.6, ramp("#7a4a62", line="#09070a", dark="#2b262d", light="#9a6a82", hi="#c08aa2"), 7)
    return P.render()

def wild_clover():
    P = Painter(30, 30, 12); R = _sp("12_clover")["main"]
    vm = ramp("#d8f0b0", line="#3a6a30", dark="#9ccf78", mid="#cfeaa0", light="#e8f8c8", hi="#ffffff")
    P.cap([(15, 29), (15, 14)], 1.8, 1.6, STEM_G, 1)
    for (x, y, a) in ((7, 24, -20), (23, 24, 20), (15, 26, 0), (10, 18, -50), (21, 18, 50)):
        P.ell(x - 2.3, y, 3.6, 3.4, LEAF if a % 20 else LEAF_L, 2, rot=a - 12); P.ell(x + 2.3, y, 3.6, 3.4, LEAF if a % 20 else LEAF_L, 2.01, rot=a + 12)
        P.ell(x, y + 2.2, 3.0, 2.8, LEAF_L if a % 20 else LEAF, 2.02, rot=a)
        P.dot(x, y, vm["hi"], 8)
    P.ell(15, 9, 7.2, 7.0, R, 5, hi=True)
    for (dx, dy) in ((-3, -3), (1, -4), (4, -1), (-4, 1), (0, 0), (3, 4), (-2, 4), (5, 3), (-5, -1)):
        P.dot(15 + dx, 9 + dy, R["hi"], 9)
    return P.render()

def wild_branch(w, h, seed, hang=True):
    P = Painter(w, h, seed); rnd = rnd_(seed)
    pts = [(w - 1, 1), (w * 0.75, h * 0.18), (w * 0.5, h * 0.4), (w * 0.28, h * 0.58), (4, h * 0.78)]
    P.cap(pts, 12.0, 3.2, WOOD, 0)
    for (fx, a, L, t0) in ((0.85, 80, 20, 4.4), (0.72, 15, 24, 4.0), (0.58, 100, 26, 3.8), (0.46, 20, 22, 3.4), (0.34, 70, 22, 3.0), (0.2, 30, 16, 2.4)):
        i = min(len(pts) - 2, int((1 - fx) * (len(pts) - 1)))
        bx, by = pts[i]
        ar = math.radians(a)
        mx, my = bx + math.cos(ar) * L * 0.5, by + math.sin(ar) * L * 0.5 + (2 if hang else 0)
        P.cap([(bx, by), (mx, my), (bx + math.cos(ar) * L, by + math.sin(ar) * L + (4 if hang else 0))], t0, 1.0, WOOD, 0.1)
    return P.render()

def wild_vine(w=64, h=44, seed=21):
    P = Painter(w, h, seed)
    pts = [(0, 4), (w * 0.25, 8), (w * 0.55, 6), (w * 0.8, 10), (w - 1, 6)]
    P.cap(pts, 3.4, 2.4, WOOD, 0)
    P.cap([(w * 0.3, 8), (w * 0.28, 22), (w * 0.34, 34)], 1.6, 0.8, WOOD, 0.1)
    P.cap([(w * 0.72, 9), (w * 0.76, 20), (w * 0.7, 30)], 1.6, 0.8, WOOD, 0.1)
    rnd = rnd_(seed)
    for k in range(18):
        x = rnd.random() * w; y = 5 + rnd.random() * 8 + (0 if k % 3 else rnd.random() * 18)
        P.ell(x, y, 2.4, 4.6, LEAF if k % 2 else LEAF_L, 1, rot=rnd.random() * 180)
    return P.render()

def wild_bush(w, h, seed, base="g"):
    P = Painter(w, h, seed); rnd = rnd_(seed)
    cols = [LEAF, {"line": PAL["g0"], "dark": PAL["g2"], "mid": PAL["g3"], "light": PAL["g4"], "hi": PAL["g5"]}, LEAF_L]
    P.ell(w / 2, h - 3, w * 0.5, 4.0, {"line": PAL["g0"], "dark": PAL["g1"], "mid": PAL["g1"], "light": PAL["g2"], "hi": PAL["g2"]}, -1)
    for k in range(34):
        x = w * (0.12 + 0.76 * rnd.random()); y = h * (0.15 + 0.7 * rnd.random())
        P.ell(x, y, 4.0 + rnd.random() * 4, 3.2 + rnd.random() * 3.2, cols[k % 3], k * 0.01 + (y / h) * 0.2, hi=(k % 5 == 0))
    return P.render()

def wild_forest(W=192, H=60, seed=31):
    P = Painter(W, H, seed); rnd = rnd_(seed)
    cols = [{"line": PAL["g0"], "dark": PAL["g1"], "mid": PAL["g2"], "light": PAL["g3"], "hi": PAL["g4"]},
            {"line": PAL["g0"], "dark": PAL["g2"], "mid": PAL["g3"], "light": PAL["g4"], "hi": PAL["g5"]},
            {"line": PAL["g1"], "dark": PAL["g2"], "mid": PAL["g3"], "light": PAL["g5"], "hi": PAL["g6"]}]
    trees = []
    x = 0
    while x < W:
        trees.append((x + rnd.random() * 6, 20 + rnd.random() * 22, 9 + rnd.random() * 6)); x += 16 + rnd.random() * 14
    for ox in (-W, 0, W):
        for (tx, ty, r) in trees:
            P.cap([(tx + ox, H), (tx + ox, ty + r * 0.5)], 3.2, 2.4, WOOD, 0)
            col = cols[int(tx) % 3]
            for (dx, dy, rr) in ((0, 0, 1.0), (-0.9, 0.6, 0.8), (0.9, 0.6, 0.8), (0, -0.7, 0.75), (-0.5, -0.3, 0.7), (0.6, -0.4, 0.7)):
                P.ell(tx + ox + dx * r, ty + dy * r, r * rr * 1.05, r * rr, col, 2 + (ty / 100.0) + dy * 0.01, hi=True)
    return P.render()

def gen_wild():
    save(wild_salgu().image(), "wild/01_salgu.png"); save(wild_gaenari().image(), "wild/02_gaenari.png")
    save(wild_halmi().image(), "wild/03_halmi.png"); save(wild_cheoljjuk().image(), "wild/04_cheoljjuk.png")
    save(wild_neungso().image(), "wild/05_neungso.png"); save(wild_geumnang().image(), "wild/06_geumnang.png")
    save(wild_mulmang().image(), "wild/07_mulmang.png"); save(wild_dalgaebi().image(), "wild/08_dalgaebi.png")
    save(wild_yongdam().image(), "wild/09_yongdam.png"); save(wild_baekmok().image(), "wild/10_baekmok.png")
    save(wild_heukjang().image(), "wild/11_heukjang.png"); save(wild_clover().image(), "wild/12_clover.png")
    save(wild_branch(110, 66, 41).image(), "wild/branch_a.png"); save(wild_branch(96, 60, 42).image(), "wild/branch_b.png")
    save(wild_vine().image(), "wild/vine.png")
    save(wild_bush(60, 36, 51).image(), "wild/bush_a.png"); save(wild_bush(52, 32, 52).image(), "wild/bush_b.png")
    save(wild_forest().image(), "scene/forest.png")

def wild_sheet():
    names = ["wild/%s.png" % n for n in ("01_salgu", "02_gaenari", "03_halmi", "04_cheoljjuk", "05_neungso", "06_geumnang",
             "07_mulmang", "08_dalgaebi", "09_yongdam", "10_baekmok", "11_heukjang", "12_clover")]
    sheet = Image.new("RGBA", (6 * 44, 2 * 48 + 130), (120, 175, 105, 255))
    for i, n in enumerate(names):
        im = Image.open(os.path.join(ROOT, n)).convert("RGBA")
        sheet.alpha_composite(im, ((i % 6) * 44 + 4, (i // 6) * 48 + 4))
    y = 2 * 48 + 2
    for j, n in enumerate(("wild/branch_a.png", "wild/vine.png", "wild/bush_a.png")):
        im = Image.open(os.path.join(ROOT, n)).convert("RGBA")
        sheet.alpha_composite(im, (j * 88 + 2 if j < 2 else 200, y))
    fo = Image.open(os.path.join(ROOT, "scene/forest.png")).convert("RGBA")
    bg = Image.new("RGBA", fo.size, (150, 200, 235, 255)); bg.alpha_composite(fo)
    big = Image.new("RGBA", (max(sheet.width, bg.width), sheet.height + bg.height), (0, 0, 0, 255))
    big.alpha_composite(sheet, (0, 0)); big.alpha_composite(bg, (0, sheet.height))
    up(big, 4).save(os.path.join(CONCEPTS, "wild_sheet.png"))


if __name__ == "__main__":
    gen_flowers(); gen_pieces(); gen_pin(); gen_fx(); gen_board2(); gen_scene(); gen_garden(); gen_basket(); gen_ui()
    make_sheets()
    make_garden_mock()
    make_game_mock()
    files = asset_sheet()
    print("written %d, kept %d, total png %d" % (len(written), len(skipped), len(files)))
