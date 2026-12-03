#!/usr/bin/env python3
# tools/gen_warehouse_art.py — 창고전(쇠스랑·호미·빗자루) 그래픽 생성기
#   python3 tools/gen_warehouse_art.py            → assets/warehouse/ 에 도트 PNG 와 manifest.json 을 다시 만듦
#   python3 tools/gen_warehouse_art.py --preview  → concepts/warehouse_preview/ 에 확대 시트와 목업(GIF) 도 만듦
# 모든 그림은 '도트 px' (게임이 PX 배로 키움). 팔레트는 tools/gen_assets.py 와 ui/button.png 에서 가져옴.
import os, sys, json, math, random
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "assets", "warehouse"))
PREV = os.path.normpath(os.path.join(HERE, "..", "concepts", "warehouse_preview"))
UI = os.path.normpath(os.path.join(HERE, "..", "assets", "ui"))

def hexc(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

# ---- 팔레트 (gen_assets.py PAL 과 같은 계열)
OUT = hexc("#1a1420")
W0, W1, W2, W3, W4, W5 = hexc("#2a1810"), hexc("#5c3a22"), hexc("#7e5432"), hexc("#a3713f"), hexc("#c9965a"), hexc("#e2b878")
K0, K1, K2, K3, K4 = hexc("#2b2f33"), hexc("#555c62"), hexc("#868d90"), hexc("#b4b9b4"), hexc("#dcdfd6")
G0, G1, G2 = (142, 94, 12, 255), (210, 154, 28, 255), (242, 197, 90, 255)     # 금빛 테두리 (ui/button.png)
S0, S1, S2, S3 = hexc("#7a5224"), hexc("#a97a38"), hexc("#d4aa54"), hexc("#f0d080")   # 짚
CLEAR = (0, 0, 0, 0)

def new(w, h): return Image.new("RGBA", (w, h), CLEAR)
def put(im, x, y, c):
    if 0 <= x < im.size[0] and 0 <= y < im.size[1]: im.putpixel((x, y), c)
def get(im, x, y):
    if 0 <= x < im.size[0] and 0 <= y < im.size[1]: return im.getpixel((x, y))
    return CLEAR
def rect(im, x, y, w, h, c):
    for j in range(h):
        for i in range(w): put(im, x + i, y + j, c)
def line(im, x0, y0, x1, y1, c, th=1):
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    err = dx + dy
    while True:
        for a in range(th):
            for b in range(th): put(im, x0 + a, y0 + b, c)
        if x0 == x1 and y0 == y1: break
        e2 = 2 * err
        if e2 >= dy: err += dy; x0 += sx
        if e2 <= dx: err += dx; y0 += sy
def poly(im, pts, c, shade=None):
    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
    for y in range(min(ys), max(ys) + 1):
        for x in range(min(xs), max(xs) + 1):
            if inside(pts, x + 0.5, y + 0.5):
                put(im, x, y, shade(x, y) if shade else c)
def inside(pts, px, py):
    n, ok, j = len(pts), False, len(pts) - 1
    for i in range(n):
        xi, yi = pts[i]; xj, yj = pts[j]
        if (yi > py) != (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi + 1e-9) + xi: ok = not ok
        j = i
    return ok
def outline(im, col, diag=True):
    w, h = im.size
    src = im.copy()
    for y in range(h):
        for x in range(w):
            if src.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)) + (((1, 1), (-1, -1), (1, -1), (-1, 1)) if diag else ()):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and src.getpixel((nx, ny))[3] > 0:
                        im.putpixel((x, y), col); break
    return im
def pad(im, n):
    o = new(im.size[0] + 2 * n, im.size[1] + 2 * n); o.alpha_composite(im, (n, n)); return o
def hflip(im): return im.transpose(Image.FLIP_LEFT_RIGHT)
def mul(c, t): return (int(c[0] * t), int(c[1] * t), int(c[2] * t), c[3])

