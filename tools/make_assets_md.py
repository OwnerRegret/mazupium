#!/usr/bin/env python3
# assets/ASSETS.md 다시 만들기:  python tools/make_assets_md.py
import os, re
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", "assets"))
DESC = [
 (r"flowers/[^/]+/bloom\.png", "활짝 핀 꽃 (32x32). 화단·꽃 피우기 마지막 단계·타이틀", "그대로", "garden, renderer drawBloom, title"),
 (r"flowers/[^/]+/grow_0\.png", "꽃 피우기 1단계: 꽃받침에 싸인 봉오리", "그대로", "renderer drawBloom"),
 (r"flowers/[^/]+/grow_1\.png", "꽃 피우기 2단계: 반쯤 벌어진 봉오리", "그대로", "renderer drawBloom"),
 (r"flowers/[^/]+/grow_2\.png", "꽃 피우기 3단계", "그대로", "renderer drawBloom"),
 (r"flowers/[^/]+/small\.png", "작은 꽃 24x24: 꽃 선택 화면의 꽃(들판·바구니 속·집은 꽃)", "그대로", "garden"),
 (r"wild/\d\d_[a-z]+\.png", "들판/나무에 자라는 꽃 한 송이(옆·비스듬한 모습). 꽃 선택 화면에서 집을 수 있는 것", "그대로", "garden"),
 (r"wild/branch_[ab]\.png", "나뭇가지 (백목련·살구꽃이 달리는 곳)", "그대로", "garden"),
 (r"wild/vine\.png", "능소화 덩굴", "그대로", "garden"),
 (r"wild/bush_[ab]\.png", "덤불 (개나리·철쭉·흑장미 뒤)", "그대로", "garden"),
 (r"scene/forest\.png", "중간 숲 (가로 반복). 게임·타이틀·꽃 선택 배경", "그대로", "scene"),
 (r"flowers/[^/]+/icon\.png", "작은 꽃 아이콘 (되짚기·돌아보기 턴 목록)", "그대로", "ui, review"),
 (r"flowers/[^/]+/petal_\d\.png", "꽃잎 조각 (꽃 필 때, 승리 때 흩날림, 타이틀)", "그대로", "renderer, title"),
 (r"pieces/[^/]+/fill\.png", "말 부채꼴(60°) 몸통. 꼭짓점 = 왼쪽 가운데. 3장 겹쳐 륄로 삼각형", "꽃 색을 곱함 (흰색으로 그릴 것)", "renderer drawPieceRaw"),
 (r"pieces/[^/]+/shade\.png", "말 부채꼴 음영/무늬 (반투명 흰색 = 밝게, 반투명 검정 = 어둡게)", "그대로 덮음", "renderer drawPieceRaw"),
 (r"pieces/[^/]+/line\.png", "말 부채꼴 바깥 호 테두리 (곧은 변엔 선 없음)", "테두리색을 곱함", "renderer drawPieceRaw"),
 (r"pin/head\.png", "핀 머리 (회색조)", "꽃 색을 곱함", "renderer drawPin"),
 (r"pin/head_line\.png", "핀 머리 테두리", "테두리색을 곱함", "renderer drawPin"),
 (r"pin/shine\.png", "핀 머리 반짝임", "그대로", "renderer drawPin"),
 (r"pin/needle\.png", "핀 바늘. 맨 아래 가운데 픽셀 = 바늘 끝 = 보드에 박히는 점", "그대로", "renderer drawPin"),
 (r"pin/shadow\.png", "핀 그림자 (바늘 끝 아래)", "그대로", "renderer drawPin"),
 (r"pin/hole\.png", "핀이 박힌 자리", "그대로", "renderer drawPin"),
 (r"fx/sparkle_\d\.png", "반짝이 프레임 0→3", "그대로", "renderer"),
 (r"fx/dust_\d\.png", "흙먼지 프레임 0→2", "그대로", "renderer, garden"),
 (r"fx/ring\.png", "원형 파동 (예비)", "그대로", "-"),
 (r"board/board\.png", "★ 보드 한 장: 잔디(바탕 → 그림자 덩어리 → 잎 무늬) + 가장자리 + 아래 흙. 가운데 픽셀 = 보드 중심", "그대로", "renderer drawBoardOnly"),
 (r"board/lines\.png", "원판 37개 원 선 레이어 (board.png 와 같은 크기·위치)", "그대로", "renderer drawBoardOnly"),
 (r"board/decor\.png", "보드 위 작은 꽃·조약돌 레이어 (같은 크기·위치)", "그대로", "renderer drawBoardOnly"),
 (r"board/light\.png", "빛줄기 도트 결. scene.lua Scene.light 가 한 줄씩 사선으로 이어 붙여 긴 빛줄기로 씀", "그대로 (config board.lightAlpha)", "renderer drawBoardOnly"),
 (r"board/sprout_\d_[ab]\.png", "보드 위 흔들리는 새싹 (_a/_b 번갈아)", "그대로", "renderer drawBoardOnly"),
 (r"board/tuft_\d_[ab]\.png", "잔디 덤불 (_a/_b 번갈아)", "그대로", "garden"),
 (r"board/lock\.png", "직전 턴에 돌린 원판 '잠김' 표시", "흰색 그대로 / 호버하면 붉은색을 곱함", "renderer drawDiscIndicators"),
 (r"scene/sky\.png", "하늘 그라디언트 (지평선까지 세로로 늘림)", "그대로", "scene.lua"),
 (r"scene/cloud_big\.png", "큰 뭉게구름", "그대로", "scene.lua, garden"),
 (r"scene/cloud_\d\.png", "작은 구름", "그대로", "scene.lua, garden"),
 (r"scene/treeline\.png", "먼 숲 (가로 반복)", "그대로", "scene.lua"),
 (r"scene/meadow\.png", "들판 (가로 반복, 지평선부터 아래로)", "그대로", "scene.lua"),
 (r"scene/flowerbed_[ab]\.png", "화면 아래 꽃밭 (가로 반복, _a/_b 흔들림)", "그대로", "scene.lua"),
 (r"scene/pollen\.png", "떠다니는 꽃가루", "그대로", "scene.lua"),
 (r"garden/sky\.png", "(예전 하늘, 지금은 scene/sky.png 사용)", "-", "-"),
 (r"garden/cloud_\d\.png", "(예전 구름)", "-", "-"),
 (r"garden/hills\.png", "화단 화면 먼 언덕", "그대로", "garden"),
 (r"garden/planter_[lmr]\.png", "나무 화단 앞판 l/m(반복)/r", "그대로", "garden"),
 (r"garden/planter_soil\.png", "화단 위 흙", "그대로", "garden"),
 (r"garden/hole\.png", "꽃 뽑은 자리 / 심을 자리", "그대로", "garden"),
 (r"garden/stem\.png", "꽃 줄기 (세로 반복)", "그대로", "garden, title"),
 (r"garden/leaf_[lr]\.png", "줄기 잎", "그대로", "garden"),
 (r"garden/roots\.png", "끌고 있는 꽃의 뿌리", "그대로", "garden"),
 (r"garden/soil\.png", "밭 흙 (이랑)", "그대로", "garden"),
 (r"garden/soil_top\.png", "밭 윗가장자리 풀", "그대로", "garden"),
 (r"garden/sign\.png", "PLAYER 1/2 팻말", "그대로", "garden"),
 (r"garden/tag\.png", "화단 이름표", "그대로", "garden"),
 (r"garden/stake\.png", "밭 가운데 말뚝", "그대로", "garden"),
 (r"garden/butterfly_\d\.png", "나비 날갯짓 프레임", "꽃 색을 곱함", "garden"),
 (r"garden/watering_can\.png", "장식: 물뿌리개", "그대로", "garden"),
 (r"garden/trowel\.png", "장식: 모종삽", "그대로", "garden"),
 (r"garden/pebble\.png", "장식: 조약돌", "그대로", "garden"),
 (r"ui/button.*\.png", "버튼 9-slice (모서리 4)", "그대로", "widgets"),
 (r"ui/panel\.png", "어두운 패널 9-slice (모서리 6)", "그대로", "widgets"),
 (r"ui/panel_paper\.png", "종이 패널 9-slice (모서리 6)", "그대로", "(예비)"),
 (r"ui/hamburger\.png", "메뉴 아이콘", "그대로", "widgets"),
]
rows = []
for dp, dirs, fs in os.walk(ROOT):
    dirs[:] = [d for d in dirs if not d.startswith("_")]
    for f in fs:
        if f.endswith(".png"): rows.append(os.path.relpath(os.path.join(dp, f), ROOT).replace("\\", "/"))
