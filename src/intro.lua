-- src/intro.lua
-- ============================================================================
-- 튜토리얼 도입부: 챕터 1 = 클로버 자기소개 (화면 가운데) / 챕터 2 = 화면이 열리며 꽃 선택 정원.
--   클로버가 자기 꽃을 담고, 실수로 바구니를 위로 올려 비웠다가 다시 담은 뒤,
--   점장(플레이어)에게 바구니를 가져오라고 시키고 아래로 사라짐 → 플레이어가 꽃을 담고 바구니를 당겨 시작.
--   바구니를 당겨 시작하면 actions.finish(내 꽃) 가 불려 본 튜토리얼(보드)로 넘어감.
--   대사 고치기: 아래 buildSteps() 의 표만 고치면 됨. kind: info(넘김) | auto(연출, run 이 true 를 돌려주면 끝) | free(플레이어가 직접)
-- ============================================================================

local Fonts    = require("src.fonts")
local W        = require("src.widgets")
local Pixel    = require("src.pixel")
local Assets   = require("src.assets")
local Flowers  = require("src.flowers")
local Config   = require("src.config")
local Garden   = require("src.garden")
local Tutorial = require("src.tutorial")

local G = love.graphics
local CLOVER = "flowers/12_clover/clover.png"
local INK, GREEN = { 0.165, 0.094, 0.063 }, { 0.10, 0.52, 0.20 }
local PADX, PADY, LH = 28, 20, 36

local Intro = {}

