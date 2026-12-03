-- src/config.lua
-- ============================================================================
-- 게임 설정값.
--   ★ 실제 값은 config/default.json 에서 읽습니다 (이 파일의 숫자는 JSON 이 없을 때의 예비값).
--   ★ 게임 안 [세부 설정] 화면에서 바꾸면 저장 폴더의 config/user.json 에 자동 저장되고,
--     불러오기/내보내기도 그 화면에서 합니다 (src/configio.lua).
--   - 함수(…Text, …Pos)는 JSON 에 들어가지 않습니다. 함수가 읽는 숫자들이 JSON 에 들어갑니다.
--   - 도트 단위: '도트 px' 는 화면에서 PX 배로 커집니다. scale 1 글자 = 12 도트 높이.
-- ============================================================================

local Config = {}

Config.font = { path = "font/Galmuri11.ttf", base = 12 }

-- 도트 1칸이 화면 몇 픽셀인지. "auto" = 창 크기와 board.discR 로 자동
Config.pixel = { scale = "auto", minScale = 1, uiScale = "auto" }   -- uiScale: 화단·타이틀 화면 배율

Config.board = {
    discR         = 26,    -- 원판 반지름 (도트) ★ 바꾸면 assets/board 그림도 다시 만들어야 함 (tools/gen_assets.py DISC_R)
    topMargin     = 24,    -- 보드 위 여백 (화면 px)
    bottomMargin  = 24,    -- 보드 아래 여백 (화면 px)
    radiusDivisor = 4.45,  -- 보드가 차지하는 높이 = discR × 이 값 (배율 자동 계산용)
    sprouts       = 16,    -- 보드 위 흔들리는 새싹 수
    lightBeam     = true,  -- 보드 위 빛줄기
    lightAlpha    = 0.55,
    lightCount    = 3,     -- 화면 위 빛줄기 개수
    shadowAlpha   = 0.30,  -- 떠 있는 보드의 그림자
    hoverDash     = { 1.0, 0.98, 0.82 },  -- 원판 돌릴 때 호버한 원판의 움직이는 점선 색
    lockHover     = { 0.92, 0.25, 0.25 }, -- 잠긴 원판에 호버했을 때 색
}

-- 게임 시작 때 보드가 아래에서 슥 올라오는 연출
Config.intro = { time = 1.1, rise = 0.85 }   -- rise = 화면 높이의 몇 배 아래에서 올라오는지

-- 배경(하늘, 구름, 들판, 꽃밭)
Config.scene = { horizon = 0.46, cloudSpeed = 1.5, pollen = 16 }

-- 말(륄로 삼각형): assets/pieces/<style>/ 부채꼴 3장
Config.piece = { style = "plain", scale = 1, shadow = 0.28, dropTime = 0.14, dropScale = 1.35 }

-- 왼쪽 위 "TURN n" (도트 좌표)
Config.turn = { x = 6, y = 3, scale = 2 }
function Config.turnText(w, h, PX)
    if h > w * 1.15 then return { x = 4, y = math.ceil(64 / (PX or 2)), scale = 1 } end     -- 세로 화면: 작게, 위쪽 메뉴 버튼 줄(도트 y≈30) 아래로
    return Config.turn
end

-- 오른쪽 아래 꽃 이름 (도트). 현재 차례가 앞, 상대가 위에 작고 어둡게
Config.flowerName = {
    rightMargin = 8, bottomMargin = 2,
    scale = 2, backScale = 1, backDrop = 12, backGap = 1,
    backAlpha = 0.95, backDim = 0.45, orbitH = 18, swing = 8, duration = 0.7,
}
function Config.flowerNameText(w, h, PX)
    local F = Config.flowerName
    local t = {}
    for k, v in pairs(F) do t[k] = v end
    if h > w * 1.15 then t.scale = 1; t.backScale = 1; t.backDrop = 9 end
    t.right = w - F.rightMargin
    t.bottom = h - F.bottomMargin
    return t
end

-- 보드 오른쪽 [턴 확정] 버튼 (아래 바는 없앰). x = 보드 중심에서 오른쪽으로 ×R, 폭/높이는 화면 px
Config.confirmBtn = { x = 2.25, w = 220, h = 76, scale = 3, resetW = 160, resetH = 44, gap = 12 }

Config.menu = {
    marginRight = 18, y = 14, buttonSize = 44, width = 220,
    itemH = 40, itemGap = 6, scale = 2, rowH = 34, tipWidth = 270,
}

-- 원판 선택 표시가 다른 원판으로 슥 이동하는 시간
Config.selection = { moveTime = 0.7, fadeTime = 0.15, brighten = 0.4, alpha = 0.5, glow = 0.12 }
Config.discRotate = { time = 0.3 }
Config.warehouse = { openTime = 3.4 }      -- 창고전: 25턴에 문이 열리고 도구가 자리 잡기까지 (초)
Config.replay = { dropTime = 0.2 }

-- 승리: 보드가 왼쪽으로, 오른쪽에 축하 멘트 (화면 px)
Config.victory = {
    panelW = 560, delay = 0.35, slideTime = 0.8,
    lineY = 0.30,          -- 첫 줄 높이 (화면 높이 비율)
    sentenceScale = 3,     -- "이 먼저 피었습니다." 글자 크기
    lineGap = 34,
    confetti = true,
}

Config.bloom = {
    radius = 1.75, pixelMul = "auto", petals = 22, sparkles = 10, mul = 0.55,
    absorbTime = 0.9, growTime = 1.1,
}

