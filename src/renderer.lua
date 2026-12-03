-- src/renderer.lua
-- ============================================================================
-- 마주피움 보드 렌더러 (도트)
-- ============================================================================
-- * 모든 그림은 Pixel 캔버스(도트 좌표)에 그린 뒤 PX 배로 확대 → 도트 크기 일정
-- * 보드 = 하나의 정원 섬: 잔디 타일 + 흙 절벽 + 회색 원 선. 처음 한 번 이미지로 구워 둠(buildBoard)
-- * 말 = 륄로 삼각형. assets/pieces/<style>/ 의 60° 부채꼴 3장을 세 꼭짓점에서 겹쳐 그림
--     그림자 → fill(꽃 색으로 물들임) → shade(그대로) → line(테두리색으로 물들임)
-- * 꽃 피우기 = 원판의 말 6개가 핀으로 빨려 듦 → grow_0..2 → bloom (32x32 를 정수배 확대) + 꽃잎/반짝이
-- * 배경 = 밤 정원 타일 + 반딧불. 보드 뒤 왼쪽 위 "TURN n", 오른쪽 아래 꽃 이름
-- ============================================================================

local Geometry = require("src.geometry")
local Config   = require("src.config")
local Fonts    = require("src.fonts")
local Flowers  = require("src.flowers")
local Records  = require("src.records")
local Assets   = require("src.assets")
local Pixel    = require("src.pixel")
local Scene    = require("src.scene")
local Victory  = require("src.victory")

local Renderer = {}

local PI, TWO_PI = math.pi, 2 * math.pi
local G = love.graphics

