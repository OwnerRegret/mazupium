-- src/title.lua
-- ============================================================================
-- 타이틀 화면(글자만) + 설정  (튜토리얼은 src/tutorial.lua 에서 진짜 보드로 진행)
--   mode = "main" | "settings"
--   위치/크기: src/config.lua 의 Config.title
-- ============================================================================

local Config  = require("src.config")
local Fonts   = require("src.fonts")
local Records = require("src.records")
local W       = require("src.widgets")
local Pixel   = require("src.pixel")
local Assets  = require("src.assets")
local Flowers = require("src.flowers")
local CIO     = require("src.configio")
local Scene   = require("src.scene")
local Settings = require("src.settings")
local AI       = require("src.ai")
local Lessons  = require("src.lessons")

local P = W.palette

local Title = {}
local OPEN_TIME = 2.0      -- 문 열리는/닫히는 연출 시간(초)
-- 열기 순서 (p = 0 → 1): 로고·버튼 빠짐 → 숲 문이 다가오며 열림(안쪽은 새하얀 빛) → 하얀 빛이 퍼지며 걷히고 들판. 닫기는 역순
local P_DOOR0, P_DOOR1, P_FADE0 = 0.10, 0.58, 0.62

-- actions = { start, review, config, tutorial, learnStage(i), coachGame }
function Title.new(actions)
    local self = { actions = actions, mode = "main", page = 1, buttons = {}, time = 0 }

    function self:reset() self.mode = "main"; self.page = 1 end
    -- 잠깐 뜨는 안내 (돌아보기 버튼 위)
    function self:notify(text)
        local y
        for _, b in ipairs(self.buttons or {}) do if b.label == "돌아보기" then y = b.y end end
        self.notice = { text = text, t = 0, y = y }
    end

    function self:update(dt)
        self.time = self.time + dt
        if self.notice then self.notice.t = self.notice.t + dt; if self.notice.t > 2.6 then self.notice = nil end end
        local o = self.opening
        if o then
            o.t = o.t + dt
            if o.t >= OPEN_TIME then
                self.opening = nil; self.snap = nil
                if o.dir == 1 then self.mode = "main" end      -- 다음에 타이틀로 돌아오면 첫 화면부터
                if o.done then o.done() end
            end
        end
    end

    -- 문 연출: 숲 배경이 가운데서 갈라져 확 다가오며 양옆으로 열리고, 밝은 빛이 번쩍 → 꽃 선택 화면(들판)
    --   열기([시작하기]) dir = 1 : p 0 → 1,  닫기(타이틀로 돌아가기) dir = -1 : p 1 → 0 (역순)
    function self:beginOpening() self.opening = { t = 0, dir = 1 }; self.snap = nil end
    function self:beginClosing(done)
        self.mode = "main"; Settings.dropOpen = false
        self.opening = { t = 0, dir = -1, done = done }; self.snap = nil
    end
    function self:isOpening() return self.opening ~= nil end
    local function progress(self)
        local o = self.opening
        local u = math.max(0, math.min(1, o.t / OPEN_TIME))
        return (o.dir == 1) and u or (1 - u)
    end
    local function smooth(a, b, p)
        local u = math.max(0, math.min(1, (p - a) / (b - a)))
        return u * u * (3 - 2 * u)
    end
    -- 뒤 화면(꽃 선택/게임)의 확대: 문이 열릴 때 다가오다가 제자리
    function self:underZoom()
        if not self.opening then return 1 end
        return 1 + 0.15 * (1 - smooth(P_FADE0, 1, progress(self)))       -- 하얀 빛이 걷히는 동안 제자리로
    end

    function self:drawOpening(w, h)
        local G = love.graphics
        if not self.snap then                                  -- 첫 프레임: 숲 배경만 그림으로 떠 둠
            self:build(w, h)                                    -- 열기: 지금 화면(시작/상대 고르기) 버튼 그대로
            self.snap = G.newCanvas(w, h)
            G.push("all"); G.setCanvas(self.snap); G.clear(0, 0, 0, 0)
            self:drawScenery(w, h)
            G.pop()
            self.snapButtons = self.buttons
            self.snapLogo = self:logoRect(w, h)
        end
        local p = progress(self)
        local e1 = smooth(0.0, 0.30, p)                         -- 로고·버튼이 빠지는 정도
        local e2 = smooth(P_DOOR0, P_DOOR1, p)                  -- 문이 열리는 정도
        local fade = smooth(P_FADE0, 1.0, p)                    -- 하얀 빛이 걷히는 정도
        -- 1) 문 안쪽: 새하얀 빛 (문이 다 열린 뒤에야 걷히며 들판이 드러남) + 가운데서 퍼지는 따뜻한 글로우
        local white = 1 - fade
        if white > 0 then
            G.setColor(1, 1, 1, white); G.rectangle("fill", 0, 0, w, h)
            local cx, cy = w / 2, h / 2
            local Rg = math.max(w, h) * (0.35 + 0.65 * fade)     -- 걷힐수록 글로우가 바깥으로 번짐
            for k = 6, 1, -1 do
                G.setColor(1, 0.93, 0.62, 0.16 * white * (1 - (k - 1) / 6))
                G.circle("fill", cx, cy, Rg * k / 6, 48)
            end
        end
        -- 2) 숲 문: 다가오며 양옆으로 열림
        if e2 < 1 then
            local z = 1 + 0.9 * e2 * e2
            local half = math.floor(w / 2)
            local dx = e2 * (half * z + 60)
            G.setColor(1, 1, 1, 1)
            local qL = G.newQuad(0, 0, half, h, w, h)
            local qR = G.newQuad(half, 0, w - half, h, w, h)
            G.draw(self.snap, qL, half - dx, h / 2, 0, z, z, half, h / 2)
            G.draw(self.snap, qR, half + dx, h / 2, 0, z, z, 0, h / 2)
            if e2 > 0 then                                      -- 문 가장자리로 새어 나오는 빛
                local a = math.min(1, e2 * 4)
                for k = 0, 5 do
                    G.setColor(1, 0.97, 0.85, 0.55 * a * (1 - k / 6))
                    G.rectangle("fill", half - dx - (k + 1) * 10 * z, 0, 10 * z, h)
                    G.rectangle("fill", half + dx + k * 10 * z, 0, 10 * z, h)
                end
            end
        end
        -- 3) 로고는 위로, 버튼은 아래로 (함께 조금 커짐)
        local R = self.snapLogo
        if R and e1 < 1 then
            local k = 1 + 0.25 * e1
            local lw, lh = R.w * k, R.h * k
            G.setColor(1, 1, 1, 1)
            G.draw(R.im, math.floor(w / 2 - lw / 2), math.floor(R.y - e1 * (R.y + lh + 40)), 0, R.k * k, R.k * k)
        end
        if e1 < 1 then
            local down = math.floor(e1 * h)
            for _, b in ipairs(self.snapButtons or {}) do
                local c = {}
                for kk, v in pairs(b) do c[kk] = v end
                c.y = b.y + down
                W.drawButton(c, -9999, -9999)
            end
        end
        G.setColor(1, 1, 1, 1)
    end

    local function applySettings()
        local s = Records.data.settings
        -- (꽃 크기, 말 무늬는 이제 config 에 저장됨. 예전 기록에 남은 값은 한 번만 옮김)
        if s.bloomMul or s.pieceStyle then
            if s.bloomMul then Config.bloom.mul = s.bloomMul end
            if s.pieceStyle then Config.piece.style = s.pieceStyle end
            s.bloomMul, s.pieceStyle = nil, nil
            CIO.saveUser(); Records.save()
        end
        Settings.apply()       -- 전체화면 / 화면 크기
    end
    Title.applySettings = applySettings

    function self:build(w, h)
        local btns = {}
        local f = Fonts.get(2)
        local function add(label, x, y, bw, bh, onClick, extra)
            local b = { label = label, font = f, x = x, y = y, w = bw, h = bh, onClick = onClick }
            if extra then for k, v in pairs(extra) do b[k] = v end end
            btns[#btns+1] = b
        end

        if self.mode == "main" then
            local B = Config.title.buttons(w, h)
            local R = self:logoRect(w, h)
            if h < 520 then B.x, B.y, B.w = w * 0.74, 12, math.min(B.w, math.floor(w * 0.4))
            elseif R then B.y = R.y + R.h + 16 end          -- 로고 바로 아래부터
            local labels = {
                { "시작하기", function() self.mode = "start" end },        -- → 1:1 대결 / 인공지능과 플레이
                { "설정",     function() self.mode = "settings" end },
                { "돌아보기", function() self.actions.review() end },
                { "온라인", function() if self.actions.online then self.actions.online() end end },
                { "튜토리얼", function() self.actions.tutorial() end },
                { "게임 종료", function() require("src.net").quit() end },
            }
            local bh, gap = B.h, B.gap                       -- 작은 창에서는 단추 높이·간격을 줄여 화면 안에 들어오게
            local need = #labels * bh + (#labels - 1) * gap
            local avail = h - B.y - 14
            if need > avail then local k = math.max(h < 520 and 0.3 or 0.6, avail / need); bh, gap = math.floor(bh * k), math.floor(gap * k) end
            for i, it in ipairs(labels) do
                add(it[1], B.x - B.w * 0.5, B.y + (i - 1) * (bh + gap), B.w, bh, it[2])
            end
        elseif self.mode == "start" or self.mode == "ai" or self.mode == "learn" or self.mode == "stages" or self.mode == "advstages" then
            -- 시작하기 → [1:1 대결] [인공지능과 플레이] / [뒤로]
            -- 인공지능과 플레이 → 누구와 상대하시겠습니까?  [초보 정원사] [프로 정원사] [아티스트] [엘프] / [뒤로]
            local B = Config.title.buttons(w, h)
            local R = self:logoRect(w, h)
            local y = (R and (R.y + R.h + 16) or B.y)
            local gap = 14
            local row
            if self.mode == "start" then
                row = { { "1:1 대결", function() self.actions.start(nil) end },
                        { "인공지능과 플레이", function() self.mode = "ai" end },
                        { "학습하기", function() self.mode = "learn" end, true },
                        { "뒤로", function() self.mode = "main" end } }
            elseif self.mode == "learn" then
                row = { { "기보 표기법 배우기", function() if self.actions.learnNotation then self.actions.learnNotation() end end },
                        { "기본기 스테이지", function() self.mode = "stages" end },
                        { "심화 배우기", function() self.mode = "advstages" end },
                        { "클로버의 가르침", function() self.coachPick = true; self.mode = "ai" end, true },
                        { "뒤로가기", function() self.mode = "start" end } }
            elseif self.mode == "stages" or self.mode == "advstages" then
                row = {}
            else
                y = y + 44                                  -- 질문 글자 자리
                row = {}
                for _, l in ipairs(AI.LEVELS) do
                    local id = l.id
                    row[#row + 1] = { l.name, function()
                        if self.coachPick then self.coachPick = false; if self.actions.coachGame then self.actions.coachGame(id) end
                        else self.actions.start(id) end
                    end, id == "elf" }
                end
            end
            local by
            self.aiDescs = {}
            if self.mode == "start" or self.mode == "learn" then
                -- 세로 한 줄: 위에서 아래로
                local bw, bh, vg = 320, 48, 10
                for i, it in ipairs(row) do
                    add(it[1], math.floor(w / 2 - bw / 2), y + (i - 1) * (bh + vg), bw, bh, it[2], it[3] and { green = true } or nil)
                end
                by = nil                                     -- 뒤로가 같은 줄에 있음
            elseif self.mode == "stages" then
                -- 기본기 스테이지: 4개씩 두 줄. 끝낸 스테이지는 초록 + [완료], 버튼 아래에 한두 줄 설명
                y = y + 44
                local port = h > w * 1.15            -- 세로 화면: 한 줄로 쭉 (설명 글은 생략)
                local cols = port and 1 or 4
                local bw = port and math.min(320, w - 40) or math.min(280, math.floor((w - 80 - gap * (cols - 1)) / cols))
                local total = bw * cols + gap * (cols - 1)
                local bh = port and 44 or 50
                local cellH = port and (bh + 8) or (50 + 8 + 2 * 18 + 12)
                for i, l in ipairs(Lessons.list) do
                    local cx = math.floor(w / 2 - total / 2 + ((i - 1) % cols) * (bw + gap))
                    local cy = y + math.floor((i - 1) / cols) * cellH
                    local done = Lessons.isDone(Records, l.id)
                    add(i .. ". " .. l.name, cx, cy, bw, bh, function() if self.actions.learnStage then self.actions.learnStage(i) end end,
                        done and { green = true } or nil)
                    if not port then self.aiDescs[#self.aiDescs + 1] = { text = l.desc, x = cx + bw / 2, y = cy + 58 } end
                end
                by = y + math.ceil(#Lessons.list / cols) * cellH + 4
                self.askText = "어떤 연습을 해 볼까요?"
            elseif self.mode == "advstages" then
                -- 심화 스테이지: 5개씩 두 줄 (실전 국면 문제 모음)
                y = y + 44
                local port = h > w * 1.15
                local cols = port and 1 or 5
                local bw = port and math.min(320, w - 40) or math.min(280, math.floor((w - 80 - gap * (cols - 1)) / cols))
                local total = bw * cols + gap * (cols - 1)
                local bh = port and 44 or 50
                local cellH = port and (bh + 8) or (50 + 8 + 2 * 18 + 12)
                for i, l in ipairs(Lessons.advList) do
                    local cx = math.floor(w / 2 - total / 2 + ((i - 1) % cols) * (bw + gap))
                    local cy = y + math.floor((i - 1) / cols) * cellH
                    local done = Lessons.isDone(Records, l.id)
                    add(i .. ". " .. l.name, cx, cy, bw, bh, function() if self.actions.learnAdv then self.actions.learnAdv(l.id) end end,
                        done and { green = true } or nil)
                    if not port then self.aiDescs[#self.aiDescs + 1] = { text = l.desc, x = cx + bw / 2, y = cy + 58 } end
                end
                by = y + math.ceil(#Lessons.advList / cols) * cellH + 4
                self.askText = "어떤 심화 연습을 해 볼까요?"
            else
                -- 상대 6명: 3개씩 두 줄, 버튼 아래에 한두 줄 설명
                local port = h > w * 1.15
                local cols = port and 1 or 3
                local bw = port and math.min(320, w - 40) or math.min(300, math.floor((w - 80 - gap * (cols - 1)) / cols))
                local total = bw * cols + gap * (cols - 1)
                local bh = port and 44 or 50
                local cellH = port and (bh + 8) or (50 + 8 + 2 * 18 + 12)
                for i, it in ipairs(row) do
                    local cx = math.floor(w / 2 - total / 2 + ((i - 1) % cols) * (bw + gap))
                    local cy = y + math.floor((i - 1) / cols) * cellH
                    add(it[1], cx, cy, bw, bh, it[2], it[3] and { green = true } or nil)
                    if not port then self.aiDescs[#self.aiDescs + 1] = { text = AI.LEVELS[i].desc, x = cx + bw / 2, y = cy + 58 } end
                end
                by = y + math.ceil(#row / cols) * cellH + 4
            end
            if by then
                add("뒤로", w * 0.5 - 120, by, 240, B.h, function()
                    if self.mode == "ai" and self.coachPick then self.coachPick = false; self.mode = "learn"; return end
                    self.mode = (self.mode == "ai" and "start") or ((self.mode == "stages" or self.mode == "advstages") and "learn") or "main"
                end)
            end
            if self.mode == "ai" then self.askText = self.coachPick and "어떤 상대와 연습해 볼까요?" or nil end
            self.askY = (self.mode == "ai" or self.mode == "stages" or self.mode == "advstages") and (y - 44) or nil
        elseif self.mode == "settings" then
            local items = Settings.items(function() if self.actions.config then self.actions.config() end end)
            local port = h > w * 1.15
            local bs, ny = Settings.grid(items, w * 0.5, port and h * 0.2 or h * 0.26, math.min(340, w - 40), 52, 14, port)
            local anchor
            for _, b in ipairs(bs) do
                add(b.label, b.x, b.y, b.w, b.h, b.onClick, { active = b.active, triangle = b.triangle, open = b.open })
                if b.isResolution then anchor = b end
            end
            add("뒤로", w * 0.5 - 120, ny + 10, 240, 52, function() Settings.dropOpen = false; self.mode = "main" end)
            for _, d in ipairs(Settings.dropdown(anchor, f)) do add(d.label, d.x, d.y, d.w, d.h, d.onClick, { active = d.active }) end
            self.settingsBottom = ny + 62
        end
        self.buttons = btns
    end

    -- 도트 배경: assets/title/bg.png (숲 일러스트, 480x270 도트) 를 화면 도트 캔버스에 가득 채움 + 떨어지는 꽃잎, 반딧불이
    function self:drawScenery(w, h)
        local G = love.graphics
        Pixel.setScale(Pixel.uiScale(w, h), w, h)
        Pixel.begin(0.35, 0.52, 0.88, 1)
        local aw, ah = Pixel.w, Pixel.h
        local bg = Assets.img("title/bg.png")
        if bg then
            local k = math.max(1, math.ceil(math.max(aw / bg:getWidth(), ah / bg:getHeight())))
            G.setColor(1, 1, 1, 1)
            G.draw(bg, math.floor((aw - bg:getWidth() * k) / 2), ah - bg:getHeight() * k, 0, k, k)   -- 가운데, 아래 맞춤
        else
            Scene.draw(aw, ah, self.time)
        end
        local n = #Flowers.list
        for k = 1, 12 do
            local f = Flowers.list[(k % n) + 1]
            local im = Assets.flower(f, "petal_" .. (k % 3))
            if im then
                local x = (k * 53 + self.time * 7 * (1 + k % 3) + math.sin(self.time + k) * 6) % (aw + 10) - 5
                local y = (k * 31 + self.time * (9 + (k % 5) * 3)) % (ah + 10) - 5
                G.setColor(1, 1, 1, 1); G.draw(im, math.floor(x), math.floor(y))
            end
        end
        -- 반딧불이: 풀숲 위를 천천히 떠다니며 깜빡임 (도트 단위)
        for k = 1, 18 do
            local x = (k * 97) % aw + math.sin(self.time * 0.6 + k * 1.7) * 8
            local y = ah * 0.55 + (k * 37) % math.floor(ah * 0.4) + math.sin(self.time * 0.9 + k) * 5
            local a = 0.5 + 0.5 * math.sin(self.time * 2.2 + k * 2.3)
            if a > 0.25 then
                x, y = math.floor(x), math.floor(y)
                G.setColor(0.78, 0.92, 0.35, 0.45 * a)
                G.rectangle("fill", x - 1, y, 3, 1); G.rectangle("fill", x, y - 1, 1, 3)
                G.setColor(0.97, 1, 0.6, a); G.rectangle("fill", x, y, 1, 1)
            end
        end
        Pixel.finish()
        Pixel.update(w, h)
    end

    -- 로고 (assets/title/logo.png): 화면 px 정수배, 아래 버튼 자리를 남기고 가능한 크게
    function self:logoRect(w, h)
        local im = Assets.img("title/logo.png")
        if not im then return nil end
        local T = Config.titleLayout
        if h < 520 then                                              -- 낮은 화면(폰 가로): 로고는 왼쪽, 단추는 오른쪽 한 줄
            local k = math.max(1, math.floor(math.min(w * 0.46 / im:getWidth(), (h - 40) / im:getHeight())))
            local lw, lh = im:getWidth() * k, im:getHeight() * k
            return { im = im, k = k, x = math.floor(w * 0.27 - lw / 2), y = math.floor((h - lh) / 2), w = lw, h = lh }
        end
        local btnH = 5 * (T.buttonH + T.buttonGap)
        local k = math.max(1, math.floor(math.min(w * 0.62 / im:getWidth(), (h - btnH - 56) / im:getHeight())))
        local lw, lh = im:getWidth() * k, im:getHeight() * k
        return { im = im, k = k, x = math.floor((w - lw) / 2), y = 20, w = lw, h = lh }
    end

    function self:draw(w, h, mx, my)
        local rw, rh = w, h
        self.vs = nil
        if h < 520 and self.mode ~= "main" then       -- 낮은 화면(폰 가로)의 하위 메뉴: 540 높이 기준 배치를 통째로 줄여서 보여 줌
            local k = h / 540
            self.vs = k; w, h = math.floor(w / k), 540; mx, my = mx / k, my / k
        end
        self:build(w, h)
        self:drawScenery(rw, rh)
        if self.vs then love.graphics.push(); love.graphics.scale(self.vs, self.vs); Fonts.smooth(true) end
        local ink, outl = { 1, 1, 1, 1 }, { 0.14, 0.24, 0.36, 1 }

        if self.mode == "main" or self.mode == "start" or self.mode == "ai" or self.mode == "learn" or self.mode == "stages" or self.mode == "advstages" then
            local R = self:logoRect(w, h)
            if R then
                local bob = (math.floor(self.time * 1.2) % 2 == 0) and 0 or R.k      -- 한 도트씩 천천히 숨쉬기
                love.graphics.setColor(1, 1, 1, 1)
                love.graphics.draw(R.im, R.x, R.y + bob, 0, R.k, R.k)
            else
                local T = Config.title.titleText(w, h)
                Fonts.printOutlined(Fonts.get(T.scale), "마주피움", T.x, T.y, "center", ink, outl, 6)
            end
            if (self.mode == "ai" or self.mode == "stages" or self.mode == "advstages") and self.askY then
                local ask = self.askText or "누구와 상대하시겠습니까?"
                local af = 3
                while af > 1 and Fonts.get(af):getWidth(ask) > w - 24 do af = af - 1 end        -- 좁은 화면: 한 줄에 들어가는 크기로
                Fonts.printOutlined(Fonts.get(af), ask, w * 0.5, self.askY, "center",
                    { 1, 1, 1, 1 }, { 0.10, 0.17, 0.12, 1 }, 2)
                for _, d in ipairs(self.aiDescs or {}) do                    -- 상대 설명 (\n 줄바꿈)
                    local i = 0
                    for ln in (d.text .. "\n"):gmatch("(.-)\n") do
                        Fonts.printOutlined(Fonts.get(1), ln, d.x, d.y + i * 18, "center", { 1, 1, 1, 1 }, { 0.08, 0.12, 0.08, 1 }, 1)
                        i = i + 1
                    end
                end
            end
        elseif self.mode == "settings" then
            W.panel(w * 0.5 - 390, h * 0.08, 780, (self.settingsBottom or h * 0.8) + 24 - h * 0.08)
            love.graphics.setColor(P.text)
            Fonts.printAligned(Fonts.get(4), "설정", w * 0.5, h * 0.14, "center")
        end

        if self.mode ~= "settings" then      -- 버전: 오른쪽 아래
            local f = Fonts.get(1)
            Fonts.printOutlined(f, require("src.version"), w - 14, h - f:getHeight() - 10, "right",
                { 1, 1, 1, 1 }, { 0.10, 0.17, 0.12, 1 }, 1)
        end

        for _, b in ipairs(self.buttons) do W.drawButton(b, mx, my) end
        local nt = self.notice
        if nt and self.mode == "main" then
            local f = Fonts.get(2)
            local a = math.min(1, (2.6 - nt.t) / 0.5)
            local tw = f:getWidth(nt.text)
            local y = (nt.y or h * 0.4) - f:getHeight() - 12 - math.min(10, nt.t * 40)
            Fonts.printOutlined(f, nt.text, math.floor(w / 2), math.floor(y), "center", { 1, 1, 1, a }, { 0.08, 0.12, 0.10, a }, 2)
        end
        if self.vs then Fonts.smooth(false); love.graphics.pop() end
    end

    function self:mousepressed(x, y, button)
        if button ~= 1 then return end
        if self.vs then x, y = x / self.vs, y / self.vs end
        for i = #self.buttons, 1, -1 do          -- 위에 그려진 것(펼친 목록)부터
            local b = self.buttons[i]
            if not b.disabled and W.inRect(x, y, b) then b.onClick(); return end
        end
    end

    function self:keypressed(key)
        if key == "escape" and self.mode ~= "main" then
            local back = { ai = "start", learn = "start", stages = "learn" }
            if self.mode == "ai" and self.coachPick then self.coachPick = false; self.mode = "learn"; return end
            self.mode = back[self.mode] or "main"; return
        end
    end

    return self
end

return Title