local function smooth(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end

function Intro.new(geo, actions)
    local self = { garden = nil, idx = 0, st = 0, t = 0, curtain = 0, buttons = {}, mx = 0, my = 0,
                   cp = { x = 0.5, y = 0.45 }, cloverGone = false, say = 0 }
    local clover
    for _, f in ipairs(Flowers.list) do if f.key == "12_clover" then clover = f end end
    clover = clover or Flowers.list[#Flowers.list]

    local function plantClover()
        local g = self.garden
        g.assigned.blue = clover; g.plantT.blue = 0
        local Lg = g:layout()
        local fx, fy = g:basketFlower("blue", Lg, 1)
        g.fx[#g.fx + 1] = { x = fx - 5, y = fy - 4, t = 0 }
        g.fx[#g.fx + 1] = { x = fx + 1, y = fy - 3, t = -0.06 }
    end

    -- 클로버가 자기 꽃(토끼풀)을 뽑아 바구니까지 옮겨 담는 모션 (순간이동 X). 담기가 끝나면 true
    --   0~0.3초: 클로버가 폴짝 / 0.3~1.2초: 꽃이 포물선으로 바구니까지 / 1.2초: 꽂히며 반짝 / 1.5초: 끝
    local function carryClover(t)
        local g = self.garden
        self.hop = 0
        if g.assigned.blue then return true end
        local Lg = g:layout()
        local ci
        for i, f in ipairs(Flowers.list) do if f == clover then ci = i end end
        if t < 0.3 then self.hop = 10 * math.sin(math.pi * t / 0.3) end
        if t >= 0.3 and t < 1.2 then
            local sx, _, sy = g:slot(ci, Lg)
            local _, _, _, _, tx, ty = g:basketFlower("blue", Lg, 1)
            local u = smooth((t - 0.3) / 0.9)
            local x, y = sx + (tx - sx) * u, sy + (ty - sy) * u - 16 * math.sin(math.pi * u)
            local px = g.drag and g.drag.x or sx
            g.drag = { flower = clover, x = x, y = y, vx = (x - px) * 2 }
        elseif t >= 1.2 then
            g.drag = nil
            plantClover()
        end
        return false
    end

    local function buildSteps()
        local S = {}
        local function add(s) S[#S + 1] = s end
        -- 챕터 1: 가운데에서 자기소개
        add { chapter = 1, kind = "info", text = "안녕하세요. *클로버*입니다! 마주피움에서 유일하게 꽃이 아니죠." }
        add { chapter = 1, kind = "info", text = "마주피움은 서로가 마주 보고 꽃을 피우는 게임이에요." }
        add { chapter = 1, kind = "info", text = "마주피움의 보드 모양은 *Osiron*이라는 게임을 참고했어요. 고맙습니다!" }
        -- 챕터 2: 화면이 열리며 꽃 선택 정원
        add { chapter = 2, kind = "auto", noBubble = true,
              run = function(dt, t)
                  self.curtain = smooth(t / 1.4)
                  local e = smooth(t / 1.4)
                  self.cp.x, self.cp.y = 0.5 + (0.86 - 0.5) * e, 0.45 + (0.80 - 0.45) * e      -- 플레이어 2 자리(오른쪽 아래)로
                  return t >= 1.6
              end }
        add { chapter = 2, kind = "info", text = "여기는 *꽃 선택* 정원이에요. 꽃을 바구니에 끌어다 담으면, 그 꽃이 *정원사*님의 말이 돼요." }
        add { chapter = 2, kind = "info", text = "저는 *토끼풀*을 고를게요! 제 친구거든요.", leave = function() end }
        add { chapter = 2, kind = "auto", noBubble = true,
              run = function(dt, t) carryClover(t); return t >= 1.6 end }
        add { chapter = 2, kind = "info", text = "자, 이제 바구니를 아래로 당겨서 시작해 볼게요!" }
        add { chapter = 2, kind = "auto", noBubble = true,                       -- 아래로 당기다가 실수로 위로 확 올림
              run = function(dt, t)
                  local g = self.garden
                  local T = Config.garden.pullThreshold
                  if t < 0.05 then g.bdrag = { gy = 0, down = true } end
                  if t < 0.7 then g.pullTarget = 8 * smooth(t / 0.7)
                  elseif t < 1.1 then g.pullTarget = -(T + Config.garden.pullSnap); g.upLatched = true end
                  if t >= 1.6 then
                      g:mousereleased(0, 0, 1)                                 -- 위로 걸린 채 놓음 → 바구니가 비워짐
                      g.bdrag, g.upLatched, g.pullTarget = nil, false, 0
                      return true
                  end
              end }
        add { chapter = 2, kind = "info", text = "앗, 위로 올려 버렸네요! 바구니를 위로 올리면 꽃을 *자연으로 돌려보낼* 수 있어요." }
        add { chapter = 2, kind = "auto", noBubble = true,
              run = function(dt, t) carryClover(t); return t >= 1.6 end }
        add { chapter = 2, kind = "info", text = "다시 담았어요. 이번에는 *정원사*님이 해 보세요. 마음에 드는 꽃을 담고, 바구니를 가져와 아래로 당겨 주세요!" }
        add { chapter = 2, kind = "info", text = "저는 *먼저 가있을게요!*" }
        add { chapter = 2, kind = "auto", noBubble = true,                       -- 바구니를 당기는 쪽(아래)으로 움직여 사라짐
              run = function(dt, t)
                  self.cp.y = 0.80 + 0.35 * smooth(t / 1.0)
                  if t >= 1.1 then self.cloverGone = true; return true end
              end }
        add { chapter = 2, kind = "free", text = "꽃을 하나 골라 바구니에 담고, 바구니를 아래로 당겨 보세요." }
        return S
    end

    function self:open()
        self.garden = Garden.new()
        self.steps = buildSteps()
        self.idx, self.st, self.t, self.curtain, self.cloverGone, self.say = 0, 0, 0, 0, false, 0
        self.hop = 0
        self.cp = { x = 0.5, y = 0.45 }
        self:advance()
    end

    function self:advance()
        if self.idx >= #self.steps then return end
        self.idx = self.idx + 1
        self.cur = self.steps[self.idx]
        self.st, self.say = 0, 0
    end

    -- 챕터 건너뛰기: 소개 → 꽃 선택 정원 처음으로 / 꽃 선택 → 랜덤한 꽃으로 바로 시작
    local function randomRed()
        local pool = {}
        for _, f in ipairs(Flowers.list) do if f ~= clover then pool[#pool + 1] = f end end
        return pool[love.math.random(1, #pool)]
    end
    function self:skip()
        if self.cur and self.cur.chapter == 2 then actions.finish(randomRed()); return end
        for i, st in ipairs(self.steps) do
            if st.chapter == 2 and st.kind == "info" then self.idx = i; self.cur = st; break end
        end
        self.curtain, self.cloverGone, self.st, self.say = 1, false, 0, 0
        self.cp = { x = 0.86, y = 0.80 }
        local g = self.garden
        g.bdrag, g.upLatched, g.pullTarget, g.drag = nil, false, 0, nil
    end

    function self:update(dt, mx, my)
        self.t = self.t + dt; self.st = self.st + dt; self.say = self.say + dt
        self.mx, self.my = mx or self.mx, my or self.my
        self.garden.p2Name = (self.garden.assigned.blue == clover) and "클로버" or nil      -- 클로버가 바구니를 쓰면 PLAYER 2 대신 이름
        local done = self.garden:update(dt)
        if self.cur and self.cur.kind == "auto" then
            if self.cur.run(dt, self.st) then self:advance() end
        end
        if done then                                       -- 바구니가 내려가는 연출이 끝남 → 본 튜토리얼로
            local g = self.garden
            local red = g.assigned.red
            if red and red.random then red = randomRed() end
            actions.finish(red or Flowers.list[1])
        end
    end

    -- ---------------------------------------------------------------- 입력
    local function inChapter1() return self.cur and self.cur.chapter == 1 end
    local function free() return self.cur and self.cur.kind == "free" end

    function self:buildButtons(w, h)
        local f = Fonts.get(2)
        local b = {}
        b[#b + 1] = { id = "exit", label = "그만두기", font = f, x = w - 18 - 150, y = 14, w = 150, h = 44, onClick = function() actions.exit() end }
        if self.cur then
            b[#b + 1] = { id = "skip", label = "챕터 건너뛰기", font = f, x = w - 18 - 150 - 8 - 190, y = 14, w = 190, h = 44, onClick = function() self:skip() end }
        end
        local total = 0
        for _, x in ipairs(b) do total = total + x.w + 8 end      -- 폭이 좁은 화면: 위쪽 버튼 줄이 화면을 넘지 않게 줄여서 오른쪽부터 다시 배치
        if total - 8 > w - 24 then       -- 먼저 이름을 줄이고 글자에 맞는 폭으로
            local short = { skipch = "건너뛰기", skip = "건너뛰기", free = "자유 F3" }
            total = 0
            for _, x in ipairs(b) do
                if short[x.id] then x.label = short[x.id] end
                if x.y == 14 then x.w = x.font:getWidth(x.label) + 28; total = total + x.w + 8 end
            end
            local right = w - 12
            for _, x in ipairs(b) do if x.y == 14 then x.x = right - x.w; right = x.x - 8 end end
        end
        if total - 8 > w - 24 then
            local k = (w - 24 - 8 * (#b - 1)) / (total - 8 * #b)
            local right = w - 12
            for _, x in ipairs(b) do x.w = math.floor(x.w * k); x.x = right - x.w; right = x.x - 8 end
        end
        self.buttons = b
    end

    function self:mousepressed(x, y, button)
        if button ~= 1 then return end
        local w, h = love.graphics.getDimensions()
        self:buildButtons(w, h)
        for _, b in ipairs(self.buttons) do if W.inRect(x, y, b) then b.onClick(); return end end
        if free() then
            -- 클로버의 꽃은 바구니에서 빼지 못하게
            local g = self.garden
            local Lg = g:layout()
            local ax, ay = x / Pixel.PX, y / Pixel.PX
            local _, _, _, _, hx, hy = g:basketFlower("blue", Lg, 1)
            if g.assigned.blue and math.abs(ax - hx) <= 11 and math.abs(ay - hy) <= 12 then return end
            g:mousepressed(x, y, button)
        elseif self.cur and self.cur.kind == "info" and self.say > 0.25 then
            self:advance()
        end
    end
    function self:mousemoved(x, y) if free() then self.garden:mousemoved(x, y) end end
    function self:mousereleased(x, y, button) if free() then self.garden:mousereleased(x, y, button) end end
    function self:keypressed(key)
        if key == "escape" then actions.exit(); return end
        if (key == "space" or key == "return") then
            if free() then self.garden:keyStart()
            elseif self.cur and self.cur.kind == "info" and self.say > 0.25 then self:advance() end
        end
    end

    -- ---------------------------------------------------------------- 그리기
    function self:draw(w, h, mx, my)
        local PX = Pixel.PX
        self.mx, self.my = mx, my
        if self.curtain > 0 then self.garden:draw(w, h, free() and mx or -9999, free() and my or -9999) end
        -- 커튼: 어두운 화면이 가운데에서 좌우로 열림
        if self.curtain < 1 then
            local half = (w / 2) * (1 - self.curtain)
            G.setColor(0.06, 0.09, 0.08, 1)
            G.rectangle("fill", 0, 0, half, h); G.rectangle("fill", w - half, 0, half, h)
        end
        -- 클로버
        local im = Assets.img(CLOVER)
        if im and not self.cloverGone or (im and self.cp.y < 1.15) then
            local k = (self.curtain < 1 and self.cp.x == 0.5) and PX * 2 or PX * 1.5
            k = math.max(1, math.floor(k))
            local bob = (math.floor(self.t * 2.5) % 2 == 0) and 0 or PX
            G.setColor(1, 1, 1, 1)
            G.draw(im, math.floor(w * self.cp.x - 16 * k), math.floor(h * self.cp.y - 16 * k - bob - (self.hop or 0) * PX / 2), 0, k, k)
        end
        -- 말풍선
        local s = self.cur
        local g = self.garden
        local started = s and s.kind == "free" and (g.drag or g.bdrag or g.assigned.red)      -- 꽃을 만지기 시작하면 안내는 사라짐
        if s and s.text and not s.noBubble and not started then
            local f = Fonts.get(2)
            local bw = math.min(620, w - 80)
            local lines = Tutorial.wrapRich(f, s.text, bw - 2 * PADX)
            local bh = math.ceil((2 * PADY + #lines * LH + (s.kind == "info" and 52 or 0)) / PX) * PX
            local bx = math.floor((w - bw) / 2 / PX) * PX
            local by = math.floor((h * 0.78 - bh) / PX) * PX
            if self.cp.x == 0.5 and self.curtain < 1 then by = math.floor((h * 0.62) / PX) * PX end     -- 챕터 1: 클로버 아래
            local a = math.min(1, self.say / 0.15)
            G.setColor(1, 1, 1, a)
            W.panel(bx, by, bw, bh, "panel_paper", PX)
            for li, ln in ipairs(lines) do
                local x = bx + PADX
                for _, r in ipairs(ln) do
                    local c = r[2] and GREEN or INK
                    G.setColor(c[1], c[2], c[3], a)
                    Fonts.print(f, r[1], x, by + PADY + (li - 1) * LH)
                    if r[2] then Fonts.print(f, r[1], x + 1, by + PADY + (li - 1) * LH); x = x + 1 end
                    x = x + f:getWidth(r[1])
                end
            end
            if s.kind == "info" then
                local nb = { id = "next", label = "▶", font = f, green = true, x = bx + bw - PADX - 48, y = by + bh - PADY - 44, w = 48, h = 44,
                             onClick = function() self:advance() end }
                W.drawButton(nb, mx, my)
                self.nextBtn = nb
            end
        else
            self.nextBtn = nil
        end
        self:buildButtons(w, h)
        for _, b in ipairs(self.buttons) do W.drawButton(b, mx, my) end
    end

    -- 말풍선 ▶ 버튼 클릭
    local baseMouse = self.mousepressed
    function self:mousepressed(x, y, button)
        if button == 1 and self.nextBtn and self.say > 0.25 and W.inRect(x, y, self.nextBtn) then self:advance(); return end
        baseMouse(self, x, y, button)
    end

    return self
end

return Intro