-- 타이틀 (화면 px)
Config.titleLayout = {
    titleY = 0.16, titleScale = 8, subGap = 120, subScale = 3,
    buttonsY = 0.46, buttonW = 300, buttonH = 48, buttonGap = 10, buttonScale = 2,
}
Config.title = {
    titleText = function(w, h) local T = Config.titleLayout; return { x = w * 0.5, y = h * T.titleY, scale = T.titleScale } end,
    subText   = function(w, h) local T = Config.titleLayout; return { x = w * 0.5, y = h * T.titleY + T.subGap, scale = T.subScale } end,
    buttons   = function(w, h) local T = Config.titleLayout
        return { x = w * 0.5, y = h * T.buttonsY, w = T.buttonW, h = T.buttonH, gap = T.buttonGap, scale = T.buttonScale } end,
}

-- 핀: 바늘 끝이 보드에 박힘
Config.pin = {
    radius = 0.17,   -- 집을 수 있는 반지름 (×R)
    homeX  = 2.3,    -- 대기 위치: 두 핀 모두 보드 왼쪽 (보드 중심에서 왼쪽으로 ×R)
    homeY  = 0.35,   -- 대기 위치: 보드 중심보다 아래로 (×R)
    gap    = 0.34,   -- 두 핀이 함께 뜰 때 서로 떨어진 거리 (×R)
    snapR  = 0.50,   -- 원판 중앙에 이 거리 안이면 달라붙음 (×R)
    headLift = 12,   -- 바늘 끝에서 핀 머리까지 높이 (도트)
    offsetX = -1, offsetY = 1,   -- 핀 그림 위치 보정 (도트, 왼쪽 아래 +)
    textScale = 2,               -- 핀 안내 글자 크기 (꽃 피우기 핀 / 원판 중앙으로… / Enter 또는 클릭!)
}

Config.garden = {
    rowY = 0.54,                                     -- 꽃 뿌리 기준 높이(화면 비율)
    arcSpread = 100, arcRx = 0.46, arcRy = 22, stemTilt = 0.6,   -- 방사형 배치: 부채 각도(도), 가로 반지름(화면 폭 비율), 세로 처짐(도트), 줄기 기울기 비율
    stemShort = 8, stemLong = 18, nameScaleMax = 3,   -- 줄기 길이(엇갈림), 이름 글자 최대 배율
    -- 꽃/이름을 하나씩 옮기기 (꽃 이름 = 12종 key). 꽃송이는 도트, 이름은 화면 px. {가로, 세로} (+는 오른쪽/아래)
    flowerOffset = {
        ["01_salgu"] = { 0, 0 },
        ["02_gaenari"] = { 0, 0 },
        ["03_halmi"] = { 0, 0 },
        ["04_cheoljjuk"] = { 0, 0 },
        ["05_neungso"] = { 0, 0 },
        ["06_geumnang"] = { 0, 0 },
        ["07_mulmang"] = { 0, 0 },
        ["08_dalgaebi"] = { 0, 0 },
        ["09_yongdam"] = { 0, 0 },
        ["10_baekmok"] = { 0, 0 },
        ["11_heukjang"] = { 0, 0 },
        ["12_clover"] = { 0, 0 },
    },
    nameOffset = {
        ["01_salgu"] = { 0, 0 },
        ["02_gaenari"] = { 0, 0 },
        ["03_halmi"] = { 0, 0 },
        ["04_cheoljjuk"] = { 0, 0 },
        ["05_neungso"] = { 0, 0 },
        ["06_geumnang"] = { 0, 0 },
        ["07_mulmang"] = { 0, 0 },
        ["08_dalgaebi"] = { 0, 0 },
        ["09_yongdam"] = { 0, 0 },
        ["10_baekmok"] = { 0, 0 },
        ["11_heukjang"] = { 0, 0 },
        ["12_clover"] = { 0, 0 },
    },
    swayAngle = 8,                                   -- 들판 꽃이 좌우로 기우는 최대 각도(도). 4도 단위 프레임으로 끊겨 움직임
    basketSide = 9, basketTilt = 0.5, basketStem = 16,   -- 바구니 속 꽃: 가운데에서 좌우 거리(도트), 기울기(라디안), 줄기 길이
    basketLift = 20, dropMargin = 14,              -- 바구니 아래 여백(도트, 안내 글자 자리), 바구니 위 이만큼 높이부터 놓으면 담김
    pullThreshold = 22, pullSnap = 5,                -- 바구니를 이만큼(도트) 당기면 '쑥' 고정, 고정 때 더 들어가는 거리
    startWait = 1.0,                                 -- 바구니가 다 사라진 뒤 보드가 올라오기까지(초)
    hintScale = 2, askScale = 3, hintFromBottom = 13,   -- 안내/확인 문구 배율, 하단 타이틀 높이(화면 아래에서 도트, 풀잎 줄)
    plantTime = 0.35, butterflies = 3,
    titleY = 14, titleScale = 2,                     -- 안내 문구 (화면 px)
    sideMargin = 28, sideBottom = 18, sideNameScale = 5, sideLabelScale = 3,   -- 양쪽 아래 PLAYER / 꽃 이름 (화면 px)
    petalCount = 7, sinkDelay = 0.1, sinkTime = 0.7, -- 시작 연출 (초)
}
Config.garden.title = function(w, h)
    local C = Config.garden; return { x = w * 0.5, y = C.titleY, scale = C.titleScale }
end

return Config
