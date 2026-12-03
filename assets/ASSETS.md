# 에셋 목록 (assets/)

모든 그림은 도트 PNG 입니다. 고친 뒤 게임에서 F5 를 누르면 다시 읽습니다.

- 크기는 '도트 px'. 게임은 창 크기에 맞춰 정수배로 확대합니다. 보드 화면 배율은 원판 반지름(config board.discR=26) 기준, 화단·타이틀은 300x200 도트 기준.
- '곱함' 표시 그림은 코드가 색을 곱합니다 → 흰색/회색으로만 그리세요 (흰색 = 꽃 색 그대로).
- 보드 레이어(board, lines, decor)는 같은 크기이고 가운데 픽셀이 보드 중심입니다. discR 를 바꾸면 tools/gen_assets.py 의 DISC_R 도 바꾸고 `--force board/` 로 다시 만드세요.
- 말 부채꼴(pieces/*/fill·shade·line)은 세 파일 크기가 같아야 하고 꼭짓점이 왼쪽 가운데. 폭-1 = 말 한 변.
- 9-slice 모서리: 버튼 4, 패널 6 도트.
- 생성기: `python tools/gen_assets.py` (없는 파일만 만듦 → 직접 고친 PNG 보존). 이 문서: `python tools/make_assets_md.py`
- `assets/_old/` 는 예전 보드 그림 (지금은 안 씀).

## 보드(정원) (board/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `board/board.png` | 109x117 | ★ 보드 한 장: 잔디(바탕 → 그림자 덩어리 → 잎 무늬) + 가장자리 + 아래 흙. 가운데 픽셀 = 보드 중심 | 그대로 | renderer drawBoardOnly |
| `board/decor.png` | 109x117 | 보드 위 작은 꽃·조약돌 레이어 (같은 크기·위치) | 그대로 | renderer drawBoardOnly |
| `board/light.png` | 64x100 | 빛줄기 도트 결. scene.lua Scene.light 가 한 줄씩 사선으로 이어 붙여 긴 빛줄기로 씀 | 그대로 (config board.lightAlpha) | renderer drawBoardOnly |
| `board/lines.png` | 109x117 | 원판 37개 원 선 레이어 (board.png 와 같은 크기·위치) | 그대로 | renderer drawBoardOnly |
| `board/lock.png` | 7x9 | 직전 턴에 돌린 원판 '잠김' 표시 | 흰색 그대로 / 호버하면 붉은색을 곱함 | renderer drawDiscIndicators |
| `board/sprout_0_a.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |
| `board/sprout_0_b.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |
| `board/sprout_1_a.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |
| `board/sprout_1_b.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |
| `board/sprout_2_a.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |
| `board/sprout_2_b.png` | 7x6 | 보드 위 흔들리는 새싹 (_a/_b 번갈아) | 그대로 | renderer drawBoardOnly |

## 배경 장면 (scene/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `scene/cloud_0.png` | 44x27 | 작은 구름 | 그대로 | scene.lua, garden |
| `scene/cloud_1.png` | 30x13 | 작은 구름 | 그대로 | scene.lua, garden |
| `scene/cloud_big.png` | 112x78 | 큰 뭉게구름 | 그대로 | scene.lua, garden |
| `scene/flowerbed_a.png` | 80x26 | 화면 아래 꽃밭 (가로 반복, _a/_b 흔들림) | 그대로 | scene.lua |
| `scene/flowerbed_b.png` | 80x26 | 화면 아래 꽃밭 (가로 반복, _a/_b 흔들림) | 그대로 | scene.lua |
| `scene/meadow.png` | 80x96 | 들판 (가로 반복, 지평선부터 아래로) | 그대로 | scene.lua |
| `scene/pollen.png` | 3x3 | 떠다니는 꽃가루 | 그대로 | scene.lua |
| `scene/sky.png` | 4x110 | 하늘 그라디언트 (지평선까지 세로로 늘림) | 그대로 | scene.lua |
| `scene/treeline.png` | 80x22 | 먼 숲 (가로 반복) | 그대로 | scene.lua |

## 말 (pieces/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `pieces/petal/fill.png` | 19x21 | 말 부채꼴(60°) 몸통. 꼭짓점 = 왼쪽 가운데. 3장 겹쳐 륄로 삼각형 | 꽃 색을 곱함 (흰색으로 그릴 것) | renderer drawPieceRaw |
| `pieces/petal/line.png` | 19x21 | 말 부채꼴 바깥 호 테두리 (곧은 변엔 선 없음) | 테두리색을 곱함 | renderer drawPieceRaw |
| `pieces/petal/shade.png` | 19x21 | 말 부채꼴 음영/무늬 (반투명 흰색 = 밝게, 반투명 검정 = 어둡게) | 그대로 덮음 | renderer drawPieceRaw |
| `pieces/plain/fill.png` | 19x21 | 말 부채꼴(60°) 몸통. 꼭짓점 = 왼쪽 가운데. 3장 겹쳐 륄로 삼각형 | 꽃 색을 곱함 (흰색으로 그릴 것) | renderer drawPieceRaw |
| `pieces/plain/line.png` | 19x21 | 말 부채꼴 바깥 호 테두리 (곧은 변엔 선 없음) | 테두리색을 곱함 | renderer drawPieceRaw |
| `pieces/plain/shade.png` | 19x21 | 말 부채꼴 음영/무늬 (반투명 흰색 = 밝게, 반투명 검정 = 어둡게) | 그대로 덮음 | renderer drawPieceRaw |
| `pieces/seed/fill.png` | 19x21 | 말 부채꼴(60°) 몸통. 꼭짓점 = 왼쪽 가운데. 3장 겹쳐 륄로 삼각형 | 꽃 색을 곱함 (흰색으로 그릴 것) | renderer drawPieceRaw |
| `pieces/seed/line.png` | 19x21 | 말 부채꼴 바깥 호 테두리 (곧은 변엔 선 없음) | 테두리색을 곱함 | renderer drawPieceRaw |
| `pieces/seed/shade.png` | 19x21 | 말 부채꼴 음영/무늬 (반투명 흰색 = 밝게, 반투명 검정 = 어둡게) | 그대로 덮음 | renderer drawPieceRaw |
| `pieces/stone/fill.png` | 19x21 | 말 부채꼴(60°) 몸통. 꼭짓점 = 왼쪽 가운데. 3장 겹쳐 륄로 삼각형 | 꽃 색을 곱함 (흰색으로 그릴 것) | renderer drawPieceRaw |
| `pieces/stone/line.png` | 19x21 | 말 부채꼴 바깥 호 테두리 (곧은 변엔 선 없음) | 테두리색을 곱함 | renderer drawPieceRaw |
| `pieces/stone/shade.png` | 19x21 | 말 부채꼴 음영/무늬 (반투명 흰색 = 밝게, 반투명 검정 = 어둡게) | 그대로 덮음 | renderer drawPieceRaw |

## 핀 (pin/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `pin/head.png` | 11x11 | 핀 머리 (회색조) | 꽃 색을 곱함 | renderer drawPin |
| `pin/head_line.png` | 11x11 | 핀 머리 테두리 | 테두리색을 곱함 | renderer drawPin |
| `pin/hole.png` | 5x3 | 핀이 박힌 자리 | 그대로 | renderer drawPin |
| `pin/needle.png` | 3x10 | 핀 바늘. 맨 아래 가운데 픽셀 = 바늘 끝 = 보드에 박히는 점 | 그대로 | renderer drawPin |
| `pin/shadow.png` | 9x3 | 핀 그림자 (바늘 끝 아래) | 그대로 | renderer drawPin |
| `pin/shine.png` | 11x11 | 핀 머리 반짝임 | 그대로 | renderer drawPin |

## 꽃 (flowers/)

꽃마다 같은 8장. 꽃 폴더: `01_salgu`, `02_gaenari`, `03_halmi`, `04_cheoljjuk`, `05_neungso`, `06_geumnang`, `07_mulmang`, `08_dalgaebi`, `09_yongdam`, `10_baekmok`, `11_heukjang`, `12_clover`

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `<꽃>/bloom.png` | 32x32 | 활짝 핀 꽃 (32x32). 화단·꽃 피우기 마지막 단계·타이틀 | 그대로 | garden, renderer drawBloom, title |
| `<꽃>/grow_0.png` | 32x32 | 꽃 피우기 1단계: 꽃받침에 싸인 봉오리 | 그대로 | renderer drawBloom |
| `<꽃>/grow_1.png` | 32x32 | 꽃 피우기 2단계: 반쯤 벌어진 봉오리 | 그대로 | renderer drawBloom |
| `<꽃>/grow_2.png` | 32x32 | 꽃 피우기 3단계 | 그대로 | renderer drawBloom |
| `<꽃>/icon.png` | 16x16 | 작은 꽃 아이콘 (되짚기·돌아보기 턴 목록) | 그대로 | ui, review |
| `<꽃>/petal_0.png` | 4x3 | 꽃잎 조각 (꽃 필 때, 승리 때 흩날림, 타이틀) | 그대로 | renderer, title |
| `<꽃>/petal_1.png` | 3x3 | 꽃잎 조각 (꽃 필 때, 승리 때 흩날림, 타이틀) | 그대로 | renderer, title |
| `<꽃>/petal_2.png` | 3x3 | 꽃잎 조각 (꽃 필 때, 승리 때 흩날림, 타이틀) | 그대로 | renderer, title |

## 효과 (fx/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `fx/dust_0.png` | 10x7 | 흙먼지 프레임 0→2 | 그대로 | renderer, garden |
| `fx/dust_1.png` | 10x7 | 흙먼지 프레임 0→2 | 그대로 | renderer, garden |
| `fx/dust_2.png` | 10x7 | 흙먼지 프레임 0→2 | 그대로 | renderer, garden |
| `fx/sparkle_0.png` | 7x7 | 반짝이 프레임 0→3 | 그대로 | renderer |
| `fx/sparkle_1.png` | 7x7 | 반짝이 프레임 0→3 | 그대로 | renderer |
| `fx/sparkle_2.png` | 7x7 | 반짝이 프레임 0→3 | 그대로 | renderer |
| `fx/sparkle_3.png` | 7x7 | 반짝이 프레임 0→3 | 그대로 | renderer |

## 꽃 선택 화면(화단) (garden/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `garden/basket_back.png` | 44x41 | 기타 | 그대로 |  |
| `garden/basket_front.png` | 44x40 | 기타 | 그대로 |  |
| `garden/butterfly_0.png` | 9x7 | 나비 날갯짓 프레임 | 꽃 색을 곱함 | garden |
| `garden/butterfly_1.png` | 9x7 | 나비 날갯짓 프레임 | 꽃 색을 곱함 | garden |
| `garden/hole.png` | 12x5 | 꽃 뽑은 자리 / 심을 자리 | 그대로 | garden |
| `garden/leaf_l.png` | 9x5 | 줄기 잎 | 그대로 | garden |
| `garden/leaf_r.png` | 9x5 | 줄기 잎 | 그대로 | garden |
| `garden/roots.png` | 11x8 | 끌고 있는 꽃의 뿌리 | 그대로 | garden |
| `garden/watering_can.png` | 23x14 | 장식: 물뿌리개 | 그대로 | garden |

## UI (ui/)

| 파일 | 크기 | 무엇 | 색 | 쓰는 곳 |
| :--- | :--- | :--- | :--- | :--- |
| `ui/button.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_active.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_disabled.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_down.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_green.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_green_hover.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/button_hover.png` | 12x12 | 버튼 9-slice (모서리 4) | 그대로 | widgets |
| `ui/hamburger.png` | 14x12 | 메뉴 아이콘 | 그대로 | widgets |
| `ui/panel.png` | 18x18 | 어두운 패널 9-slice (모서리 6) | 그대로 | widgets |
| `ui/panel_paper.png` | 18x18 | 종이 패널 9-slice (모서리 6) | 그대로 | (예비) |



쓰지 않는 그림은 `assets/_old/` 에 같은 하위 경로로 모아 둠 (추억 폴더. 배포·웹 빌드에서 제외됨, `_to_delete` 와는 별개). `tools/gen_assets.py` 는 없는 파일을 다시 만드니, 옮긴 그림이 되살아나지 않게 주의.
## 창고전 그림 (`assets/warehouse/`, 생성기 `tools/gen_warehouse_art.py`, 배치는 `manifest.json`)

| 파일 | 크기 | 설명 | 쓰는 곳 |
| :--- | :--- | :--- | :--- |
| `tool_fork.png` `tool_hoe.png` `tool_broom.png` | 24x32 | 도구 아이콘 (쇠스랑·호미·빗자루) | `src/warehouse_ui.lua` |
| `energy_full.png` `energy_empty.png` | 16x22 | 기력(번개): 채움 / 빔 | `src/warehouse_ui.lua` |
| `energy_glow.png` | 28x34 | 기력·누른 도구 뒤의 은은한 발광 | `src/warehouse_ui.lua` |
| `cost_pip.png` | 7x10 | 도구 아래 비용 표시(번개 한 알) | `src/warehouse_ui.lua` |
| `question.png` | 14x12 | [?] 버튼 글자 (`ui/hamburger.png` 와 같은 규칙) | `src/widgets.lua` |
| `door_back.png` | 64x65 | 창고 앞면(지붕·문틀·안쪽), 문짝 없음 | 연출용 (예비) |
| `door_leaf_l_0~5.png` `door_leaf_r_0~5.png` | 28x46 | 문짝 왼/오른쪽, 닫힘(0)→활짝(5) | 연출용 (예비) |
| `door_0~5.png` | 64x65 | 앞면 + 문짝을 합친 완성 프레임 | `src/warehouse_ui.lua` |