rows.sort()
groups = {}
for r in rows:
    d, t, u = "기타", "그대로", ""
    for pat, desc, tint, use in DESC:
        if re.fullmatch(pat, r): d, t, u = desc, tint, use; break
    groups.setdefault(r.split("/")[0], []).append((r, Image.open(os.path.join(ROOT, r)).size, d, t, u))
names = {"board": "보드(정원)", "scene": "배경 장면", "flowers": "꽃", "fx": "효과", "garden": "꽃 선택 화면(화단)",
         "pieces": "말", "pin": "핀", "ui": "UI"}
out = ["# 에셋 목록 (assets/)", "",
"모든 그림은 도트 PNG 입니다. 고친 뒤 게임에서 F5 를 누르면 다시 읽습니다.", "",
"- 크기는 '도트 px'. 게임은 창 크기에 맞춰 정수배로 확대합니다. 보드 화면 배율은 원판 반지름(config board.discR=26) 기준, 화단·타이틀은 300x200 도트 기준.",
"- '곱함' 표시 그림은 코드가 색을 곱합니다 → 흰색/회색으로만 그리세요 (흰색 = 꽃 색 그대로).",
"- 보드 레이어(board, lines, decor)는 같은 크기이고 가운데 픽셀이 보드 중심입니다. discR 를 바꾸면 tools/gen_assets.py 의 DISC_R 도 바꾸고 `--force board/` 로 다시 만드세요.",
"- 말 부채꼴(pieces/*/fill·shade·line)은 세 파일 크기가 같아야 하고 꼭짓점이 왼쪽 가운데. 폭-1 = 말 한 변.",
"- 9-slice 모서리: 버튼 4, 패널 6 도트.",
"- 생성기: `python tools/gen_assets.py` (없는 파일만 만듦 → 직접 고친 PNG 보존). 이 문서: `python tools/make_assets_md.py`",
"- `assets/_old/` 는 예전 보드 그림 (지금은 안 씀).", ""]
order = ["board", "scene", "pieces", "pin", "flowers", "fx", "garden", "ui"]
for g in order:
    if g not in groups: continue
    out += ["## " + names.get(g, g) + " (" + g + "/)", ""]
    if g == "flowers":
        keys = sorted(set(r[0].split("/")[1] for r in groups[g]))
        out += ["꽃마다 같은 8장. 꽃 폴더: " + ", ".join("`" + k + "`" for k in keys), ""]
        out += ["| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |", "| :--- | :--- | :--- | :--- | :--- |"]
        seen = set()
        for r, sz, d, t, u in groups[g]:
            nm = r.split("/")[-1]
            if nm in seen: continue
            seen.add(nm); out.append("| `<꽃>/%s` | %dx%d | %s | %s | %s |" % (nm, sz[0], sz[1], d, t, u))
        out.append(""); continue
    out += ["| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |", "| :--- | :--- | :--- | :--- | :--- |"]
    for r, sz, d, t, u in groups[g]:
        out.append("| `%s` | %dx%d | %s | %s | %s |" % (r, sz[0], sz[1], d, t, u))
    out.append("")
open(os.path.join(ROOT, "ASSETS.md"), "w", encoding="utf-8").write("\n".join(out) + "\n")
print(len(rows), "files")
