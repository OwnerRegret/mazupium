-- src/garden.lua
-- ============================================================================
-- 꽃 선택 화면 — 게임 화면과 같은 배경(src/scene.lua)의 들판
--   들판에 꽃 11송이가 심겨 있고(이름은 흰 글씨), 끌어서 아래 두 바구니에 담는다.
--   왼쪽 바구니 = 플레이어 1, 오른쪽 = 플레이어 2.
--   [게임 시작] → 바구니가 아래로 사라지고, 남은 꽃은 꽃잎이 되어 흩어지고, 보드가 올라온다.
--   위치/크기 수정: src/config.lua Config.garden (또는 config JSON 의 garden)
--   그림 단위: 게임 화면과 같은 도트 배율(Pixel.PX)
-- ============================================================================

local Config  = require("src.config")
local Fonts   = require("src.fonts")
local Flowers = require("src.flowers")
local Assets  = require("src.assets")
local Pixel   = require("src.pixel")
local Scene   = require("src.scene")
local W       = require("src.widgets")

local Garden = {}
-- 랜덤: 물뿌리개(garden/watering_can.png). 바구니에 담으면 게임을 시작할 때 꽃이 무작위로 정해짐. 양쪽 바구니에 다 담을 수 있음
Garden.RANDOM = { key = "random", name = "랜덤", random = true, color = { 0.62, 0.84, 0.96 }, edge = { 0.16, 0.33, 0.50 } }
local RANDOM = Garden.RANDOM
local CAN = "garden/watering_can.png"
-- 물뿌리개를 바구니에 담으면: 바구니 위에서 기울여 물을 붓고 → 새싹이 뿅 (무한한 가능성). 시간(초)
local POUR_IN, POUR_WATER0, POUR_WATER1, SPROUT_AT, POUR_END = 0.15, 0.15, 0.80, 0.70, 1.05
local G = love.graphics

