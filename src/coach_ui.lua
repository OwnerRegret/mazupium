-- src/coach_ui.lua
-- ============================================================================
-- 클로버의 가르침 (학습하기): 본 게임 화면 위에 얹는 클로버 말풍선.
--   내가 둘 때마다 그 수를 평가하고(coach:explain), 상대의 수를 풀이하고(coach:describeOpp),
--   내 차례에는 조언(coach:advise)을 함. [힌트] 로 추천 수, 왼쪽 아래 [뒤로가기] 로 한 수 무르기.
--   바깥(main.lua)에서 쓰는 곳: start / update / draw / mousepressed / keypressed
-- ============================================================================

local Fonts   = require("src.fonts")
local W       = require("src.widgets")
local Pixel   = require("src.pixel")
local Assets  = require("src.assets")
local Coach   = require("src.coach")
local Config  = require("src.config")
local Tutorial = require("src.tutorial")
local Victory = require("src.victory")

local CoachUI = {}
local utf8 = require("utf8")      -- LÖVE(LuaJIT)는 utf8 을 require 로 가져와야 함
local INK, GREEN, GOLD = { 0.165, 0.094, 0.063 }, { 0.10, 0.52, 0.20 }, { 1.0, 0.82, 0.25 }
local PADX, PADY = 28, 24
local CLOVER = "flowers/12_clover/clover.png"
local SCORE = { brilliant = 100, best = 100, good = 85, inacc = 60, mistake = 30, blunder = 0 }

