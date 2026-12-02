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
            return (dx / m) * lt[0] + (dy / m) * lt[1] if False else -((dx / m) * -lt[0] * -1 * 0 + 0) + ((-dx / m) * (-lt[0]) * -1 * 0) + (dx * lt[0] + dy * lt[1]) / m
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
            tt = t + (0.12 if (x + y) % 2 else -0.12)
            name = "mid"
            if tt > 0.34: name = "light"
            elif tt < -0.38: name = "dark"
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
                    if lj > li: edge[(x, y)] = r["dark"] if lj - li < 5 else r["line"]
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
    hair = ramp("#c9c3b8", line="#5a4a56", dark="#a39aa0", light="#e9e4da", hi="#ffffff")
    for k, (x, a) in enumerate(((6, -70), (10, -100), (15, -60), (19, -110), (22, -75))):
        P.ell(x, 35, 1.5, 6.5, LEAF_L if k % 2 else LEAF, 1, rot=a + 90)
    P.cap([(13, 37), (13, 24), (13, 14), (16, 9), (19, 10)], 2.6, 2.2, hair, 2)
    P.ell(19.5, 17, 6.4, 8.0, R, 5, rot=10, hi=True)
    P.ell(19.5, 22, 7.4, 4.0, hair, 6)
    for k in range(5): P.dot(15 + k * 2, 25 + (k % 2), hair["hi"], 8)
    P.ell(14, 9, 2.4, 2.2, hair, 6)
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
    P = Painter(34, 40, 10); R = _sp("10_baekmok")["main"]
    bud = ramp("#b8b09a", line="#4e4636", dark="#8e8672", light="#d4ccb8", hi="#ece6d4")
    P.cap([(17, 39), (17, 31)], 3.0, 2.6, WOOD, 0)
    P.ell(17, 31, 4.2, 2.4, ramp("#8a6a44", line="#2a1810", dark="#5c3a22", light="#a98458", hi="#c9a46e"), 1)
    P.ell(28, 27, 3.0, 7.0, bud, 2, rot=-15)                       # 곁의 봉오리
    P.ell(10, 20, 7.0, 11.0, R, 3, rot=-10, hi=True)                # 왼쪽 꽃잎
    P.ell(24, 20, 7.0, 11.0, R, 3, rot=10, hi=True)                 # 오른쪽 꽃잎
    P.ell(17, 19, 7.4, 12.5, R, 4, rot=0, hi=True)                  # 앞 꽃잎
    P.ell(17, 10.5, 3.6, 4.0, R, 4.5, hi=True)                      # 끝의 뾰족한 봉우리
    P.poly([(14, 4), (17, 0), (20, 4), (18, 8), (16, 8)], R, 4.6, hi=True)
    P.ell(17, 29, 7.0, 3.4, ramp("#efe4c0", line="#6e6258", dark="#d6c89a", light="#f7eed2", hi="#fff8e0"), 5)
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
    P.cap(pts, 8.0, 2.4, WOOD, 0)
    for (fx, a, L, t0) in ((0.78, 70, 22, 3.6), (0.55, 100, 26, 3.2), (0.38, 60, 20, 2.8), (0.62, -20, 18, 2.6)):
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
