-- src/game.lua
-- ============================================================================
-- 마주피움 게임 상태 머신 및 규칙 엔진
-- ============================================================================
-- [규칙]
--   한 턴 = ① 빈 칸에 내 말 1개 설치(클릭)  →  ② 원판 회전(선택, 각도 제한 없음)  →  턴 확정
--   한 원판의 6칸을 모두 내 말로 채우면(설치/회전 미리보기 단계에서도) 즉시 핀이 제공됨
--   핀을 그 원판 중앙으로 끌어다 놓고 클릭 또는 Enter 하면 '꽃 피우기' (강제 아님) → 승리
-- [상태]
--   "select"   : 시작 화면(화단에서 꽃 고르기)  ※ main.lua / garden.lua 가 처리
--   "idle"     : 턴 진행 중 (회전 미리보기 없음)
--   "preview"  : 회전 미리보기 중
--   "gameover" : 꽃이 피어 승부 결정
-- ============================================================================

local Geometry = require("src.geometry")
local Config   = require("src.config")
local Records  = require("src.records")
local Flowers  = require("src.flowers")
local Timers   = require("src.timers")
local Rules    = require("src.rules")

local Game = {}

local PI      = math.pi
local TWO_PI  = 2 * PI
local STEP    = Geometry.STEP_ANGLE
local MAX_STEPS = 5          -- 한 턴 최대 ±5칸 (= 제한 없음과 동일, 6칸은 한 바퀴)
local DRAG_THRESHOLD = 6     -- 클릭/드래그 구분 거리(px)
local PLAYERS = { "red", "blue" }   -- 내부 키: red = 플레이어1, blue = 플레이어2
local LAST_TURN = 50                 -- 판이 가득 찬 뒤 이 턴까지 승부가 안 나면 위더메이트(무승부)
local LATE_TURN = 25                  -- 이식전·창고전: 이 턴부터 규칙이 달라짐 (판이 가득 찬 첫 턴)

local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end
local function round(v) return v >= 0 and math.floor(v + 0.5) or math.ceil(v - 0.5) end
local function normAngle(a)
    while a >  PI do a = a - TWO_PI end
    while a < -PI do a = a + TWO_PI end
    return a
end
local function dist(x1, y1, x2, y2) return math.sqrt((x1-x2)^2 + (y1-y2)^2) end

