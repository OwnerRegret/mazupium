# 새 규칙 엔진 + 인공지능을 실제 Game API 로 끝까지 두어 봄 (합법성/종료 시험)
import sys, time
from harness import L, run_lua
N = int(sys.argv[1]) if len(sys.argv) > 1 else 4
LEVEL = sys.argv[2] if len(sys.argv) > 2 else "decent"
run_lua(r'''
love.system = { getClipboardText = function() return "" end }
local Game = require("src.game")
local AIV = require("src.aivariants")
AI.elfBudget = 0.05; AI.proBudget = 0.03
local function spec(g, side, level)
    local b = {}
    for c = 1, #g.geo.cells do
        local v = g.owners[c]
        b[c] = (v == "red") and 1 or ((v == "blue") and 2 or ((v == "swept_red") and 3 or ((v == "swept_blue") and 4 or 0)))
    end
    return { rule = g:ruleId(), p = (side == "red") and 1 or 2, turn = g.turnCount, b = b, level = level,
             first = (g:firstOf() == "red") and 1 or 2,
             locks = { [1] = g:protectedDiscs("red"), [2] = g:protectedDiscs("blue") },
             energy = { [1] = g.energy.red, [2] = g.energy.blue }, tick = { [1] = g.etick.red, [2] = g.etick.blue } }
end
local function runco(co) local ok, v; repeat ok, v = coroutine.resume(co); assert(ok, v) until coroutine.status(co) == "dead"; return v end
function playOne(rule, level, seed, first)
    math.randomseed(seed)
    local g = Game.new(geo)
    g.flowers = { red = { id = "a", name = "a", color = {1,1,1} }, blue = { id = "b", name = "b", color = {1,1,1} } }
    g.rule = rule; g.firstPlayer = first or "red"; g.sandbox = true
    g.rec = { game = { rule = rule }, branch = { turns = {} } }
    g:resetBoard(); g.introT = 1; g.state = "idle"
    local used = { fork = 0, hoe = 0, broom = 0 }
    local guard = 0
    while g.state ~= "gameover" and guard < 80 do
        guard = guard + 1
        g.whAnim = nil
        local side = g.currentPlayer
        local mine = g:getCompleteDiscs(side)
        if #mine > 0 then g:bloom(side, mine[1]); break end
        if g.turnCount < 24 or rule == "two" then
            local mv = runco(AI.think(geo, g.owners, side, g:getBlockedDisc("red"), g:getBlockedDisc("blue"), level, "two", { turn = g.turnCount }))
            assert(mv, "수 없음")
            if mv.cell then g:togglePending(mv.cell) end
            if mv.disc then assert(g:selectDisc(mv.disc)); g:stepRotation(mv.steps) end
        else
            local plan = runco(AIV.think(geo, spec(g, side, level)))
            assert(plan, "계획 없음 turn " .. g.turnCount)
            for _, n in ipairs({ "fork", "hoe", "broom" }) do if plan.tools[n] then assert(g:toggleTool(n), "도구 " .. n); used[n] = used[n] + 1 end end
            if plan.conv then g:togglePending(plan.conv); assert(g.convCell == plan.conv, "conv") end
            if plan.cell then g:togglePending(plan.cell); assert(g.pendingCell == plan.cell, "cell") end
            for _, r in ipairs(plan.rots) do assert(g:selectDisc(r.disc), "disc lock " .. r.disc .. " turn " .. g.turnCount); g.previewSteps = r.steps end
        end
        local lst = g:getCompleteDiscsIn(g:getPreviewOwners(), side)
        if #lst > 0 then g:bloom(side, lst[1]); break end
        assert(g:confirmTurn(), "확정 실패 turn " .. (g.turnCount) .. " rule " .. rule)
    end
    local res = g.winner and (g.winner == "red" and 1 or 2) or 0
    return res, g.turnCount, used.fork, used.hoe, used.broom
end
''')
for rule in ["conv", "convlite", "warehouse"]:
    t0 = time.time(); w = {0: 0, 1: 0, 2: 0}; turns = []; u = [0, 0, 0]
    for i in range(N):
        r = L.eval("playOne")(rule, LEVEL, 100 + i, "red")
        res, tc, f, h, b = r
        w[res] += 1; turns.append(tc); u[0] += f; u[1] += h; u[2] += b
    print(rule, "선공", w[1], "후공", w[2], "무", w[0], "평균턴", sum(turns) / len(turns), "도구", u, "%.1fs" % (time.time() - t0))
