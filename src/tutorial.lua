-- src/tutorial.lua
-- ============================================================================
-- 튜토리얼: 진짜 보드(Game + Renderer)를 그대로 써서 직접 해 보는 방식
--   * 마우스(클릭·드래그·휠), Space, Enter 만 가르침 (키보드는 보조)
--   * 단계(steps)마다 허용 입력(allow)과 완료 조건(done)이 있고, 빛나는 칸/원판으로 안내
--   * 기록은 저장하지 않음 (game.sandbox = true)
--   단계 고치기: 아래 buildSteps() 의 표만 고치면 됨
-- ============================================================================

local Config   = require("src.config")
local Fonts    = require("src.fonts")
local W        = require("src.widgets")
local Game     = require("src.game")
local Renderer = require("src.renderer")
local Flowers  = require("src.flowers")
local Victory  = require("src.victory")
local Pixel    = require("src.pixel")
local Assets   = require("src.assets")
local Geometry = require("src.geometry")
local Coach    = require("src.coach")
local utf8     = require("utf8")      -- LÖVE(LuaJIT)는 utf8 을 require 로 가져와야 함

local P = W.palette
local GOLD = { 1, 0.88, 0.35 }

local Tutorial = {}

-- 색 글자 줄바꿈: "*...*" 사이는 초록색(클로버색). "\n" 은 강제 줄바꿈. 반환: 줄 목록, 줄 = { {text, green}, ... }
local function wrapRich(font, text, maxW)
    local words, cur, green = {}, {}, false
    local function push(str) if str ~= "" then cur[#cur + 1] = { str, green } end end
    local buf = ""
    local function flushWord() push(buf); buf = ""; if #cur > 0 then words[#words + 1] = cur; cur = {} end end
    for ch in text:gmatch(utf8.charpattern) do
        if ch == "*" then push(buf); buf = ""; green = not green
        elseif ch == " " then flushWord()
        elseif ch == "\n" then flushWord(); words[#words + 1] = "\n"
        else buf = buf .. ch end
    end
    flushWord()
    local function wordW(w) local n = 0; for _, r in ipairs(w) do n = n + font:getWidth(r[1]) + (r[2] and 1 or 0) end; return n end
    local sp = font:getWidth(" ")
    local lines, line, lw = {}, {}, 0
    for _, w in ipairs(words) do
        if w == "\n" then lines[#lines + 1] = line; line, lw = {}, 0
        else
            local ww = wordW(w)
            if #line > 0 and lw + sp + ww > maxW then lines[#lines + 1] = line; line, lw = {}, 0 end
            if #line > 0 then line[#line + 1] = { " ", false }; lw = lw + sp end
            for _, r in ipairs(w) do line[#line + 1] = r end
            lw = lw + ww
        end
    end
    if #line > 0 then lines[#lines + 1] = line end
    return lines
end

local function easeOutBack(t)
    local c1 = 1.70158; local c3 = c1 + 1
    return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end

local TOAST_LIFE = 1.5               -- 알림이 나타나서 사라질 때까지(초)
local PADX, PADY = 28, 24            -- 말풍선 안쪽 여백
local INK, GREEN = { 0.165, 0.094, 0.063 }, { 0.10, 0.52, 0.20 }
local CLOVER = "flowers/12_clover/clover.png"

-- actions = { layout = fn(game)->L, exit = fn, start = fn }
function Tutorial.new(geo, actions, opts)
    opts = opts or {}
    local self = { geo = geo, actions = actions, game = Game.new(geo), renderer = Renderer.new(geo),
                   coach = Coach.new(geo), idx = 0, cur = nil, t = 0, buttons = {}, toasts = {}, mx = 0, my = 0, steps = {}, snaps = {}, say = { t = 0 }, cloverT = 0 }
    local game = self.game
    game.sandbox = true
    game.rule = "two"              -- 튜토리얼은 '전통' 규칙으로 설명
    game.pinFlip = true            -- 내 핀 대기 자리를 오른쪽으로 (왼쪽은 클로버와 말풍선 자리)
    game.onNotify = function(msg)
        self:addToast(msg)
        if msg:find("돌릴 수 없어요", 1, true) then self.lockSeen = true end
    end

    -- ---------------------------------------------------------------- 보드 도우미
    local function disc1() return geo.discs[1] end
    local function inDisc(disc, id)
        for _, c in ipairs(disc.slots) do if c == id then return true end end
        return false
    end
    -- 중앙 원판 밖의 빈 칸 중 n 번째
    local function emptyOutside(n)
        local k = 0
        for _, c in ipairs(geo.cells) do
            if not game.owners[c.id] and not inDisc(disc1(), c.id) then
                k = k + 1
                if k == n then return c.id end
            end
        end
    end

    self.h = { disc1 = disc1, inDisc = inDisc, emptyOutside = emptyOutside, copyMap = nil }

    -- 장면 1: 중앙 원판에 내 말 하나, 상대 말 둘 (돌리면 상대 말도 같이 움직이는 걸 보여 줌)
    local function sceneOne()
        local fl = Flowers.list
        local clover
        for _, f in ipairs(fl) do if f.key == "12_clover" then clover = f end end
        game.flowers.red, game.flowers.blue = self.chosenRed or fl[1], clover or fl[7] or fl[2]     -- 상대는 클로버
        game:resetBoard(); game.state = "idle"; game.sandbox = true
        game.rec = { game = {}, branch = { turns = {} } }
        local D = disc1()
        game.owners = { [D.slots[2]] = "red", [D.slots[4]] = "blue", [D.slots[6]] = "blue" }
        self.T1 = D.slots[1]
    end

    -- 장면 2: 중앙 원판 5칸이 내 말, 마지막 한 칸만 비어 있음
    local function sceneTwo()
        local D = disc1()
        game.owners = {}
        for s = 1, 5 do game.owners[D.slots[s]] = "red" end
        for _, n in ipairs({ 1, 4, 8 }) do game.owners[emptyOutside(n)] = "blue" end
        game.pendingCell, game.selectedDiscId = nil, nil
        game.previewSteps, game.visualAngle, game.rawDragAngle, game.angleTo = 0, 0, 0, nil
        game.isDragging, game.press, game.pinPress = false, nil, nil
        game.currentPlayer = "red"
        game.rec.branch.turns = {}
        game.state = "idle"
        self.T6 = D.slots[6]
    end

    -- ---------------------------------------------------------------- 단계표
    -- kind: "info"(Space/Enter/[다음]) | "action"(직접 해 보기) | "auto"(상대 차례 자동)
    -- allow: cell(칸 클릭) rotate(원판 드래그) wheel(휠) confirm(Space/Enter/[턴 확정]) pin(핀 끌기·꽂기)
    -- focus(): 빛나는 표시 목록 { {type="cell",id=}, {type="disc",id=}, {type="pin"} }
    local function buildSteps()
        local S = {}
        local function add(s) S[#S + 1] = s end

        add { title = "목표", kind = "info",
              text = "좋아요, 바구니를 잘 당기셨네요! *지금부터 우리 게임 시작이에요.*" }

        add { title = "설명", kind = "info",
              text = "한 원판의 여섯 칸을 모두 내 말로 채우면 꽃이 피어요. 같이 해 볼까요, *정원사*님?" }

        add { title = "말 놓기", kind = "action", allow = { cell = true },
              text = "내 차례에는 먼저 빈 칸에 말을 놓아요. 반짝이는 칸을 클릭해 보세요.",
              onlyCell = function() return self.T1 end,
              focus = function() return { { type = "cell", id = self.T1 } } end,
              done = function() return game.pendingCell == self.T1 end }

        add { title = "취소하기", kind = "action", allow = { cell = true },
              text = "마음이 바뀌면 같은 칸을 한 번 더 클릭하면 취소돼요. 눌러 보세요.",
              onlyCell = function() return self.T1 end,
              focus = function() return { { type = "cell", id = self.T1 } } end,
              done = function() return game.pendingCell == nil end }

        add { title = "다시 놓기", kind = "action", allow = { cell = true },
              text = "좋아요! 이번에는 정말 놓아 볼까요? 반짝이는 칸을 다시 클릭해 주세요.",
              onlyCell = function() return self.T1 end,
              focus = function() return { { type = "cell", id = self.T1 } } end,
              done = function() return game.pendingCell == self.T1 end }

        add { title = "원판 돌리기", kind = "action", allow = { rotate = true },
              text = "이제 원판을 끌어서 돌려 보세요. 원판 위의 말은 상대 말도 함께 움직인답니다.",
              onlyDisc = 1,
              focus = function() return { { type = "disc", id = 1 } } end,
              done = function() return game.previewSteps % 6 ~= 0 and not game.isDragging end }

        add { title = "휠로 돌리기", kind = "action", allow = { rotate = true, wheel = true },
              text = "마우스 휠로도 원판을 한 칸씩 돌릴 수 있어요. 휠을 굴려 보세요.",
              onlyDisc = 1,
              setup = function() self.mark = game.previewSteps end,
              focus = function() return { { type = "disc", id = 1 } } end,
              done = function() return game.previewSteps ~= self.mark end }

        add { title = "턴 확정", kind = "action", allow = { confirm = true },
              text = "마음에 들면 Space 키나 [턴 확정]을 눌러 턴을 끝내요. 돌리지 않고 바로 확정해도 돼요.",
              setup = function() self.mark = game.turnCount end,
              done = function() return game.turnCount > self.mark end }

        add { title = "상대 차례", kind = "auto",
              text = "이제 제 차례예요! 저는 여기에 말을 두고, 이 원판을 한 칸 돌릴게요. 잘 지켜봐 주세요.",
              setup = function()
                  self.autoT, self.autoPhase = 0, 0
                  self.clCell = emptyOutside(3)
                  self.clDisc = nil                        -- 클로버가 돌릴 원판: 그 칸이 속한 원판 중 중앙 원판이 아닌 것
                  for _, d in ipairs(geo.cells[self.clCell].discIds) do if d ~= 1 then self.clDisc = d; break end end
                  self.clDisc = self.clDisc or 2
              end,
              run = function(dt)
                  self.autoT = self.autoT + dt
                  if self.autoPhase == 0 and self.autoT > 1.0 then
                      game:togglePending(self.clCell); self.autoPhase = 1
                  elseif self.autoPhase == 1 and self.autoT > 1.7 then
                      game:selectDisc(self.clDisc); game:stepRotation(1); self.autoPhase = 2
                  elseif self.autoPhase == 2 and self.autoT > 2.7 then
                      game:confirmTurn(); self.autoPhase = 3
                  elseif self.autoPhase == 3 and self.autoT > 3.5 then
                      return true
                  end
              end }

        add { title = "다시 내 차례", kind = "action", allow = { cell = true },
              text = "다시 *정원사*님 차례예요! 반짝이는 칸에 말을 놓아 보세요.",
              setup = function() self.L1 = emptyOutside(5) end,
              onlyCell = function() return self.L1 end,
              focus = function() return { { type = "cell", id = self.L1 } } end,
              done = function() return game.pendingCell == self.L1 end }

        add { title = "잠긴 원판", kind = "info",
              text = "자물쇠가 두 개 보이죠? *정원사*님이 직전에 돌린 원판과 제가 방금 돌린 원판은 이번 턴에 보호돼요.",
              setup = function()
                  if not game:getBlockedDisc("red") then          -- 돌리지 않고 확정했다면 자물쇠 표시만 보여 줌
                      local turns = game:getTurns()
                      for i = #turns, 1, -1 do
                          if turns[i].player == "red" then turns[i].discId, turns[i].steps = 1, 1; break end
                      end
                  end
              end,
              focus = function() return { { type = "disc", id = 1 }, { type = "disc", id = self.clDisc or 2 } } end }

        add { title = "꽃 피우기 준비", kind = "info",
              text = "나머지 원판은 마음껏 돌릴 수 있어요. 이제 꽃을 피워 볼까요?",
              leave = function() sceneTwo() end }

        add { title = "마지막 한 칸", kind = "action", allow = { cell = true },
              text = "중앙 원판이 한 칸만 남기고 *정원사*님의 말로 찼어요. 마지막 말을 놓아 보세요!",
              onlyCell = function() return self.T6 end,
              focus = function() return { { type = "cell", id = self.T6 } } end,
              done = function() return game.pendingCell == self.T6 end }

        add { title = "체크메이트", kind = "info", allow = { pin = true },          -- 여기서 핀을 잡으면 바로 다음(핀 옮기기)으로
              text = "여섯 칸이 모두 채워지는 순간 핀이 나타나요. 긴 게임을 원하시면 턴 확정을 누르지 않고 넘길 수도 있답니다.",
              focus = function() return { { type = "pin" } } end }

        add { title = "핀 옮기기", kind = "action", allow = { pin = true },
              text = "핀을 끌어서 빛나는 원판 중앙에 놓으세요. 가까이 가면 달라붙어요.",
              focus = function() return { { type = "disc", id = 1 }, { type = "pin" } } end,
              done = function() local p = game.pins.red; return p.mode == "placed" and p.disc == 1 end }

        add { title = "꽃 피우기", kind = "action", allow = { pin = true },
              text = "핀이 달라붙었네요! Enter 키를 누르거나 핀을 클릭해서 꽂아 주세요.",
              focus = function() return { { type = "pin" } } end,
              done = function() return game.state == "gameover" end }

        add { title = "끝", kind = "end", text = "와, 꽃이 활짝 피었어요! 그럼, *정원사*님의 *행운*을 빕니다!" }
        -- 챕터: [챕터 건너뛰기] 가 다음 챕터 첫 단계로 보냄 (챕터 경계는 판이 새로 깔리는 곳)
        local ch = 1
        for _, st in ipairs(S) do
            st.chapter = ch
            if st.title == "꽃 피우기 준비" then ch = 2 end
        end
        return S
    end

    -- ---------------------------------------------------------------- 진행
    function self:open()
        self.fb, self.hintFocus, self.hintLevel = nil, nil, 0
        self.steps = (opts.build or function() return buildSteps() end)(self, game, geo)
        ;(opts.scene or function() sceneOne() end)(self, game, geo)
        self.idx, self.t, self.toasts, self.holdT, self.locked = 0, 0, {}, nil, false
        self.cloverT, self.snaps = 0, {}
        self:advance()
    end

    local function copyMap(m) local o = {}; for k, v in pairs(m) do o[k] = v end; return o end
    local function snapshot()
        local turns = {}
        for i, t in ipairs(game:getTurns()) do turns[i] = copyMap(t) end
        return { owners = copyMap(game.owners), turns = turns, cur = game.currentPlayer, turnCount = game.turnCount,
                 pending = game.pendingCell, sel = game.selectedDiscId, steps = game.previewSteps }
    end
    local function restore(sn)
        game.owners = copyMap(sn.owners)
        local turns = {}
        for i, t in ipairs(sn.turns) do turns[i] = copyMap(t) end
        game.rec.branch.turns = turns
        game.currentPlayer, game.turnCount = sn.cur, sn.turnCount
        game.pendingCell, game.selectedDiscId, game.previewSteps = sn.pending, sn.sel, sn.steps
        game.rawDragAngle = sn.steps * Geometry.STEP_ANGLE; game.visualAngle = game.rawDragAngle; game.angleTo = nil
        game.isDragging, game.press, game.pinPress = false, nil, nil
        game.winner, game.bloomDisc, game.bloomT, game.state = nil, nil, 0, "idle"
        game.notice, game.noticeT = nil, 0
        for _, p in ipairs({ "red", "blue" }) do game.pins[p].mode = "home"; game.pins[p].disc = nil; game.pins[p].visible = false end
    end

    local function enter()
        self.holdT, self.locked, self.ready = nil, false, false
        self.fb, self.hintFocus, self.hintLevel = nil, nil, 0
        self.say = { t = (self.idx == 1) and -0.5 or 0 }      -- 대사가 바뀔 때마다 말풍선이 다시 떠오름 (첫 대사는 클로버가 들어온 뒤)
        if self.cur and self.cur.kind == "puzzle" then
            self.prePos = self.coach:posFromGame(game)
            self.cur.mark = game.turnCount
            self.cur.turns0 = #game:getTurns()
        end
        if self.cur and self.cur.setup then self.cur.setup() end
    end

    function self:advance()
        self:clearFailView()
        if self.cur and self.cur.leave then self.cur.leave() end
        if self.idx >= #self.steps then return end
        self.idx = self.idx + 1
        self.cur = self.steps[self.idx]
        self.snaps[self.idx] = snapshot()
        enter()
    end

    -- 현재 챕터를 건너뛰고 다음 챕터 첫 단계로
    function self:skipChapter()
        local s = self.cur
        if not s or not s.chapter then return end
        local target
        for i = self.idx + 1, #self.steps do
            if self.steps[i].chapter and self.steps[i].chapter > s.chapter then target = i; break end
        end
        if not target then return end
        while self.idx < target do self:advance() end
    end

    function self:back()
        self:clearFailView()
        if self.idx <= 1 then return end
        self.idx = self.idx - 1
        self.cur = self.steps[self.idx]
        restore(self.snaps[self.idx])
        enter()
    end

    local function joinLines(lines, n)
        local o = {}
        for i, l in ipairs(lines or {}) do if i <= (n or 99) then o[#o + 1] = l end end
        return table.concat(o, " ")
    end

    -- 퍼즐 단계: 한 턴이 끝나면(또는 꽃이 피면) goal 로 판정. 실패하면 이유를 말하고 처음 국면으로 되돌림
    function self:judge()
        local s = self.cur
        local turns = game:getTurns()
        local pos, mv = self.prePos, {}                -- 가득 찬 판에서 돌려서 이긴 턴은 기록이 남지 않음
        if #turns > (s.turns0 or 0) then
            local t = turns[#turns]
            mv = { cell = t.cell, disc = t.discId, steps = t.discId and (t.steps or 0) or nil }
            if mv.disc then
                mv.steps = mv.steps % 6
                if mv.steps == 0 then mv.disc, mv.steps = nil, nil end
            end
        end
        -- 계산은 코루틴으로 나눠서 (게임 화면이 멈추지 않게)
        local turnsN = #turns
        self.judging = Coach.job(function()
            local ok = s.goal(self, pos, mv)
            local r = { ok = ok }
            if ok then
                r.msg = type(s.praise) == "function" and s.praise(self, pos, mv) or s.praise
                if not r.msg and not mv.cell then r.msg = "좋아요! 꽃이 피었어요." end
                if not r.msg then
                    local ex = self.coach:explain(pos, mv, game.winner == "red")
                    r.msg = joinLines(ex.lines, 2)
                end
            else
                r.why = s.fail and s.fail(self, pos, mv)
                if not r.why then
                    local ex = self.coach:explain(pos, mv, false)
                    r.why = joinLines(ex.lines, 3)
                end
            end
            return r
        end)
        self.judgeCtx = { s = s, mv = mv, turns = turns, turnsN = turnsN }
    end

    local function finishJudge(res)
        local s, ft = self.cur, self.judgeCtx
        local turns = ft.turns
        self.judging, self.judgeCtx = nil, nil
        if res.ok then
            if s.onSolved then s.onSolved(self) end
            self.fb, self.fbFail = res.msg, nil
            self.say = { t = 0 }
            self.holdT, self.locked = 0, true
            game.press, game.pinPress = nil, nil
        else
            self.fb, self.fbFail = "아쉬워요. " .. res.why .. " 다시 해 볼까요?", true
            self.say = { t = 0 }
            local ftn = (ft.turnsN > (s.turns0 or 0)) and turns[ft.turnsN] or nil
            local ftc = ftn and copyMap(ftn) or nil
            restore(self.snaps[self.idx])
            self.hintFocus = nil
            self:clearFailView()
            if ftc and ftc.owners then               -- 실패한 국면을 그대로 보여 줌 → [다시하기] 로 거꾸로 감아 되돌림
                local f0 = { owners = copyMap(self.snaps[self.idx].owners), player = ftc.player }
                self.failView = { turns = { f0, ftc }, t = 0, back = false }
                game.viewTurns, game.viewIdx = self.failView.turns, 2
            end
        end
    end
    self.finishJudge = finishJudge

    function self:clearFailView()
        if self.failView then game.viewTurns, game.viewIdx = nil, nil; self.failView = nil end
    end

    -- 자유 보드 (F3 / 버튼): 스테이지에서 수를 두고 [다시하기] 탭이 떠 있을 때만. 튜토리얼에서는 못 씀
    function self:setFree(on)
        if on then
            local fv = self.failView
            if game.free or not actions.freeAllowed or not fv or fv.back then return end
            local shown = game.viewTurns and game.viewTurns[game.viewIdx]
            game:freeStart(shown and shown.owners)
            game.viewTurns, game.viewIdx = nil, nil
        elseif game.free then
            game:freeStop()
            local fv = self.failView
            if fv then game.viewTurns, game.viewIdx = fv.turns, fv.back and 1 or 2 end
        end
    end
    function self:toggleFree()
        if game.free then self:setFree(false); return end
        if not actions.freeAllowed then self:addToast("튜토리얼에서는 자유 보드를 쓸 수 없어요"); return end
        local fv = self.failView
        if not fv or fv.back then self:addToast("수를 두고 [다시하기]가 뜰 때 자유 보드를 쓸 수 있어요"); return end
        self:setFree(true)
    end

    -- [다시하기]: 둔 수를 거꾸로 감으며 처음 국면으로
    function self:retry()
        if game.free then self:setFree(false) end
        local fv = self.failView
        if not fv or fv.back then return end
        fv.back, fv.t = true, 0
        game.viewIdx = 1
        self.fb, self.fbFail = nil, nil
        self.say = { t = 0 }
    end

    function self:giveHint()
        local s = self.cur
        if not s or s.kind ~= "puzzle" or self.locked then return end
        self:clearFailView()
        self.hintLevel = math.min(3, (self.hintLevel or 0) + 1)
        if s.hint then                      -- 퍼즐이 따로 정한 힌트 (심화 스테이지)
            self.fb, self.fbFail, self.hintFocus = s.hint(self, self.hintLevel), nil, nil
            self.say = { t = 0 }
            return
        end
        local h = self.coach:hint(self.prePos, self.hintLevel)
        self.fb, self.fbFail = joinLines(h.lines), nil
        self.hintFocus = h.focus
        self.say = { t = 0 }
    end

    function self:update(dt, mx, my)
        do   -- 세로 화면: 말풍선이 떠 있는 동안 보드를 위로 (말풍선이 가로로 넓게 보드 아래에 깔림)
            local sw, sh = love.graphics.getDimensions()
            local want = (sh > sw * 1.15 and self.cur and not (self.cur.kind == "end" and not self.cur.noVictory)) and 1 or 0
            game.coachLift = (game.coachLift or 0) + (want - (game.coachLift or 0)) * math.min(1, dt * 6)
        end
        local L = actions.layout(game)
        self.t = self.t + dt
        self.cloverT = math.min(1, self.cloverT + dt / 0.5)
        self.say.t = self.say.t + dt
        game:update(dt, mx, my, L)
        if game.free and not self.failView then self:setFree(false) end      -- [다시하기] 탭이 사라지면(다시 두기 시작 등) 자유 보드도 끝
        self.renderer:update(dt)
        self.mx, self.my = mx or self.mx, my or self.my
        for i = #self.toasts, 1, -1 do
            local tt = self.toasts[i]
            tt.t = tt.t + dt
            if tt.t > TOAST_LIFE then table.remove(self.toasts, i) end
        end
        local s = self.cur
        if not s then return end
        if s.kind == "auto" then
            if s.run(dt) then self:advance() end
        elseif s.kind == "puzzle" and game:introDone() then
            if self.judging then
                if self.judging:step(0.006) then
                    local j = self.judging
                    if j.err then print("judge error: " .. tostring(j.err)); j.result = { ok = false, why = "잠시 문제가 생겼어요." } end
                    finishJudge(j.result)
                end
            elseif self.holdT then
                self.holdT = self.holdT + dt
                if s.autoNext then if self.holdT >= (s.hold or 2.4) then self:advance() end
                else self.ready = true end            -- 클로버의 말은 점장이 직접 넘길 때까지 그대로 (▶ / Space / Enter)
            else
                local fv = self.failView
                if fv then
                    fv.t = fv.t + dt
                    if fv.back and fv.t > 0.1 and not self.renderer.view.anim then self:clearFailView() end
                end
                if self.fbFail and (game.pendingCell or game.isDragging) then self.fb, self.fbFail = nil, nil end
                if self.failView and (game.pendingCell or game.isDragging) then self:clearFailView() end
                if game.turnCount > s.mark or game.state == "gameover" then self:judge() end
            end
        elseif s.kind == "action" and game:introDone() then
            if self.holdT then
                self.holdT = self.holdT + dt
                if self.holdT >= 0.7 then self:advance() end
            elseif s.done() then
                self.holdT, self.locked = 0, true       -- 결과를 잠깐 보여 준 뒤 다음 단계
                game.press, game.pinPress = nil, nil
            end
        end
    end

    -- ---------------------------------------------------------------- 입력
    -- 알림: 커서 위에서 뿅 하고 나타났다가 위로 떠오르며 증발. (x, y 를 안 주면 현재 커서 위치)
    function self:addToast(text, x, y)
        for _, tt in ipairs(self.toasts) do if tt.text == text and tt.t < 0.6 then return end end   -- 같은 알림이 겹쳐 쌓이지 않게
        self.toasts[#self.toasts + 1] = { text = text, x = x or self.mx, y = y or self.my, t = 0 }
    end
    local function toast(msg, x, y) self:addToast(msg, x, y) end

    function self:mousepressed(x, y, button)
        if game.free and (button == 2 or button == 3) then game:freeClick(x, y, actions.layout(game), button); return end
        if button == 2 then            -- 우클릭: 되돌리기
            local s = self.cur
            if s and not self.locked and game:introDone() and ((s.kind == "puzzle") or (s.kind == "action" and (s.allow.cell or s.allow.rotate))) then
                game:resetPreview()
            end
            return
        end
        if button ~= 1 then return end
        local w, h = love.graphics.getDimensions()
        self:buildButtons(w, h)
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if not b.disabled and W.inRect(x, y, b) then b.onClick(); return end
        end
        if game.free then game:freeClick(x, y, actions.layout(game), 1); return end      -- 클로버의 피드백 시간: 자유 보드
        local s = self.cur
        -- 설명 단계라도 핀을 잡을 수 있으면 잡는 순간 다음 단계로 (잡은 채로 계속 끌 수 있음)
        if s and s.kind == "info" and s.allow and s.allow.pin and game:introDone() then
            local L = actions.layout(game)
            game:pressPin(x, y, L)
            if game.pinPress then self:advance() end
            return
        end
        if s and s.kind == "puzzle" and not self.locked and game:introDone() then game:pressBoard(x, y, actions.layout(game)); return end
        if s and (s.kind == "info" or s.kind == "end" or self.ready) then      -- 클로버의 말을 넘겨야 하는 때
            toast("클로버의 말을 먼저 넘겨 주세요 (▶ 또는 Space)", x, y); return
        end
        if not s or s.kind ~= "action" or self.locked or not game:introDone() then return end
        local L, a = actions.layout(game), s.allow
        if a.pin then game:pressPin(x, y, L); return end
        if a.cell then
            local c = geo:pickCell(x, y, L)
            local only = s.onlyCell and s.onlyCell()
            if c and (only == nil or c == only) and not game.owners[c] then game:pressBoard(x, y, L)
            else toast("빛나는 칸을 클릭해 보세요", x, y) end
            return
        end
        if a.rotate then
            local pd = geo:pickDisc(x, y, L)
            if (s.onlyDisc and pd ~= s.onlyDisc) or (s.onlyDiscs and not s.onlyDiscs()[pd or 0]) then toast("빛나는 원판을 끌어 보세요", x, y); return end
            game:pressBoard(x, y, L)
        end
    end

    function self:mousemoved(x, y)
        if game.free then game:moveBoard(x, y, actions.layout(game)); return end      -- 자유 보드: 우클릭 드래그로 원판 돌리기
        local s = self.cur
        if s and s.kind == "puzzle" and not self.locked then game:moveBoard(x, y, actions.layout(game)); return end
        if not s or s.kind ~= "action" or self.locked then return end
        if s.allow.rotate or s.allow.pin then game:moveBoard(x, y, actions.layout(game)) end
    end

    function self:mousereleased(x, y, button)
        if game.free then if button == 2 then game:freeRotateEnd() end; return end
        if button ~= 1 then return end
        local s = self.cur
        if s and s.kind == "puzzle" and not self.locked then game:releaseBoard(actions.layout(game)); return end
        if not s or s.kind ~= "action" then game.press, game.pinPress = nil, nil; return end
        local L = actions.layout(game)
        if s.allow.rotate then
            if game.press then game.press = nil else game:releaseBoard(L) end    -- 원판 단계에서는 칸 클릭으로 말이 취소되지 않게
        elseif s.allow.cell or s.allow.pin then
            game:releaseBoard(L)
        end
    end

    function self:wheel(wy)
        local s = self.cur
        if s and s.kind == "puzzle" and not self.locked and game:introDone() then
            game:stepRotation(wy > 0 and 1 or -1); return
        end
        if s and s.kind == "action" and s.allow.wheel and not self.locked and game:introDone() then
            game:stepRotation(wy > 0 and 1 or -1)
        end
    end

    function self:keypressed(key)
        if key == "escape" then actions.exit(); return end
        if game.free and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then          -- 자유 보드: Ctrl+Z / Ctrl+Y / Ctrl+V
            if key == "z" then game:freeUndo(); return end
            if key == "y" then game:freeRedo(); return end
            if key == "v" then
                local str = require("src.clip").get() or ""
                local ok, pos = pcall(function() return self.coach.N:parseBoard(str) end)
                if ok and pos then game:freeLoad(pos); self:addToast("붙여넣었어요", self.mx, self.my)
                else self:addToast("보드 표기법을 읽지 못했어요", self.mx, self.my) end
                return
            end
        end
        if key ~= "space" and key ~= "return" then return end
        local s = self.cur
        if s and s.kind == "puzzle" and self.ready then self:advance(); return end
        if not s or self.locked then return end
        if s.kind == "info" then self:advance()
        elseif s.kind == "puzzle" and game:introDone() then
            if not game:confirmPin() then game:confirmTurn() end
        elseif s.kind == "action" and game:introDone() then
            if s.allow.confirm then
                if not game:confirmPin() then game:confirmTurn() end
            elseif s.allow.pin and key == "return" then
                game:confirmPin()
            end
        end
    end

    -- ---------------------------------------------------------------- 그리기
    -- 말풍선: 왼쪽 기둥(TURN 아래, 보드 왼쪽, 클로버 바로 위). 대사가 바뀌면 클로버 쪽에서 통통 떠오름
    function self:bubble(w, h)
        local s = self.cur
        local PX = Pixel.PX
        local L = actions.layout(game)
        local x0 = 16
        local port = h > w * 1.15
        local atEnd = s and s.kind == "end" and not s.noVictory and not port       -- 세로 화면은 일반 말풍선처럼 가로로 넓게 (보드 위, 멘트 아래)
        if atEnd then x0 = 16 + 36 * PX + 8 end                    -- 꽃이 핀 뒤: 클로버 오른쪽 아래, 가로로 넓게 (왼쪽 꼬리 자리 4도트 + 여유)
        local bw = math.max(200, math.floor((L.cx - 1.95 * L.R - 14 - x0) / PX) * PX)      -- 도트 배수 (찌그러짐 방지)
        if atEnd then bw = math.max(300, math.floor((w * 0.58 - x0) / PX) * PX) end
        if port and not atEnd then bw = math.floor((w - 32) / PX) * PX end       -- 세로 화면: 가로로 넓게 (보드는 위로 올라감)
        local txt = s and (self.fb or (type(s.text) == "function" and s.text() or s.text)) or ""
        local lines = wrapRich(Fonts.get(2), txt, bw - 2 * PADX)
        local lh = 38                                              -- 줄 간격 (글자 24 + 여유)
        local bh = math.ceil((PADY + #lines * lh + 8 + 16 + 12 + 44 + PADY) / PX) * PX    -- 대사 + 안내줄 + 버튼줄 (도트 배수)
        local bottom = h - 8 - 32 * PX - 4 * PX                    -- 클로버 머리 위 (꼬리 자리 4도트)
        if x0 > 16 then bottom = h - 8 - 4 * PX end                  -- 클로버 오른쪽에서는 클로버 발 높이에 맞춤
        local e = easeOutBack(math.max(0, math.min(1, self.say.t / 0.28)))
        local off = math.floor((1 - e) * PX * 8 + 0.5)
        if self.say.t < 0 then off = PX * 8 end
        return { x = x0, y = bottom - bh + off, w = bw, h = bh, lines = lines, lh = lh, shown = self.say.t >= 0, tailLeft = atEnd and true or false }
    end

    function self:buildButtons(w, h)
        local f = Fonts.get(2)
        local b = {}
        b[#b + 1] = { id = "exit", label = "그만두기", font = f, x = w - 18 - 110 - 8 - 150, y = 14, w = 150, h = 44,
                      onClick = function() actions.exit() end }
        b[#b + 1] = { id = "notes", label = "표기법", font = f, x = w - 18 - 110, y = 14, w = 110, h = 44, active = self.notesOpen,
                      onClick = function() self.notesOpen = not self.notesOpen end }
        if actions.freeAllowed and (game.free or (self.failView and not self.failView.back)) then
            b[#b + 1] = { id = "free", label = "자유 보드 F3", font = f, active = game.free ~= nil, x = w - 18 - 110 - 8 - 150 - 8 - 190, y = 14, w = 190, h = 44,       -- [그만두기] 왼쪽
                          onClick = function() self:toggleFree() end }
        end
        local s = self.cur
        if s and s.chapter then
            local last = true
            for _, st in ipairs(self.steps) do if st.chapter and st.chapter > s.chapter then last = false; break end end
            b[#b + 1] = { id = "skipch", label = "챕터 건너뛰기", font = f, x = w - 18 - 110 - 8 - 150 - 8 - 190, y = 14, w = 190, h = 44,
                          disabled = last, onClick = function() self:skipChapter() end }
        end
        if game.free then                                          -- ⟳ : 꽃 이름 구역 위, 오른쪽 정렬. 차례만 바꿈
            local n = Config.flowerNameText(w, h, Pixel.PX)
            local top = n.bottom - Fonts.getArt(n.scale):getHeight() - n.backGap - Fonts.getArt(n.backScale):getHeight() + n.backDrop
            b[#b + 1] = { id = "swap", label = "↻", font = f, x = w - 18 - 48, y = math.max(70, top - 12 - 44), w = 48, h = 44,
                          onClick = function() game:freeSwitchPlayer() end }
        end
        do  -- 폭이 좁은 세로 화면: 위쪽 버튼 줄이 화면을 넘지 않게 줄여서 오른쪽부터 다시 배치
            local top, total = {}, 0
            for _, x in ipairs(b) do if x.y == 14 then top[#top + 1] = x; total = total + x.w + 8 end end
            if total - 8 > w - 24 then       -- 먼저 이름을 줄이고 글자에 맞는 폭으로
                local short = { skipch = "건너뛰기", skip = "건너뛰기", free = "자유 F3" }
                total = 0
                for _, x in ipairs(top) do
                    if short[x.id] then x.label = short[x.id] end
                    if x.y == 14 then x.w = x.font:getWidth(x.label) + 28; total = total + x.w + 8 end
                end
                local right = w - 12
                for _, x in ipairs(top) do if x.y == 14 then x.x = right - x.w; right = x.x - 8 end end
            end
            if total - 8 > w - 24 then
                local k = (w - 24 - 8 * (#top - 1)) / (total - 8 * #top)
                local right = w - 12
                for _, x in ipairs(top) do x.w = math.floor(x.w * k); x.x = right - x.w; right = x.x - 8 end
            end
        end
        local B = self:bubble(w, h)
        if s and B.shown then
            local ry = B.y + B.h - PADY - 44                          -- 버튼줄
            b[#b + 1] = { id = "prev", label = "◀", font = f, x = B.x + B.w - PADX - 48 * 2 - 8, y = ry, w = 48, h = 44,
                          disabled = self.idx <= 1, onClick = function() self:back() end }
            local canNext = (s.kind == "info") or (s.kind == "puzzle" and self.ready)
            b[#b + 1] = { id = "next", label = "▶", font = f, green = canNext, x = B.x + B.w - PADX - 48, y = ry, w = 48, h = 44,
                          disabled = not canNext, onClick = function() self:advance() end }
            if s.kind == "puzzle" and not self.locked and not self.ready then
                local ok = game:canConfirm()
                local hw = 84
                b[#b + 1] = { id = "hint", label = "힌트", font = f, x = B.x + PADX, y = ry, w = hw, h = 44, onClick = function() self:giveHint() end }
                if self.failView and not self.failView.back then
                    b[#b + 1] = { id = "retry", label = "다시하기", font = f, green = true,
                                  x = B.x + PADX + hw + 8, y = ry, w = B.w - 2 * PADX - 48 * 2 - 8 - 10 - hw - 8, h = 44, onClick = function() self:retry() end }
                else
                    b[#b + 1] = { id = "confirm", label = "턴 확정", font = f, green = ok, disabled = not ok or self.failView ~= nil,
                                  x = B.x + PADX + hw + 8, y = ry, w = B.w - 2 * PADX - 48 * 2 - 8 - 10 - hw - 8, h = 44, onClick = function() game:confirmTurn() end }
                end
            end
            if h > w * 1.15 and not self.locked and (s.kind == "puzzle" or (s.kind == "action" and (s.allow.cell or s.allow.rotate)))
               and not (self.failView and not self.failView.back) then      -- 세로(폰) 화면엔 우클릭이 없어서 [되돌리기] 버튼을 위쪽 메뉴 버튼 줄 아래 오른쪽에
                b[#b + 1] = { id = "undo", label = "되돌리기", font = f, x = w - 12 - 120, y = 66, w = 120, h = 44,
                              disabled = not (game.pendingCell or game.previewSteps ~= 0), onClick = function() game:resetPreview() end }
            end
            if s.kind == "action" and s.allow.confirm and not self.locked then
                local ok = game:canConfirm()
                b[#b + 1] = { id = "confirm", label = "턴 확정", font = f, green = ok, disabled = not ok,
                              x = B.x + PADX, y = ry, w = B.w - 2 * PADX - 48 * 2 - 8 - 10, h = 44, onClick = function() game:confirmTurn() end }
            end
        end
        local Lv = s and s.kind == "end" and (not s.noVictory) and game:getVictorySlide() >= 0.9 and Victory.layout(game, w, h, Pixel.PX)
        local plain = s and s.kind == "end" and s.noVictory
        if plain then
            local L = actions.layout(game)
            Lv = { garden = { x = L.cx - 130, y = L.cy - 80, w = 260 } }
        end
        if Lv and h > w * 1.15 and s.kind == "end" and not s.noVictory and B.shown then      -- 세로 화면: [타이틀로] 하나만, 말풍선 안 버튼 줄에
            local ry = B.y + B.h - PADY - 44
            b[#b + 1] = { id = "end3", label = "타이틀로", font = f, green = true, x = B.x + PADX, y = ry, w = B.w - 2 * PADX - 48 * 2 - 8 - 10, h = 44,
                          onClick = function() actions.exit() end }
        elseif Lv then
            do
                local g, bw = Lv.garden, 260
                local x = g.x + g.w / 2 - bw / 2
                local items = opts.endItems and opts.endItems(self) or {
                    { "게임 시작하기", true, function() actions.start() end },
                    { "다시 해 보기", false, function() self:open() end },
                    { "타이틀로", false, function() actions.exit() end },
                }
                for i, it in ipairs(items) do
                    b[#b + 1] = { id = "end" .. i, label = it[1], font = f, green = it[2],
                                  x = x, y = g.y + (i - 1) * 62, w = bw, h = 52, onClick = it[3] }
                end
            end
        end
        self.buttons = b
    end

    local function dashedCircle(x, y, r, t)
        local n = 40
        for i = 0, n - 1, 2 do
            local a0 = i / n * math.pi * 2 + t * 0.6
            love.graphics.arc("line", "open", x, y, r, a0, a0 + math.pi * 2 / n, 6)
        end
    end

    function self:drawFocus(L)
        local s = self.cur
        if not s or self.locked then return end
        local list = s.focus and s.focus() or {}
        for _, f in ipairs(self.hintFocus or {}) do list[#list + 1] = f end
        if #list == 0 then return end
        local G = love.graphics
        local pulse = 0.5 + 0.5 * math.sin(self.t * 5)
        for _, f in ipairs(list) do
            if f.type == "cell" then
                local c = geo.cells[f.id]
                local x, y = geo:toScreen(c.x, c.y, L)
                G.setLineWidth(3)
                G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.25 + 0.2 * pulse); G.circle("fill", x, y, L.R * 0.30, 32)
                G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.7 + 0.3 * pulse); G.circle("line", x, y, L.R * (0.30 + 0.04 * pulse), 32)
            elseif f.type == "disc" then
                local d = geo.discs[f.id]
                local x, y = geo:toScreen(d.x, d.y, L)
                G.setLineWidth(3)
                G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.55 + 0.4 * pulse)
                dashedCircle(x, y, L.R * 0.97, self.t)
            elseif f.type == "pin" then
                local pin = game.pins.red
                if pin.visible and pin.mode ~= "placed" then
                    local d = geo.discs[1]
                    local tx, ty = geo:toScreen(d.x, d.y, L)
                    G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.85)
                    local dx, dy = tx - pin.x, ty - pin.y
                    local len = math.sqrt(dx * dx + dy * dy)
                    for k = 0, 14 do                          -- 핀에서 원판 중앙으로 흐르는 점
                        local u = ((k / 15) + self.t * 0.5) % 1
                        G.circle("fill", pin.x + dx * u, pin.y + dy * u, 4 * (0.5 + 0.5 * (1 - math.abs(u - 0.5) * 2)), 10)
                    end
                elseif pin.visible then
                    G.setLineWidth(3); G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.6 + 0.4 * pulse)
                    G.circle("line", pin.x, pin.y - Config.pin.headLift * Pixel.PX * 0.7, 26 + 4 * pulse, 28)
                end
            end
        end
        G.setLineWidth(1)
    end

    function self:draw(w, h, mx, my)
        local G = love.graphics
        local L = actions.layout(game)
        self.renderer:draw(game, L)
        if game:introDone() then self:drawFocus(L) end

        -- 클로버 + 말풍선
        local s = self.cur
        local PX = Pixel.PX
        local sprH = 32 * PX
        local slide = 1 - (1 - self.cloverT) ^ 3
        local cx0 = math.floor(16 - (1 - slide) * (32 * PX + 40))
        local hopTab = { 1, 3, 4, 4, 3, 1, 0, 1, 0 }              -- 대사가 바뀔 때 폴짝 (도트 단위, 계단식)
        local hop = (self.say.t >= 0 and self.say.t < 0.45) and (hopTab[math.floor(self.say.t / 0.05) + 1] or 0) or 0
        local bob = (math.floor(self.t * 2.5) % 2 == 0) and 0 or 1   -- 가만히 있을 때 한 도트씩 숨쉬기
        local cy0 = h - 8 - sprH - (hop - bob) * PX
        local im = Assets.img(CLOVER)
        if im then G.setColor(1, 1, 1, 1); G.draw(im, cx0, cy0, 0, PX, PX) end
        self:buildButtons(w, h)
        local hidden = rawget(_G, "UI_HIDDEN")                   -- F1: 보드와 클로버만 남기고 UI 숨김
        if hidden then self.buttons = {} end
        local B = self:bubble(w, h)
        if s and B.shown and not hidden then
            W.panel(B.x, B.y, B.w, B.h, "panel_paper", PX)
            -- 꼬리 (도트 계단 모양). 평소엔 아래(클로버 머리 쪽), 꽃이 핀 뒤엔 왼쪽(클로버 얼굴 쪽)
            local ext = { [-3] = 1, [-2] = 2, [-1] = 3, [0] = 4, [1] = 3, [2] = 2, [3] = 1 }
            if B.tailLeft then
                local yc = math.max(B.y + 5 * PX, math.min(B.y + B.h - 5 * PX, cy0 + 16 * PX))
                yc = B.y + math.floor((yc - B.y) / PX) * PX
                local bx = B.x
                G.setColor(0.165, 0.094, 0.063, 1)
                for j = -3, 3 do G.rectangle("fill", bx - ext[j] * PX, yc + j * PX, ext[j] * PX + PX, PX) end
                G.setColor(0.953, 0.918, 0.824, 1)
                for j = -2, 2 do G.rectangle("fill", bx - (ext[j] - 1) * PX, yc + j * PX, (ext[j] - 1) * PX + PX, PX) end
            else
                local xc = math.max(B.x + 6 * PX, math.min(B.x + B.w - 6 * PX, cx0 + 16 * PX))
                xc = B.x + math.floor((xc - B.x) / PX) * PX
                local by = B.y + B.h
                G.setColor(0.165, 0.094, 0.063, 1)
                for j = -3, 3 do G.rectangle("fill", xc + j * PX, by - PX, PX, ext[j] * PX + PX) end
                G.setColor(0.953, 0.918, 0.824, 1)
                for j = -2, 2 do G.rectangle("fill", xc + j * PX, by - PX, PX, (ext[j] - 1) * PX + PX) end
            end
            -- 대사
            local f2, f1 = Fonts.get(2), Fonts.get(1)
            for i, ln in ipairs(B.lines) do
                local x = B.x + PADX
                local y = B.y + PADY + (i - 1) * B.lh
                for _, r in ipairs(ln) do
                    local c = r[2] and GREEN or INK
                    G.setColor(c[1], c[2], c[3], 1)
                    Fonts.print(f2, r[1], x, y)
                    if r[2] then Fonts.print(f2, r[1], x + 1, y); x = x + 1 end      -- 굵게: 한 칸 겹쳐 그림
                    x = x + f2:getWidth(r[1])
                end
            end
            -- 안내줄: 넘기는 방법 / 진행도
            local hy = B.y + B.h - PADY - 44 - 12 - 16
            G.setColor(0.45, 0.36, 0.28, 1)
            local prog = string.format("%d / %d", math.min(self.idx, #self.steps), #self.steps)
            local tip = "Space 또는 Enter 로도 넘어가요"
            local room = B.w - 2 * PADX - f1:getWidth(prog) - 12
            if f1:getWidth(tip) > room then tip = "Space / Enter" end          -- 좁은 말풍선에서 글자가 삐져나오지 않게
            if f1:getWidth(tip) > room then tip = "" end
            if (s.kind == "info" or self.ready) and tip ~= "" then Fonts.print(f1, tip, B.x + PADX, hy) end
            Fonts.printAligned(f1, prog, B.x + B.w - PADX, hy, "right")
        end
        for _, b in ipairs(self.buttons) do
            W.drawButton(b, mx, my)
            if b.id == "confirm" and not b.disabled and self.cur and not self.locked then
                local pulse = 0.5 + 0.5 * math.sin(self.t * 5)
                G.setLineWidth(3); G.setColor(GOLD[1], GOLD[2], GOLD[3], 0.5 + 0.5 * pulse)
                G.rectangle("line", b.x - 4, b.y - 4, b.w + 8, b.h + 8, 8, 8); G.setLineWidth(1)
            end
        end

        -- 표기법 간략 안내 (토글)
        if self.notesOpen and not hidden then
            local lines = {
                "한 수 = 설치 - 회전      예) 0b-3>2",
                "원판 번호: 0 중앙, 1 상단, 2 우상, 3 우하, 4 하단, 5 좌하, 6 좌상",
                "칸 글자 (원판 안, 읽는 순서):  a b / c d / e f",
                "회전: 원판 번호 + 방향(> 시계, < 반시계) + 칸 수",
                "0b 설치만,  -3<1 돌리기만,  끝에 # = 꽃을 피운 수",
                "보드 표기법: 1abd 2ae ... p (원판 번호 + 말이 있는 칸)",
            }
            local f1 = Fonts.get(1)
            local pw, ph = 470, 24 * #lines + 28
            local px, py = w - 18 - pw, 14 + 44 + 8
            W.panel(px, py, pw, ph)
            G.setColor(0.93, 0.95, 1.0, 1)
            for i, ln in ipairs(lines) do Fonts.print(f1, ln, px + 16, py + 14 + (i - 1) * 24) end
        end

        -- 알림: 커서 위, 큰 흰 글씨. 0.12초 만에 뿅 튀어 오르고, 잠깐 머문 뒤 떠오르며 사라짐
        if not hidden then
            local f3 = Fonts.get(3)
            for _, tt in ipairs(self.toasts) do
                local u = tt.t
                local rise
                if u < 0.12 then rise = -12 * (u / 0.12)
                elseif u < 0.3 then rise = -12 - 6 * math.sin((u - 0.12) / 0.18 * math.pi) * 0.0 - 4 * ((u - 0.12) / 0.18)
                else rise = -16 - ((u - 0.3) / (TOAST_LIFE - 0.3)) ^ 1.5 * 46 end
                local a = (u < 0.7) and 1 or math.max(0, 1 - (u - 0.7) / (TOAST_LIFE - 0.7))
                local pop = (u < 0.12) and (0.5 + 0.5 * u / 0.12) or 1                    -- 처음엔 흐리게 나타남
                local tw = f3:getWidth(tt.text)
                local x = math.max(tw / 2 + 12, math.min(w - tw / 2 - 12, tt.x))
                local y = tt.y - 54 + rise
                Fonts.printOutlined(f3, tt.text, math.floor(x), math.floor(y), "center",
                    { 1, 1, 1, a * pop }, { 0.08, 0.12, 0.10, a * pop }, 2)
            end
        end

        -- 끝: 이긴 꽃 멘트
        if s and s.kind == "end" and not s.noVictory then
            local Lv = Victory.layout(game, w, h, Pixel.PX)
            local a = math.max(0, math.min(1, (game:getVictorySlide() - 0.55) / 0.35))
            if Lv then
                local sn = Lv.sentence
                Fonts.printOutlined(sn.font, sn.text, sn.x, sn.y, "left", { 1, 1, 1, a }, { 0.10, 0.17, 0.30, a }, 3)
            end
        end
    end

    return self
end

Tutorial.wrapRich = wrapRich
return Tutorial