function Game.new(geo)
    local self = {
        geo           = geo,
        state         = "select",
        currentPlayer = "red",
        turnCount     = 1,
        winner        = nil,

        flowers       = { red = nil, blue = nil },  -- 플레이어별 꽃(스킨)
        owners        = {},                          -- [cellId] = "red" | "blue"
        pendingCell   = nil,                         -- 이번 턴에 설치 예정인 칸

        firstRot      = nil,                         -- 이식전·창고전: 이번 턴에 이미 정한 첫 번째 회전 { disc, steps } (판에 반영된 상태)
        convCell      = nil,                         -- 이식전: 25턴에 선공이 상대 말로 바꾼 내 말의 칸
        tools         = { fork = false, hoe = false, broom = false },   -- 창고전: 이번 턴에 쓰기로 한 도구
        energy        = { red = 0, blue = 0 },       -- 창고전: 기력
        etick         = { red = 0, blue = 0 },       -- 창고전: 지금까지 센 각자의 턴 수 (충전 주기)
        whAnim        = nil,                         -- 창고전: 문이 열리는 연출 { t }

        selectedDiscId = nil,
        hoveredDiscId  = nil,
        hoveredCellId  = nil,
        previewSteps   = 0,
        visualAngle    = 0,
        isDragging     = false,
        dragLastAngle  = 0,
        rawDragAngle   = 0,

        rec      = nil,   -- { game=기록, branch=기록 }  (records.lua)
        viewOwners = nil, -- 되짚기로 보고 있는 과거 보드 (nil 이면 실제 보드)
        press    = nil,   -- 빈 칸 위 마우스 누름 (클릭=설치 / 드래그=회전 구분용)
        pinPress = nil,
        pins = {
            red  = { mode = "home", x = 0, y = 0, visible = false, eligible = {} },
            blue = { mode = "home", x = 0, y = 0, visible = false, eligible = {} },
        },

        bloomDisc = nil,
        bloomT    = 0,

        notice  = nil,
        noticeT = 0,
    }

    -- ------------------------------------------------------------------
    -- 도우미
    -- ------------------------------------------------------------------
    -- 안내 알림: 튜토리얼처럼 커서 위에 뿅 떠올랐다 사라짐 (src/ui.lua 가 그림)
    self.toasts = {}
    function self:notify(msg)
        if self.onNotify then self.onNotify(msg); return end      -- 튜토리얼이 안내 문구를 받는 곳
        for _, tt in ipairs(self.toasts) do if tt.text == msg and tt.t < 0.6 then return end end
        self.toasts[#self.toasts + 1] = { text = msg, x = self.mx or 0, y = self.my or 0, t = 0 }
    end

    function self:flowerName(player)
        local f = self.flowers[player]
        if f then return f.name end
        return player == "red" and "플레이어 1" or "플레이어 2"
    end

    function self:syncState()
        if self.state == "gameover" or self.state == "select" then return end
        self.state = (self.previewSteps % 6 ~= 0 or self.isDragging) and "preview" or "idle"
    end

    -- 회전/설치 이후의 칸 소유 상태 (미리보기용)
    function self:getPreviewOwners()
        local o = {}
        for k, v in pairs(self.owners) do o[k] = v end
        if self.pendingCell then o[self.pendingCell] = self.pendingBroom and ("swept_" .. self.currentPlayer) or self.currentPlayer end
        if self.selectedDiscId and self.previewSteps % 6 ~= 0 then
            local disc = self.geo.discs[self.selectedDiscId]
            local res = {}
            for k, v in pairs(o) do res[k] = v end
            for si = 1, 6 do res[disc.slots[si]] = nil end
            for si = 1, 6 do
                local v = o[disc.slots[si]]
                if v then
                    local ni = ((si - 1 + self.previewSteps) % 6) + 1
                    res[disc.slots[ni]] = v
                end
            end
            o = res
        end
        return o
    end

    -- owners 기준으로 player 의 말로 6칸이 모두 찬 원판 목록
    function self:getCompleteDiscsIn(owners, player)
        local list = {}
        for _, disc in ipairs(self.geo.discs) do
            local full = true
            for si = 1, 6 do
                if owners[disc.slots[si]] ~= player then full = false; break end
            end
            if full then list[#list+1] = disc.id end
        end
        return list
    end

    function self:getCompleteDiscs(player) return self:getCompleteDiscsIn(self.owners, player) end

    -- 회전 없이도 확정 가능 (말만 놓으면 됨)
    function self:canConfirm()
        if self.state ~= "idle" and self.state ~= "preview" then return false end
        if self.isDragging then return false end
        local pin = self.pins[self.currentPlayer]
        if pin.visible and pin.mode == "placed" then return true end      -- 핀을 꽂아 두었으면 확정 = 꽃 피우기
        if self:convNeeded() and not self.convCell then return false end         -- 이식전 25턴: 바꿀 말을 먼저
        if self.pendingCell ~= nil then return true end
        -- 판이 가득 차면 원판만 돌려도 확정
        return self:isFull() and self:rotCount() > 0
    end

    -- 빈 칸이 하나도 없음 (25턴 무렵부터): 이때부터는 원판 돌리기만 (창고전은 빗자루로 상대 말 하나를 쓸어 내는 수도)
    -- (창고전) 쓸어 낸 칸은 owners 에 "swept_<쓴 사람>" 으로 남음: 원판과 함께 돌고, 쓴 사람의 다음 턴부터 그 사람만 놓을 수 있음
    function self:canPlaceAt(cellId, p)
        local v = self.owners[cellId]
        return v == nil or v == ("swept_" .. (p or self.currentPlayer))
    end
    function self:isFull()
        for _, c in ipairs(self.geo.cells) do if self:canPlaceAt(c.id) then return false end end
        return true
    end
    function self:firstOf() return self.firstPlayer or "red" end
    function self:isWarehouse() return self:ruleId() == "warehouse" end
    -- 창고가 열린 뒤인가 (창고전 25턴부터)
    function self:warehouseOpen() return self:isWarehouse() and self.turnCount >= LATE_TURN end
    -- 이식전 25턴: 선공이 먼저 자기 말 하나를 상대 말로 바꿔야 함
    function self:convNeeded()
        local id = self:ruleId()
        return (id == "conv" or id == "convlite") and self.turnCount == LATE_TURN and self.currentPlayer == self:firstOf() and not self.free
    end
    function self:convable(cellId)
        return cellId ~= nil and self:convNeeded() and self.owners[cellId] == self.currentPlayer
    end
    -- 원판을 돌릴 차례인가 (말을 놓았거나, 이식전·창고전에서 판이 가득 차 돌리기만 할 때) — 호버 표시용
    function self:rotateReady()
        if self.pendingCell ~= nil then return true end
        if self:ruleId() ~= "two" and self.turnCount >= LATE_TURN and self:isFull() then
            return (not self:convNeeded()) or self.convCell ~= nil
        end
        return false
    end
    -- 이번 턴에 정한 회전 수 (이미 정한 첫 회전 + 지금 돌려 보는 원판)
    function self:rotCount()
        local n = self.firstRot and 1 or 0
        if self.selectedDiscId and self.previewSteps % 6 ~= 0 then n = n + 1 end
        return n
    end
    -- 이번 턴에 돌릴 수 있는 원판 수
    function self:maxRots()
        local id = self:ruleId()
        if (id == "conv" or id == "convlite") and self.turnCount >= LATE_TURN then return 2 end
        if id == "warehouse" and self:warehouseOpen() and self.tools.hoe then return 2 end
        return 1
    end
    -- 빗자루(창고전): 놓을 빈칸이 없을 때 도구로 골라 두었으면 상대 말을 쓸어 낼 수 있음
    function self:broomable(cellId)
        local other = (self.currentPlayer == "red") and "blue" or "red"
        return cellId and self.tools.broom and self.owners[cellId] == other
    end
    function self:toolsCost()
        local c = 0
        for _, k in ipairs(Rules.WH.ORDER) do if self.tools[k] then c = c + Rules.WH.COST[k] end end
        return c
    end
    -- 이 도구를 지금 켤 수 있는가 (켜져 있으면 끌 수 있음). 이유 문구를 함께 돌려줌
    function self:canArm(name, p)
        p = p or self.currentPlayer
        if not self:warehouseOpen() then return false, "" end
        if self.tools[name] then return true end
        if name == "broom" and not self:isFull() then return false, "빗자루는 놓을 빈칸이 없을 때만 쓸 수 있어요" end
        if self:toolsCost() + Rules.WH.COST[name] > (self.energy[p] or 0) then return false, "기력이 모자라요" end
        return true
    end
    -- 기력이 모자라 못 쓰는 도구 (어둡게 그림): 아직 안 켠 도구 중, 지금 기력으로 켤 수 없는 것
    function self:toolDim(name, p)
        p = p or self.currentPlayer
        if Rules.WH.COST[name] > (self.energy[p] or 0) then return true end
        if p == self.currentPlayer and not self.tools[name] then return not (self:canArm(name, p)) end
        return false
    end
    -- 도구 켜기/끄기. 원판 회전·쓸기 미리보기는 처음부터 다시 (도구에 따라 돌릴 수 있는 원판이 달라지므로)
    function self:toggleTool(name)
        if not self:warehouseOpen() or self.free then return false end
        if self.state ~= "idle" and self.state ~= "preview" then return false end
        local ok, why = self:canArm(name)
        if not ok then if why and why ~= "" then self:notify(why) end; return false end
        self:rollbackTurn(false)
        self.tools[name] = not self.tools[name]
        return true
    end
    -- 이번 턴의 설치/회전/바꿈 미리보기를 모두 되돌림 (도구는 그대로). keepConv 면 바꾼 말은 남김
    function self:rollbackTurn(keepConv)
        self.isDragging = false
        self:undoFirstRot()
        self.previewSteps, self.rawDragAngle, self.visualAngle, self.angleTo = 0, 0, 0, nil
        self.selectedDiscId = nil
        self.pendingCell, self.pendingBroom = nil, false
        if self.convCell and not keepConv then
            self.owners[self.convCell] = self.currentPlayer
            self.convCell = nil
        end
        self:syncState()
    end
    -- 첫 번째 회전을 판에서 되돌려, 다시 돌려 보는 상태로 (선택 원판 = 그 원판)
    function self:undoFirstRot()
        local fr = self.firstRot
        if not fr then return end
        self.owners = self:rotatedOwners(self.owners, fr.disc, -fr.steps)
        self.firstRot = nil
        self.selectedDiscId, self.previewSteps = fr.disc, fr.steps
        self.rawDragAngle = fr.steps * STEP; self.visualAngle = self.rawDragAngle; self.angleTo = self.rawDragAngle
    end
    function self:rotatedOwners(o, discId, steps)
        local disc = self.geo.discs[discId]
        local res = {}
        for k, v in pairs(o) do res[k] = v end
        for si = 1, 6 do res[disc.slots[si]] = nil end
        for si = 1, 6 do
            local v = o[disc.slots[si]]
            if v then res[disc.slots[((si - 1 + steps) % 6) + 1]] = v end
        end
        return res
    end

    -- 턴이 시작될 때: 창고전 기력 충전 (25턴부터, 각자 자기 턴 2번에 한 번 +1, 최대 3)
    function self:grantEnergy()
        if not self:warehouseOpen() then return end
        local p = self.currentPlayer
        self.etick[p] = (self.etick[p] or 0) + 1
        if (self.etick[p] - 1) % Rules.WH.EVERY == 0 then
            self.energy[p] = math.min(Rules.WH.CAP, (self.energy[p] or 0) + 1)
        end
    end

    -- 창고 문이 열리는 연출 중 (입력·인공지능 잠시 멈춤)
    function self:warehouseBusy() return self.whAnim ~= nil end

    function self:hasPin(player) return self.pins[player].visible end

    -- 현재 차례 플레이어는 설치/회전 도중에도 핀 사용 가능, 상대 핀은 설치 전에만
    function self:pinUsable(player)
        if self.state ~= "idle" and self.state ~= "preview" then return false end
        if self.isDragging then return false end
        return player == self.currentPlayer     -- 자기 차례에만 핀을 꽂을 수 있음
    end

    -- 승리 후 보드가 왼쪽으로 이동하는 진행도 0~1
    function self:getVictorySlide()
        if self.state ~= "gameover" or not self.winner then return 0 end
        local B, V = Config.bloom, Config.victory
        local t = (self.bloomT - (B.absorbTime + B.growTime + V.delay)) / V.slideTime
        t = math.max(0, math.min(1, t))
        return t * t * (3 - 2 * t)
    end

    function self:getTurns() return self.rec and self.rec.branch.turns or {} end

    function self:getStatusText()
        if self.state == "select" then return "" end
        if self.state == "gameover" then
            return "꽃이 활짝 피었습니다 — " .. self:flowerName(self.winner) .. " 승리!"
        end
        if self.noticeT > 0 and self.notice then return self.notice end
        local name = self:flowerName(self.currentPlayer)
        if self.pins[self.currentPlayer].visible then
            return "체크메이트! 핀을 원판 중앙에 놓고 Enter (또는 클릭)"
        end
        if self:convNeeded() and not self.convCell then
            return name .. " 차례 — 상대 말로 바꿀 내 말을 클릭하세요 (의무)"
        elseif self:isFull() and self.pendingCell == nil and self.turnCount >= LATE_TURN and self:ruleId() ~= "two" then
            if self:rotCount() == 0 then return name .. " 차례 — 돌릴 원판을 고르세요" end
            return "Space 키 또는 [턴 확정]을 누르세요"
        elseif self.pendingCell == nil then
            return name .. " 차례 — 말을 놓을 빈 칸을 클릭하세요"
        elseif self.previewSteps % 6 == 0 then
            return "원판을 돌리거나, 바로 Space 로 확정하세요"
        end
        return "Space 키 또는 [턴 확정]을 누르세요"
    end

    -- ------------------------------------------------------------------
    -- 시작 / 재시작
    -- ------------------------------------------------------------------
    -- 보드가 아래에서 올라오는 연출 (0 = 다 올라옴). 화면 높이에 곱해서 씀
    function self:introDone() return (self.introT or 1) >= 1 end
    function self:getIntroOffset()
        local t = math.min(1, self.introT or 1)
        local c1, c3 = 1.2, 2.2
        local e = 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2     -- 살짝 튀어 오르며 멈춤
        return (1 - e) * Config.intro.rise
    end

    function self:resetBoard()
        self.introT = 0
        self.currentPlayer = self:firstOf(); self.turnCount = 1; self.winner = nil
        self.stalemate = false; self.pendingBroom = false
        self.firstRot, self.convCell, self.whAnim = nil, nil, nil
        self.tools = { fork = false, hoe = false, broom = false }
        self.energy = { red = 0, blue = 0 }; self.etick = { red = 0, blue = 0 }
        self.timeoutWinner, self.timeoutLoser = nil, nil
        self:resetTimer()
        self.owners = {}; self.pendingCell = nil
        self.selectedDiscId = nil; self.hoveredDiscId = nil; self.hoveredCellId = nil
        self.previewSteps = 0; self.visualAngle = 0; self.rawDragAngle = 0
        self.isDragging = false; self.press = nil; self.pinPress = nil
        for _, p in ipairs(PLAYERS) do
            self.pins[p].mode = "home"; self.pins[p].visible = false; self.pins[p].eligible = {}
        end
        self.bloomDisc = nil; self.bloomT = 0
        self.notice = nil; self.noticeT = 0
        self.viewOwners = nil
    end

    function self:newRecord()
        if self.sandbox then            -- 튜토리얼·클로버의 가르침: 기록 목록에 넣지 않는 임시 기록
            local g = { id = -1, created = os.time(), flowers = { red = self.flowers.red.id, blue = self.flowers.blue.id },
                        branches = {}, nextBranchId = 2, ai = self.aiLevel, rule = self:ruleId(), first = self:firstOf() }
            local b = { id = 1, parent = nil, turns = {} }
            g.branches[1] = b
            self.rec = { game = g, branch = b }
            return
        end
        local g, b = Records.newGame(self.flowers.red.id, self.flowers.blue.id)
        g.ai = self.aiLevel                 -- 인공지능과 둔 판이면 레벨 (돌아보기·이어하기용)
        if self.aiLevel ~= "artist" then self.aiPersona = nil end      -- (아티스트 인격은 상대를 고를 때 정해짐)
        self.pierrotFace, self.pierrotBlock = nil, nil
        g.aiPersona = self.aiPersona
        g.rule = self:ruleId()              -- 이 판의 규칙
        g.first = self:firstOf()            -- 선공
        g.timer = self.timerId              -- 턴 타이머 (src/timers.lua)
        g.timerExtra = self.timerExtra or nil
        self.rec = { game = g, branch = b }
    end

    function self:startPlay(flowerRed, flowerBlue)
        self.flowers.red = flowerRed
        self.flowers.blue = flowerBlue
        self:resetBoard()
        self.state = "idle"
        self:newRecord()
    end

    -- 다시하기: 같은 꽃으로 새 게임(새 기록)
    function self:restart()
        if self.state == "select" then return end
        self:resetBoard()
        self.state = "idle"
        self:newRecord()
    end

    function self:backToGarden()
        self.coachMode, self.sandbox, self.pinFlip = false, false, false     -- 클로버의 가르침 해제
        self:resetBoard()
        self.state = "select"
    end

    -- 기록의 turn k 직후 상태에서 새 분기로 이어하기 (이전 기록은 그대로 둠)
    -- 기록의 분기 끝 상태로 보드를 맞춤 (그 분기에 이어서 둠). 이어하기와 돌아보기(클로버 분기)가 같이 씀
    function self:attachBranch(gameRec, nb)
        self.flowers.red  = Flowers.byId(gameRec.flowers.red)
        self.flowers.blue = Flowers.byId(gameRec.flowers.blue)
        self.rule = Rules.norm(gameRec.rule)       -- (없어진 빗자루전 등 예전 기록의 규칙은 '전통'으로)
        self.firstPlayer = gameRec.first or "red"
        self.timerId = gameRec.timer
        self.timerExtra = gameRec.timerExtra
        self.aiPersona = gameRec.aiPersona
        self.pierrotFace, self.pierrotBlock = nil, nil
        self:resetBoard()
        self.rec = { game = gameRec, branch = nb }
        local k = #nb.turns
        local snap = (k > 0) and nb.turns[k].owners or {}
        for c, v in pairs(snap) do self.owners[c] = v end
        self.turnCount = k + 1
        if self.clock and k > 0 and nb.turns[k].clock then          -- 체스 시계: 그 턴이 끝났을 때 남은 시간부터
            self.clock = { red = nb.turns[k].clock.red, blue = nb.turns[k].clock.blue }
        end
        local second = (self:firstOf() == "red") and "blue" or "red"
        self.currentPlayer = (k % 2 == 0) and self:firstOf() or second
        -- 창고전: 지난 턴들을 따라가며 기력(충전·사용) 다시 계산. 25턴 이후로 이어하면 문은 이미 열린 상태
        if self:isWarehouse() then
            for t = 1, k + 1 do
                local tp = (t % 2 == 1) and self:firstOf() or second
                if t >= LATE_TURN then
                    self.etick[tp] = self.etick[tp] + 1
                    if (self.etick[tp] - 1) % Rules.WH.EVERY == 0 then self.energy[tp] = math.min(Rules.WH.CAP, self.energy[tp] + 1) end
                end
                local tr = nb.turns[t]
                if tr and tr.tools then
                    for name, on in pairs(tr.tools) do if on then self.energy[tp] = self.energy[tp] - Rules.WH.COST[name] end end
                end
            end
        end
        self.state = "idle"
    end

    function self:resumeFrom(gameRec, branchRec, k)
        local nb = Records.branchFrom(gameRec, branchRec, k)
        local cm, sb, pf = self.coachMode, self.sandbox, self.pinFlip      -- 클로버의 가르침 중이면 분기 뒤에도 계속 (resetBoard 가 해제하므로 되돌림)
        self:attachBranch(gameRec, nb)
        if cm then self.coachMode, self.sandbox, self.pinFlip, self.introT = cm, sb, pf, 1 end
        Records.save()
        self:notify(string.format("분기 %d 로 저장 — 턴 %d 부터 다시 시작", nb.id, k + 1))
        return nb
    end

    -- ------------------------------------------------------------------
    -- 1) 말 설치
    -- ------------------------------------------------------------------
    function self:togglePending(cellId)
        if self.state ~= "idle" and self.state ~= "preview" then return end
        if self:convable(cellId) or (self.convCell and cellId == self.convCell) then       -- 이식전 25턴: 바꿀 내 말 고르기
            if self.firstRot or self.previewSteps % 6 ~= 0 then
                self:notify("회전을 되돌린(R) 뒤에 바꿀 말을 고를 수 있어요")
                return
            end
            if self.convCell == cellId then
                self.owners[cellId] = self.currentPlayer; self.convCell = nil
            else
                if self.convCell then self.owners[self.convCell] = self.currentPlayer end
                self.convCell = cellId
                self.owners[cellId] = (self.currentPlayer == "red") and "blue" or "red"
            end
            self:syncState()
            return
        end
        local broom = false
        if not self:canPlaceAt(cellId) then
            -- 빗자루(창고전): 상대 말을 쓸어 냄 → 그 칸은 비어서, 다음 내 턴에 내가 놓을 수 있음 (이번 턴엔 못 놓고, 상대도 못 놓음)
            if not self:broomable(cellId) then return end
            broom = true
        end
        if self.previewSteps % 6 ~= 0 or self.firstRot then
            self:notify("회전을 되돌린(R) 뒤에 칸을 바꿀 수 있어요")
            return
        end
        if self.pendingCell == cellId then
            self.pendingCell = nil; self.pendingBroom = false
            if not self:isFull() then self.selectedDiscId = nil end
            self.previewSteps = 0; self.rawDragAngle = 0
        else
            self.pendingCell = cellId; self.pendingBroom = broom
        end
        self:syncState()
    end

    -- ------------------------------------------------------------------
    -- 2) 원판 회전
    -- ------------------------------------------------------------------
    function self:requirePending()
        if self:convNeeded() and not self.convCell then
            self:notify("먼저 상대 말로 바꿀 내 말을 클릭하세요")
            return false
        end
        if self.pendingCell or self:isFull() then return true end       -- 판이 가득 차면 말 없이 돌리기만
        self:notify("먼저 말을 놓을 빈 칸을 클릭하세요")
        return false
    end

    -- 이 플레이어가 자신의 직전 턴에 돌린 원판 (없으면 nil). 이번 턴에는 돌릴 수 없음
    function self:getBlockedDisc(player)
        local turns = self:getTurns()
        for i = #turns, 1, -1 do
            if turns[i].player == player then return turns[i].discId end
        end
        return nil
    end

    -- 규칙 (src/rules.lua): "two" 전통 / "conv" 이식전 / "convlite" 이식전 라이트 / "warehouse" 창고전 (예전 빗자루전은 전통)
    function self:ruleId() return Rules.norm(self.rule) end

    -- player 가 직전 자기 턴에 돌려서 보호받는 원판들 (규칙마다 다름)
    --   전통·이식전·창고전: 돌린 원판 전부 / 이식전 라이트: 두 개를 돌렸으면 두 번째 원판만
    function self:protectedDiscs(player)
        local turns = self:getTurns()
        local lite = (self:ruleId() == "convlite")
        for i = #turns, 1, -1 do
            local t = turns[i]
            if t.player == player then
                local out = {}
                if t.disc2 then
                    if lite then out[t.disc2] = true else out[t.discId] = true; out[t.disc2] = true end
                elseif t.discId then out[t.discId] = true end
                return out
            end
        end
        return {}
    end

    -- 이번 턴에 player 가 돌릴 수 없는 원판들: { [원판] = "mine" | "theirs" }
    function self:getLockedDiscs(player)
        local out = {}
        if self.free then                                  -- 자유 보드: 손으로 정한 결계
            local F = self.free
            if F.mine then out[F.mine] = "mine" end
            if F.theirs and F.theirs ~= F.mine then out[F.theirs] = "theirs" end
            return out
        end
        if self:warehouseOpen() and self.tools.fork and player == self.currentPlayer then return out end   -- 쇠스랑: 이번 턴 모든 잠금 무시
        for d in pairs(self:protectedDiscs(player)) do out[d] = "mine" end
        do                                     -- 상대가 방금 돌린 원판도 잠김
            local other = (player == "red") and "blue" or "red"
            for d in pairs(self:protectedDiscs(other)) do if not out[d] then out[d] = "theirs" end end
        end
        return out
    end

    -- ------------------------------------------------------------------
    -- 자유 보드: 클로버의 피드백 시간에 판을 마음껏 만져 보는 모드 (턴 기록에는 아무것도 남기지 않음)
    --   칸 좌클릭 = 빈 칸이면 지금 차례의 말 놓기, 말이 있으면 부수기(누구 말이든) / 휠클릭 = 차례 바꾸기 / 우클릭 누른 채 움직이기 = 원판 돌리기 / 원판 중앙 좌클릭 = 온전결계 → 손상결계 → 없음
    --   Ctrl+Z / Ctrl+Y / ⟳ 차례 바꾸기 / 보드 표기법 붙여넣기
    -- ------------------------------------------------------------------
    local function freeSnap(g)
        local o = {}
        for c, v in pairs(g.owners) do o[c] = v end
        return { owners = o, mine = g.free.mine, theirs = g.free.theirs, player = g.currentPlayer }
    end
    local function freeRestore(g, sn)
        for c in pairs(g.owners) do g.owners[c] = nil end
        for c, v in pairs(sn.owners) do g.owners[c] = v end
        g.free.mine, g.free.theirs, g.currentPlayer = sn.mine, sn.theirs, sn.player
    end
    local function freePush(g)
        local F = g.free
        F.undo[#F.undo + 1] = freeSnap(g)
        if #F.undo > 100 then table.remove(F.undo, 1) end
        F.redo = {}
    end
    -- 켤 때 판을 저장해 두고, 끌 때 그대로 되돌려 놓음 (진짜 게임·스테이지 기록에는 아무것도 남기지 않음)
    function self:freeStart(shownOwners)
        if self.free then return end
        local cur = self.currentPlayer
        local other = (cur == "red") and "blue" or "red"
        self.pendingCell, self.pendingBroom, self.selectedDiscId, self.previewSteps = nil, false, nil, 0
        self.press, self.isDragging = nil, false
        self.free = { mine = self:getBlockedDisc(cur), theirs = self:getBlockedDisc(other), undo = {}, redo = {}, events = {} }
        self.free.origin = freeSnap(self)
        if shownOwners then                              -- 화면에 보이던 판(실패한 국면 등)에서 시작
            for c in pairs(self.owners) do self.owners[c] = nil end
            for c, v in pairs(shownOwners) do self.owners[c] = v end
        end
    end
    function self:freeStop()
        local F = self.free
        if not F then return end
        if self.freeRot then self.freeRot = nil; self.isDragging = false; self.selectedDiscId, self.previewSteps, self.rawDragAngle, self.visualAngle = nil, 0, 0, 0 end
        if F.origin then freeRestore(self, F.origin) end
        self.free = nil
    end
    -- 지금 켤 수 있는 판인가 (진행 중인 판이고, 인공지능이 생각 중이 아닐 때)
    function self:canFree()
        return not self.online and self.state ~= "select" and self.state ~= "gameover" and not self.aiLock and not self.viewOwners and self:introDone()
    end

    function self:freeUndo()
        local F = self.free
        if not F or #F.undo == 0 then return end
        F.redo[#F.redo + 1] = freeSnap(self)
        freeRestore(self, table.remove(F.undo))
    end
    function self:freeRedo()
        local F = self.free
        if not F or #F.redo == 0 then return end
        F.undo[#F.undo + 1] = freeSnap(self)
        freeRestore(self, table.remove(F.redo))
    end

    function self:freePlace(cellId)
        local F = self.free
        if not F or not cellId or self.owners[cellId] then return end
        freePush(self)
        self.owners[cellId] = self.currentPlayer
        F.events[#F.events + 1] = { kind = "place", cell = cellId }
    end
    function self:freeRemove(cellId)
        local F = self.free
        if not F or not cellId or not self.owners[cellId] then return end
        freePush(self)
        F.events[#F.events + 1] = { kind = "pop", cell = cellId, owner = self.owners[cellId] }
        self.owners[cellId] = nil
    end
    -- 원판 중앙: 없음 → 온전(상대가 방금 돌림) → 손상(내가 직전에 돌림) → 없음
    function self:freeCycleLock(discId)
        local F = self.free
        if not F or not discId then return end
        freePush(self)
        if F.theirs == discId then F.theirs, F.mine = nil, discId
        elseif F.mine == discId then F.mine = nil
        else F.theirs = discId; if F.mine == discId then F.mine = nil end end
    end
    function self:freeSwitchPlayer()
        if not self.free then return end
        freePush(self)
        self.currentPlayer = (self.currentPlayer == "red") and "blue" or "red"
    end
    -- 보드 표기법 pos(notation:parseBoard)를 그대로 올림
    function self:freeLoad(pos)
        local F = self.free
        if not F or not pos then return end
        freePush(self)
        for c in pairs(self.owners) do self.owners[c] = nil end
        for c, v in pairs(pos.owners or {}) do self.owners[c] = v end
        F.mine, F.theirs = pos.mine, pos.theirs
        self.currentPlayer = (pos.p == 2) and "blue" or "red"
    end
    -- 화면 좌표 클릭 처리. 반환: true = 처리함
    function self:freeClick(sx, sy, L, button)
        local F = self.free
        if not F or not self:introDone() then return false end
        if button == 2 then self:freeRotateBegin(sx, sy, L); return true end      -- 우클릭 누른 채 움직이면 원판이 돎
        if button == 3 then self:freeSwitchPlayer(); return true end      -- 휠클릭: 차례(플레이어) 바꾸기
        if button ~= 1 then return false end
        for d, disc in ipairs(self.geo.discs) do                       -- 원판 중앙
            local x, y = self.geo:toScreen(disc.x, disc.y, L)
            if (sx - x) ^ 2 + (sy - y) ^ 2 < (L.R * 0.28) ^ 2 then self:freeCycleLock(d); return true end
        end
        local c = self.geo:pickCell(sx, sy, L)
        if c then
            if self.owners[c] then self:freeRemove(c) else self:freePlace(c) end      -- 말이 있으면 부수기, 없으면 놓기
        end
        return true
    end

    -- 자유 보드 원판 돌리기: 우클릭을 누른 채 원판 둘레를 따라 움직임 → 놓으면 그 각도(60° 단위)로 돌아감 (잠금과 상관없이, 되돌리기 가능)
    function self:freeRotateBegin(sx, sy, L)
        local F = self.free
        if not F or self.freeRot then return end
        local discId = self.geo:pickDisc(sx, sy, L)
        if not discId then return end
        local disc = self.geo.discs[discId]
        local dcx, dcy = self.geo:toScreen(disc.x, disc.y, L)
        self.selectedDiscId, self.previewSteps, self.rawDragAngle, self.visualAngle, self.angleTo = discId, 0, 0, 0, nil
        self.isDragging, self.freeRot = true, true
        self.dragLastAngle = math.atan2(sy - dcy, sx - dcx)
        self:syncState()
    end
    function self:freeRotateEnd()
        if not self.freeRot then return end
        self.freeRot = nil
        self:endDrag()
        if self.free and self.previewSteps % 6 ~= 0 then
            freePush(self)
            self.owners = self:getPreviewOwners()
        end
        self.selectedDiscId, self.previewSteps, self.rawDragAngle, self.visualAngle, self.angleTo = nil, 0, 0, 0, nil
        self.isDragging = false
        self:syncState()
    end

    function self:selectDisc(discId)
        if self.state == "gameover" or self.state == "select" then return false end
        if not self.geo.discs[discId] then return false end
        if not self:requirePending() then return false end
        local lock = self:getLockedDiscs(self.currentPlayer)[discId]
        if lock then
            self:notify(lock == "mine" and "직전 턴에 돌린 원판은 이번 턴에 돌릴 수 없어요"
                or "상대가 방금 돌린 원판은 이번 턴에 돌릴 수 없어요")
            return false
        end
        if self.selectedDiscId ~= discId then
            if self.firstRot and self.firstRot.disc == discId then
                self:notify("이미 돌린 원판이에요 — 서로 다른 원판 두 개를 돌려야 해요")
                return false
            end
            if self.selectedDiscId and self.previewSteps % 6 ~= 0 then      -- 돌려 본 원판이 있는 채로 다른 원판을 고름
                if self:maxRots() < 2 then
                    -- (한 번만 돌릴 수 있음: 예전처럼 새 원판으로 바꾸고 앞의 회전은 버림)
                elseif self.firstRot then
                    self:notify("원판은 두 개까지만 돌릴 수 있어요 — 되돌리기(R)로 하나를 취소하세요")
                    return false
                else
                    -- 첫 번째 회전을 판에 반영해 두고 두 번째 원판을 고름
                    self.firstRot = { disc = self.selectedDiscId, steps = self.previewSteps }
                    self.owners = self:rotatedOwners(self.owners, self.firstRot.disc, self.firstRot.steps)
                end
            end
            self.selectedDiscId = discId
            self.previewSteps   = 0
            self.visualAngle    = 0
            self.rawDragAngle   = 0
            self.angleTo        = nil
            self:syncState()
        end
        return true
    end

    function self:cycleDisc(dir)
        if self.state == "gameover" or self.state == "select" then return end
        if not self:requirePending() then return end
        local idx = self.selectedDiscId or 0
        local locked = self:getLockedDiscs(self.currentPlayer)
        for _ = 1, 7 do
            idx = ((idx - 1 + (dir or 1)) % 7) + 1
            if not locked[idx] and not (self.firstRot and self.firstRot.disc == idx) then self:selectDisc(idx); return end
        end
    end

    function self:beginDrag(sx, sy, layout)
        if self.state == "gameover" or self.state == "select" then return false end
        local discId = self.geo:pickDisc(sx, sy, layout)
        if not discId then return false end
        if not self:selectDisc(discId) then return false end
        local disc = self.geo.discs[discId]
        local dcx, dcy = self.geo:toScreen(disc.x, disc.y, layout)
        self.isDragging    = true
        self.dragLastAngle = math.atan2(sy - dcy, sx - dcx)
        self.rawDragAngle  = self.previewSteps * STEP
        self:syncState()
        return true
    end

    function self:updateDrag(sx, sy, layout)
        if not self.isDragging or not self.selectedDiscId then return end
        local disc = self.geo.discs[self.selectedDiscId]
        local dcx, dcy = self.geo:toScreen(disc.x, disc.y, layout)
        local dx, dy = sx - dcx, sy - dcy
        if dx*dx + dy*dy < 100 then return end
        local cur   = math.atan2(dy, dx)
        local delta = normAngle(cur - self.dragLastAngle)
        self.dragLastAngle = cur
        local maxA = MAX_STEPS * STEP
        self.rawDragAngle = clamp(self.rawDragAngle + delta, -maxA, maxA)
        self.visualAngle  = self.rawDragAngle
        self.angleTo = nil      -- 드래그 후 놓으면 스냅 회전을 새로 시작
        self.previewSteps = clamp(round(self.rawDragAngle / STEP), -MAX_STEPS, MAX_STEPS)
        self:syncState()
    end

    function self:endDrag()
        if not self.isDragging then return end
        self.isDragging   = false
        self.previewSteps = clamp(round(self.rawDragAngle / STEP), -MAX_STEPS, MAX_STEPS)
        self.rawDragAngle = self.previewSteps * STEP
        self:syncState()
    end

    function self:stepRotation(dir)
        if self.state == "gameover" or self.state == "select" then return end
        if not self:requirePending() then return end
        if not self.selectedDiscId then
            self:cycleDisc(1)
            if not self.selectedDiscId then return end
        end
        self.previewSteps = clamp(self.previewSteps + dir, -MAX_STEPS, MAX_STEPS)
        self.rawDragAngle = self.previewSteps * STEP
        self:syncState()
    end

    -- R / Esc : 회전부터 되돌리고, 이미 0이면 설치 예정 칸도 취소
    function self:resetPreview()
        if self.state == "gameover" or self.state == "select" then return end
        self.isDragging = false
        if self.previewSteps ~= 0 then
            self.previewSteps = 0
            self.rawDragAngle = 0
        elseif self.firstRot then
            self:undoFirstRot()                                   -- 첫 번째 회전을 다시 돌려 보는 상태로
        elseif self.convCell then
            self.owners[self.convCell] = self.currentPlayer       -- 바꾸려던 말을 되돌림
            self.convCell = nil
            self.selectedDiscId = nil
        else
            self.pendingCell = nil; self.pendingBroom = false
            self.selectedDiscId = nil
        end
        self:syncState()
    end

    -- 이번 턴(설치 + 선택적 회전)을 보드와 기록에 반영
    function self:commitTurn(bloomDisc)
        local rotated = self.selectedDiscId and self.previewSteps % 6 ~= 0
        local newOwners = self:getPreviewOwners()
        local rots = {}                                       -- 이번 턴의 회전 (최대 2): { disc, steps }
        if self.firstRot then rots[#rots + 1] = self.firstRot end
        if rotated then rots[#rots + 1] = { disc = self.selectedDiscId, steps = self.previewSteps } end
        local toolsUsed
        if self:warehouseOpen() then
            for _, k in ipairs(Rules.WH.ORDER) do
                if self.tools[k] then toolsUsed = toolsUsed or {}; toolsUsed[k] = true end
            end
        end
        local snap = {}
        for k, v in pairs(newOwners) do snap[k] = v end
        local turns = self.rec.branch.turns
        turns[#turns+1] = {
            n = self.turnCount, player = self.currentPlayer, cell = self.pendingCell,
            discId = rots[1] and rots[1].disc or nil,
            steps = rots[1] and rots[1].steps or 0,
            disc2 = rots[2] and rots[2].disc or nil, steps2 = rots[2] and rots[2].steps or nil,
            conv = self.convCell, tools = toolsUsed,
            owners = snap, bloom = bloomDisc, broom = self.pendingBroom or nil,
            clock = self.clock and { red = self.clock.red, blue = self.clock.blue } or nil,
        }
        if toolsUsed then self.energy[self.currentPlayer] = self.energy[self.currentPlayer] - self:toolsCost() end
        self.tools = { fork = false, hoe = false, broom = false }
        self.firstRot, self.convCell = nil, nil
        self.pendingBroom = false
        self.owners = newOwners
        self.pendingCell = nil
        self.selectedDiscId = nil
        self.previewSteps = 0; self.visualAngle = 0; self.rawDragAngle = 0
        self.isDragging = false
        if not self.sandbox then Records.save() end        -- 튜토리얼(sandbox)은 기록하지 않음
        if self.onCommit then self.onCommit(turns[#turns]) end      -- 온라인: 둔 수를 서버로
    end

    function self:confirmTurn()
        if self:confirmPin() then return true end      -- 원판 중앙에 핀을 놓아 두었으면 턴 확정으로도 꽃이 핌
        if not self:canConfirm() then
            self:notify(self:isFull() and "판이 가득 찼어요 — 원판을 돌려 주세요" or "먼저 말을 놓을 빈 칸을 클릭하세요")
            return false
        end
        self:commitTurn(nil)
        if self.turnLeft then self.turnLeft = Timers.get(self.timerId).sec; self.turnExtra = false end       -- 턴 타이머: 새 턴
        self.currentPlayer = (self.currentPlayer == "red") and "blue" or "red"
        self.turnCount = self.turnCount + 1
        self.state = "idle"
        if self.turnCount > LAST_TURN then self:endStalemate(); return true end
        if self.turnCount == LATE_TURN and self:isWarehouse() and not self.sandbox then
            self.whAnim = { t = 0 }                           -- 창고 문이 열리는 연출
            self:notify("창고가 열렸어요! 도구와 기력을 쓸 수 있어요")
        end
        self:grantEnergy()
        return true
    end

    -- 위더메이트: 50턴까지 꽃이 피지 않음 → 모든 말이 꽃잎으로 부서지고 무승부
    function self:endStalemate()
        self.stalemate = true
        self.winner = nil
        self.state = "gameover"
        self.bloomT = 0
        self.pendingCell = nil; self.selectedDiscId = nil
        self.previewSteps = 0; self.visualAngle = 0; self.isDragging = false
        for _, p in ipairs(PLAYERS) do self.pins[p].mode = "home"; self.pins[p].visible = false end
        self.rec.branch.result = { stalemate = true, turns = #self.rec.branch.turns }
        if not self.sandbox then Records.save() end
    end

    -- ------------------------------------------------------------------
    -- 3) 꽃 피우기 (핀)
    -- ------------------------------------------------------------------
    function self:bloom(player, discId)
        local committed = false
        if player == self.currentPlayer and self.pendingCell then
            self:commitTurn(discId)       -- 설치(+회전)한 턴을 그대로 확정하며 승리
            committed = true
        end
        if not committed and self.onBloom then self.onBloom(player, discId) end      -- 온라인: 수 없이 핀만 꽂은 꽃 피우기
        self.winner = player
        self.bloomDisc = discId
        self.bloomT = 0
        self.state = "gameover"
        self.pendingCell = nil; self.selectedDiscId = nil
        self.previewSteps = 0; self.visualAngle = 0; self.isDragging = false
        for _, p in ipairs(PLAYERS) do self.pins[p].mode = "home"; self.pins[p].visible = false end
        self.rec.branch.result = { winner = player, turns = #self.rec.branch.turns, disc = discId }
        if not self.sandbox then Records.save() end
    end

    -- Enter: 원판 중앙에 놓인 핀이 있으면 꽂기. 처리했으면 true
    function self:confirmPin()
        for _, p in ipairs({ self.currentPlayer, (self.currentPlayer == "red") and "blue" or "red" }) do
            local pin = self.pins[p]
            if pin.visible and pin.mode == "placed" and pin.disc and self:pinUsable(p) then
                self:bloom(p, pin.disc)
                return true
            end
        end
        return false
    end

    function self:pressPin(sx, sy, L)
        local pr = Config.pin.radius * L.R * 1.4
        local lift = Config.pin.headLift * (L.PX or 1)      -- 핀 머리는 바늘 끝보다 위
        for _, p in ipairs(PLAYERS) do
            local pin = self.pins[p]
            if pin.visible and (dist(sx, sy, pin.x, pin.y - lift) <= pr or dist(sx, sy, pin.x, pin.y - lift * 0.5) <= pr) then
                if not self:pinUsable(p) then
                    self:notify("자기 차례에만 핀을 꽂을 수 있어요")
                    return true
                end
                self.pinPress = { player = p, x = sx, y = sy, moved = false }
                return true
            end
        end
        return false
    end

    function self:releasePin(L)
        local pp = self.pinPress
        self.pinPress = nil
        if not pp then return end
        local pin = self.pins[pp.player]
        if not pp.moved then
            if pin.mode == "placed" and pin.disc and self:pinUsable(pp.player) then self:bloom(pp.player, pin.disc) end
            return
        end
        -- 드래그 후 놓음: 가까운 완성 원판 중앙에 달라붙기
        local bestId, bestD = nil, Config.pin.snapR * L.R
        for _, discId in ipairs(pin.eligible) do
            local disc = self.geo.discs[discId]
            local dx, dy = self.geo:toScreen(disc.x, disc.y, L)
            local d = dist(pin.x, pin.y, dx, dy)
            if d <= bestD then bestD = d; bestId = discId end
        end
        if bestId then pin.mode = "placed"; pin.disc = bestId
        else pin.mode = "home"; pin.disc = nil end
    end

    -- ------------------------------------------------------------------
    -- 보드 마우스 입력 (main.lua 에서 호출)
    -- ------------------------------------------------------------------
    function self:pressBoard(sx, sy, L)
        if self.state == "gameover" or self.state == "select" then return end
        if self.viewOwners then return end      -- 되짚기로 과거 보드를 고정해 보는 중
        if not self:introDone() then return end   -- 보드가 올라오는 중
        if self:pressPin(sx, sy, L) then return end
        local cellId = self.geo:pickCell(sx, sy, L)
        if self:warehouseBusy() then return end
        if cellId and (self:canPlaceAt(cellId) or self:broomable(cellId) or self:convable(cellId) or cellId == self.convCell or cellId == self.pendingCell) and self.previewSteps % 6 == 0 and not self.firstRot then
            self.press = { x = sx, y = sy, cellId = cellId }
            return
        end
        if not self:requirePending() then return end
        self:beginDrag(sx, sy, L)
    end

    function self:moveBoard(sx, sy, L)
        if self.free then
            if self.freeRot then self:updateDrag(sx, sy, L) end
            return
        end
        if self.pinPress then
            local pp = self.pinPress
            if not pp.moved and dist(sx, sy, pp.x, pp.y) > DRAG_THRESHOLD then
                pp.moved = true
                self.pins[pp.player].mode = "drag"
                self.pins[pp.player].disc = nil
            end
            return
        end
        if self.press then
            local p = self.press
            if dist(sx, sy, p.x, p.y) > DRAG_THRESHOLD then
                self.press = nil
                if self:requirePending() and self:beginDrag(p.x, p.y, L) then
                    self:updateDrag(sx, sy, L)
                end
            end
        elseif self.isDragging then
            self:updateDrag(sx, sy, L)
        end
    end

    function self:releaseBoard(L)
        if self.pinPress then self:releasePin(L); return end
        if self.press then
            local p = self.press
            self.press = nil
            self:togglePending(p.cellId)
            return
        end
        self:endDrag()
    end

    -- ------------------------------------------------------------------
    -- 프레임 갱신
    -- ------------------------------------------------------------------
    -- ------------------------------------------------------------------
    -- 턴 타이머 (src/timers.lua)
    -- ------------------------------------------------------------------
    function self:resetTimer()
        local T = Timers.get(self.timerId)
        self.clock, self.turnLeft, self.turnExtra = nil, nil, false
        if T.kind == "clock" then self.clock = { red = T.sec, blue = T.sec }
        elseif T.kind == "turn" then self.turnLeft = T.sec end
    end

    -- 체스 시계를 다 씀: 상대 승 (꽃은 피지 않음)
    function self:endTimeout(loser)
        local winner = (loser == "red") and "blue" or "red"
        self.timeoutWinner, self.timeoutLoser = winner, loser
        self.winner = winner
        self.bloomDisc = nil
        self.state = "gameover"
        self.bloomT = Config.bloom.absorbTime + Config.bloom.growTime     -- 꽃 피는 연출 없이 바로 승리 화면으로
        self.pendingCell = nil; self.selectedDiscId = nil; self.pendingBroom = false
        self.previewSteps = 0; self.visualAngle = 0; self.isDragging = false
        for _, p in ipairs(PLAYERS) do self.pins[p].mode = "home"; self.pins[p].visible = false end
        self.rec.branch.result = { winner = winner, timeout = true, turns = #self.rec.branch.turns }
        Records.save()
    end

    function self:tickTimer(dt)
        if not (self.clock or self.turnLeft) or self.sandbox or self.paused then return end
        if not (self.pendingCell or #self:getTurns() > 0) then return end      -- 첫 말을 보드에 올리기 전에는 시간이 흐르지 않음
        if (self.state ~= "idle" and self.state ~= "preview") or not self:introDone() then return end
        if self.clock then
            local p = self.currentPlayer
            self.clock[p] = self.clock[p] - dt
            if self.clock[p] <= 0 then self.clock[p] = 0; self:endTimeout(p) end
        else
            self.turnLeft = self.turnLeft - dt
            if self.turnLeft <= 0 then
                if self.timerExtra and not self.turnExtra then        -- 연장 허용: 이번 턴에 10초 더
                    self.turnExtra = true
                    self.turnLeft = Timers.EXTRA
                    self:notify("연장 10초!")
                else
                    self.turnLeft = 0
                    self:endTimeout(self.currentPlayer)
                end
            end
        end
    end

    function self:update(dt, mx, my, L)
        if self.noticeT > 0 then self.noticeT = self.noticeT - dt end
        self.mx, self.my = mx or self.mx, my or self.my
        for i = #self.toasts, 1, -1 do
            local tt = self.toasts[i]
            tt.t = tt.t + dt
            if tt.t > 1.5 then table.remove(self.toasts, i) end
        end
        self:tickTimer(dt)
        if self.cameo then self.cameo.t = self.cameo.t + dt; if self.cameo.t > 3.2 then self.cameo = nil end end
        if self.state == "gameover" then self.bloomT = self.bloomT + dt end
        if self.whAnim then
            self.whAnim.t = self.whAnim.t + dt
            if self.whAnim.t > Config.warehouse.openTime then self.whAnim = nil end
        end
        if (self.introT or 1) < 1 then self.introT = math.min(1, self.introT + dt / math.max(0.05, Config.intro.time)) end

        if not self.isDragging then
            -- 목표 각도까지 Config.discRotate.time 초 동안 부드럽게 회전
            local target = self.previewSteps * STEP
            if self.angleTo ~= target then
                self.angleFrom, self.angleTo, self.angleT = self.visualAngle, target, 0
            end
            self.angleT = math.min(1, (self.angleT or 0) + dt / math.max(0.01, Config.discRotate.time))
            local e = self.angleT * self.angleT * (3 - 2 * self.angleT)
            self.visualAngle = self.angleFrom + (self.angleTo - self.angleFrom) * e
        end

        if self.state == "idle" or self.state == "preview" then
            if not self.isDragging and not self.pinPress and mx and my and L then
                self.hoveredDiscId = self.geo:pickDisc(mx, my, L)
                local c = self.geo:pickCell(mx, my, L)
                local okCell = c and (self:canPlaceAt(c) or self:broomable(c) or self:convable(c))
                self.hoveredCellId = (okCell and self.previewSteps % 6 == 0 and not self.firstRot) and c or nil
            end
        else
            self.hoveredDiscId = nil; self.hoveredCellId = nil
        end

        -- 핀 상태 / 위치
        if L then
            for _, p in ipairs(PLAYERS) do
                local pin = self.pins[p]
                local list = {}
                if self.state == "idle" or self.state == "preview" then
                    if p == self.currentPlayer then
                        list = self:getCompleteDiscsIn(self:getPreviewOwners(), p)  -- 설치/회전 미리보기 포함
                    else
                        list = self:getCompleteDiscs(p)
                    end
                end
                pin.eligible = list
                pin.visible  = #list > 0
                if not pin.visible then pin.mode = "home"; pin.disc = nil
                elseif pin.mode == "placed" then
                    local ok = false
                    for _, id in ipairs(list) do if id == pin.disc then ok = true end end
                    if not ok then pin.mode = "home"; pin.disc = nil end
                end
                if pin.mode == "home" then
                    -- 두 핀 모두 보드 왼쪽 조금 아래 (빨강이 왼쪽, 파랑이 오른쪽에 나란히). pinFlip: 튜토리얼은 오른쪽
                    local side = self.pinFlip and 1 or -1
                    local sw, sh = love.graphics.getDimensions()
                    if sh > sw * 1.15 then
                        -- 세로 화면: 보드 옆엔 자리가 없어서 보드 위 하늘 쪽, 오른쪽 절반에 나란히 (왼쪽 위엔 이름표)
                        local top = L.cy
                        for _, d in pairs(self.geo.discs) do local _, dy = self.geo:toScreen(d.x, d.y, L); top = math.min(top, dy - L.R) end
                        pin.x = sw * ((p == "red") and 0.86 or 0.72)       -- 보드 위 오른쪽, 바늘 끝이 보드 맨 위에 닿을 듯이 (글자는 왼쪽)
                        pin.y = top + 2 * (L.PX or 3)
                    else
                        pin.x = L.cx + side * Config.pin.homeX * L.R + ((p == "red") and -0.5 or 0.5) * Config.pin.gap * L.R
                        pin.y = L.cy + Config.pin.homeY * L.R
                    end
                elseif pin.mode == "placed" then
                    local d = self.geo.discs[pin.disc]
                    pin.x, pin.y = self.geo:toScreen(d.x, d.y, L)
                elseif pin.mode == "drag" and mx and my then
                    -- 머리를 잡고 끄는 느낌: 바늘 끝은 커서보다 아래
                    pin.x, pin.y = mx, my + Config.pin.headLift * (L.PX or 1) * 0.8
                end
            end
        end
    end

    return self
end

return Game