-- game = 본 게임, actions = { layout = fn(game)->L }
function CoachUI.new(game, geo, actions)
    local self = { game = game, geo = geo, coach = Coach.new(geo), actions = actions,
                   active = false, t = 0, feedT = 0, nextAt = 0, feed = {}, queue = {}, history = {}, sent = {}, buttons = {}, mx = 0, my = 0 }

    function self:start()
        self.active = true
        self.nTurns, self.log = 0, {}
        self.myEx, self.oppEx, self.advice = nil, nil, nil
        self.hintLevel, self.hintFocus, self.hintLines = 0, nil, nil
        self.focus, self.ended, self.toast = nil, false, nil
        self.feed, self.history, self.sent = {}, {}, {}                    -- 채팅처럼 올라오는 말풍선들
        self.queue = { { text = "같이 한 판 둬 봐요, *정원사*님!", kind = "sys" },       -- 게임에 들어오자마자
                       { text = "제가 옆에서 조언할게요.", kind = "sys" } }
        self.t, self.feedT, self.nextAt = 0, 0, 0
        self.scroll, self.maxScroll = 0, 0
        self.greeted = true
        self.histOpen, self.myExTurn, self.wouldJob, self.wouldFor, self.oppExTurn = false, nil, nil, nil, nil
        self.lastBranch = game.rec and game.rec.branch
    end
    function self:stop() self.active = false; game.coachHoverTurn = nil; self:endWould() end

    local function join(lines, from, to)
        local o = {}
        for i = from or 1, to or #lines do if lines[i] then o[#o + 1] = lines[i] end end
        return table.concat(o, " ")
    end

    local function myTurn() return game.state ~= "gameover" and game.state ~= "select" and game.currentPlayer == "red" end

    -- 말풍선 글 다시 만들기. 같은 말은 (종류, 몇 번째 턴) 기준으로 한 번만 올림 → 상대가 둔 뒤에 내 수 피드백이 다시 올라오지 않음
    function self:compose()
        local parts, focus = {}, {}
        local function add(kind, id, text, round) if text and text ~= "" then parts[#parts + 1] = { kind = kind, id = id, text = text, round = round } end end
        if game.state == "gameover" then
            local say, insight = self:summary()
            self.insight = insight
            add("sys", "end", say, true)
        else
            if self.myEx then
                local ex = self.myEx
                add("my", self.myExTurn, "내 수: " .. ex.name .. " " .. ex.mark .. " — " .. (ex.lines[2] or ex.lines[1] or ""), true)   -- 내 수 피드백에서 새 턴 묶음이 시작됨
            end
            if self.oppEx and myTurn() then
                add("opp", self.oppExTurn, self.oppEx.lines[1])
                for _, f in ipairs(self.oppEx.focus or {}) do focus[#focus + 1] = f end
            end
            if myTurn() and self.advice then
                local urgent = (self.advice.kind == "win" or self.advice.kind == "danger")
                add("advice", game.turnCount, join(self.advice.lines, 1, urgent and 2 or 1))
                for _, f in ipairs(self.advice.focus or {}) do focus[#focus + 1] = f end
            end
            if self.hintLines then
                add("hint", game.turnCount, "힌트 " .. self.hintLevel .. "/3: " .. join(self.hintLines))
                for _, f in ipairs(self.hintFocus or {}) do focus[#focus + 1] = f end
            end
        end
        if game.state ~= "gameover" then self.insight = nil end
        self.focus = focus
        -- 한 덩어리씩 따로 말풍선으로 올림
        for _, part in ipairs(parts) do
            local first = true
            for line in (part.text .. "\n"):gmatch("(.-)\n") do
                if line ~= "" then
                    local key = part.kind .. "|" .. tostring(part.id) .. "|" .. line
                    if not self.sent[key] then
                        self.sent[key] = true
                        self.queue[#self.queue + 1] = { text = line, kind = part.kind, round = part.round and first }
                        first = false
                    end
                end
            end
        end
    end

    function self:summary()                      -- 돌려주는 값: 클로버의 말(머리말+팁), 통계 한 줄(승리 멘트 아래 별도 상자)
        local n, cnt, sum = 0, {}, 0
        for _, tag in pairs(self.log) do n = n + 1; cnt[tag] = (cnt[tag] or 0) + 1; sum = sum + SCORE[tag] end
        local head
        if game.winner == "red" then head = "꽃이 활짝 피었어요! 정말 잘 두셨어요."
        elseif game.winner == "blue" then head = "아쉽게 졌어요. 하지만 한 판 두면서 배운 게 있을 거예요."
        else head = "끝까지 꽃이 피지 않았어요. 위더메이트, 비겼어요." end
        if n == 0 then return head, nil end
        local bits = {}
        local order = { { "brilliant", "탁월" }, { "best", "최선" }, { "good", "좋은 수" }, { "inacc", "아쉬움" }, { "mistake", "실수" }, { "blunder", "블런더" } }
        for _, o in ipairs(order) do if cnt[o[1]] then bits[#bits + 1] = o[2] .. " " .. cnt[o[1]] end end
        local line = string.format("내 수 %d개 — %s. 정확도 *%d%%*예요.", n, table.concat(bits, ", "), math.floor(sum / n + 0.5))
        local tip
        if (cnt.blunder or 0) > 0 then tip = "블런더가 있었어요. [돌아보기]에서 어느 수였는지, 왜 그랬는지 같이 살펴봐요."
        elseif (cnt.mistake or 0) > 0 then tip = "실수가 조금 있었어요. [돌아보기]에서 확인해 봐요."
        else tip = "큰 실수 없이 깔끔했어요!" end
        return head .. "\n" .. tip, line
    end

    -- 새 턴 기록을 읽어 평가/풀이 갱신
    local function syncTurns()
        local turns = game:getTurns()
        local k = #turns
        if self.job and self.jobTurn > k then self.job = nil end            -- 무르기로 사라진 턴의 계산은 버림
        if k < self.nTurns then                            -- 무르기 등으로 줄어듦
            for i = k + 1, self.nTurns do self.log[i] = nil end
            self.nTurns = k
            self.myEx, self.oppEx = nil, nil
            if k > 0 then
                local pos, mv = self.coach:posFromTurns(turns, k)
                local t = turns[k]
                if t.player == "red" then self.myEx = nil end
            end
        end
        local changed = false
        -- 새 턴은 한 번에 하나씩, 코루틴으로 나눠서 계산 (게임 화면이 멈추지 않게)
        while self.nTurns < k or self.job do
            if not self.job then
                local i = self.nTurns + 1
                local t = turns[i]
                local pos, mv = self.coach:posFromTurns(turns, i)
                local mine = (t.player == "red")
                self.job = Coach.job(function()
                    if mine then return self.coach:explain(pos, mv, t.bloom ~= nil) end
                    return self.coach:describeOpp(pos, mv)
                end)
                self.jobTurn, self.jobMine = i, mine
            end
            if not self.job:step(0.006) then self.thinking = true; return changed end
            local j = self.job
            if j.err then print("coach error: " .. tostring(j.err)) end
            local i = self.jobTurn
            if self.jobMine then
                self.myEx, self.oppEx = j.result, nil
                self.myExTurn = i
                self.log[i] = j.result and j.result.tag
                self.hintLevel, self.hintFocus, self.hintLines = 0, nil, nil
            else
                self.oppEx = j.result
                self.oppExTurn = i
            end
            self.job, self.nTurns, changed = nil, i, true
        end
        self.thinking = false
        return changed
    end

    function self:update(dt)
        if not self.active then return end
        self.t = self.t + dt
        self.feedT = self.feedT + dt
        -- 되짚기 [여기서부터] 로 다른 분기가 이어졌으면: 물렀을 때처럼 말풍선·평가를 비우고 이 자리에서 다시 조언
        local br = game.rec and game.rec.branch
        if br ~= self.lastBranch then
            self.lastBranch = br
            self:endWould()
            local k = #game:getTurns()
            self.ended, self.job, self.thinking = false, nil, false
            self.hintLevel, self.hintFocus, self.hintLines = 0, nil, nil
            self.myEx, self.oppEx, self.myExTurn, self.oppExTurn, self.wouldJob, self.wouldFor = nil, nil, nil, nil, nil, nil
            self.advice, self.adviceJob = nil, nil
            for i = k + 1, self.nTurns do self.log[i] = nil end
            self.nTurns = k
            self.sent, self.feed, self.queue, self.scroll = {}, {}, {}, 0
            self.sig = nil
        end
        local wv = self.wouldView
        if wv then
            wv.t = wv.t + dt
            if game.turnCount ~= wv.tc or game.state == "gameover" then self:endWould()
            else game.coachView.idx = (wv.t > 1.0) and 2 or 1 end
        end
        local changed = syncTurns()
        if self.wouldJob and self.wouldJob:step(0.006) then       -- [너라면?] 계산 끝
            local r = self.wouldJob.result
            self.wouldJob = nil
            if r and r.B and r.B.mv then
                local line = "저라면 *" .. self.coach.N:format(r.B.mv) .. "* 을 뒀어요. " .. join(r.h.lines)
                self.queue[#self.queue + 1] = { text = line, kind = "would" }
                self.wouldFor = self.myExTurn
                self:startWouldView(r)
            end
        end
        if self.thinking then return end                    -- 계산 중에는 조용히 (화면은 계속 흐름). 끝나면 말풍선이 올라옴
        if self.adviceJob then
            if self.adviceJob:step(0.006) then
                self.advice = self.adviceJob.result
                self.adviceJob = nil
                self:compose()
            end
        end
        local sig = game.turnCount .. ":" .. tostring(game.state) .. ":" .. tostring(game.currentPlayer) .. ":" .. tostring(game.winner)
        if sig ~= self.sig or changed then
            self.sig = sig
            if self.hintTurn ~= game.turnCount then self.hintLines, self.hintFocus, self.hintLevel = nil, nil, 0 end
            if game:introDone() and game.state ~= "select" then
                self.advice = nil
                self.adviceJob = nil
                if game.state ~= "gameover" and myTurn() then
                    local pos = self.coach:posFromGame(game)
                    self.adviceJob = Coach.job(function() return self.coach:advise(pos) end)
                end
                if game.state == "gameover" then self.hintLines = nil end
                self:compose()
                self.greeted = true
            end
        end
        if self.focus and (game.pendingCell or game.selectedDiscId) then self.focus = nil end     -- 두기 시작하면 표시 끔
        self:stepFeed(dt)
    end

    -- [힌트]
    function self:giveHint()
        if not myTurn() or game.aiLock then return end
        self.hintLevel = math.min(3, self.hintLevel + 1)
        local h = self.coach:hint(self.coach:posFromGame(game), self.hintLevel)
        self.hintLines, self.hintFocus, self.hintTurn = h.lines, h.focus, game.turnCount
        self:compose()
    end

    -- [너라면?]: 내가 아쉬움·실수·블런더를 둔 판에서 클로버라면 어떻게 뒀을지
    function self:canWould()
        local e = self.myEx
        return e and (e.tag == "inacc" or e.tag == "mistake" or e.tag == "blunder") and self.myExTurn and not self.wouldJob and not game.aiLock
            and self.wouldFor ~= self.myExTurn and game.state ~= "gameover" and game.state ~= "select"
    end
    function self:whatWouldYou()
        if not self:canWould() then return end
        local turns = game:getTurns()
        if not turns[self.myExTurn] then return end
        local pos = self.coach:posFromTurns(turns, self.myExTurn)
        self.wouldJob = Coach.job(function()
            local B = self.coach:best(pos)
            return { B = B, h = self.coach:hint(pos, 3), after = B.mv and self.coach:rate(pos, B.mv).after or nil }
        end)
    end

    -- [너라면?] 보기: 내 수 직전 판으로 돌아가 클로버의 수를 두어 보임 (되짚기의 과거 보기 장치를 재사용)
    function self:startWouldView(r)
        local turns, k = game:getTurns(), self.myExTurn
        if not (r.after and k and turns[k]) then return end
        local prev = turns[k - 1]
        local t0 = { owners = {}, player = "blue" }
        if prev then for key, v in pairs(prev) do t0[key] = v end; t0.owners = prev.owners or {} end
        local owners = {}
        for c = 1, #r.after do owners[c] = (r.after[c] == 1 and "red") or (r.after[c] == 2 and "blue") or nil end
        local mv = r.B.mv
        local t1 = { owners = owners, player = "red", cell = mv.cell, discId = mv.disc, steps = mv.steps, n = k }
        self.wouldView = { turns = { t0, t1 }, t = 0, tc = game.turnCount }
        game.coachView = { turns = self.wouldView.turns, idx = 1 }
    end
    function self:endWould()
        self.wouldView = nil
        game.coachView = nil
    end
    function self:wouldBack() self:endWould() end
    function self:wouldHere()
        local k = self.myExTurn
        if not k or game.aiLock then return end
        self:endWould()
        game:resumeFrom(game.rec.game, game.rec.branch, math.max(0, k - 1))      -- 내 수 직전부터 다시 (되짚기 [여기서부터]와 같음)
    end

    -- [뒤로가기]: 미리보기부터 취소하고, 없으면 내 마지막 수 직전(내 차례)으로
    function self:undo()
        if game.aiLock or game.state == "select" then return end
        if game.pendingCell or game.previewSteps ~= 0 then game:resetPreview(); return end
        self:endWould()
        local turns = game:getTurns()
        local cut
        for i = #turns, 1, -1 do if turns[i].player == "red" then cut = i; break end end
        if not cut then game:notify("더 이상 물릴 수가 없어요."); return end
        local nt = {}
        for i = 1, cut - 1 do nt[i] = turns[i] end
        local nb = { id = 1, parent = nil, turns = nt }
        game.rec.game.branches = { nb }
        game:attachBranch(game.rec.game, nb)
        self.lastBranch = game.rec.branch
        game.sandbox, game.coachMode, game.pinFlip = true, true, true
        game.introT = 1                                  -- 보드가 다시 올라오지 않게
        self.ended = false
        self.hintLevel, self.hintFocus, self.hintLines = 0, nil, nil
        self.myEx, self.myExTurn, self.wouldJob, self.wouldFor = nil, nil, nil, nil
        self.sent, self.feed, self.queue, self.scroll = {}, {}, {}, 0       -- 물렀으니 같은 조언도 다시 말해 주고, 이번 묶음은 비움
        syncTurns()
        game:notify("한 수 물렀어요. 다시 생각해 봐요!")
        self.sig = nil
    end

    -- ------------------------------------------------------------ 그리기
    local LH, GAP, CPADY = 38, 10, 16
    local function feedGeom(w, h)
        local PX = Pixel.PX
        local L = self.actions.layout(game)
        if game.state == "gameover" and game.winner then           -- 승리 화면: 튜토리얼 끝 화면처럼 클로버 오른쪽에 넓게
            local x0 = 16 + 36 * PX + 8
            return L, math.max(300, math.floor((w * 0.58 - x0) / PX) * PX), h - 8 - 4 * PX, x0, true
        end
        local bw = math.max(220, math.floor((L.cx - 1.95 * L.R - 14 - 16) / PX) * PX)
        local bottom = h - 8 - 44 - 8 - 32 * PX - 4 * PX
        if h > w * 1.15 then bw = math.floor((w - 32) / PX) * PX end     -- 세로 화면: 가로로 넓게 (보드는 위로 올라감)
        return L, bw, bottom, 16, false
    end

    -- 말풍선 하나의 글줄 (폭이 바뀌면 다시 계산)
    local function wrapOf(m, bw)
        if m.bw ~= bw then m.lines = Tutorial.wrapRich(Fonts.get(2), m.text, bw - 2 * PADX); m.bw = bw end
        return m.lines
    end

    -- 대기열에서 한 개씩 올리고, 위치(목표/현재)를 갱신. 새 턴 묶음(round)이 시작되면 쌓인 말풍선을 비움
    function self:stepFeed(dt)
        local w, h = love.graphics.getDimensions()
        local L, bw, bottom = feedGeom(w, h)
        if #self.queue > 0 and self.feedT >= self.nextAt then
            local e = table.remove(self.queue, 1)
            if e.round then self.feed = {}; self.scroll = 0 end
            self.feed[#self.feed + 1] = { text = e.text, kind = e.kind, age = 0, y = nil }
            self.history[#self.history + 1] = { text = e.text, turn = game.turnCount, k = #game:getTurns() }
            self.nextAt = self.feedT + 0.55
        end
        local cur = bottom
        local topLimit = 130
        if h > w * 1.15 then       -- 세로 화면: 말풍선이 있으면 보드를 위로 올리고, 말풍선은 그 아래에만 쌓임
            local want = (#self.feed > 0 or #self.queue > 0) and 1 or 0
            game.coachLift = (game.coachLift or 0) + (want - (game.coachLift or 0)) * math.min(1, dt * 6)
            local Lb = self.actions.layout(game)
            local lowest = Lb.cy
            for _, d in pairs(game.geo.discs) do local _, dy = game.geo:toScreen(d.x, d.y, Lb); lowest = math.max(lowest, dy + Lb.R) end
            topLimit = math.max(130, math.floor(lowest + 8))
        else game.coachLift = 0 end
        local wouldOk = self:canWould()
        local lastMy, wouldBub
        for i = #self.feed, 1, -1 do if self.feed[i].kind == "my" then lastMy = self.feed[i]; break end end
        for i = #self.feed, 1, -1 do if self.feed[i].kind == "would" then wouldBub = self.feed[i]; break end end
        self.scroll = math.max(0, math.min(self.scroll or 0, self.maxScroll or 0))
        self.scrollNow = (self.scrollNow or 0) + (self.scroll - (self.scrollNow or 0)) * math.min(1, dt * 14)
        for i = #self.feed, 1, -1 do
            local m = self.feed[i]
            local lines = wrapOf(m, bw)
            local btnRow = (i == #self.feed) or (m == lastMy and wouldOk) or (m == wouldBub and self.wouldView ~= nil)
            m.h = math.ceil((2 * CPADY + #lines * LH + (btnRow and (44 + 8) or 0)) / Pixel.PX) * Pixel.PX   -- 도트 배수 (찌그러짐 방지)
            m.ty0 = cur - m.h
            cur = m.ty0 - GAP
        end
        self.maxScroll = math.max(0, topLimit - cur - GAP)
        for i = 1, #self.feed do
            local m = self.feed[i]
            m.ty = m.ty0 + self.scrollNow
            m.hide = m.ty < topLimit or m.ty + m.h > bottom + 8
            if not m.y then m.y = bottom + 36 end
            m.y = m.y + (m.ty - m.y) * math.min(1, dt * 14)
            m.age = m.age + dt
        end
        while #self.feed > 80 do table.remove(self.feed, 1) end
    end

    -- 마우스 휠: 올라온 말풍선 오르내리기
    function self:wheel(mx, my, wy)
        if not self.active or game.state == "select" or self.histOpen then return false end
        local w, h = love.graphics.getDimensions()
        local L, bw = feedGeom(w, h)
        if mx > 16 + bw + 8 or my < 120 then return false end
        self.scroll = math.max(0, math.min((self.scroll or 0) + wy * 60, self.maxScroll or 0))
        return true
    end

    function self:layoutButtons(w, h)
        local f = Fonts.get(2)
        local L, bw, bottom, fx0, endMode = feedGeom(w, h)
        local b = {}
        b[#b + 1] = { id = "undo", label = "뒤로가기", font = f, x = 16, y = h - 8 - 44, w = 150, h = 44,
                      disabled = game.aiLock or game.state == "select", onClick = function() self:undo() end }
        local last = self.feed[#self.feed]
        local hy = last and (last.y + last.h - CPADY - 44) or (bottom - 44)
        local hintX = fx0 + bw - PADX - 84
        local scrolled = (self.scrollNow or 0) > 2
        b[#b + 1] = { id = "hint", label = "힌트", font = f, x = hintX, y = hy, w = 84, h = 44,
                      disabled = (not myTurn()) or game.aiLock or not last, hidden = scrolled or endMode, onClick = function() self:giveHint() end }
        local my                                              -- [너라면?] 은 "내 수" 피드백 말풍선에 붙임
        for i = #self.feed, 1, -1 do if self.feed[i].kind == "my" then my = self.feed[i]; break end end
        if my then
            local wx = hintX + 84 - 112                              -- 오른쪽 아래 (힌트와 같은 말풍선이면 힌트 왼쪽)
            if my == last then wx = hintX - 8 - 112 end
            b[#b + 1] = { id = "would", label = "너라면?", font = f, x = wx, y = my.y + my.h - CPADY - 44, w = 112, h = 44,
                          disabled = not self:canWould(), hidden = scrolled or not self:canWould() or my.hide, onClick = function() self:whatWouldYou() end }
        end
        local wb                                              -- [너라면?] 대답 말풍선: [돌아가기] [여기서부터]
        for i = #self.feed, 1, -1 do if self.feed[i].kind == "would" then wb = self.feed[i]; break end end
        if wb and self.wouldView then
            local hw = W.fitWidth(f, "여기서부터", 26)
            local bk = W.fitWidth(f, "돌아가기", 26)
            local by = wb.y + wb.h - CPADY - 44
            local hx = fx0 + bw - PADX - hw
            b[#b + 1] = { id = "wouldHere", label = "여기서부터", font = f, x = hx, y = by, w = hw, h = 44, green = true,
                          hidden = scrolled or wb.hide, onClick = function() self:wouldHere() end }
            b[#b + 1] = { id = "wouldBack", label = "돌아가기", font = f, x = hx - 8 - bk, y = by, w = bk, h = 44,
                          hidden = scrolled or wb.hide, onClick = function() self:wouldBack() end }
            for _, x in ipairs(b) do if x.id == "hint" then x.hidden = true end end
        end
        -- 대화 기록 (햄버거 왼쪽)
        local M = Config.menu
        self.histBtn = { id = "hist", icon = "chat", active = self.histOpen, x = w - M.marginRight - M.buttonSize * 2 - 8, y = M.y,
                         w = M.buttonSize, h = M.buttonSize, onClick = function() self.histOpen = not self.histOpen end }
        b[#b + 1] = self.histBtn
        self.buttons = b
        return bw, fx0, endMode
    end

    local function ring(G, x, y, r, t)
        local pulse = 0.5 + 0.5 * math.sin(t * 5)
        G.setLineWidth(3)
        G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.25 + 0.2 * pulse); G.circle("fill", x, y, r * 0.30, 32)
        G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.7 + 0.3 * pulse); G.circle("line", x, y, r * (0.30 + 0.04 * pulse), 32)
    end

    function self:drawFocus(L)
        if not self.focus or #self.focus == 0 or not myTurn() or game.aiLock then return end
        local G = love.graphics
        local pulse = 0.5 + 0.5 * math.sin(self.t * 5)
        for _, f in ipairs(self.focus) do
            if f.type == "cell" then
                local c = geo.cells[f.id]
                local x, y = geo:toScreen(c.x, c.y, L)
                ring(G, x, y, L.R, self.t)
            elseif f.type == "disc" then
                local d = geo.discs[f.id]
                local x, y = geo:toScreen(d.x, d.y, L)
                G.setLineWidth(3)
                G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.45 + 0.35 * pulse)
                local n = 40
                for i = 0, n - 1, 2 do
                    local a0 = i / n * math.pi * 2 + self.t * 0.6
                    G.arc("line", "open", x, y, L.R * 0.97, a0, a0 + math.pi * 2 / n, 6)
                end
            end
        end
        G.setLineWidth(1)
    end

    function self:draw(w, h, mx, my)
        if not self.active or game.state == "select" then return end
        local G = love.graphics
        local PX = Pixel.PX
        self.mx, self.my = mx, my
        local L = self.actions.layout(game)
        self:drawFocus(L)
        local bw, fx0, endMode = self:layoutButtons(w, h)
        -- 클로버
        local sprH = 32 * PX
        local cy0 = h - 8 - 44 - 8 - sprH - ((math.floor(self.t * 2.5) % 2 == 0) and 0 or PX)
        local im = Assets.img(CLOVER)
        if im then G.setColor(1, 1, 1, 1); G.draw(im, 16, cy0, 0, PX, PX) end
        local f2 = Fonts.get(2)
        local nFeed = #self.feed
        for i, m in ipairs(self.feed) do
            local alpha = math.max(0, math.min(1, m.age / 0.18))
            if m.hide then alpha = alpha * math.max(0, math.min(1, (m.y - 110) / 40)) end
            if alpha > 0 and m.y then
                local x0, y0 = fx0, math.floor(m.y)
                G.setColor(1, 1, 1, alpha)
                W.panel(x0, y0, bw, m.h, "panel_paper", PX)
                if i == nFeed and endMode then  -- 승리 화면: 꼬리는 왼쪽 (클로버 쪽)
                    local ext = { [-3] = 1, [-2] = 2, [-1] = 3, [0] = 4, [1] = 3, [2] = 2, [3] = 1 }
                    local yc = math.max(y0 + 5 * PX, math.min(y0 + m.h - 5 * PX, cy0 + 16 * PX))
                    yc = y0 + math.floor((yc - y0) / PX) * PX
                    G.setColor(0.165, 0.094, 0.063, alpha)
                    for j = -3, 3 do G.rectangle("fill", x0 - ext[j] * PX, yc + j * PX, ext[j] * PX + PX, PX) end
                    G.setColor(0.953, 0.918, 0.824, alpha)
                    for j = -2, 2 do G.rectangle("fill", x0 - (ext[j] - 1) * PX, yc + j * PX, (ext[j] - 1) * PX + PX, PX) end
                elseif i == nFeed then              -- 꼬리: 가장 아래(최근) 말풍선만 클로버 쪽으로
                    local xc = x0 + 16 * PX
                    local ext = { [-3] = 1, [-2] = 2, [-1] = 3, [0] = 4, [1] = 3, [2] = 2, [3] = 1 }
                    local by = y0 + m.h
                    G.setColor(0.165, 0.094, 0.063, alpha)
                    for j = -3, 3 do G.rectangle("fill", xc + j * PX, by - PX, PX, ext[j] * PX + PX) end
                    G.setColor(0.953, 0.918, 0.824, alpha)
                    for j = -2, 2 do G.rectangle("fill", xc + j * PX, by - PX, PX, (ext[j] - 1) * PX + PX) end
                end
                for li, ln in ipairs(m.lines or {}) do
                    local x = x0 + PADX
                    local y = y0 + CPADY + (li - 1) * LH
                    for _, r in ipairs(ln) do
                        local c = r[2] and GREEN or INK
                        G.setColor(c[1], c[2], c[3], alpha)
                        Fonts.print(f2, r[1], x, y)
                        if r[2] then Fonts.print(f2, r[1], x + 1, y); x = x + 1 end
                        x = x + f2:getWidth(r[1])
                    end
                end
            end
        end
        -- 승리 화면: 통계 한 줄은 승리 멘트 블록(꽃 이름·TURN·버튼) 아래에 별도 상자로
        if endMode and self.insight and game.state == "gameover" then
            local Lv = Victory.layout(game, w, h, PX)
            local a = math.max(0, math.min(1, (game:getVictorySlide() - 0.55) / 0.35))
            if Lv and a > 0 then
                local pw = Victory.panelW(w)
                local cx = w - 24 - pw / 2
                local lines = Tutorial.wrapRich(f2, self.insight, pw - 2 * PADX)
                local ph = math.ceil((2 * CPADY + #lines * LH) / PX) * PX
                local px, py = math.floor(cx - pw / 2), Lv.garden.y + Lv.garden.h + 20
                G.setColor(1, 1, 1, a)
                W.panel(px, py, pw, ph, "panel_paper", PX)
                for li, ln in ipairs(lines) do
                    local x, y = px + PADX, py + CPADY + (li - 1) * LH
                    for _, r in ipairs(ln) do
                        local c = r[2] and GREEN or INK
                        G.setColor(c[1], c[2], c[3], a)
                        Fonts.print(f2, r[1], x, y)
                        if r[2] then Fonts.print(f2, r[1], x + 1, y); x = x + 1 end
                        x = x + f2:getWidth(r[1])
                    end
                end
            end
        end
        for _, b in ipairs(self.buttons) do
            local fromFeed = (b.id == "hint" or b.id == "would" or b.id == "wouldHere" or b.id == "wouldBack")
            if not b.hidden and not (fromFeed and (nFeed == 0 or #self.queue > 0)) then W.drawButton(b, mx, my) end
        end
        self:drawHistory(w, h, mx, my)
    end

    -- 지난 대사 목록: 줄에 마우스를 올리면 그때의 보드를 보여 줌
    local HROW, HW, HMAX = 28, 340, 12
    function self:histLayout(w)
        local M = Config.menu
        local n = math.min(#self.history, HMAX)
        local x = w - M.marginRight - M.buttonSize * 2 - 8 + M.buttonSize - HW
        local y = M.y + M.buttonSize + 8
        return { x = x, y = y, w = HW, h = math.max(1, n) * HROW + 16, n = n }
    end

    function self:drawHistory(w, h, mx, my)
        game.coachHoverTurn = nil
        if not self.histOpen then return end
        local G = love.graphics
        local R = self:histLayout(w)
        W.panel(R.x, R.y, R.w, R.h)
        local f = Fonts.get(1)
        if #self.history == 0 then
            G.setColor(0.7, 0.72, 0.78, 1); Fonts.print(f, "아직 대화가 없어요", R.x + 14, R.y + 12)
            return
        end
        local first = #self.history - R.n
        for i = 1, R.n do
            local e = self.history[first + i]
            local ry = R.y + 8 + (i - 1) * HROW
            local hov = mx >= R.x and mx <= R.x + R.w and my >= ry and my < ry + HROW
            if hov then
                G.setColor(1, 1, 1, 0.14); G.rectangle("fill", R.x + 6, ry, R.w - 12, HROW - 2, 4, 4)
                if (e.k or 0) > 0 then game.coachHoverTurn = e.k end
            end
            local txt = e.text:gsub("%*", "")
            if f:getWidth(txt) > R.w - 28 then                -- 글자(UTF-8) 단위로 자름 (바이트로 자르면 한글이 깨져 오류)
                local n = utf8.len(txt) or 0
                local function cut(k) return txt:sub(1, (utf8.offset(txt, k + 1) or (#txt + 1)) - 1) .. "…" end
                while n > 1 and f:getWidth(cut(n)) > R.w - 28 do n = n - 1 end
                txt = cut(n)
            end
            G.setColor(0.93, 0.95, 1.0, 1); Fonts.print(f, txt, R.x + 14, ry + 7)
        end
    end

    function self:mousepressed(x, y, button)
        if not self.active or button ~= 1 or game.state == "select" then return false end
        local w, h = love.graphics.getDimensions()
        self:layoutButtons(w, h)
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if not b.hidden and W.inRect(x, y, b) then
                if not b.disabled then b.onClick() end
                return true
            end
        end
        if self.histOpen and W.inRect(x, y, self:histLayout(w)) then return true end
        return false
    end

    return self
end

return CoachUI
