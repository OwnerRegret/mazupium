-- tools/broomsim.lua — 빗자루전(과 비교용 전통) 규칙으로 AI 끼리 한 판 (화면 없이, lupa 에서 사용)
--   spec = { a, b = 레벨(선공 빨강, 후공 파랑), seed, open = 무작위 시작 수, rule = "broom" | "two" }
--   규칙은 src/game.lua 와 같음: 빗자루는 선공 25턴·후공 26턴부터 5턴마다(각자 1개까지), 50턴 안에 꽃이 안 피면 무승부.
--   빗자루로 상대 말을 쓸면 그 칸은 그 사람만 다음 턴부터 놓을 수 있는 빈칸(3/4)이 되어 원판과 함께 돌아감.
local Json     = require("src.json")
local Geometry = require("src.geometry")
local AI       = require("src.ai")

local SP = {}
local geo = Geometry.new()
local I   = AI._internal
local ctx = I.makeCtx(geo)

local function owners(b)
    local o = {}
    for c = 1, ctx.n do
        o[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or (b[c] == 3 and "swept_red") or (b[c] == 4 and "swept_blue") or nil
    end
    return o
end
local function runCo(co)
    local ok, v
    repeat ok, v = coroutine.resume(co); assert(ok, v) until coroutine.status(co) == "dead"
    return v
end
local function countOf(b, v) local k = 0; for c = 1, ctx.n do if b[c] == v then k = k + 1 end end; return k end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    AI.elfBudget = spec.elfBudget or 0.3
    AI.proBudget = spec.proBudget or 0.1
    local broomOn = (spec.rule or "broom") == "broom"
    local b = {}
    for c = 1, ctx.n do b[c] = 0 end
    local last, brooms = {}, { [1] = 0, [2] = 0 }
    local uses, grants, winner, ending, fullTurn, lastBroomTurn = {}, {}, 0, "draw50", nil, nil
    local n, finalBroom = 0, false
    local S0, EVERY = spec.start or 25, spec.every or 5
    local firstStart = { [1] = S0, [2] = S0 + 1 }
    local threats, threatFirst, brokenThreat = 0, nil, 0
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        if broomOn then
            for q = 1, 2 do
                local st = firstStart[q]
                if turn >= st and (turn - st) % EVERY == 0 and brooms[q] < 1 then
                    brooms[q] = 1; grants[#grants + 1] = { t = turn, p = q }
                end
            end
        end
        local mv
        if turn <= (spec.open or 0) then
            local ms = I.moves(ctx, b, p, last[p], last[3 - p])
            mv = ms[math.random(#ms)]
        else
            local extra = { turn = turn, broomRed = brooms[1] > 0, broomBlue = brooms[2] > 0 }
            local lv = (p == 1) and spec.a or spec.b
            extra.style = (p == 1) and spec.sa or spec.sb
            if (spec.eps or 0) > 0 and math.random() < spec.eps then          -- 사람처럼 가끔 실수: 무작위 수
                local ms = I.moves(ctx, b, p, last[p], last[3 - p], brooms[p] > 0)
                mv = ms[math.random(#ms)]
            else
                mv = runCo(AI.think(geo, owners(b), p == 1 and "red" or "blue", last[1], last[2], lv, broomOn and "broom" or "two", extra))
            end
        end
        if not mv then ending = "stuck"; break end
        n = turn
        b = I.apply(ctx, b, mv, p)
        last[p] = mv.disc
        if mv.broom then
            brooms[p] = 0; uses[#uses + 1] = { t = turn, p = p, rot = mv.disc and 1 or 0 }; lastBroomTurn = turn
        end
        if not fullTurn and countOf(b, 0) + countOf(b, 3) + countOf(b, 4) == 0 then fullTurn = turn end
        local res = I.result(ctx, b, p)
        if not res then                                           -- 긴장: 상대가 바로 이길 수 있는 판인가 (판이 찬 뒤 센다)
            local q = 3 - p
            if I.canWinNow(ctx, b, q, last[q], mv.disc, brooms[q] > 0) then
                threats = threats + 1; threatFirst = threatFirst or turn
            end
        end
        if res then
            winner = res; ending = (res == p) and "bloom" or "gift"
            finalBroom = (lastBroomTurn ~= nil and turn - lastBroomTurn <= 2) and true or false
            break
        end
    end
    return Json.encode({ a = spec.a, b = spec.b, rule = spec.rule or "broom", seed = spec.seed, open = spec.open,
        winner = winner, ending = ending, n = n, fullTurn = fullTurn or 0, uses = uses, grants = grants,
        nearBroomWin = finalBroom and 1 or 0, threats = threats, threatFirst = threatFirst or 0, start = S0, every = EVERY, eps = spec.eps or 0,
        sa = spec.sa, sb = spec.sb, red = countOf(b, 1), blue = countOf(b, 2) })
end

return SP