local function smooth(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end
local function easeOutBack(t)
    t = math.max(0, math.min(1, t))
    local c1, c3 = 1.70158, 2.70158
    return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end
local function img(rel) return Assets.img(rel) end
local function draw(rel, x, y)
    local im = img(rel)
    if im then G.draw(im, math.floor(x), math.floor(y)) end
    return im
end
-- 바구니·집은 꽃은 배경 도트 캔버스 밖에서 화면 해상도로 그림. 위치를 '화면 픽셀' 단위로 맞춰서
-- (도트 단위로 끊기지도, 도트 폭이 들쭉날쭉해지지도 않게) 움직이는 내내 도트 크기가 일정함
local function snapPx(v) return math.floor(v * Pixel.PX + 0.5) / Pixel.PX end
local function drawF(rel, x, y)
    local im = img(rel)
    if im then G.draw(im, snapPx(x), snapPx(y)) end
end
local function toArt(x, y) return x / Pixel.PX, y / Pixel.PX end

function Garden.new()
    local self = {
        assigned = { red = nil, blue = nil },
        drag = nil,            -- { flower, x, y, vx } (도트 좌표)
        time = 0,
        plantT = { red = 1, blue = 1 },
        order = "p1",         -- 인공지능 대전의 선공: "p1" | "p2" | "random"
        fx = {},               -- 흙먼지
        petals = {},           -- 시작할 때 흩어지는 꽃잎
        flies = nil,
        hover = nil,
        leave = nil,           -- { t = 0.. } 시작 연출 중
    }
    local C = Config.garden
    Flowers.prewarm({ -8, -4, 0, 4, 8 })          -- 들판 꽃 흔들림 프레임을 미리 만들어 둠 (처음 호버할 때 끊기지 않게)

    function self:isTaken(f) return self.assigned.red == f or self.assigned.blue == f end
    function self:canStart() return self.assigned.red ~= nil and self.assigned.blue ~= nil end
    function self:isLeaving() return self.leave ~= nil end

    -- ---------------------------------------------------------------
    -- 배치 (도트 좌표)
    -- ---------------------------------------------------------------
    function self:layout()
        local sw, sh = love.graphics.getDimensions()
        if sh > sw * 1.15 then Pixel.setScale(Pixel.uiScale(sw, sh), sw, sh) end      -- 세로: 꽃밭은 보드보다 작은 배율
        local w, h = Pixel.w, Pixel.h
        self.extraLift = (h > w * 1.15) and 26 or 0       -- 세로 화면은 바구니·물뿌리개를 더 위로
        local n = #Flowers.list
        local sp = (w * C.arcRx) * math.rad(C.arcSpread) / n * math.cos(math.rad(C.arcSpread) / 2)   -- 부채꼴 가장자리의 꽃 간격(도트)
        if h > w * 1.15 then           -- 세로 화면: 2줄 x 6칸 격자
            local cols = 6
            return { w = w, h = h, sp = w / cols, n = n, portrait = true, cols = cols,
                     rootY = math.floor(h * 0.44), rowGap = math.floor(h * 0.19), bw = 44, bh = 30,
                     basketTop = h - 30 - C.basketLift - 26 }
        end
        local bw, bh = 44, 30          -- 바구니 몸통(그림은 위 10도트 손잡이 포함 44x40)
        return { w = w, h = h, sp = sp, n = n, x0 = (w - sp * n) / 2,
                 rootY = math.floor(h * C.rowY), bw = bw, bh = bh,
                 basketTop = h - bh - C.basketLift }
    end

    -- 꽃 i 의 자리. 꽃송이는 부채꼴(방사형)로 퍼져 있고, 줄기는 중심 쪽으로 살짝 기울어 땅에 닿음
    -- 반환: 꽃송이 x, 줄기 길이, 꽃송이 y, 뿌리 x, 뿌리 y
    function self:slot(i, Lg)
        if Lg.portrait then
            local col, row = (i - 1) % Lg.cols, math.floor((i - 1) / Lg.cols)
            local stemH = (i % 2 == 0) and C.stemLong or C.stemShort
            local hx = (col + 0.5) * Lg.sp
            local ry = Lg.rootY + row * Lg.rowGap
            local hy = ry - stemH - 7
            return math.floor(hx), stemH, math.floor(hy), math.floor(hx), math.floor(ry)
        end
        local a = math.rad(C.arcSpread) * ((i - 0.5) / Lg.n - 0.5)
        local stemH = (i % 2 == 0) and C.stemLong or C.stemShort
        local hx = Lg.w * 0.5 + Lg.w * C.arcRx * math.sin(a)
        local hy = Lg.rootY - stemH - 7 + C.arcRy * (1 - math.cos(a))
        local o = C.flowerOffset[Flowers.list[i].key]          -- 꽃 하나만 옮기기: config garden.flowerOffset
        if o then hx, hy = hx + o[1], hy + o[2] end
        local ta = a * C.stemTilt
        local len = stemH + 6
        return math.floor(hx), stemH, math.floor(hy), math.floor(hx - math.sin(ta) * len), math.floor(hy + math.cos(ta) * len)
    end

    -- 바구니가 내려간 거리(도트): 당겨진 만큼 + 시작할 때 완전히 내려가는 만큼
    function self:sinkOffset()
        local off = self.pullDisp or 0
        if self.leave then
            off = off + smooth((self.leave.t - C.sinkDelay) / C.sinkTime) * (30 + C.basketLift + 8 + (self.extraLift or 0))
        end
        return off
    end

    -- 바구니는 가운데 하나. 두 꽃이 양쪽 가장자리에 기울어 꽂힘
    function self:basketPos(p, Lg)
        return math.floor(Lg.w * 0.5), Lg.basketTop + self:sinkOffset()
    end
    local function lean(p) return (p == "red") and -1 or 1 end
    function self:basketFlower(p, Lg, grow)
        local bx, by = self:basketPos(p, Lg)
        local ax, ay = bx + lean(p) * C.basketSide, by + 5
        local th = lean(p) * C.basketTilt
        local L = C.basketStem * (grow or 1)
        return ax, ay, th, L, ax + math.sin(th) * (L + 6), ay - math.cos(th) * (L + 6)
    end

    local function hit(ax, ay, x, y, rx, ry) return math.abs(ax - x) <= rx and math.abs(ay - y) <= ry end

    -- 바구니 몸통 (도트): 여기를 잡고 아래로 당기면 시작
    function self:basketRect(Lg)
        local bx, by = self:basketPos("red", Lg)
        return { x = bx - Lg.bw / 2, y = by, w = Lg.bw, h = Lg.bh }
    end

    -- 물뿌리개(랜덤) 자리: 바구니 왼쪽 (도트, 그림 가운데). 바구니를 당겨도 따라 움직이지 않음 (시작할 때만 같이 내려감)
    function self:canPos(Lg)
        local bx, by = self:basketPos("red", Lg)
        by = by - (self.pullDisp or 0)
        return bx - Lg.bw / 2 - 26 + (C.canOffset and C.canOffset[1] or 0), by + 14 + (C.canOffset and C.canOffset[2] or 0)
    end
    function self:canHit(ax, ay, Lg)
        local cx, cy = self:canPos(Lg)
        return hit(ax, ay, cx, cy, 13, 9)
    end

    -- 붓는 중인 물뿌리개: 바구니 기준 도트 좌표. l = -1(왼쪽 바구니) / 1(오른쪽)
    -- 반환: 그림 가운데 x, y, 회전(라디안), 좌우 뒤집기, 주둥이 끝 x, y
    local function pourPose(l, t)
        local tilt = math.min(1, t / POUR_IN)
        local rot = -l * 0.62 * tilt                 -- 주둥이가 바구니 쪽으로 기울어짐
        local sx = -l                                -- 그림의 주둥이는 오른쪽 → 오른쪽 바구니는 뒤집음
        local cx, cy = l * (C.basketSide + 15), -24
        local ox, oy = sx * 10, -5                   -- 그림 가운데 → 주둥이 끝
        local c, sn = math.cos(rot), math.sin(rot)
        return cx, cy, rot, sx, cx + ox * c - oy * sn, cy + ox * sn + oy * c
    end
    self.pourPose = pourPose

    -- 인공지능 대전: 선공 고르기 버튼 (바구니 오른쪽, 화면 px). 1:1 대결이면 없음
    function self:orderButtons(Lg)
        if not self.p2Label or self.leave then return {} end
        local PX = Pixel.PX
        local bx = self:basketPos("red", Lg)
        local x = (bx + Lg.bw / 2 + 12) * PX
        -- 아래 끝을 물뿌리개(랜덤) 그림의 아래 끝에 맞춤
        local cx, cy = self:canPos(Lg)
        local im = img(CAN)
        local canBottom = (cy + (im and im:getHeight() / 2 or 7)) * PX
        local y = canBottom - (22 + 2 * 38 + 34)
        local f = Fonts.get(1)
        local out = {}
        for i, o in ipairs({ { "p1", "PLAYER 1" }, { "p2", self.p2Label }, { "random", "랜덤" } }) do
            local id = o[1]
            out[#out + 1] = { label = o[2], font = f, x = x, y = y + 22 + (i - 1) * 38, w = 150, h = 34,
                              active = (self.order == id), onClick = function() self.order = id end }
        end
        return out, x, y
    end

    -- 아티스트 인격: PLAYER 2 이름 위에 앉은 클로버 (누르면 설명 토글). 화면 px
    function self:cloverRect(w, h)
        if not self.p2Desc or not self.p2Label or self.leave then return nil end
        local lf = Fonts.get(C.sideLabelScale)
        local nf = Fonts.get(Lg.portrait and 3 or C.sideNameScale)
        local ly = h - C.sideBottom - nf:getHeight() - lf:getHeight() - 4
        local k = math.max(2, math.floor(Pixel.PX * 0.5))
        local s = 32 * k
        return { x = math.floor((w - C.sideMargin) - s), y = math.floor(ly - s + 2 * k), w = s, h = s, k = k }   -- 이름과 오른쪽 정렬
    end

    function self:backRect()
        return { x = 16, y = 14, w = 150, h = 44 }
    end

    function self:dropTarget(ax, ay, Lg)
        if ay < Lg.basketTop - C.dropMargin then return nil end
        return (ax < Lg.w * 0.5) and "red" or "blue"
    end

    -- ---------------------------------------------------------------
    -- 입력 (화면 좌표로 들어옴)
    -- ---------------------------------------------------------------
    function self:startLeave()
        if self.leave or not self:canStart() then return end
        self.drag = nil
        self.leave = { t = 0 }
        self.bdrag = nil
        local Lg = self:layout()
        local rnd = love.math.newRandomGenerator(os.time())
        for i, f in ipairs(Flowers.list) do
            if not self:isTaken(f) then
                local x, _, hy = self:slot(i, Lg)
                for k = 1, C.petalCount do
                    self.petals[#self.petals + 1] = {
                        img = Assets.flower(f, "petal_" .. rnd:random(0, 2)),
                        x = x + (rnd:random() - 0.5) * 14, y = hy + (rnd:random() - 0.5) * 14,
                        vx = (rnd:random() - 0.5) * 36, vy = -12 - rnd:random() * 22,
                        spin = (rnd:random() - 0.5) * 8, rot = rnd:random() * 6, t = 0,
                        life = 0.9 + rnd:random() * 0.6,
                    }
                end
            end
        end
        self.gone = {}
        for i, f in ipairs(Flowers.list) do if not self:isTaken(f) then self.gone[f] = true end end
    end

    function self:mousepressed(x, y, button)
        if button ~= 1 or self.leave then return nil end
        local Lg = self:layout()
        for _, b in ipairs(self:orderButtons(Lg)) do
            if W.inRect(x, y, b) then b.onClick(); return nil end
        end
        local cr = self:cloverRect(love.graphics.getDimensions())
        if cr and W.inRect(x, y, cr) then self.p2DescOpen = not self.p2DescOpen; return nil end
        local ax, ay = toArt(x, y)
        for _, p in ipairs({ "red", "blue" }) do
            local f = self.assigned[p]
            if f then
                local _, _, _, _, hx, hy = self:basketFlower(p, Lg, 1)
                if hit(ax, ay, hx, hy, 11, 12) then
                    self.assigned[p] = nil
                    self.drag = { flower = f, x = ax, y = ay, vx = 0 }
                    return nil
                end
            end
        end
        if self:canHit(ax, ay, Lg) then self.drag = { flower = RANDOM, x = ax, y = ay, vx = 0 }; return nil end
        local i = self:hoverIndex(ax, ay, Lg)
        if i then self.drag = { flower = Flowers.list[i], x = ax, y = ay, vx = 0 }; return nil end
        -- 바구니를 잡고 아래로 당기면 시작 (꽃 두 송이를 담았을 때만), 위로 당기면 전부 비우기
        local r = self:basketRect(Lg)
        local any = self.assigned.red or self.assigned.blue
        if any and ax >= r.x and ax <= r.x + r.w and ay >= r.y - 12 and ay <= r.y + r.h then
            self.bdrag = { gy = y, down = self:canStart() }
        end
        return nil
    end

    function self:hoverIndex(ax, ay, Lg)
        for pass = 1, 2 do          -- 앞줄(줄기 짧음)을 먼저 검사
            for i, f in ipairs(Flowers.list) do
                if (i % 2 == 1) == (pass == 1) and not self:isTaken(f) then
                    local x, _, hy = self:slot(i, Lg)
                    if hit(ax, ay, x, hy, 9, 12) then return i end
                end
            end
        end
        return nil
    end

    function self:mousemoved(x, y)
        self:layout()          -- 세로 화면: 꽃밭 배율로 되돌려 둠 (안 하면 끄는 꽃이 손가락과 다른 곳에 그려짐)
        if self.bdrag then
            local raw = (y - self.bdrag.gy) / Pixel.PX
            local T = C.pullThreshold
            if raw >= 0 then
                self.upLatched = false
                if not self.bdrag.down then raw = 0 end
                if not self.latched and raw >= T then self.latched = true; self.snapT = 0
                elseif self.latched and raw < T * 0.75 then self.latched = false end     -- 다시 올리면 꽃 선택으로
                self.pullTarget = self.latched and (T + C.pullSnap) or math.min(raw, T - 1)
            else
                -- 위로: 일정 거리 넘으면 '쑥' 걸리고, 놓으면 바구니를 비움
                self.latched = false
                local up = -raw
                if not self.upLatched and up >= T then self.upLatched = true
                elseif self.upLatched and up < T * 0.75 then self.upLatched = false end
                self.pullTarget = -(self.upLatched and (T + C.pullSnap) or math.min(up, T - 1))
            end
        end
        if self.drag then
            local ax, ay = toArt(x, y)
            self.drag.vx = self.drag.vx * 0.6 + (ax - self.drag.x) * 0.4
            self.drag.x, self.drag.y = ax, ay
        end
    end

    function self:mousereleased(x, y, button)
        if button == 1 and self.bdrag then
            self.bdrag = nil
            if self.upLatched then                     -- 위로 당겨 놓음: 바구니 비우기
                self.upLatched = false
                local Lg = self:layout()
                for _, p in ipairs({ "red", "blue" }) do
                    if self.assigned[p] then
                        local fx, fy = self:basketFlower(p, Lg, 1)
                        self.fx[#self.fx + 1] = { x = fx - 5, y = fy - 4, t = 0 }
                    end
                end
                self.assigned.red, self.assigned.blue = nil, nil
                self.pours = nil
                self.pullTarget = 0
            elseif self.latched then self:startLeave() else self.pullTarget = 0 end     -- 놓으면: 내려가며 시작 / 되돌아감
            return
        end
        if button ~= 1 or not self.drag then return end
        local Lg = self:layout()
        local ax, ay = toArt(x, y)
        local target = self:dropTarget(ax, ay, Lg)
        if target then
            self.assigned[target] = self.drag.flower
            self.plantT[target] = 0
            if self.drag.flower.random then
                self.pours = self.pours or {}
                self.pours[target] = { t = 0, drops = {}, next = 0, sprouted = false }
                self.plantT[target] = -1               -- 새싹은 물을 부은 뒤에 남
            end
            local fx, fy = self:basketFlower(target, Lg, 1)
            self.fx[#self.fx + 1] = { x = fx - 5, y = fy - 4, t = 0 }
            self.fx[#self.fx + 1] = { x = fx + 1, y = fy - 3, t = -0.06 }
        end
        self.drag = nil
    end

    -- 키보드: 시작
    function self:keyStart() self:startLeave() end     -- 키보드 단축: 바로 시작
    function self:resetPull() self.latched, self.upLatched, self.pullDisp, self.pullTarget, self.bdrag = false, false, 0, 0, nil end

    -- ---------------------------------------------------------------
    -- update. 시작 연출이 끝나면 true 를 돌려줌 (main 이 보드 게임으로 넘어감)
    -- ---------------------------------------------------------------
    function self:update(dt)
        self.time = self.time + dt
        -- 바구니 당김: 목표 위치로 빠르게 따라감 (고정되는 순간 '쑥' 들어감)
        self.pullTarget = self.pullTarget or 0; self.pullDisp = self.pullDisp or 0
        if not self.bdrag and not self.leave and not self.latched then self.pullTarget = 0; self.upLatched = false end
        local k = (self.latched and 34 or 22) * dt
        self.pullDisp = self.pullDisp + (self.pullTarget - self.pullDisp) * math.min(1, k)
        if math.abs(self.pullTarget - self.pullDisp) < 0.02 then self.pullDisp = self.pullTarget end
        for _, p in ipairs({ "red", "blue" }) do
            if self.plantT[p] >= 0 and self.plantT[p] < 1 then self.plantT[p] = math.min(1, self.plantT[p] + dt / C.plantTime) end
        end
        -- 물 붓기
        for p, po in pairs(self.pours or {}) do
            po.t = po.t + dt
            local l = (p == "red") and -1 or 1
            local _, _, _, _, tx, ty = pourPose(l, po.t)
            local axl, ayl = l * C.basketSide, 4                  -- 물이 떨어질 곳 (줄기 자리)
            if po.t >= POUR_WATER0 and po.t <= POUR_WATER1 then
                po.next = po.next - dt
                while po.next <= 0 do
                    po.next = po.next + 0.025
                    local T = 0.28 + love.math.random() * 0.06
                    local vy0 = -6
                    po.drops[#po.drops + 1] = { x = tx, y = ty, vx = (axl - tx) / T + (love.math.random() - 0.5) * 6,
                        vy = vy0, g = 2 * ((ayl - ty) - vy0 * T) / (T * T), t = 0, T = T, k = love.math.random(0, 3) }
                end
            end
            local keepD = {}
            for _, d in ipairs(po.drops) do
                d.t = d.t + dt
                d.x = d.x + d.vx * dt; d.vy = d.vy + d.g * dt; d.y = d.y + d.vy * dt
                if d.t < d.T then keepD[#keepD + 1] = d end
            end
            po.drops = keepD
            if not po.sprouted and po.t >= SPROUT_AT then
                po.sprouted = true
                if self.assigned[p] == RANDOM then self.plantT[p] = 0 end
            end
            if po.t >= POUR_END and #po.drops == 0 then self.pours[p] = nil end
        end
        local keep = {}
        for _, f in ipairs(self.fx) do f.t = f.t + dt; if f.t < 0.3 then keep[#keep + 1] = f end end
        self.fx = keep
        if self.drag then self.drag.vx = self.drag.vx * math.max(0, 1 - dt * 6) end

        local pk = {}
        for _, p in ipairs(self.petals) do
            p.t = p.t + dt
            p.vy = p.vy + 14 * dt
            p.vx = p.vx * math.max(0, 1 - dt * 1.5)
            p.x = p.x + p.vx * dt; p.y = p.y + p.vy * dt; p.rot = p.rot + p.spin * dt
            if p.t < p.life then pk[#pk + 1] = p end
        end
        self.petals = pk

        local w = Pixel.w
        if not self.flies then
            local rnd = love.math.newRandomGenerator(3)
            self.flies = {}
            for i = 1, C.butterflies do
                local f = Flowers.list[rnd:random(1, #Flowers.list)]
                self.flies[i] = { x = rnd:random() * w, y = 10 + rnd:random() * 40, tx = 0, ty = 0, t = 0,
                                  col = f.color, ph = rnd:random() * 6, rnd = rnd }
            end
        end
        for _, b in ipairs(self.flies) do
            b.t = b.t - dt
            if b.t <= 0 then
                b.tx = b.rnd:random() * w; b.ty = 8 + b.rnd:random() * (Pixel.h * 0.5)
                b.t = 1.5 + b.rnd:random() * 2.5
            end
            local dx, dy = b.tx - b.x, b.ty - b.y
            local d = math.sqrt(dx * dx + dy * dy) + 0.01
            local sp = math.min(d, 22) * dt
            b.x = b.x + dx / d * sp
            b.y = b.y + dy / d * sp + math.sin(self.time * 6 + b.ph) * 0.25
        end

        if self.leave then
            self.leave.t = self.leave.t + dt
            if self.leave.t >= C.sinkDelay + C.sinkTime + C.startWait then return true end
        end
        return false
    end

    -- ---------------------------------------------------------------
    -- 그리기
    -- ---------------------------------------------------------------
    -- 꽃송이(x0,y0)에서 뿌리(x1,y1)까지 도트 줄기
    local function drawStem(x0, y0, x1, y1, leafSide)
        local n = math.max(math.abs(x1 - x0), math.abs(y1 - y0))
        for k = 0, n do
            local t = n == 0 and 0 or k / n
            local x, y = math.floor(x0 + (x1 - x0) * t), math.floor(y0 + (y1 - y0) * t)
            G.setColor(0.17, 0.40, 0.17, 1); G.rectangle("fill", x + 1, y, 1, 1)
            G.setColor(0.36, 0.70, 0.28, 1); G.rectangle("fill", x, y, 1, 1)
        end
        local mx, my = math.floor((x0 + x1) / 2), math.floor((y0 + y1) / 2)
        G.setColor(1, 1, 1, 1)
        if n > 9 then
            if leafSide ~= "r" then draw("garden/leaf_l.png", mx - 9, my) end
            if leafSide ~= "l" then draw("garden/leaf_r.png", mx + 1, my - 3) end
        end
    end

    -- 화면 글자 크기: 상자 폭에 들어가는 가장 큰 배율
    local function fitScale(text, maxW, maxScale)
        for sc = maxScale, 1, -1 do
            if Fonts.get(sc):getWidth(text) <= maxW then return sc end
        end
        return 1
    end

    function self:draw(w, h, mx, my)
        local Lg = self:layout()
        local PX = Pixel.PX
        local amx, amy = toArt(mx, my)
        self.hover = (not self.drag and not self.leave) and self:hoverIndex(amx, amy, Lg) or nil
        local gone = self.gone or {}

        Pixel.begin(0.68, 0.84, 0.94, 1)
        G.setColor(1, 1, 1, 1)
        Scene.draw(Lg.w, Lg.h, self.time)

        -- 꽃 (뒷줄 → 앞줄), 들판에 심겨 있음
        for pass = 1, 2 do
            for i, f in ipairs(Flowers.list) do
                local back = (i % 2 == 0)
                if back == (pass == 1) and not self:isTaken(f) and not gone[f]
                    and not (self.drag and self.drag.flower == f) then
                    local x, stemH, hy, rx, ry = self:slot(i, Lg)
                    local hov = (self.hover == i)
                    -- 흔들림: 초당 8번만 갱신(계단식) → 같은 각도는 항상 같은 도트, 지글거리지 않음
                    local tq = math.floor(self.time * 8) / 8
                    local swv = math.sin(tq * 1.6 + i * 0.9)
                    local sway = math.floor(swv * 1.2 + 0.5)
                    local lift = hov and (2 + math.floor(math.abs(math.sin(self.time * 8)) * 1.5)) or 0
                    G.setColor(1, 1, 1, 1)
                    draw("garden/hole.png", rx - 6, ry - 2)
                    drawStem(x + sway, hy + 5 - lift, rx, ry, (i % 3 == 0) and "l" or ((i % 3 == 1) and "r" or nil))
                    Flowers.drawFrame(f, swv * C.swayAngle, x + sway, hy - lift, hov and "hover" or nil)
                end
            end
        end

        -- 나비
        for _, b in ipairs(self.flies or {}) do
            local fr = (math.floor(self.time * 9 + b.ph) % 2 == 0) and 0 or 1
            G.setColor(b.col[1], b.col[2], b.col[3], 1)
            draw("garden/butterfly_" .. fr .. ".png", b.x - 4, b.y - 3)
        end

        -- 흙먼지
        G.setColor(1, 1, 1, 1)
        for _, f in ipairs(self.fx) do
            if f.t >= 0 then draw("fx/dust_" .. math.min(2, math.floor(f.t / 0.1)) .. ".png", f.x, f.y) end
        end

        -- 꽃잎 (시작할 때 남은 꽃이 흩어짐)
        for _, p in ipairs(self.petals) do
            if p.img then
                local a = 1 - smooth((p.t / p.life - 0.5) * 2)
                G.setColor(1, 1, 1, a)
                G.draw(p.img, math.floor(p.x), math.floor(p.y), p.rot, 1, 1, p.img:getWidth() / 2, p.img:getHeight() / 2)
            end
        end
        Scene.light(Lg.w, Lg.h, self.time)
        Pixel.finish()

        -- ===== 꽃 이름 (바구니·담긴 꽃·집은 꽃보다 아래 층: 그것들이 글자를 덮음)
        local fade = self.leave and (1 - smooth(self.leave.t / 0.35)) or 1
        -- 꽃 이름: 배경 없이 흰 글씨, 꽃송이 바로 아래. 하나만 옮기기: config garden.nameOffset
        local nsc = fitScale("하나둘", Lg.sp * PX * (Lg.portrait and 1 or 2) - 8, C.nameScaleMax)
        local nf = Fonts.get(nsc)
        for i, f in ipairs(Flowers.list) do
            if not gone[f] then
                local x, _, hy = self:slot(i, Lg)
                local o = (not Lg.portrait and C.nameOffset[f.key]) or { 0, 0 }
                local taken = self:isTaken(f) or (self.drag and self.drag.flower == f)
                local a = (taken and 0.35 or 1) * fade
                local nx, ny = x * PX + o[1], (hy + 13) * PX + o[2]
                G.setColor(0, 0, 0, 0.30 * a)
                Fonts.printAligned(nf, f.name, nx + 2, ny + 2, "center")
                G.setColor(1, 1, 1, a)
                Fonts.printAligned(nf, f.name, nx, ny, "center")
            end
        end
        -- ===== 바구니와 담긴 꽃, 끌고 있는 꽃: 배경 도트 격자와 따로 (화면 해상도에서 도트 크기 그대로 확대)
        -- 바구니 위치만 화면 px 단위로 부드럽게 움직이고, 그 안의 꽃·줄기는 모두 '바구니 기준 정수 도트' 위치라
        -- 바구니가 움직여도 도트 무늬가 변하지 않음. 꽃은 미리 만든 기운 프레임(Flowers.frame)을 갈아 끼움
        G.push()
        G.scale(PX, PX)
        -- 물뿌리개(랜덤): 늘 그 자리에 있음 (몇 번이든 담을 수 있음). 마우스를 올리면 살짝 들림
        do
            local im = img(CAN)
            local pouring = false
            for _ in pairs(self.pours or {}) do pouring = true end
            if im and not self.leave and not pouring then
                local cx, cy = self:canPos(Lg)
                local hov = not self.drag and self:canHit(amx, amy, Lg)
                local lift = hov and 2 or 0
                G.setColor(0, 0, 0, 0.22)
                G.rectangle("fill", math.floor(cx - 9), math.floor(cy + im:getHeight() / 2 - 1), 18, 2)
                G.setColor(1, 1, 1, (self.drag and self.drag.flower == RANDOM) and 0.5 or 1)
                G.draw(im, snapPx(cx - im:getWidth() / 2), snapPx(cy - im:getHeight() / 2 - lift))
            end
        end
        local dropT = self.drag and self:dropTarget(self.drag.x, self.drag.y, Lg)
        local bx, by = self:basketPos("red", Lg)
        local pop = dropT and -2 or 0
        G.push()
        G.translate(snapPx(bx), snapPx(by + pop))
        G.setColor(1, 1, 1, 1)
        draw("garden/basket_back.png", -Lg.bw / 2, -10)           -- 그림 위 10도트는 손잡이
        local tq = math.floor(self.time * 8) / 8
        for _, p in ipairs({ "red", "blue" }) do
            local f = self.assigned[p]
            if f then
                local s = 0.4 + 0.6 * easeOutBack(self.plantT[p])
                local l = (p == "red") and -1 or 1
                local L = math.floor(C.basketStem * s + 0.5)
                local deg = l * math.deg(C.basketTilt) + math.sin(tq * 2 + (p == "red" and 0 or 1.7)) * C.swayAngle
                local qdeg = 0
                if not f.random then local _im; _im, qdeg = Flowers.frame(f, deg) end   -- 4도 단위로 맞춘 각도
                local a = math.rad(qdeg)
                local ax, ay = l * C.basketSide, 5                     -- 줄기 시작점 (바구니 기준 도트)
                local hx, hy = ax + math.floor(math.sin(a) * (L + 6) + 0.5), ay - math.floor(math.cos(a) * (L + 6) + 0.5)
                G.setColor(1, 1, 1, 1)
                if f.random then                                           -- 랜덤: 물을 받고 돋아난 새싹
                    if self.plantT[p] >= 0 then
                        local gT = self.plantT[p]
                        local hgt = math.floor(9 * math.min(1.25, easeOutBack(gT)) + 0.5)      -- 뿅: 살짝 넘쳤다가 제자리
                        local sw = (math.floor(self.time * 3 + (l > 0 and 1 or 0)) % 2 == 0) and 0 or l
                        local x0, y0 = ax, ay - 1
                        G.setColor(0.17, 0.40, 0.17, 1); G.rectangle("fill", x0 + 1, y0 - hgt, 1, hgt)
                        G.setColor(0.36, 0.70, 0.28, 1); G.rectangle("fill", x0, y0 - hgt, 1, hgt)
                        if hgt >= 4 then                                     -- 떡잎 두 장
                            local tx, ty = x0 + sw, y0 - hgt
                            G.setColor(0.17, 0.40, 0.17, 1)
                            G.rectangle("fill", tx - 4, ty - 2, 4, 3); G.rectangle("fill", tx + 1, ty - 3, 4, 3)
                            G.setColor(0.48, 0.80, 0.32, 1)
                            G.rectangle("fill", tx - 4, ty - 2, 3, 2); G.rectangle("fill", tx + 2, ty - 3, 3, 2)
                            G.setColor(0.72, 0.92, 0.48, 1)
                            G.rectangle("fill", tx - 4, ty - 2, 1, 1); G.rectangle("fill", tx + 4, ty - 3, 1, 1)
                        end
                        if gT < 1 then                                       -- 돋아날 때 반짝
                            local a = 1 - gT
                            G.setColor(1, 1, 0.8, a)
                            for k = 0, 3 do
                                local ang = k * math.pi / 2 + 0.6
                                local r = 4 + gT * 8
                                G.rectangle("fill", math.floor(x0 + math.cos(ang) * r), math.floor(y0 - hgt + math.sin(ang) * r), 1, 1)
                            end
                        end
                    end
                else
                    drawStem(ax, ay, ax + math.floor(math.sin(a) * L + 0.5), ay - math.floor(math.cos(a) * L + 0.5), "r")
                    Flowers.drawFrame(f, qdeg, hx, hy)
                end
            end
        end
        G.setColor(1, 1, 1, 1)
        draw("garden/basket_front.png", -Lg.bw / 2, -10)
        if dropT then
            G.setColor(1, 1, 0.8, 0.22)
            G.rectangle("fill", (dropT == "red") and -Lg.bw / 2 or 0, 0, Lg.bw / 2, Lg.bh)
        end
        -- 물 붓기: 기울인 물뿌리개 + 물방울 줄기
        for p, po in pairs(self.pours or {}) do
            local l = (p == "red") and -1 or 1
            local im = img(CAN)
            local cx, cy, rot, sx = pourPose(l, po.t)
            local a = (po.t < POUR_IN) and (po.t / POUR_IN) or ((po.t > POUR_END - 0.2) and math.max(0, (POUR_END - po.t) / 0.2) or 1)
            for _, d in ipairs(po.drops) do
                local u = d.t / d.T
                G.setColor(0.55, 0.82, 0.98, 0.95)
                G.rectangle("fill", math.floor(d.x), math.floor(d.y), 1, (d.k == 0) and 2 or 1)
                if d.k == 1 then G.setColor(0.92, 0.98, 1, 1); G.rectangle("fill", math.floor(d.x), math.floor(d.y), 1, 1) end
                if u > 0.9 then                                          -- 바닥에 닿으며 튐
                    G.setColor(0.70, 0.90, 1, 0.8)
                    G.rectangle("fill", math.floor(d.x) - 1, math.floor(d.y) - 1, 1, 1); G.rectangle("fill", math.floor(d.x) + 1, math.floor(d.y) - 1, 1, 1)
                end
            end
            if im and a > 0 then
                G.setColor(1, 1, 1, a)
                G.draw(im, cx, cy, rot, sx, 1, im:getWidth() / 2, im:getHeight() / 2)
            end
        end
        G.pop()

        -- 끌고 있는 꽃 (뿌리째): 속도에 따라 기운 프레임
        if self.drag then
            local d = self.drag
            local tilt = math.max(-14, math.min(14, d.vx * 2.5))
            G.push()
            G.translate(snapPx(d.x), snapPx(d.y))
            G.setColor(1, 1, 1, 1)
            if d.flower.random then
                local im = img(CAN)
                if im then G.draw(im, 0, 0, math.rad(tilt), 1, 1, math.floor(im:getWidth() / 2), math.floor(im:getHeight() / 2)) end
            else
                drawStem(0, 4, 0, 14, "r")
                draw("garden/roots.png", -5, 13)
                Flowers.drawFrame(d.flower, tilt, 0, 0)
            end
            G.pop()
        end

        G.pop()

        -- ===== 화면 글자 =====
        if not self.leave then
            local cx, cy = self:canPos(Lg)
            local f = Fonts.get(math.max(1, nsc - 1))
            local hov = not self.drag and self:canHit(amx, amy, Lg)
            Fonts.printOutlined(f, "랜덤", cx * PX, (cy + 9) * PX, "center",
                hov and { 1, 1, 0.85, 1 } or { 1, 1, 1, 1 }, { 0.10, 0.17, 0.30, 1 }, 2)
        end
        local tt = C.title(w, h)
        if fade > 0 then
            local ttl = "꽃을 골라 아래 바구니에 담아 주세요"
            if Lg.portrait then tt = { x = w / 2, y = Config.menu.y + Config.menu.buttonSize + 14, scale = fitScale(ttl, w - 16, tt.scale) } end
            local tf = Fonts.get(tt.scale)
            local tw = tf:getWidth(ttl)
            local tx = Lg.portrait and w / 2 or math.max(tw / 2 + 8, math.min(tt.x, (w - 300) - tw / 2))      -- 창이 좁으면 오른쪽 위 단추(타이머·규칙·메뉴)를 피해 왼쪽으로
            Fonts.printOutlined(tf, "꽃을 골라 아래 바구니에 담아 주세요", tx, tt.y, "center",
                { 1, 1, 1, fade }, { 0.16, 0.30, 0.45, fade }, 2)
        end
        -- 바구니 안내: 아래 = 드래그 안내 (당겨져 고정되면 사라짐), 위 = 시작 확인
        if not self.leave then
            if self.latched or self.upLatched then
                local askMsg = self.latched and "게임을 시작하시겠습니까?" or "놓으면 바구니를 비워요"
                local f = Fonts.get(Lg.portrait and fitScale(askMsg, w - 16, C.askScale) or C.askScale)
                local askY = Lg.basketTop - (C.pullThreshold + C.pullSnap)     -- 위로 당겨 고정된 자리 기준 (두 안내 모두 같은 높이)
                Fonts.printOutlined(f, self.latched and "게임을 시작하시겠습니까?" or "놓으면 바구니를 비워요", w / 2, (askY - 46) * PX - f:getHeight(), "center",
                    { 1, 1, 1, 1 }, { 0.10, 0.17, 0.30, 1 }, 2)
            else
                local ok = self:canStart()
                local any = self.assigned.red or self.assigned.blue
                local msg = ok and "바구니를 아래로 드래그해 게임 시작 · 위로 당기면 비우기"
                    or (any and "꽃 두 송이를 담아 주세요 · 바구니를 위로 당기면 비우기" or "꽃 두 송이를 담아 주세요")
                local f = Fonts.get(Lg.portrait and fitScale(msg, w - 16, C.hintScale) or C.hintScale)
                local ty = (Lg.h - C.hintFromBottom) * PX - f:getHeight() / 2     -- 화면 맨 아래 풀잎 줄
                G.setColor(0, 0, 0, 0.30); Fonts.printAligned(f, msg, w / 2 + 2, ty + 2, "center")
                G.setColor(1, 1, 1, ok and 1 or 0.7); Fonts.printAligned(f, msg, w / 2, ty, "center")
            end
        end

        -- 양쪽 아래: PLAYER n + 색이 입혀진 꽃 이름 (인 게임 꽃 이름처럼)
        for _, p in ipairs({ "red", "blue" }) do
            local left = (p == "red")
            local x = left and (Lg.portrait and 10 or C.sideMargin) or (w - (Lg.portrait and 10 or C.sideMargin))
            local align = left and "left" or "right"
            local fl = self.assigned[p]
            local nf = Fonts.get(Lg.portrait and 3 or C.sideNameScale)
            local lf = Fonts.get(Lg.portrait and 2 or C.sideLabelScale)
            local ny = h - C.sideBottom - nf:getHeight()
            local ly = ny - lf:getHeight() - 4
            local a = fade
            Fonts.printOutlined(lf, (left and "PLAYER 1" or (self.p2Name or self.p2Label or "PLAYER 2")), x, ly, align,
                { 1, 1, 1, a }, { 0.10, 0.17, 0.30, a }, 2)
            if fl then
                local bc = fl.random and fl.edge or Flowers.borderColor(fl)
                Fonts.printOutlined(nf, fl.name, x, ny, align, { fl.color[1], fl.color[2], fl.color[3], a }, { bc[1], bc[2], bc[3], a }, 3)
            else
                local pulse = (0.35 + 0.25 * math.sin(self.time * 4)) * a
                Fonts.printOutlined(nf, "- - -", x, ny, align, { 1, 1, 1, pulse }, { 0.10, 0.17, 0.30, pulse }, 3)
            end
        end
        -- 아티스트 인격: 이름 위 클로버 + (열려 있으면) 설명 말풍선
        local cr = self:cloverRect(w, h)
        if cr then
            local hov = W.inRect(mx, my, cr)
            local bob = math.floor((math.sin(self.time * 3) * 0.5 + 0.5) * cr.k + (hov and cr.k or 0))
            local im = img("flowers/12_clover/clover.png")
            if im then G.setColor(1, 1, 1, fade); G.draw(im, cr.x + cr.w, cr.y - bob, 0, -cr.k, cr.k) end     -- 오른쪽을 보는 도트 → 좌우 반전
            if self.p2DescOpen then
                local f = Fonts.get(1)
                local maxW = math.min(380, w * 0.34)
                local lines = W.wrap(f, self.p2Desc, maxW - 40)
                local tw = 0
                for _, ln in ipairs(lines) do tw = math.max(tw, f:getWidth(ln)) end
                local lh = f:getHeight() + 8
                local bw, bh = tw + 40, #lines * lh + 24
                local bx = w - C.sideMargin - bw
                local by = cr.y - bob - bh - 6
                W.panel(bx, by, bw, bh, "panel_paper")
                G.setColor(0.165, 0.094, 0.063, fade)
                for i, ln in ipairs(lines) do Fonts.print(f, ln, bx + 20, by + 12 + (i - 1) * lh) end
            end
        end
        -- 선공 고르기 (인공지능 대전)
        local obs, ox, oy = self:orderButtons(Lg)
        if #obs > 0 then
            Fonts.printOutlined(Fonts.get(2), "선공", ox + 75, oy - 8, "center", { 1, 1, 1, fade }, { 0.10, 0.17, 0.30, fade }, 2)
            for _, b in ipairs(obs) do W.drawButton(b, mx, my) end
        end
        -- (메뉴는 오른쪽 위 햄버거 버튼: src/quickmenu.lua, main.lua 에서 그림)
        Pixel.update(w, h)
    end

    return self
end

return Garden
