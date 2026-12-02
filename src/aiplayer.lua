-- src/aiplayer.lua
-- ============================================================================
-- 인공지능 차례 진행: 생각(src/ai.lua, 프레임마다 조금씩) → 말 놓기 → 원판 돌리기(한 칸씩) → 턴 확정 / 핀 꽂기
--   사람처럼 보이게 단계마다 잠깐씩 쉼. 진행 중에는 game.aiLock = true (사람 입력 막음)
--   인공지능은 PLAYER 2 (blue, 오른쪽 바구니). game.aiLevel 이 nil 이면 1:1 대결
-- ============================================================================

local AI = require("src.ai")

local AP = {}
local THINK_MIN, PLACE_WAIT, STEP_WAIT, CONFIRM_WAIT, PIN_WAIT = 0.6, 0.15, 0.28, 0.45, 0.6

function AP.new(game, geo)
    local self = { game = game, geo = geo, side = "blue" }

    local function reset()
        self.phase, self.co, self.mv, self.t, self.turn = nil, nil, nil, 0, nil
        self.bd, self.bloomOnly = nil, nil
        game.aiLock = false
        if game.online then game.online.applying = false end
    end
    reset()
    function self:reset() reset() end

    function self:update(dt)
        local g = game
        if g.free then return end                             -- 자유 보드 동안은 인공지능도 멈춤
        local online = g.online                               -- 온라인: 두 자리 모두 사람(직접)/인공지능(방장)/원격(네트워크)
        local kind = "ai"
        if online then
            if g.state == "select" or g.state == "gameover" then if self.phase or g.aiLock then reset() end; return end
            kind = online.drivers[g.currentPlayer]
            if not kind or online.dead then if self.phase or g.aiLock then reset() end; return end
            self.side = g.currentPlayer
        else
            if not g.aiLevel or g.state == "select" or g.state == "gameover" then if self.phase or g.aiLock then reset() end; return end
            if g.currentPlayer ~= self.side then if self.phase or g.aiLock then reset() end; return end
        end
        local level = online and online.levels[self.side] or g.aiLevel
        local persona = online and online.personas[self.side] or g.aiPersona
        if self.turn and self.turn ~= g.turnCount then reset() end     -- 다시하기·분기 등으로 판이 바뀜
        g.aiLock = true
        if not g:introDone() or g.viewOwners then return end
        self.t = self.t + dt
        local name = (kind == "remote") and (online.names[self.side] or "상대") or AI.name(level, persona)
        local josa = require("src.victory").josa(name)
        if kind ~= "remote" and persona and self.announced ~= g.rec then           -- 아티스트: 이번 판의 인격 소개 (한 번)
            self.announced = g.rec
            g.notice, g.noticeT = name .. " — " .. AI.ARTISTS[persona].style, 4     -- 긴 소개는 확정 버튼 위에 (알림 말고)
        end
        -- 일곱 얼굴 피에로: 5턴마다 얼굴(인격)을 바꿈. 바뀌면 클로버가 왼쪽 아래에서 튀어나와 알려 줌
        local style = persona
        if kind ~= "remote" and persona == AI.PIERROT then
            local block = math.floor((g.turnCount - 1) / 5)
            if g.pierrotBlock ~= block then
                local old = g.pierrotFace
                g.pierrotBlock, g.pierrotFace = block, AI.pierrotFace()
                local face = AI.ARTISTS[g.pierrotFace].name
                local text
                if g.pierrotFace == AI.PIERROT then text = "피에로가 자기 얼굴 그대로예요! 뭘 둘지 아무도 몰라요."
                elseif old == g.pierrotFace then text = "피에로가 또 '" .. face .. "'의 얼굴이에요!"
                else text = "피에로가 '" .. face .. "'의 얼굴을 꺼냈어요!" end
                g.cameo = { text = text, t = 0 }
            end
            style = g.pierrotFace
        end
        local pin = g.pins[self.side]

        if not self.phase then
            self.turn = g.turnCount
            if kind == "remote" then self.phase, self.t = "wait", 0; return end        -- 네트워크로 상대 수가 올 때까지 기다림
            if pin.visible and #pin.eligible > 0 then         -- 이미 내 원판이 꽉 차 있음: 바로 꽃 피우기
                self.phase, self.t = "pin", 0
                return
            end
            self.co = AI.think(self.geo, g.owners, self.side, g:getBlockedDisc("red"), g:getBlockedDisc("blue"), level, g:ruleId(),
                { broomRed = g:hasBroom("red"), broomBlue = g:hasBroom("blue"), turn = g.turnCount,
                  persona = style, oppCell = (function() local t = g:getTurns(); t = t[#t]; return t and t.cell end)() })
            self.phase, self.t = "think", 0
        end

        if self.phase == "wait" then                           -- 원격: 서버에서 온 수를 꺼내 그대로 둠
            g.notice, g.noticeT = name .. josa .. " 두는 중…", 1
            local q = online.queue
            local act = q[1]
            if act and act.side == self.side then
                table.remove(q, 1)
                if act.n and act.n < g.turnCount then return end                 -- 이미 지난 수 (중복)
                online.applying = true
                g.noticeT = 0
                if act.kind == "bloom" then self.bloomOnly, self.phase, self.t = act.d, "pin", 0
                else self.mv, self.bd, self.phase, self.t = act.mv, act.bd, "place", 0 end
            end
            return
        end
        if self.phase == "think" then
            g.notice, g.noticeT = name .. josa .. " 생각하는 중…", 1
            local t0 = love.timer.getTime()
            while self.co and coroutine.status(self.co) ~= "dead" and love.timer.getTime() - t0 < 0.008 do
                local ok, mv = coroutine.resume(self.co)
                if not ok then print("AI 오류: " .. tostring(mv)); self.co = nil; self.mv = false; break end
                if coroutine.status(self.co) == "dead" then self.mv = mv or false end
            end
            if self.mv ~= nil and self.t >= THINK_MIN then
                g.noticeT = 0
                if not self.mv then g:notify(name .. ": 둘 곳이 없어요"); self.phase = "stuck"; return end
                self.phase, self.t = "place", 0
            end
        elseif self.phase == "place" and self.t >= PLACE_WAIT then
            if self.mv.cell then g:togglePending(self.mv.cell) end      -- (판이 가득 차면 돌리기만, 빗자루면 상대 말 자리)
            self.left, self.dir = 0, 1
            if self.mv.disc then
                g:selectDisc(self.mv.disc)
                local s = self.mv.steps
                if s <= 3 then self.left, self.dir = s, 1 else self.left, self.dir = 6 - s, -1 end   -- 가까운 쪽으로 돌림
            end
            self.phase, self.t = "rotate", 0
        elseif self.phase == "rotate" then
            if self.left > 0 and self.t >= STEP_WAIT then
                g:stepRotation(self.dir); self.left = self.left - 1; self.t = 0
            elseif self.left == 0 and self.t >= CONFIRM_WAIT then
                local wantBloom = (kind == "remote") and self.mv.bloom or (kind ~= "remote" and pin.visible and #pin.eligible > 0)
                if wantBloom then self.phase, self.t = "pin", 0
                else g:confirmTurn(); reset() end
            end
        elseif self.phase == "pin" then
            if pin.visible and #pin.eligible > 0 then
                local want = self.bd or self.bloomOnly
                local d = pin.eligible[1]
                for _, e in ipairs(pin.eligible) do if e == want then d = e end end
                pin.mode, pin.disc = "placed", d                     -- 핀이 원판 중앙으로
                if self.t >= PIN_WAIT then g:confirmPin(); reset() end
            elseif self.t >= PIN_WAIT then
                if self.bloomOnly then g:bloom(self.side, self.bloomOnly) else g:confirmTurn() end
                reset()
            end
        end
    end

    return self
end

return AP