local function smooth(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end
local function easeOutBack(t)
    local c1, c3 = 1.70158, 2.70158
    return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end
local function setC(c, a) G.setColor(c[1], c[2], c[3], a or 1) end

-- 점선 원 (도트)
local function dashedCircle(cx, cy, r, n, phase)
    local step = TWO_PI / n
    for i = 0, n - 1 do
        local a1 = phase + i * step
        G.arc("line", "open", cx, cy, r, a1, a1 + step * 0.5, 6)
    end
end

-- 밝은 꽃(백목련 등)은 잔디 위 오버레이로 테두리색 사용
local function overlayColor(flower)
    local c = flower.color
    local lum = c[1] * 0.299 + c[2] * 0.587 + c[3] * 0.114
    if lum > 0.72 or lum < 0.2 then c = Flowers.borderColor(flower) end
    local k = Config.selection.brighten or 0.4          -- 흰색 쪽으로 밝게 (칙칙함 방지)
    return { c[1] + (1 - c[1]) * k, c[2] + (1 - c[2]) * k, c[3] + (1 - c[3]) * k }
end

function Renderer.new(geo)
    local self = {
        geo = geo, time = 0, dt = 0,
        nameT = 1, _lastFront = nil,
        view = {},
        showBarriers = true,  -- 되짚기·돌아보기 보드에도 잠긴 원판(결계) 표시
        sel = { id = nil, x = 0, y = 0, fromX = 0, fromY = 0, toX = 0, toY = 0, t = 1, alpha = 0 },
        board = nil,          -- { img, ox, oy, tufts }
        fireflies = nil,
        fx = {},
        drop = { cell = nil, t = 1 },
        lastPending = nil,
        bloomSpawned = false,
    }

    -- ======================================================================
    -- 보드: assets/board/ 의 레이어 (board → decor → 새싹 → lines → 빛줄기)
    --   이미지 가운데 픽셀 = 보드 중심. 크기는 원판 반지름 discR 기준 (2*discR+2)*2+1
    -- ======================================================================
    local function sproutSpots()
        local Rd = Config.board.discR
        local key = Rd .. "_" .. Config.board.sprouts
        if self._sprKey == key then return self._spr end
        local rnd = love.math.newRandomGenerator(91)
        local out, tries = {}, 0
        while #out < Config.board.sprouts and tries < 3000 do
            tries = tries + 1
            local x, y = (rnd:random() * 2 - 1) * 2 * Rd, (rnd:random() * 2 - 1) * 2 * Rd
            local ok = false
            for _, d in ipairs(geo.discs) do
                if (x - d.x * Rd) ^ 2 + (y - d.y * Rd) ^ 2 <= (Rd - 4) ^ 2 then ok = true end
            end
            if ok then
                for _, c in ipairs(geo.allCircles) do
                    if math.abs(math.sqrt((x - c.x * Rd) ^ 2 + (y - c.y * Rd) ^ 2) - Rd) < 3.5 then ok = false; break end
                end
            end
            if ok then out[#out + 1] = { x = math.floor(x), y = math.floor(y), k = rnd:random(0, 2), ph = rnd:random() * 6 } end
        end
        self._sprKey, self._spr = key, out
        return out
    end

    function self:drawBoardOnly(A)
        local b = Assets.img("board/board.png")
        local Rd = Config.board.discR
        if not b then
            G.setColor(0.36, 0.68, 0.33, 1)
            for _, d in ipairs(geo.discs) do
                local x, y = geo:toScreen(d.x, d.y, A); G.circle("fill", x, y, A.R, 48)
            end
            return
        end
        local ext = (b:getWidth() - 1) / 2
        local s = (2 * Rd + 2) / ext
        local ox, oy = A.cx - 0.5 - ext * s, A.cy - 0.5 - ext * s
        G.setColor(0.06, 0.14, 0.06, Config.board.shadowAlpha)
        G.draw(b, ox + 3, oy + 6, 0, s, s)
        G.setColor(1, 1, 1, 1)
        G.draw(b, ox, oy, 0, s, s)
        local dec = Assets.img("board/decor.png")
        if dec then G.draw(dec, ox, oy, 0, s, s) end
        for _, sp in ipairs(sproutSpots()) do
            local fr = (math.floor(self.time * 1.3 + sp.ph) % 2 == 0) and "a" or "b"
            local im = Assets.img("board/sprout_" .. sp.k .. "_" .. fr .. ".png")
            if im then G.draw(im, math.floor(A.cx + sp.x - 3), math.floor(A.cy + sp.y - 5)) end
        end
        local ln = Assets.img("board/lines.png")
        if ln then G.draw(ln, ox, oy, 0, s, s) end
        G.setColor(1, 1, 1, 1)
    end

    -- ======================================================================
    -- 화면 라이팅: 보드가 아니라 화면 전체에 비스듬한 빛줄기를 '더하기'로 겹침
    --   Config.board.lightBeam / lightAlpha / lightCount
    -- ======================================================================
    function self:drawLight(A) Scene.light(A.w, A.h, self.time) end

    -- ======================================================================
    -- 배경: 하늘 + 구름 + 들판 + 꽃밭 (src/scene.lua)
    -- ======================================================================
    function self:drawBackground(A)
        Scene.draw(A.w, A.h, self.time)
    end

    -- ======================================================================
    -- 배경 글자: TURN n / 꽃 이름 (보드 뒤, 도트 글꼴)
    -- ======================================================================
    local function drawOrbitName(flower, n, phi)
        local Fy = n.bottom
        local frontH = Fonts.getArt(n.scale):getHeight()
        local By = n.bottom - frontH - n.backGap + n.backDrop
        local cy = (Fy + By) * 0.5
        local x = n.right + n.swing * math.sin(phi)
        local y = cy + (Fy - cy) * math.cos(phi) - n.orbitH * math.sin(phi)
        local depth = (math.cos(phi) + 1) * 0.5
        local ratio = n.backScale / n.scale
        local sc = ratio + (1 - ratio) * depth
        local alpha = n.backAlpha + (1 - n.backAlpha) * depth
        local dim = n.backDim + (1 - n.backDim) * depth
        local font = Fonts.getArt(n.scale)
        local c, bc = flower.color, Flowers.borderColor(flower)
        G.push()
        G.translate(math.floor(x), math.floor(y))
        G.scale(sc, sc)
        Fonts.printOutlined(font, flower.name, 0, -font:getHeight(), "right",
            { c[1] * dim, c[2] * dim, c[3] * dim, alpha }, { bc[1] * dim, bc[2] * dim, bc[3] * dim, alpha }, 1)
        G.pop()
    end

    -- 승리 연출 진행도 0~1 와, 이름/TURN 이 날아갈 목표(도트)
    local function victoryTargets(game)
        local v = (game.state == "gameover") and game:getVictorySlide() or 0
        if v <= 0 then return 0 end
        local sw, sh = G.getDimensions()
        local Lv = Victory.layout(game, sw, sh, Pixel.PX)
        if not Lv then return 0 end
        return v, Lv
    end

    function self:drawBackdrop(game, A)
        local frontP = (game.state == "gameover") and game.winner or game.currentPlayer
        local backP = (frontP == "red") and "blue" or "red"
        local v, Lv = victoryTargets(game)
        local PX = Pixel.PX
        local ink, outl = { 0.98, 0.99, 1.0, 1 }, { 0.10, 0.17, 0.30, 1 }

        -- TURN n : 승리하면 멘트 둘째 줄로 이동
        local t = Config.turnText(A.w, A.h, PX)
        if v > 0 then
            local e = smooth(v)
            local tx, ty = Lv.turn.x / PX, Lv.turn.y / PX
            if e >= 1 then
                Fonts.printOutlined(Fonts.getArt(1), Lv.turn.text, math.floor(tx), math.floor(ty), "left", ink, outl, 1)
            else
                local sc = t.scale + (1 - t.scale) * e
                G.push(); G.translate(math.floor(t.x + (tx - t.x) * e), math.floor(t.y + (ty - t.y) * e))
                G.scale(sc / t.scale, sc / t.scale)
                Fonts.printOutlined(Fonts.getArt(t.scale), Lv.turn.text, 0, 0, "left", ink, outl, 1)
                G.pop()
            end
        else
            Fonts.printOutlined(Fonts.getArt(t.scale), "TURN " .. game.turnCount, t.x, t.y, "left", ink, outl, 1)
            if game.stageLabel then
                local fa = Fonts.getArt(t.scale)
                local fs = Fonts.getArt(Config.flowerNameText(A.w, A.h, PX).backScale)       -- 상대(뒤쪽) 꽃 이름과 같은 크기
                Fonts.printOutlined(fs, game.stageLabel, t.x, t.y + fa:getHeight() + 2, "left", ink, outl, 1)
            end
        end

        local ff, bf = game.flowers[frontP], game.flowers[backP]
        if not (ff and bf) then return end
        local n = Config.flowerNameText(A.w, A.h, PX)
        if self._lastFront ~= nil and self._lastFront ~= frontP and game.state ~= "gameover" then
            self.nameT = 0
        end
        self._lastFront = frontP

        if v > 0 then
            -- 이긴 꽃 이름이 오른쪽 아래에서 멘트 자리로 올라옴, 진 꽃 이름은 사라짐
            local e = smooth(v)
            local font, bfont = Fonts.getArt(n.scale), Fonts.getArt(n.backScale)
            local d = n.backDim
            local bc = Flowers.borderColor(bf)
            local by = n.bottom - font:getHeight() - n.backGap - bfont:getHeight() + n.backDrop
            if e < 1 then
                Fonts.printOutlined(bfont, bf.name, n.right, by, "right",
                    { bf.color[1] * d, bf.color[2] * d, bf.color[3] * d, n.backAlpha * (1 - e) },
                    { bc[1] * d, bc[2] * d, bc[3] * d, n.backAlpha * (1 - e) }, 1)
            end
            local sx = n.right - font:getWidth(ff.name)
            local sy = n.bottom - font:getHeight()
            local tx, ty = Lv.name.x / PX, Lv.name.y / PX
            if e >= 1 then
                Fonts.printOutlined(Fonts.getArt(1), ff.name, math.floor(tx), math.floor(ty), "left", ff.color, Flowers.borderColor(ff), 1)
            else
                local sc = n.scale + (1 - n.scale) * e
                G.push(); G.translate(math.floor(sx + (tx - sx) * e), math.floor(sy + (ty - sy) * e))
                G.scale(sc / n.scale, sc / n.scale)
                Fonts.printOutlined(font, ff.name, 0, 0, "left", ff.color, Flowers.borderColor(ff), 1)
                G.pop()
            end
            return
        end

        if self.nameT < 1 then
            local e = smooth(self.nameT)
            local items = { { f = ff, phi = PI + PI * e }, { f = bf, phi = PI * e } }
            table.sort(items, function(a, b) return math.cos(a.phi) < math.cos(b.phi) end)
            for _, it in ipairs(items) do drawOrbitName(it.f, n, it.phi) end
        else
            local font, bfont = Fonts.getArt(n.scale), Fonts.getArt(n.backScale)
            local d = n.backDim
            local bc = Flowers.borderColor(bf)
            local by = n.bottom - font:getHeight() - n.backGap - bfont:getHeight() + n.backDrop
            Fonts.printOutlined(bfont, bf.name, n.right, by, "right",
                { bf.color[1] * d, bf.color[2] * d, bf.color[3] * d, n.backAlpha },
                { bc[1] * d, bc[2] * d, bc[3] * d, n.backAlpha }, 1)
            Fonts.printOutlined(font, ff.name, n.right, n.bottom - font:getHeight(), "right",
                ff.color, Flowers.borderColor(ff), 1)
        end
    end

    -- ======================================================================
    -- 원판 선택/호버 표시
    -- ======================================================================
    function self:updateSelection(game)
        local S = self.sel
        local dt = self.dt or 0
        local sel = (game.state ~= "gameover") and game.selectedDiscId or nil
        if sel ~= S.id then
            if sel then
                local d = geo.discs[sel]
                if S.alpha > 0.01 then
                    S.fromX, S.fromY = S.x, S.y
                    S.toX, S.toY = d.x, d.y
                    S.t = 0
                else
                    S.x, S.y, S.toX, S.toY, S.t = d.x, d.y, d.x, d.y, 1
                end
            end
            S.id = sel
        end
        if S.t < 1 then
            S.t = math.min(1, S.t + dt / math.max(0.001, Config.selection.moveTime))
            local e = smooth(S.t)
            S.x = S.fromX + (S.toX - S.fromX) * e
            S.y = S.fromY + (S.toY - S.fromY) * e
        end
        local step = dt / math.max(0.001, Config.selection.fadeTime)
        if S.id then S.alpha = math.min(1, S.alpha + step) else S.alpha = math.max(0, S.alpha - step) end
    end

    local function boardStencil(A)
        G.stencil(function()
            for _, disc in ipairs(geo.discs) do
                local x, y = geo:toScreen(disc.x, disc.y, A)
                G.circle("fill", x, y, A.R + 0.5, 64)
            end
        end, "replace", 1, false)
    end

    function self:drawDiscIndicators(game, A)
        if game.state == "gameover" then return end
        self:updateSelection(game)
        local S = self.sel
        local flower = game.flowers[game.currentPlayer]
        local acol, fcol, ocol = Flowers.borderColor(flower), flower.color, overlayColor(flower)
        local ready = game:rotateReady()
        local locked = game:getLockedDiscs(game.currentPlayer)
        local R = A.R
        local hid = (not game.isDragging) and game.hoveredDiscId or nil

        -- 호버 색 (선택 색원판과 겹친 곳은 빼서 색이 쌓이지 않게)
        if ready and hid and hid ~= game.selectedDiscId and not locked[hid] then
            local d = geo.discs[hid]
            local x, y = geo:toScreen(d.x, d.y, A)
            boardStencil(A)
            if S.alpha > 0.01 then
                local sx, sy = geo:toScreen(S.x, S.y, A)
                G.stencil(function() G.circle("fill", sx, sy, R, 64) end, "replace", 0, true)
            end
            G.setStencilTest("greater", 0)
            setC(ocol, 0.22); G.circle("fill", x, y, R, 64)
            G.setStencilTest()
        end

        -- 선택 원판: 색과 테두리가 함께 슥 이동
        if S.alpha > 0.01 then
            local sx, sy = geo:toScreen(S.x, S.y, A)
            boardStencil(A); G.setStencilTest("greater", 0)
            setC(ocol, (Config.selection.alpha or 0.5) * S.alpha); G.circle("fill", sx, sy, R, 64)
            G.setBlendMode("add"); setC(ocol, (Config.selection.glow or 0.12) * S.alpha); G.circle("fill", sx, sy, R, 64)
            G.setBlendMode("alpha")
            local angle = game.visualAngle
            if math.abs(angle) > 0.015 then          -- 돌린 각도만큼 원판 전체 크기의 케이크 조각 (보드 밖은 잘라냄)
                setC(fcol, 0.45 * S.alpha)
                G.arc("fill", "pie", sx, sy, R, -PI / 2, -PI / 2 + angle, 64)
            end
            G.setStencilTest()
            if math.abs(angle) > 0.015 then
                setC(acol, S.alpha)
                G.arc("line", "pie", sx, sy, R, -PI / 2, -PI / 2 + angle, 64)
            end
            setC(acol, S.alpha)
            G.circle("line", sx, sy, R, 96)
            for k = 0, 5 do
                local ta = k * PI / 3 + angle
                G.line(sx + math.cos(ta) * R * 0.84, sy + math.sin(ta) * R * 0.84, sx + math.cos(ta) * R, sy + math.sin(ta) * R)
            end
            setC(fcol, S.alpha); G.circle("fill", sx, sy, 2, 12)
            setC(acol, S.alpha); G.circle("line", sx, sy, 2.5, 12)
        end
    end

    -- ======================================================================
    -- 결계 (잠긴 원판)
    --   원판을 돌리면 그 원판에 결계가 생김 (온전). 한 턴 지나면 금이 감, 두 턴 지나면 부서져 없어짐
    --   턴 확정 연출: 0~0.5 금 간 결계가 떨다가 쨍! 깨져 유리 조각과 자물쇠가 떨어짐
    --                 0.5~1.0 남은 결계에 쩌적 금이 감 / 1.2~1.5 새 결계가 반짝이며 생김
    -- ======================================================================
    local BAR_FILL, BAR_RIM, BAR_CRACK = { 1.00, 0.84, 0.30 }, { 1.00, 0.93, 0.48 }, { 1.00, 0.99, 0.88 }
    local BAR_SHATTER, BAR_CRACK0, BAR_CRACK1, BAR_FORM0, BAR_FORM1 = 0.26, 0.26, 0.56, 0.76, 1.06
    -- 약식 템포 (quality "mid"/"none"): 진동·대기 없이 즉시 깨지고, 남은 결계에 바로 금이 가며, 새 결계가 바로 생김
    local BAR_FAST = { 0, 0, 0.12, 0, 0.14 }
    -- 애니메이션 품질: "high" 느긋한 연출 (일반 플레이) / "mid" 약식 (되짚기·돌아보기: 결계 빠르게, 원판 돌기 짧게) / "none" 연출 없이 바로 바뀜
    --   self.quality 는 그리는 쪽이 정함 (게임 화면: 과거를 보는 중이면 mid, 아니면 high / 돌아보기: mid). 설정의 [모션]을 끄면 어디서나 none.
    local function effQuality(r)
        if Records.data.settings.motion == false then return "none" end
        return r.quality or "high"
    end
    self.effQuality = function() return effQuality(self) end
    local CRACK_LOCK_A = 0.55        -- 금 간(깨진) 결계의 자물쇠 투명도 (온전한 결계는 1)

    -- 원판마다 정해진 금 모양 (단위 원 좌표). 중심 근처 한 점에서 가장자리로 뻗는 7~8 갈래
    local crackCache = {}
    local function cracksOf(discId)
        if crackCache[discId] then return crackCache[discId] end
        local seed = discId * 7919 + 17
        local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
        local cx, cy = (rnd() - 0.5) * 0.3, (rnd() - 0.5) * 0.3
        local n = 7 + math.floor(rnd() * 2)
        local lines = {}
        local a0 = rnd() * 2 * PI
        for i = 1, n do
            local a = a0 + (i - 1) / n * 2 * PI + (rnd() - 0.5) * 0.5
            local pts = { { cx, cy } }
            local segs = 3
            for k = 1, segs do
                local r = k / segs
                local aa = a + (rnd() - 0.5) * 0.35 * (k < segs and 1 or 0)
                local px, py = cx + math.cos(aa) * r * 1.1, cy + math.sin(aa) * r * 1.1
                if k == segs then px, py = math.cos(a), math.sin(a) end       -- 끝은 테두리 위
                pts[#pts + 1] = { px, py }
            end
            lines[i] = { a = a, pts = pts }
        end
        table.sort(lines, function(u, v) return (u.a % (2 * PI)) < (v.a % (2 * PI)) end)
        crackCache[discId] = { cx = cx, cy = cy, lines = lines }
        return crackCache[discId]
    end

    local function barrierBase(x, y, R, A, alpha, shake)
        G.setLineWidth(1)
        boardStencil(A); G.setStencilTest("greater", 0)
        setC(BAR_FILL, 0.30 * alpha); G.circle("fill", x + shake, y, R, 64)
        G.setBlendMode("add")
        setC(BAR_FILL, (0.10 + 0.04 * math.sin(self.time * 2.4)) * alpha); G.circle("fill", x + shake, y, R * 0.78, 64)
        G.setBlendMode("alpha")
        G.setStencilTest()
        setC(BAR_RIM, 0.95 * alpha); G.circle("line", x + shake, y, R, 96)
        setC(BAR_RIM, 0.45 * alpha); dashedCircle(x + shake, y, R * 0.86, 24, self.time * 0.15)
        for k = 0, 5 do                                       -- 결계 문양: 안쪽 여섯 점
            local ta = k * PI / 3 + self.time * 0.15
            setC(BAR_RIM, 0.7 * alpha); G.circle("fill", x + shake + math.cos(ta) * R * 0.86, y + math.sin(ta) * R * 0.86, 1, 8)
        end
    end

    local function drawCracks(discId, x, y, R, alpha, prog)
        local cr = cracksOf(discId)
        prog = prog or 1
        G.setLineWidth(1)
        for _, ln in ipairs(cr.lines) do
            local pts, n = ln.pts, #ln.pts - 1
            local upto = prog * n
            for k = 1, n do
                if upto <= k - 1 then break end
                local f = math.min(1, upto - (k - 1))
                local ax, ay = pts[k][1], pts[k][2]
                local bx, by = ax + (pts[k + 1][1] - ax) * f, ay + (pts[k + 1][2] - ay) * f
                G.setColor(0.45, 0.32, 0.08, 0.55 * alpha)
                G.line(x + ax * R, y + ay * R + 1, x + bx * R, y + by * R + 1)
                setC(BAR_CRACK, 0.95 * alpha)
                G.line(x + ax * R, y + ay * R, x + bx * R, y + by * R)
            end
        end
    end

    local function drawLockIcon(x, y, red, alpha)
        local lk = Assets.img("board/lock.png")
        if not lk then return end
        local lx, ly = math.floor(x - lk:getWidth() / 2), math.floor(y - lk:getHeight() / 2)
        G.setColor(0.20, 0.13, 0.03, 0.9 * alpha)                 -- 노란 결계 위에서도 보이게 어두운 테두리
        for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do G.draw(lk, lx + o[1], ly + o[2]) end
        if red then setC(Config.board.lockHover, alpha) else G.setColor(1, 1, 1, alpha) end
        G.draw(lk, lx, ly)
    end

    -- 깨진 결계 → 유리 조각(슈가글라스처럼 큰 조각) + 자물쇠 반쪽 두 개
    self.shards = {}
    local function shatter(discId, x, y, R)
        local cr = cracksOf(discId)
        local L = cr.lines
        for i = 1, #L do
            local a1, a2 = L[i], L[i % #L + 1]
            local poly = {}
            for _, p in ipairs(a1.pts) do poly[#poly + 1] = p[1]; poly[#poly + 1] = p[2] end
            local s1, s2 = a1.a, a2.a
            if s2 <= s1 then s2 = s2 + 2 * PI end
            for k = 1, 3 do local t = s1 + (s2 - s1) * k / 4; poly[#poly + 1] = math.cos(t); poly[#poly + 1] = math.sin(t) end
            for k = #a2.pts, 2, -1 do poly[#poly + 1] = a2.pts[k][1]; poly[#poly + 1] = a2.pts[k][2] end
            -- 조각의 무게중심 기준으로
            local mx, my, nv = 0, 0, #poly / 2
            for k = 1, #poly, 2 do mx = mx + poly[k]; my = my + poly[k + 1] end
            mx, my = mx / nv, my / nv
            local loc = {}
            for k = 1, #poly, 2 do loc[#loc + 1] = (poly[k] - mx) * R; loc[#loc + 1] = (poly[k + 1] - my) * R end
            local ok, tris = pcall(love.math.triangulate, loc)
            self.shards[#self.shards + 1] = { x = x + mx * R, y = y + my * R, rot = 0, tris = ok and tris or nil, poly = loc,
                vx = mx * 26 + (love.math.random() - 0.5) * 10, vy = -4 - love.math.random() * 8 + my * 8,
                spin = (love.math.random() - 0.5) * 6, t = -love.math.random() * 0.04, life = 0.55 + love.math.random() * 0.15 }
        end
        local lk = Assets.img("board/lock.png")
        if lk then
            local hw = math.floor(lk:getWidth() / 2)
            for side = 0, 1 do
                self.shards[#self.shards + 1] = { lock = true, quad = G.newQuad(side * hw, 0, side == 0 and hw or lk:getWidth() - hw, lk:getHeight(), lk:getDimensions()),
                    ox = side == 0 and hw or 0, x = x + (side == 0 and -1 or 1), y = y, rot = 0,
                    vx = (side == 0 and -1 or 1) * (10 + love.math.random() * 6), vy = -10 - love.math.random() * 6,
                    spin = (side == 0 and -1 or 1) * (5 + love.math.random() * 3), t = 0, life = 0.7 }
            end
        end
        self.barFlash = { x = x, y = y, R = R, t = 0 }
    end

    -- 턴 목록의 n 번째 턴이 끝난 뒤의 결계: 온전 = 방금 돌린 원판, 금 감 = 그 전 턴에 돌린 원판
    -- turns 표가 같고 n 이 하나 늘면 깨지고 생기는 연출, 그 밖(처음·되돌리기·건너뛰기)은 바로
    function self:drawBarriers(A, turns, n, hot)
        local R = A.R
        hot = hot or function() return false end
        -- 보호받는 원판: 한 개 돌렸으면 그 원판 / 두 개 돌렸으면 둘(이식전·창고전) 또는 두 번째만(이식전 라이트)
        local function prot(t)
            if not t then return {} end
            if t.disc2 then
                if self.barLite then return { t.disc2 } end
                return { t.discId, t.disc2 }
            end
            return t.discId and { t.discId } or {}
        end
        local pi, pc = prot(turns[n]), prot(turns[n - 1])
        local now = { intact = pi[1], cracked = pc[1] }
        if now.intact == now.cracked then now.cracked = nil end
        local extraI, extraC = pi[2], pc[2]                          -- 둘째 결계는 연출 없이 바로 서고 사라짐
        if extraC and (extraC == pi[1] or extraC == pi[2] or extraC == now.cracked) then extraC = nil end
        if now.cracked and (now.cracked == pi[2]) then now.cracked = nil end
        local B = self.bar
        if not B or B.key ~= turns or n ~= B.n + 1 then
            if not B or B.key ~= turns or n ~= B.n then self.bar = { key = turns, n = n, cur = now } end
        else
            self.bar = { key = turns, n = n, cur = now, old = B.cur, t = 0, shattered = false }
        end
        B = self.bar
        local locks = {}                                              -- 자물쇠는 결계를 다 그린 뒤 맨 위에 (1차·2차 결계에 가려지지 않게)
        local function lock(x, y, red, al) locks[#locks + 1] = { x, y, red, al } end
        local function flush() for _, l in ipairs(locks) do drawLockIcon(l[1], l[2], l[3], l[4]) end end
        local function pos(d) local dd = geo.discs[d]; return geo:toScreen(dd.x, dd.y, A) end
        local BAR_SHATTER, BAR_CRACK0, BAR_CRACK1, BAR_FORM0, BAR_FORM1 = BAR_SHATTER, BAR_CRACK0, BAR_CRACK1, BAR_FORM0, BAR_FORM1
        local ql = effQuality(self)
        if ql ~= "high" then BAR_SHATTER, BAR_CRACK0, BAR_CRACK1, BAR_FORM0, BAR_FORM1 = unpack(BAR_FAST) end
        if ql == "none" then B.old = nil end                           -- 연출 없음: 새 결계가 바로 서고 깨진 조각도 없음
        if extraC then local x, y = pos(extraC); barrierBase(x, y, R, A, 0.85, 0); drawCracks(extraC, x, y, R, 1); lock(x, y, hot(extraC), CRACK_LOCK_A) end
        if extraI then local x, y = pos(extraI); barrierBase(x, y, R, A, 1, 0); lock(x, y, hot(extraI), 1) end

        if not B.old then
            if B.cur.cracked then local x, y = pos(B.cur.cracked); barrierBase(x, y, R, A, 0.85, 0); drawCracks(B.cur.cracked, x, y, R, 1); lock(x, y, hot(B.cur.cracked), CRACK_LOCK_A) end
            if B.cur.intact then local x, y = pos(B.cur.intact); barrierBase(x, y, R, A, 1, 0); lock(x, y, hot(B.cur.intact), 1) end
            flush()
            return
        end
        B.t = B.t + (self.dt or 0)
        local t = B.t
        -- ① 금 간 결계: 떨다가 0.5초에 쨍! (그 뒤로는 조각만)
        local C = B.old.cracked
        if C then
            local x, y = pos(C)
            if t < BAR_SHATTER then
                local u = t / BAR_SHATTER
                -- 부르르(아주 빠른 진동, 점점 세짐) → 쨍(깨짐)
                local amp = 1 + u * 2
                local shake = ((math.floor(t * 90) % 2 == 0) and 1 or -1) * math.floor(amp + 0.5)
                local hit = u * 0.6
                barrierBase(x, y, R, A, 0.85, shake)
                drawCracks(C, x + shake, y, R, 1 + u * 0.4)
                G.setBlendMode("add"); setC(BAR_CRACK, u * u * 0.25 + hit * 0.3); G.circle("fill", x + shake, y, R, 64); G.setBlendMode("alpha")
                lock(x + shake, y, false, CRACK_LOCK_A)
            elseif not B.shattered then
                B.shattered = true
                shatter(C, x, y, R)
            end
        end
        -- ② 온전하던 결계: 0.5초부터 쩌적 금이 감
        local I = B.old.intact
        if I then
            local x, y = pos(I)
            local u = math.max(0, math.min(1, (t - BAR_CRACK0) / (BAR_CRACK1 - BAR_CRACK0)))
            barrierBase(x, y, R, A, 1 - 0.15 * u, 0)
            if u > 0 then
                local e = 1 - (1 - u) ^ 3
                drawCracks(I, x, y, R, 1, e)
                if u < 0.35 then G.setBlendMode("add"); setC(BAR_CRACK, (0.35 - u) * 1.2); G.circle("fill", x, y, R, 64); G.setBlendMode("alpha") end
            end
            lock(x, y, hot(I), 1 - (1 - CRACK_LOCK_A) * u)      -- 금이 가며 자물쇠도 옅어짐
        end
        -- ③ 쉬었다가 새 결계가 반짝 (금속빛이 스치듯)
        local N = B.cur.intact
        if N and t >= BAR_FORM0 then
            local x, y = pos(N)
            local u = math.min(1, (t - BAR_FORM0) / (BAR_FORM1 - BAR_FORM0))
            local e = smooth(u)
            barrierBase(x, y, R * (0.9 + 0.1 * e), A, e, 0)
            -- 빛띠: 왼쪽 위 → 오른쪽 아래로 스침
            G.stencil(function() G.circle("fill", x, y, R, 64) end, "replace", 1, false)
            G.setStencilTest("greater", 0)
            G.setBlendMode("add")
            local band = -R * 1.6 + u * R * 3.2
            G.push(); G.translate(x, y); G.rotate(-PI / 4)
            G.setColor(1, 1, 0.92, 0.75 * (1 - u * 0.5)); G.rectangle("fill", band - 2, -R * 1.5, 4, R * 3)
            G.setColor(1, 0.95, 0.70, 0.35 * (1 - u * 0.5)); G.rectangle("fill", band - 6, -R * 1.5, 12, R * 3)
            G.pop()
            G.setBlendMode("alpha")
            G.setStencilTest()
            if u > 0.5 then lock(x, y, hot(N), (u - 0.5) * 2) end
        end
        flush()
        if t >= BAR_FORM1 then B.old = nil end
    end

    -- 게임 화면의 결계: 말 위에 덮음 (잠긴 원판 = 노란 결계, 돌릴 차례에 호버하면 자물쇠가 붉게)
    function self:drawGameBarriers(game, A)
        if game.state == "gameover" then return end
        local turns = game:getTurns()
        local locked = game:getLockedDiscs(game.currentPlayer)
        local ready = game:rotateReady()
        local hid = (not game.isDragging) and game.hoveredDiscId or nil
        if game.free then                                    -- 자유 보드: 결계 두 개를 가짜 기록으로 그림 (바뀔 때만 새 표)
            local F = game.free
            if not F.fake or F.fakeM ~= F.mine or F.fakeT ~= F.theirs then
                F.fake = { { discId = F.mine }, { discId = F.theirs } }; F.fakeM, F.fakeT = F.mine, F.theirs
            end
            self:drawBarriers(A, F.fake, 2, function() return false end)
            return
        end
        self.barLite = (game:ruleId() == "convlite")
        self:drawBarriers(A, turns, #turns, function(d) return ready and hid == d and locked[d] end)
    end

    -- 결계 조각 (가장 위 레이어, 판 밖으로도 떨어짐)
    function self:drawBarrierShards(A)
        local dt = self.dt or 0
        local f = self.barFlash
        if f then
            f.t = f.t + dt
            local k = 1 - f.t / 0.18
            if k <= 0 then self.barFlash = nil
            else G.setBlendMode("add"); setC(BAR_CRACK, 0.6 * k); G.circle("fill", f.x, f.y, f.R * (1 + 0.15 * (1 - k)), 64); G.setBlendMode("alpha") end
        end
        local lk = Assets.img("board/lock.png")
        local keep = {}
        for _, s in ipairs(self.shards) do
            s.t = s.t + dt
            if s.t < s.life then
                keep[#keep + 1] = s
                if s.t > 0 then
                    s.vy = s.vy + 420 * dt                           -- 중력가속도: 점점 빨리 떨어짐
                    s.x, s.y = s.x + s.vx * dt, s.y + s.vy * dt
                    s.rot = s.rot + s.spin * dt
                    local a = (1 - s.t / s.life) ^ 1.6                -- 깨지자마자 빠르게 투명해짐
                    G.push(); G.translate(math.floor(s.x + 0.5), math.floor(s.y + 0.5)); G.rotate(s.rot)
                    if s.lock then
                        if lk then G.setColor(1, 1, 1, a); G.draw(lk, s.quad, 0, 0, 0, 1, 1, s.ox, lk:getHeight() / 2) end
                    else
                        setC(BAR_FILL, 0.42 * a)
                        if s.tris then for _, tr in ipairs(s.tris) do G.polygon("fill", tr) end end
                        setC(BAR_CRACK, 0.9 * a)
                        G.polygon("line", s.poly)
                        G.setColor(1, 1, 1, 0.55 * a)                  -- 유리 반사 한 줄
                        G.line(s.poly[1] * 0.5, s.poly[2] * 0.5, s.poly[3] * 0.5, s.poly[4] * 0.5)
                    end
                    G.pop()
                end
            end
        end
        self.shards = keep
    end

    -- 원판 돌릴 차례에 호버한 원판의 움직이는 점선 (가장 위 레이어, 밝게)
    function self:drawHoverDash(game, A)
        if game.state == "gameover" or not game:rotateReady() or game.isDragging then return end
        local hid = game.hoveredDiscId
        if not hid or hid == game.selectedDiscId then return end
        local d = geo.discs[hid]
        local x, y = geo:toScreen(d.x, d.y, A)
        local col = game:getLockedDiscs(game.currentPlayer)[hid] and Config.board.lockHover or Config.board.hoverDash
        local ph = self.time * 0.6
        G.setColor(0.05, 0.1, 0.05, 0.45); dashedCircle(x, y + 1, A.R, 28, ph)
        setC(col, 1); dashedCircle(x, y, A.R, 28, ph)
    end

    -- ======================================================================
    -- 말 (부채꼴 3장 = 륄로 삼각형)
    -- ======================================================================
    local function pieceImgs()
        local st = Config.piece.style or "plain"
        local f = Assets.img("pieces/" .. st .. "/fill.png") or Assets.img("pieces/plain/fill.png")
        local s = Assets.img("pieces/" .. st .. "/shade.png") or Assets.img("pieces/plain/shade.png")
        local l = Assets.img("pieces/" .. st .. "/line.png") or Assets.img("pieces/plain/line.png")
        return f, s, l
    end
    Renderer.pieceImgs = pieceImgs

    -- (cx,cy) 중심, ang = 첫 꼭짓점 방향, scale = 크기 배율
    local function drawPieceRaw(cx, cy, ang, flower, alpha, scale, noShadow)
        alpha, scale = alpha or 1, (scale or 1) * (Config.piece.scale or 1)      -- 세부 설정 '말 크기'
        -- 중심을 정수 픽셀에 맞춤: 소수점 좌표 그대로 그리면 칸마다 도트 반올림이 달라져 말 사이 간격이 0~3px 들쭉날쭉해짐
        cx, cy = math.floor(cx + 0.5), math.floor(cy + 0.5)
        local fill, shade, line = pieceImgs()
        if not fill then
            local pts = Geometry.buildReuleaux(cx, cy, ang, 25 * scale, 12)
            setC(flower.color, alpha); G.polygon("fill", pts)
            return
        end
        local S = fill:getWidth() - 1
        local rv = S * scale / math.sqrt(3)
        local oy = fill:getHeight() / 2
        local function pass(img, dx, dy)
            for i = 0, 2 do
                local a = ang + i * (TWO_PI / 3)
                G.draw(img, cx + math.cos(a) * rv + dx, cy + math.sin(a) * rv + dy, a + PI, scale, scale, 0.5, oy)
            end
        end
        if not noShadow then
            G.setColor(0, 0, 0, Config.piece.shadow * alpha); pass(fill, 0, 2)
        end
        setC(flower.color, alpha); pass(fill, 0, 0)
        if shade then G.setColor(1, 1, 1, alpha); pass(shade, 0, 0) end
        if line then setC(Flowers.borderColor(flower), alpha); pass(line, 0, 0) end
    end

    -- 반투명 말: 부채꼴이 겹치는 가운데가 진해지지 않도록 임시 캔버스에 불투명하게 그린 뒤 통째로 투명하게
    local tmp
    local function drawPiece(cx, cy, ang, flower, alpha, scale, noShadow)
        alpha = alpha or 1
        if alpha >= 0.999 then return drawPieceRaw(cx, cy, ang, flower, 1, scale, noShadow) end
        local size = 64
        if not tmp then
            tmp = G.newCanvas(size, size, { dpiscale = 1 })
            tmp:setFilter("nearest", "nearest")
        end
        cx, cy = math.floor(cx + 0.5), math.floor(cy + 0.5)
        local fx, fy = 0, 0
        G.push("all")
        G.setCanvas(tmp)
        G.origin()
        G.clear(0, 0, 0, 0)
        drawPieceRaw(size / 2 + fx, size / 2 + fy, ang, flower, 1, scale, noShadow)
        G.pop()
        G.setColor(1, 1, 1, alpha)
        G.draw(tmp, math.floor(cx) - size / 2, math.floor(cy) - size / 2)
    end
    self.drawPiece = function(_, ...) drawPiece(...) end

    -- 고정 보드(되짚기/돌아보기) : o = { discId, angle, cell, cellScale, cellAlpha }
    function self:drawStaticPieces(owners, flowers, A, o)
        for cellId = 1, #geo.cells do
            local owner = owners[cellId]
            local sw = type(owner) == "string" and owner:match("^swept_(%a+)$")
            if sw and flowers[sw] then                       -- 빗자루로 쓸어 낸 칸: 쓴 사람의 꽃을 희미하게 (예약된 자리)
                local cx, cy, ang = geo:getPieceTransform(cellId, o and o.discId, o and o.angle or 0, A)
                drawPiece(cx, cy, ang, flowers[sw], 0.22, 0.9)
            elseif owner and flowers[owner] then
                local cx, cy, ang = geo:getPieceTransform(cellId, o and o.discId, o and o.angle or 0, A)
                local sc, al = 1, 1
                if o and o.cell == cellId then sc = o.cellScale; al = o.cellAlpha end
                drawPiece(cx, cy, ang, flowers[owner], al, sc)
                if o and o.glowCell == cellId then          -- 잔상: 갓 놓은 말을 밝게 (같은 그림을 더하기 섞기로 한 번 더)
                    G.setBlendMode("add")
                    drawPieceRaw(cx, cy, ang, flowers[owner], o.glow or 0.4, sc, true)
                    G.setBlendMode("alpha")
                end
            end
        end
    end

    -- 돌린 각도 원형 화살표 (말 위 레이어): 옮겨진 말이 있던 자리 중앙에서 꼬리가 시작해 옮겨진 자리 중앙에 머리 끝이 닿음
    -- cell = 돌리기 전 그 말의 칸. 그 원판 위의 말이 아니면 원판 안쪽 둘레(위쪽 기준)에 그림
    -- 흰 선 1px + 진한 회색 테두리 1px
    function self:drawRotateArrow(discId, angle, flower, A, alpha, cell)
        if not discId or not flower or math.abs(angle) < 0.015 then return end
        alpha = alpha or 1
        local d = geo.discs[discId]
        local sx, sy = geo:toScreen(d.x, d.y, A)
        local r, a0 = A.R * 0.62, -PI / 2
        if cell and geo.cells[cell] and geo:getSlotInDisc(discId, cell) then
            local c = geo.cells[cell]
            local cx, cy = geo:toScreen(c.x, c.y, A)
            local rr = math.sqrt((cx - sx) ^ 2 + (cy - sy) ^ 2)
            if rr > 2 then r, a0 = rr, (math.atan2 or math.atan)(cy - sy, cx - sx) end
        end
        local dir = (angle > 0) and 1 or -1
        local a1 = a0 + angle
        local ha = math.min(5 / r, math.abs(angle) * 0.6)                 -- 머리가 차지하는 각도
        local ae = a1 - dir * ha                                          -- 몸통 끝 = 머리 밑
        local span = ae - a0
        local n = math.max(2, math.ceil(math.abs(span) / 0.12))
        local pts = {}
        for k = 0, n do
            local t = a0 + span * k / n
            pts[#pts + 1] = sx + math.cos(t) * r; pts[#pts + 1] = sy + math.sin(t) * r
        end
        local tipx, tipy = sx + math.cos(a1) * r, sy + math.sin(a1) * r
        local bx, by = sx + math.cos(ae) * r, sy + math.sin(ae) * r
        local nx, ny = math.cos(ae), math.sin(ae)
        local head = { tipx, tipy, bx + nx * 3, by + ny * 3, bx - nx * 3, by - ny * 3 }
        G.setLineJoin("bevel")
        G.setColor(0.36, 0.36, 0.40, alpha)
        if #pts >= 4 then G.setLineWidth(3); G.line(pts) end
        G.setLineWidth(2); G.polygon("line", head)
        G.setColor(1, 1, 1, alpha)
        if #pts >= 4 then G.setLineWidth(1); G.line(pts) end
        G.polygon("fill", head)
        G.setLineWidth(1)
    end

    -- 지금 고른 원판의 화살표 (게임·돌아보기 직접 두기 보드에서 말 위에 그림)
    function self:drawSelectionArrow(game, A)
        local S = self.sel
        if game.state == "gameover" or not S.id or S.alpha < 0.05 then return end
        self:drawRotateArrow(S.id, game.visualAngle or 0, game.flowers[game.currentPlayer], A, S.alpha, game.pendingCell)
    end

    -- 잔상: 그 턴에 돌린 원판을 게임에서 돌릴 때와 똑같이 (색 원판 + 돌아간 만큼 부채꼴 + 눈금)
    -- angle 을 주면 그 각도로 (돌아가는 도중), 없으면 다 돌아간 각도로
    function self:drawGhostDisc(discId, steps, flower, A, angleNow)
        if not discId or not steps or steps == 0 or not flower then return end
        local d = geo.discs[discId]
        local sx, sy = geo:toScreen(d.x, d.y, A)
        local R = A.R
        local acol, fcol, ocol = Flowers.borderColor(flower), flower.color, overlayColor(flower)
        local angle = angleNow or (steps * Geometry.STEP_ANGLE)
        boardStencil(A); G.setStencilTest("greater", 0)
        setC(ocol, (Config.selection.alpha or 0.5)); G.circle("fill", sx, sy, R, 64)
        G.setBlendMode("add"); setC(ocol, Config.selection.glow or 0.12); G.circle("fill", sx, sy, R, 64)
        G.setBlendMode("alpha")
        setC(fcol, 0.45); G.arc("fill", "pie", sx, sy, R, -PI / 2, -PI / 2 + angle, 64)      -- 원판 전체 크기 케이크
        G.setStencilTest()
        setC(acol, 1); G.arc("line", "pie", sx, sy, R, -PI / 2, -PI / 2 + angle, 64)
        G.circle("line", sx, sy, R, 96)
        for k = 0, 5 do
            local ta = k * PI / 3 + angle
            G.line(sx + math.cos(ta) * R * 0.84, sy + math.sin(ta) * R * 0.84, sx + math.cos(ta) * R, sy + math.sin(ta) * R)
        end
        setC(fcol, 1); G.circle("fill", sx, sy, 2, 12)
        setC(acol, 1); G.circle("line", sx, sy, 2.5, 12)
    end

    function self:setView(turns, idx)
        local V = self.view
        if not idx or not turns then V.idx = nil; V.turns = nil; V.anim = nil; return end
        if V.idx ~= idx or V.turns ~= turns then
            local motion = effQuality(self) ~= "none"
            if motion and V.turns == turns and V.idx and math.abs(idx - V.idx) == 1
               and turns[math.max(idx, V.idx)] then
                local fwd = idx > V.idx
                local ti = fwd and idx or V.idx
                local prev = turns[ti - 1]
                V.anim = { fwd = fwd, t = 0, turn = turns[ti], base = prev and prev.owners or {} }
            else
                V.anim = nil
            end
            V.idx, V.turns = idx, turns
        end
    end

    function self:drawView(flowers, A)
        local V = self.view
        if not V.idx then return end
        local a = V.anim
        if not a then
            local T = V.turns[V.idx]
            local o
            if self.ghost then                                    -- 잔상: 돌린 원판 + 갓 놓은 말
                self:drawGhostDisc(T.discId, T.steps, flowers[T.player], A)
                if T.cell then
                    local c = T.cell
                    if T.discId and T.steps then c = geo:rotateCell(T.discId, c, T.steps) end
                    o = { glowCell = c, glow = 0.14 + 0.06 * math.sin(self.time * 4) }      -- 살짝만 밝게
                end
            end
            if self.showBarriers then self:drawBarriers(A, V.turns, V.idx) end   -- 결계는 말 뒤 레이어
            self:drawStaticPieces(T.owners, flowers, A, o)
            if self.ghost and T.discId and T.steps then self:drawRotateArrow(T.discId, T.steps * Geometry.STEP_ANGLE, flowers[T.player], A, nil, T.cell) end
            return
        end
        local T = a.turn
        local D, Rt = Config.replay.dropTime, Config.discRotate.time
        local owners = {}
        for k, v in pairs(a.base) do owners[k] = v end
        if T.cell then owners[T.cell] = T.player end      -- (판이 가득 찬 뒤에는 말 없이 돌리기만)
        local steps = (T.steps or 0) * Geometry.STEP_ANGLE
        local angle, cs, ca = 0, 1, 1
        if a.fwd then
            if a.t < D then
                local e = smooth(a.t / D)
                cs, ca = 1 + 0.35 * (1 - e) * (1 - e), math.min(1, e * 2)
            elseif T.discId then
                angle = steps * smooth((a.t - D) / Rt)
            end
        else
            if T.discId and a.t < Rt then
                angle = steps * (1 - smooth(a.t / Rt))
            else
                local e = smooth((a.t - (T.discId and Rt or 0)) / D)
                cs, ca = 1 + 0.35 * e, 1 - e
            end
        end
        -- 잔상: 원판이 돌기 시작하는 순간부터 돌아가는 각도 그대로 표시
        if self.ghost and T.discId and math.abs(angle) > 0.001 then
            self:drawGhostDisc(T.discId, T.steps, flowers[T.player], A, angle)
        end
        if self.showBarriers then self:drawBarriers(A, V.turns, (a.fwd and effQuality(self) == "high") and V.idx - 1 or V.idx) end   -- 앞으로: 돌고 난 뒤 결계가 바뀜 (말 뒤 레이어)
        self:drawStaticPieces(owners, flowers, A,
            { discId = T.discId, angle = angle, cell = T.cell, cellScale = cs, cellAlpha = ca })
        if self.ghost and T.discId and math.abs(angle) > 0.001 then self:drawRotateArrow(T.discId, angle, flowers[T.player], A, nil, T.cell) end
    end

    -- ======================================================================
    -- 효과(파티클)
    -- ======================================================================
    local function spawn(p) self.fx[#self.fx + 1] = p end

    local function spawnDust(x, y)
        spawn({ frames = { "fx/dust_0.png", "fx/dust_1.png", "fx/dust_2.png" }, x = x - 5, y = y - 2, t = 0, life = 0.3 })
        spawn({ frames = { "fx/dust_0.png", "fx/dust_1.png", "fx/dust_2.png" }, x = x + 3, y = y + 1, t = -0.05, life = 0.3 })
    end

    local function spawnBloom(x, y, flower, R)
        local rnd = love.math.newRandomGenerator(os.time())
        for i = 1, Config.bloom.petals do
            local a = rnd:random() * TWO_PI
            local sp = 25 + rnd:random() * 55
            spawn({ img = Assets.flower(flower, "petal_" .. (i % 3)), x = x, y = y,
                vx = math.cos(a) * sp, vy = math.sin(a) * sp - 20, g = 40, drag = 1.6,
                t = 0, life = 1.4 + rnd:random() * 0.8, spin = (rnd:random() - 0.5) * 6 })
        end
        for i = 1, Config.bloom.sparkles do
            local a = rnd:random() * TWO_PI
            local r = R * (0.5 + rnd:random() * 1.1)
            spawn({ frames = { "fx/sparkle_0.png", "fx/sparkle_1.png", "fx/sparkle_2.png", "fx/sparkle_3.png", "fx/sparkle_1.png" },
                x = x + math.cos(a) * r - 3, y = y + math.sin(a) * r - 3, t = -rnd:random() * 0.6, life = 0.6 })
        end
        spawn({ ring = true, x = x, y = y, t = 0, life = 0.45, r0 = 6, r1 = R * 1.3 })
    end

    function self:updateFx(dt)
        local keep = {}
        for _, p in ipairs(self.fx) do
            p.t = p.t + dt
            if p.t >= 0 then
                if p.vx then
                    local k = math.max(0, 1 - (p.drag or 0) * dt)
                    p.vx, p.vy = p.vx * k, p.vy * k + (p.g or 0) * dt
                    p.x, p.y = p.x + p.vx * dt, p.y + p.vy * dt
                end
            end
            if p.t < p.life then keep[#keep + 1] = p end
        end
        self.fx = keep
    end

    function self:drawFx()
        for _, p in ipairs(self.fx) do
            if p.t >= 0 then
                local k = p.t / p.life
                if p.ring then
                    G.setColor(1, 1, 0.9, 0.8 * (1 - k))
                    G.circle("line", p.x, p.y, p.r0 + (p.r1 - p.r0) * smooth(k), 48)
                elseif p.frames then
                    local im = Assets.img(p.frames[math.min(#p.frames, math.floor(k * #p.frames) + 1)])
                    if im then G.setColor(1, 1, 1, 1); G.draw(im, math.floor(p.x), math.floor(p.y)) end
                elseif p.img then
                    local tc = p.tint or { 1, 1, 1 }
                    G.setColor(tc[1], tc[2], tc[3], math.min(1, (1 - k) * 2.5))
                    local ang = math.floor(p.t * p.spin * 2) * (PI / 2)   -- 90° 단위로 회전 (도트 유지)
                    G.draw(p.img, math.floor(p.x), math.floor(p.y), ang, 1, 1, p.img:getWidth() / 2, p.img:getHeight() / 2)
                end
            end
        end
    end

    -- ======================================================================
    -- 말 그리기 (게임)
    -- ======================================================================
    -- 자유 보드의 이벤트: 말을 지우면 꽃잎이 펑 터졌다가 파스스 흩어짐
    local function freeEvents(game, A)
        local F = game.free
        if not F or #F.events == 0 then return end
        for _, ev in ipairs(F.events) do
            local cx, cy = geo:getPieceTransform(ev.cell, nil, 0, A)
            if ev.kind == "pop" and game.flowers[ev.owner] then
                local fl = game.flowers[ev.owner]
                for k = 1, 9 do
                    local a = k / 9 * 2 * PI + love.math.random() * 0.6
                    local sp = 60 + love.math.random() * 70
                    self.fx[#self.fx + 1] = { img = Assets.flower(fl, "petal_" .. (k % 3)), x = cx, y = cy,
                        vx = math.cos(a) * sp, vy = math.sin(a) * sp * 0.7 - 20, g = 55, drag = 3.2,
                        t = -love.math.random() * 0.05, life = 0.9 + love.math.random() * 0.7, spin = (love.math.random() - 0.5) * 6 }
                end
                self.fx[#self.fx + 1] = { ring = true, x = cx, y = cy, t = 0, life = 0.3, r0 = 4, r1 = A.R * 0.6 }
            end
            spawnDust(cx, cy + 4)
        end
        F.events = {}
    end

    function self:drawPieces(game, A)
        freeEvents(game, A)
        local over = (game.state == "gameover" and game.bloomDisc)
        local absorb, tx, ty = 0, 0, 0
        local absorbed = {}
        if over then
            absorb = math.min(1, game.bloomT / Config.bloom.absorbTime)
            local d = geo.discs[game.bloomDisc]
            tx, ty = geo:toScreen(d.x, d.y, A)
            for si = 1, 6 do absorbed[d.slots[si]] = true end
        end

        -- 놓기 연출 감지
        if game.pendingCell ~= self.lastPending then
            if game.pendingCell then
                self.drop = { cell = game.pendingCell, t = 0 }
                local c = geo.cells[game.pendingCell]
                local x, y = geo:toScreen(c.x, c.y, A)
                spawnDust(x, y + 6)
            end
            self.lastPending = game.pendingCell
        end

        -- 위더메이트: 모든 말이 시들어(갈색으로 바래고 살짝 처짐) → 마른 꽃잎으로 부서져 떨어짐
        if game.stalemate then
            local WITHER = 0.9
            if game.bloomT < WITHER then
                local w = smooth(game.bloomT / WITHER)
                local dry = { 0.48, 0.38, 0.26 }
                for cellId = 1, #geo.cells do
                    local owner = game.owners[cellId]
                    if game.flowers[owner] then
                        local cx, cy, ang = geo:getPieceTransform(cellId, nil, 0, A)
                        local fl = game.flowers[owner]
                        local c = fl.color
                        local proxy = setmetatable({ color = { c[1] + (dry[1] - c[1]) * w, c[2] + (dry[2] - c[2]) * w, c[3] + (dry[3] - c[3]) * w } },
                            { __index = fl })
                        drawPiece(cx, cy + w * 2, ang, proxy, 1, 1 - 0.12 * w)
                    end
                end
            elseif not self.shattered then
                self.shattered = true
                for cellId = 1, #geo.cells do
                    local owner = game.owners[cellId]
                    if game.flowers[owner] then
                        local cx, cy = geo:getPieceTransform(cellId, nil, 0, A)
                        local fl = game.flowers[owner]
                        for k = 1, 6 do
                            local a = k / 6 * 2 * PI + love.math.random() * 0.8
                            local sp = 6 + love.math.random() * 12
                            self.fx[#self.fx + 1] = { img = Assets.flower(fl, "petal_" .. (k % 3)), x = cx, y = cy,
                                vx = math.cos(a) * sp, vy = math.sin(a) * sp * 0.5, g = 34, drag = 1.6,
                                tint = { 0.66, 0.54, 0.38 },                    -- 마른 꽃잎 색
                                t = -love.math.random() * 0.25, life = 1.5 + love.math.random() * 0.7, spin = (love.math.random() - 0.5) * 3 }
                        end
                        spawnDust(cx, cy + 4)
                    end
                end
            end
            return
        end
        self.shattered = false

        for cellId = 1, #geo.cells do
            local owner = game.owners[cellId]
            local sw = type(owner) == "string" and owner:match("^swept_(%a+)$")
            if sw and cellId ~= game.pendingCell then      -- 빗자루로 쓸어 낸 칸: 쓴 사람의 꽃을 희미하게 (그 사람의 다음 턴에 놓을 자리)
                local cx, cy, ang = geo:getPieceTransform(cellId, game.selectedDiscId, game.visualAngle, A)
                if not over then drawPiece(cx, cy, ang, game.flowers[sw], 0.22 + 0.06 * math.sin(self.time * 3), 0.9) end
            elseif owner and not sw and not (game.pendingBroom and cellId == game.pendingCell) then      -- 빗자루로 치울 상대 말은 숨김
                local cx, cy, ang = geo:getPieceTransform(cellId, game.selectedDiscId, game.visualAngle, A)
                local sc = 1
                if over and absorbed[cellId] then
                    local e = smooth(absorb)
                    cx, cy = cx + (tx - cx) * e, cy + (ty - cy) * e
                    sc = 1 - e
                end
                if sc > 0.05 then drawPiece(cx, cy, ang, game.flowers[owner], 1, sc) end
            end
        end
        if over then return end

        local hov = game.hoveredCellId
        if hov and hov ~= game.pendingCell then
            local cx, cy, ang = geo:getPieceTransform(hov, nil, 0, A)
            drawPiece(cx, cy, ang, game.flowers[game.currentPlayer], 0.35, 1, true)
        end

        if game.pendingCell then
            local d = self.drop
            local sc, al = 1, 1
            if d.cell == game.pendingCell and d.t < 1 then
                local e = smooth(d.t)
                sc = Config.piece.dropScale + (1 - Config.piece.dropScale) * e
                al = math.min(1, 0.4 + e)
            else
                al = 0.82 + 0.18 * (0.5 + 0.5 * math.sin(self.time * 6))
            end
            local cx, cy, ang = geo:getPieceTransform(game.pendingCell, game.selectedDiscId, game.visualAngle, A)
            if game.pendingBroom then al = al * 0.3 end       -- 빗자루: 쓸어 낸 자리 (이번 턴엔 놓지 않음)
            drawPiece(cx, cy - (sc - 1) * 6, ang, game.flowers[game.currentPlayer], al, sc)
        end
    end

    -- ======================================================================
    -- 핀
    -- ======================================================================
    -- (x, y) = 바늘 끝. mode = "home" | "drag" | "placed" | "stuck"(박힘)
    local needleTop
    local function drawPin(x, y, flower, alpha, mode)
        x = math.floor(x + 0.5) + (Config.pin.offsetX or 0)      -- 핀 그림 위치 보정 (도트)
        y = math.floor(y + 0.5) + (Config.pin.offsetY or 0)
        local head, line, shine = Assets.img("pin/head.png"), Assets.img("pin/head_line.png"), Assets.img("pin/shine.png")
        local needle, shadow, hole = Assets.img("pin/needle.png"), Assets.img("pin/shadow.png"), Assets.img("pin/hole.png")
        local lift = (mode == "drag") and 7 or ((mode == "home") and 3 or ((mode == "placed") and 2 or 0))
        G.setColor(1, 1, 1, alpha)
        if shadow then G.draw(shadow, x - 4 + math.floor(lift / 2), y - 1) end
        local ty = y - lift                       -- 바늘 끝 위치
        local nh = needle and needle:getHeight() or 10
        local hc                                  -- 머리 가운데 y
        if mode == "stuck" then
            if hole then G.draw(hole, x - 2, y - 1) end
            local show = 4
            if needle then
                needleTop = needleTop or G.newQuad(0, 0, needle:getWidth(), show, needle:getWidth(), nh)
                G.draw(needle, needleTop, x - 1, ty - show)
            end
            hc = ty - show - 2
        else
            if needle then G.draw(needle, x - 1, ty - nh + 1) end
            hc = ty - nh - 1
        end
        if not head then setC(flower.color, alpha); G.circle("fill", x, hc, 4, 12); return end
        local hw = head:getWidth()
        local hx, hy = x - math.floor(hw / 2), hc - math.floor(head:getHeight() / 2)
        setC(flower.color, alpha); G.draw(head, hx, hy)
        if line then setC(Flowers.borderColor(flower), alpha); G.draw(line, hx, hy) end
        if shine then G.setColor(1, 1, 1, alpha); G.draw(shine, hx, hy) end
    end

    function self:drawPins(game, A)
        local P = Pixel.PX
        local pulse = 0.5 + 0.5 * math.sin(self.time * 5)
        for _, p in ipairs({ "red", "blue" }) do
            local pin = game.pins[p]
            if pin.visible then
                local flower = game.flowers[p]
                local b = Flowers.borderColor(flower)
                local usable = game:pinUsable(p)
                for _, discId in ipairs(pin.eligible) do
                    local disc = geo.discs[discId]
                    local dcx, dcy = geo:toScreen(disc.x, disc.y, A)
                    setC(overlayColor(flower), 0.18 + 0.12 * pulse)
                    G.circle("fill", dcx, dcy, A.R, 64)
                    setC(b, 1)
                    G.circle("line", dcx, dcy, A.R - 1 - math.floor(pulse * 2), 96)
                end
                local x, y = pin.x / P, pin.y / P
                if pin.mode == "placed" then
                    setC(b, 0.6 + 0.4 * pulse)
                    G.circle("line", x, y, 5 + pulse * 2, 20)
                end
                drawPin(x, y, flower, usable and 1 or 0.45, pin.mode == "placed" and "placed" or pin.mode)
            end
        end
    end

    -- 핀 안내 글자 (화면 좌표, 캔버스 밖)
    function self:drawOverlay(game, L)
        if game.state == "gameover" or game.viewIdx then return end
        local sw, sh = love.graphics.getDimensions()
        local port = sh > sw * 1.15
        local font = Fonts.get(port and 1 or (Config.pin.textScale or 2))
        local gap = font:getHeight() + 6
        for _, p in ipairs({ "red", "blue" }) do
            local pin = game.pins[p]
            if pin.visible then
                local usable = game:pinUsable(p)
                local y0 = pin.y + 4 * Pixel.PX
                if pin.mode == "home" and port then
                    -- 세로 화면: 가장 왼쪽 핀의 왼쪽에 글자 (보드 위 하늘, 핀과 안 겹침)
                    local leftmost = true
                    for _, q in ipairs({ "red", "blue" }) do
                        local o = game.pins[q]
                        if q ~= p and o.visible and o.mode == "home" and o.x < pin.x then leftmost = false end
                    end
                    if leftmost then
                        local tx, ty = pin.x - 6 * Pixel.PX, pin.y - Config.pin.headLift * Pixel.PX * 0.5 - gap
                        Fonts.printOutlined(font, "꽃 피우기 핀", tx, ty, "right",
                            { 0.95, 0.97, 1, usable and 1 or 0.5 }, { 0.03, 0.05, 0.04, usable and 1 or 0.5 }, 2)
                        Fonts.printOutlined(font, usable and "원판 중앙으로" or "상대 차례예요", tx, ty + gap, "right",
                            { 0.8, 0.85, 0.8, usable and 1 or 0.5 }, { 0.03, 0.05, 0.04, usable and 1 or 0.5 }, 2)
                    end
                elseif pin.mode == "home" then
                    Fonts.printOutlined(font, "꽃 피우기 핀", pin.x, y0, "center",
                        { 0.95, 0.97, 1, usable and 1 or 0.5 }, { 0.03, 0.05, 0.04, usable and 1 or 0.5 }, 2)
                    Fonts.printOutlined(font, usable and (port and "원판 중앙으로" or "원판 중앙으로 끌어가세요") or (port and "상대 차례예요" or "상대 차례에는 못 꽂아요"), pin.x, y0 + gap, "center",
                        { 0.8, 0.85, 0.8, usable and 1 or 0.5 }, { 0.03, 0.05, 0.04, usable and 1 or 0.5 }, 2)
                elseif pin.mode == "placed" then
                    Fonts.printOutlined(font, "Enter 또는 클릭!", pin.x, y0, "center",
                        { 1, 1, 1, 1 }, { 0.03, 0.05, 0.04, 1 }, 2)
                end
            end
        end
    end

    -- ======================================================================
    -- 꽃 피우기
    -- ======================================================================
    -- 꽃 한 송이(32x32)의 도트 한 칸 크기 = 화면 px.  화면 도트(Pixel.PX)의 정수배로 하면 0.8 처럼 1 미만은 표현이 안 되므로
    -- 꽃은 배경 도트 캔버스 밖(화면 해상도)에서 그림: 화면 px 단위로 정수 반올림 → 모든 도트가 같은 크기로 또렷함
    local function bloomPx(A)
        local B = Config.bloom
        local PX = Pixel.PX
        local m = B.pixelMul
        if type(m) == "number" then return math.max(1, math.floor(PX * m + 0.5)) end
        return math.max(1, math.floor(PX * B.radius * 2 * A.R * (B.mul or 1) / 32 + 0.5))
    end
    self.bloomMul = function(_, A) return bloomPx(A) / Pixel.PX end

    function self:drawBloom(game, A)
        self._bloom = nil
        if not game.bloomDisc then self.bloomSpawned = false; return end
        local B = Config.bloom
        local disc = geo.discs[game.bloomDisc]
        local dcx, dcy = geo:toScreen(disc.x, disc.y, A)
        local flower = game.flowers[game.winner]
        local g = (game.bloomT - B.absorbTime) / B.growTime
        if g > 0 then
            if not self.bloomSpawned then
                self.bloomSpawned = true
                spawnBloom(dcx, dcy, flower, A.R)
            end
            g = math.min(1, g)
            local name = (g < 0.22) and "grow_0" or ((g < 0.45) and "grow_1" or ((g < 0.68) and "grow_2" or "bloom"))
            local k = bloomPx(A)
            if g < 1 then k = k * (0.55 + 0.45 * easeOutBack(g)) end
            self._bloom = { x = dcx * Pixel.PX, y = dcy * Pixel.PX, flower = flower, name = name, k = k, g = g }
        end
        if g <= 0 then drawPin(dcx, dcy, flower, 1, "stuck") end   -- 꽃이 피기 시작하면 핀은 꽃 속으로
    end

    function self:drawBloomScreen()
        local b = self._bloom
        if not b then return end
        G.setColor(1, 1, 0.9, 0.18 * b.g)
        G.circle("fill", b.x, b.y, 16 * b.k * 1.05, 48)
        Flowers.draw(b.flower, b.name, b.x, b.y, b.k, 1)
        G.setColor(1, 1, 1, 1)
    end

    -- ======================================================================
    function self:update(dt)
        self.dt = dt
        self.time = self.time + dt
        if self.drop.t < 1 then self.drop.t = math.min(1, self.drop.t + dt / Config.piece.dropTime) end
        local V = self.view
        if V.anim then
            V.anim.t = V.anim.t + dt
            local T = V.anim.turn
            local total = Config.replay.dropTime + (T.discId and Config.discRotate.time or 0)
            if V.anim.t >= total then V.anim = nil end
        end
        if self.nameT < 1 then
            local d = Config.flowerName.duration
            self.nameT = math.min(1, self.nameT + dt / d)
        end
        self:updateFx(dt)
    end

    -- 게임 화면 전체
    function self:draw(game, L)
        local A = Pixel.art(L)
        self.quality = game.viewIdx and "mid" or "high"      -- 일반 플레이는 고퀄리티, 되짚기로 과거를 볼 때는 중퀄리티(약식)
        Pixel.begin()
        self:drawBackground(A)
        self:drawBackdrop(game, A)
        self:drawBoardOnly(A)
        if game.viewIdx then
            self:setView(game.viewTurns, game.viewIdx)
            self:drawView(game.flowers, A)
        else
            self:setView(nil)
            self:drawDiscIndicators(game, A)
            self:drawGameBarriers(game, A)   -- 결계는 말 뒤 레이어
            self:drawPieces(game, A)
            self:drawSelectionArrow(game, A)
            self:drawBloom(game, A)
            self:drawPins(game, A)
            self:drawHoverDash(game, A)
            self:drawBarrierShards(A)
        end
        -- 승리: 이긴 꽃의 꽃잎이 화면 위에서 흩날림
        if game.state == "gameover" and Config.victory.confetti and game:getVictorySlide() > 0 then
            self._conf = (self._conf or 0) + (self.dt or 0) * 9
            local fl = game.flowers[game.winner]
            while self._conf >= 1 do
                self._conf = self._conf - 1
                local x = love.math.random() * A.w
                self.fx[#self.fx + 1] = { img = Assets.flower(fl, "petal_" .. love.math.random(0, 2)), x = x, y = -4,
                    vx = (love.math.random() - 0.5) * 12, vy = 14 + love.math.random() * 12, g = 2, drag = 0.1,
                    t = 0, life = A.h / 18 + 2, spin = (love.math.random() - 0.5) * 3 }
            end
        end
        self:drawLight(A)
        self:drawFx()
        Pixel.finish()
        if not game.viewIdx then self:drawBloomScreen() end
        self:drawOverlay(game, L)
    end

    return self
end

return Renderer