written = []
def save(im, name):
    os.makedirs(ROOT, exist_ok=True)
    im.save(os.path.join(ROOT, name)); written.append((name, im.size))

# =================================================================
# 도구 아이콘 (24x32, 세로로 세운 모습. 위가 자루 끝, 아래가 날)
# =================================================================
def shaft(im, x, y0, y1, w=3):
    for y in range(y0, y1 + 1):
        for i in range(w):
            c = W3 if i == 0 else (W1 if i == w - 1 else W2)
            put(im, x + i, y, c)
        if (y // 5) % 2 == 0 and w >= 3: put(im, x + 1, y, W3)     # 나뭇결
    put(im, x, y0, W4)

def make_fork():
    im = new(24, 32)
    shaft(im, 10, 1, 17)
    rect(im, 9, 16, 5, 4, K2); rect(im, 9, 16, 5, 1, K3); rect(im, 9, 19, 5, 1, K1)    # 이음쇠
    rect(im, 4, 20, 15, 3, K2); rect(im, 4, 20, 15, 1, K3); rect(im, 4, 22, 15, 1, K1)   # 가로대
    for x0 in (4, 8, 12, 16):                                                              # 살 네 개
        for y in range(23, 29):
            put(im, x0, y, K3); put(im, x0 + 1, y, K2); put(im, x0 + 2, y, K1)
        for y in (29, 30):
            put(im, x0 + 1, y, K2)
    put(im, 11, 1, W4)
    return outline(pad(im, 0), OUT)

def make_hoe():
    im = new(24, 32)
    shaft(im, 15, 1, 12)
    rect(im, 14, 11, 5, 3, K2); rect(im, 14, 11, 5, 1, K3); rect(im, 14, 13, 5, 1, K1)      # 이음쇠
    line(im, 16, 14, 11, 19, K2, 2)                                                          # 꺾인 목
    line(im, 16, 14, 11, 19, K3, 1)
    def blade(x, y):                                                                          # 호미 날: 넓은 잎 모양, 끝은 뾰족하게
        base = K2
        if x - (y - 19) * 0.45 < 8: base = K3
        elif x - (y - 19) * 0.45 > 11.4: base = K1
        return base
    poly(im, [(6, 19), (15, 20), (13, 25), (4, 30), (3, 29), (4, 24)], K2, blade)
    line(im, 6, 20, 4, 27, K4)                                                                # 날 앞쪽의 빛
    return outline(im, OUT)

def make_broom():
    im = new(24, 32)
    shaft(im, 11, 0, 17, 2)
    # 묶음 (끈)
    rect(im, 8, 15, 8, 4, S1); rect(im, 8, 15, 8, 1, W1); rect(im, 8, 18, 8, 1, W1); rect(im, 8, 16, 8, 1, S3)
    for x in (9, 11, 13): put(im, x, 17, W2)
    # 솔: 아래로 갈수록 넓게 퍼지는 짚
    rnd = random.Random(7)
    for y in range(19, 31):
        t = (y - 19) / 11.0
        half = 4 + t * 7
        x0, x1 = int(round(12 - half)), int(round(12 + half)) - 1
        for x in range(x0, x1 + 1):
            if y >= 28 and rnd.random() < (y - 27) * 0.28: continue          # 삐죽한 끝
            k = (x + (y // 4)) % 4
            c = [S2, S1, S2, S3][k]
            if x >= x1 - 1: c = S0
            elif x <= x0 + 1: c = S3
            put(im, x, y, c)
    for x in range(5, 19, 3):
        for y in range(23, 28): put(im, x, y, S1 if x < 12 else S0)       # 짚 결
    return outline(im, OUT)

# =================================================================
# 기력(번개): 채움 / 빔 / 발광 / 작은 비용 표시
# =================================================================
BOLT = [(10, 0), (2, 12), (7, 12), (4, 21), (14, 8), (9, 8), (13, 0)]

def make_bolt(full):
    im = new(16, 22)
    def shade(x, y):
        if full:
            t = y / 21.0
            base = (255, int(238 - 52 * t), int(120 - 80 * t), 255)
            if x <= 6 - y * 0.12: base = (255, 246, 170, 255)         # 왼쪽 빛
            return base
        return (66, 52, 44, 255) if (x + y) % 5 else (56, 44, 38, 255)
    poly(im, BOLT, None, shade)
    if full:
        for (x, y) in ((8, 3), (7, 4), (6, 6)): put(im, x, y, (255, 255, 235, 255))   # 반짝
    else:
        line(im, 9, 1, 3, 11, (92, 74, 62, 255))
    return outline(im, G0 if full else W0, diag=True)

def make_glow():
    im = new(28, 34)
    cx, cy = 13.5, 16.5
    for y in range(34):
        for x in range(28):
            d = math.hypot((x - cx) / 13.5, (y - cy) / 16.5)
            if d < 1:
                a = int(255 * 0.9 * (1 - d) ** 1.3)
                if a > 6: put(im, x, y, (255, 226, 110, a))
    return im

def make_pip():
    im = new(7, 10)
    poly(im, [(4, 0), (1, 5), (3, 5), (2, 9), (6, 3), (4, 3), (5, 0)], (255, 214, 70, 255))
    return outline(im, G0)

# =================================================================
# "?" 버튼 아이콘 (ui/hamburger.png 와 같은 규칙: 흰 글자 + 아래·오른쪽 검은 그림자, 14x12)
# =================================================================
Q = ["..###.", ".#...#", "....#.", "...#..", "..#...", "..#...", "......", "..#..."]
def make_question():
    im = new(14, 12)
    ox, oy = 4, 1
    for y, row in enumerate(Q):
        for x, ch in enumerate(row):
            if ch == "#": put(im, ox + x + 1, oy + y + 1, (0, 0, 0, 255))
    for y, row in enumerate(Q):
        for x, ch in enumerate(row):
            if ch == "#": put(im, ox + x, oy + y, (255, 255, 255, 255))
    return im

# =================================================================
# 창고 (64x65): 지붕 + 문틀 + 안쪽 + 양쪽 문짝 6프레임(닫힘→활짝)
# =================================================================
WW, ROOF, DH = 64, 9, 56
CW, CH = WW, ROOF + DH
IX0, IY0, IW, IH = 4, ROOF + 5, 56, 46          # 문 안쪽(문짝이 덮는 영역)
LEAF_W = IW // 2

def make_frame_and_back():
    im = new(CW, CH)
    # 지붕: 붉은 갈색 기와 줄
    for y in range(ROOF):
        for x in range(CW):
            row = y // 3
            c = (143, 66, 52, 255) if (x + (row % 2) * 3) % 6 else (110, 46, 38, 255)
            if y % 3 == 0: c = (176, 92, 70, 255)
            put(im, x, y, c)
    rect(im, 0, ROOF - 1, CW, 1, W0)
    # 문틀
    rect(im, 0, ROOF, CW, DH, W1)
    rect(im, 0, ROOF, CW, 4, W2); rect(im, 0, ROOF, CW, 1, W3); rect(im, 0, ROOF + 3, CW, 1, W0)      # 윗들보
    rect(im, 0, ROOF, 4, DH, W2); rect(im, 0, ROOF, 1, DH, W3); rect(im, 3, ROOF, 1, DH, W0)           # 왼기둥
    rect(im, CW - 4, ROOF, 4, DH, W2); rect(im, CW - 1, ROOF, 1, DH, W0); rect(im, CW - 4, ROOF, 1, DH, W0)
    rect(im, 0, CH - 4, CW, 4, K1); rect(im, 0, CH - 4, CW, 1, K3); rect(im, 0, CH - 1, CW, 1, K0)    # 돌 문턱
    # 안쪽: 어둠 + 따뜻한 빛
    cx, cy = IX0 + IW / 2, IY0 + IH * 0.78
    for y in range(IY0, IY0 + IH):
        for x in range(IX0, IX0 + IW):
            d = math.hypot((x - cx) / (IW * 0.6), (y - cy) / (IH * 0.8))
            t = max(0.0, 1 - d)
            base = (34, 22, 16)
            warm = (255, 214, 124)
            c = tuple(int(base[i] + (warm[i] - base[i]) * t * 0.55) for i in range(3)) + (255,)
            put(im, x, y, c)
    # 선반과 자루·단지 실루엣
    for sy in (IY0 + 14, IY0 + 30):
        rect(im, IX0, sy, IW, 2, (70, 44, 26, 255)); rect(im, IX0, sy, IW, 1, (104, 68, 38, 255))
    for (x, y, w, h, c) in ((IX0 + 3, IY0 + 5, 6, 9, (96, 66, 38, 255)), (IX0 + 12, IY0 + 7, 5, 7, (110, 84, 50, 255)),
                            (IX0 + 40, IY0 + 4, 7, 10, (92, 62, 36, 255)), (IX0 + 49, IY0 + 8, 4, 6, (118, 90, 54, 255)),
                            (IX0 + 5, IY0 + 21, 8, 9, (118, 88, 50, 255)), (IX0 + 44, IY0 + 22, 6, 8, (96, 66, 38, 255)),
                            (IX0 + 22, IY0 + 36, 12, 10, (122, 92, 54, 255)), (IX0 + 8, IY0 + 38, 7, 8, (96, 66, 38, 255))):
        rect(im, x, y, w, h, c); rect(im, x, y, w, 1, mul(c, 1.25))
    return im

def make_leaf():
    """왼쪽 문짝 한 장 (28x46). 닫힌 상태의 모습."""
    im = new(LEAF_W, IH)
    for x in range(LEAF_W):
        plank = (x // 4) % 2
        for y in range(IH):
            c = W3 if plank else W2
            if x % 4 == 0: c = W1
            put(im, x, y, c)
    for (y0) in (5, 33):                          # 가로 보강목
        rect(im, 0, y0, LEAF_W, 4, W1); rect(im, 0, y0, LEAF_W, 1, W2); rect(im, 0, y0 + 3, LEAF_W, 1, W0)
    line(im, 2, 33, LEAF_W - 4, 8, W1, 2)         # 사선 버팀대
    line(im, 2, 34, LEAF_W - 4, 9, W0)
    for y in (6, 34):                              # 경첩
        rect(im, 0, y, 8, 2, K1); rect(im, 0, y, 8, 1, K3); put(im, 7, y, K0)
    # 손잡이 고리 (금)
    for (x, y) in ((LEAF_W - 6, 22), (LEAF_W - 5, 21), (LEAF_W - 4, 22), (LEAF_W - 5, 23)): put(im, x, y, G2)
    put(im, LEAF_W - 5, 22, G0)
    rect(im, 0, 0, LEAF_W, 1, W0); rect(im, 0, IH - 1, LEAF_W, 1, W0); rect(im, 0, 0, 1, IH, W0)      # 바깥 테두리
    rect(im, LEAF_W - 1, 0, 1, IH, W0)
    return im

OPEN_W = [28, 23, 17, 12, 8, 5]            # 프레임별 보이는 폭 (0 = 닫힘 … 5 = 활짝)
FREE_H = [1.0, 0.97, 0.9, 0.82, 0.74, 0.68]  # 열릴수록 안쪽 끝이 작아짐(문이 안으로 열림)

def leaf_frame(leaf, k):
    w, f = OPEN_W[k], FREE_H[k]
    out = new(LEAF_W, IH)
    shade = 1.0 - 0.30 * (k / 5.0)
    for x in range(w):
        u = min(LEAF_W - 1, int(x * LEAF_W / w))
        s = 1.0 - (1.0 - f) * (x / max(1, w - 1))
        hh = IH * s
        top = (IH - hh) / 2.0
        for y in range(IH):
            if top <= y < top + hh:
                v = int((y - top) / hh * IH)
                c = leaf.getpixel((u, min(IH - 1, v)))
                if c[3]: out.putpixel((x, y), mul(c, shade))
    return out

def compose(back, leaf_l, leaf_r):
    im = back.copy()
    im.alpha_composite(leaf_l, (IX0, IY0))
    im.alpha_composite(leaf_r, (IX0 + IW - LEAF_W, IY0))
    return im

# =================================================================
def build():
    save(make_fork(), "tool_fork.png")
    save(make_hoe(), "tool_hoe.png")
    save(make_broom(), "tool_broom.png")
    save(make_bolt(True), "energy_full.png")
    save(make_bolt(False), "energy_empty.png")
    save(make_glow(), "energy_glow.png")
    save(make_pip(), "cost_pip.png")
    save(make_question(), "question.png")
    back = make_frame_and_back()
    save(back, "door_back.png")
    leaf = make_leaf()
    frames = []
    for k in range(6):
        ll = leaf_frame(leaf, k)
        lr = hflip(ll)
        save(ll, "door_leaf_l_%d.png" % k)
        save(lr, "door_leaf_r_%d.png" % k)
        full = compose(back, ll, lr)
        save(full, "door_%d.png" % k)
        frames.append(full)
    manifest = {
        "note": "모든 크기는 도트 px. 문짝 그림은 door_back.png 위의 (leafLX, leafY) / (leafRX, leafY) 에 겹침. 닫힘=0 … 활짝=5",
        "tools": {"fork": "tool_fork.png", "hoe": "tool_hoe.png", "broom": "tool_broom.png"},
        "energy": {"full": "energy_full.png", "empty": "energy_empty.png", "glow": "energy_glow.png", "pip": "cost_pip.png"},
        "question": "question.png",
        "door": {"size": [CW, CH], "back": "door_back.png", "frames": 6, "leafLX": IX0, "leafRX": IX0 + IW - LEAF_W, "leafY": IY0,
                 "composed": ["door_%d.png" % k for k in range(6)]},
        "sizes": {n: list(s) for n, s in written},
    }
    with open(os.path.join(ROOT, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    return frames

def sheet(scale=8):
    """확대 시트: 아이콘/기력/문 프레임을 한 장에"""
    names = ["tool_fork.png", "tool_hoe.png", "tool_broom.png", "energy_full.png", "energy_empty.png", "energy_glow.png", "cost_pip.png", "question.png"]
    ims = [Image.open(os.path.join(ROOT, n)) for n in names]
    doors = [Image.open(os.path.join(ROOT, "door_%d.png" % k)) for k in range(6)]
    gap = 3
    row1w = sum(i.size[0] for i in ims) + gap * (len(ims) + 1)
    row2w = sum(i.size[0] for i in doors) + gap * (len(doors) + 1)
    W = max(row1w, row2w)
    H = max(i.size[1] for i in ims) + max(d.size[1] for d in doors) + gap * 3
    bg = Image.new("RGBA", (W, H), (120, 170, 120, 255))
    x = gap
    for n, i in zip(names, ims):
        bg.alpha_composite(i, (x, gap)); x += i.size[0] + gap
    x = gap
    y2 = max(i.size[1] for i in ims) + gap * 2
    for d in doors:
        bg.alpha_composite(d, (x, y2)); x += d.size[0] + gap
    return bg.resize((W * scale, H * scale), Image.NEAREST)

if __name__ == "__main__":
    frames = build()
    print("assets/warehouse/ 에 %d 개 저장" % len(written))
    if "--preview" in sys.argv:
        os.makedirs(PREV, exist_ok=True)
        sheet().save(os.path.join(PREV, "sheet.png"))
        print("미리보기:", PREV)
