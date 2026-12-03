# 이식전·이식전 라이트·창고전 규칙 엔진 시험 (LÖVE 없이)
from harness import L, run_lua
run_lua(r'''
love.system = { getClipboardText = function() return "" end }
local Game = require("src.game")
local Rules = require("src.rules")
local function mk(rule, first)
    local g = Game.new(geo)
    g.flowers = { red = { id = "a", name = "a", color = {1,1,1} }, blue = { id = "b", name = "b", color = {1,1,1} } }
    g.rule = rule; g.firstPlayer = first or "red"; g.introT = 1
    g.rec = { game = { rule = rule }, branch = { turns = {} } }
    g:resetBoard(); g.introT = 1; g.state = "idle"
    return g
end
-- 규칙 목록: 빗자루전 없음, 옛 broom 은 전통
local ids = {}
for _, r in ipairs(Rules.LIST) do ids[#ids + 1] = r.id end
assert(table.concat(ids, ",") == "two,conv,convlite,warehouse", table.concat(ids, ","))
assert(Rules.norm("broom") == "two")

-- 24칸을 다 채운 25턴 판 (빨강/파랑 번갈아, 한 원판이 한 색으로 차지 않게 배치)
local function fill(g)
    local pat = {}
    for c = 1, 24 do pat[c] = (c % 2 == 1) and "red" or "blue" end
    for c = 1, 24 do g.owners[c] = pat[c] end
    for d = 1, 7 do
        local all = true
        local first = g.owners[geo.discs[d].slots[1]]
        for si = 2, 6 do if g.owners[geo.discs[d].slots[si]] ~= first then all = false end end
        assert(not all, "원판 " .. d .. " 한 색")
    end
    g.turnCount = 25
end

-- ===== 이식전: 25턴 선공은 말을 바꿔야 확정 가능, 이후 두 원판 =====
local g = mk("conv"); fill(g)
assert(g:isFull() and g:convNeeded() and g:maxRots() == 2)
assert(not g:canConfirm())
local cell
for c = 1, 24 do if g.owners[c] == "red" then cell = c; break end end
g:togglePending(cell)
assert(g.convCell == cell and g.owners[cell] == "blue")
assert(not g:canConfirm())                          -- 아직 안 돌림
assert(g:selectDisc(2)); g:stepRotation(1)
assert(g:selectDisc(3)); assert(g.firstRot and g.firstRot.disc == 2)   -- 첫 회전이 판에 반영됨
g:stepRotation(2)
assert(g:rotCount() == 2 and g:canConfirm())
local before = {}; for c, v in pairs(g.owners) do before[c] = v end
assert(not g:selectDisc(2) or g.selectedDiscId ~= 2)  -- 이미 돌린 원판은 못 고름
g:resetPreview()                                    -- 두 번째 회전 취소
assert(g.previewSteps == 0 and g.firstRot)
g:resetPreview()                                    -- 첫 회전을 다시 돌려 보는 상태로
assert(not g.firstRot and g.selectedDiscId == 2 and g.previewSteps == 1)
g:stepRotation(0); g:selectDisc(3); g:stepRotation(2)
assert(g:confirmTurn())
local t = g:getTurns()[1]
assert(t.conv == cell and t.discId == 2 and t.disc2 == 3 and t.steps == 1 and t.steps2 == 2, "기록")
assert(g.turnCount == 26 and g.currentPlayer == "blue" and not g.convCell and not g.firstRot)
-- 이식전: 돌린 원판 둘 다 보호 (다음 턴에 후공도 못 돌림)
local lk = g:getLockedDiscs("blue")
assert(lk[2] and lk[3], "이식전은 둘 다 보호")
-- 이식전 라이트: 두 번째만
local g2 = mk("convlite"); fill(g2)
for c = 1, 24 do if g2.owners[c] == "red" then g2:togglePending(c); break end end
g2:selectDisc(2); g2:stepRotation(1); g2:selectDisc(3); g2:stepRotation(1)
assert(g2:confirmTurn())
local lk2 = g2:getLockedDiscs("blue")
assert(not lk2[2] and lk2[3], "라이트는 두 번째만")
-- 26턴(후공)부터는 바꾸기 의무 없음
assert(not g2:convNeeded() and g2:canConfirm() == false)

-- ===== 창고전 =====
local w = mk("warehouse"); fill(w)
assert(w:warehouseOpen() and w.energy.red == 0)
w:grantEnergy(); assert(w.energy.red == 1 and w.etick.red == 1)
assert(w:maxRots() == 1)
local ok = w:toggleTool("broom"); assert(ok and w.tools.broom)           -- 빗자루(1) 켜짐
assert(not w:toggleTool("fork"))                                          -- 기력 모자람
w:toggleTool("broom"); assert(not w.tools.broom)
-- 기력 3일 때: 쇠스랑(2)+빗자루(1) 동시, 호미(3)는 불가
w.energy.red = 3
assert(w:toggleTool("fork") and w:toggleTool("broom") and not w:toggleTool("hoe"))
assert(w:toolsCost() == 3)
-- 빗자루: 상대 말 쓸기 (판이 가득 찬 상태)
local opp
for c = 1, 24 do if w.owners[c] == "blue" then opp = c; break end end
w:togglePending(opp)
assert(w.pendingCell == opp and w.pendingBroom)
assert(w:canConfirm())
w:resetPreview(); assert(w.pendingCell == nil)
w:toggleTool("fork"); w:toggleTool("broom")
-- 호미: 두 원판
w.energy.red = 3
assert(w:toggleTool("hoe") and w:maxRots() == 2)
w:selectDisc(1); w:stepRotation(1); w:selectDisc(4); w:stepRotation(1)
assert(w:rotCount() == 2 and w:canConfirm())
assert(w:confirmTurn())
assert(w.energy.red == 0, "호미 3 소모: " .. tostring(w.energy.red))
local tt = w:getTurns()[1]
assert(tt.tools and tt.tools.hoe and tt.disc2 == 4)
assert(not w.tools.hoe)
-- 후공 첫 턴(26턴) 충전
assert(w.energy.blue == 1 and w.etick.blue == 1)
-- 쇠스랑: 잠금 무시
local lkw = w:getLockedDiscs("blue"); assert(lkw[1] and lkw[4])
w.energy.blue = 3; w:toggleTool("fork")
assert(next(w:getLockedDiscs("blue")) == nil)
w:rollbackTurn(false)
-- 분기 이어하기 때 기력 다시 계산
local sw = mk("warehouse"); sw.rec.game.flowers = { red = "a", blue = "b" }
print("rules_new ok")
''')
