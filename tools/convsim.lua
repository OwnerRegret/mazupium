-- tools/convsim.lua — "25턴 변환" 규칙 시뮬레이터 (화면 없이, lupa 에서 사용)
--   24턴까지: 기본 규칙(말 놓기 + 원판 한 번 돌리기 선택). 판이 24턴에 가득 참.
--   25턴부터(판이 가득 찬 뒤): 매 턴 서로 다른 원판 한 개 또는 두 개를 돌림(말은 더 못 놓음).
--   25턴에 선공은 먼저 자기 말 하나를 후공의 말로 바꾸고(의무, 어느 말이든, 상대 꽃이 완성돼도 금지 안 함) 이어서 돌림.
--   보호: lock2 = 두 번째로 돌린 원판만 / 아니면 돌린 원판 전부를 (나도 상대도) 다음 한 턴씩 못 돌림.
--   정책(양쪽 동일): 24턴부터 3수 읽기 = 내 수 → 상대 응수 → 내 수. 상위 K1 수만 깊이 읽고 상대 응수는 상위 K2 만 봄.
--     상대가 즉시 이기는 수는 전부 검사해 피하고, 내가 이기는 수는 바로 둠.
local Json     = require("src.json")
local Geometry = require("src.geometry")
local AI       = require("src.ai")

local SP = {}
local geo = Geometry.new()
local I   = AI._internal
local ctx = I.makeCtx(geo)
local N, ND = ctx.n, ctx.nd
local slots = ctx.slots

local function owners(b)
    local o = {}
    for c = 1, N do o[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or nil end
    return o
end
local function runCo(co)
    local ok, v
    repeat ok, v = coroutine.resume(co); assert(ok, v) until coroutine.status(co) == "dead"
    return v
end
local function copy(b) local o = {}; for i = 1, N do o[i] = b[i] end; return o end
local function fullDisc(b, p)
    for d = 1, ND do
        local sl = slots[d]
        if b[sl[1]] == p and b[sl[2]] == p and b[sl[3]] == p and b[sl[4]] == p and b[sl[5]] == p and b[sl[6]] == p then return d end
    end
    return nil
end
local function rotateDisc(o, d, s)
    local sl, old = slots[d], {}
    for i = 1, 6 do old[i] = o[sl[i]] end
    for i = 1, 6 do o[sl[((i - 1 + s) % 6) + 1]] = old[i] end
end
local evalB = I.eval

local LOCK2, CONV = false, true
local K1, K2 = 6, 4
local DBL_FROM = 25   -- 이 턴부터 원판 두 개 돌리기 허용 (그 전에는 한 개만)

local function lockSet(d1, d2)
    local t = {}
    if d1 then
        if LOCK2 then t[d2 or d1] = true else t[d1] = true; if d2 then t[d2] = true end end
    end
    return t
end

-- 한 턴에 가능한 수 훑기. visit(o, d1, d2, cell) 가 true 를 돌려주면 중단.
--   turn <= 24: 말 놓기 + (원판 한 번 돌리기)  (cell = 놓은 칸)
--   turn >= 25: (25턴 선공이면 먼저 자기 말 하나를 상대 말로 변환) + 원판 한 개 또는 두 개 돌리기
local function acts(b, p, turn, Fown, Fopp, visit)
    if turn <= 24 then
        local lp, lq = next(Fown), next(Fopp)
        for _, mv in ipairs(I.moves(ctx, b, p, lp, lq)) do
            local o = copy(b)
            if mv.cell then o[mv.cell] = p end
            if mv.disc then rotateDisc(o, mv.disc, mv.steps) end
            if visit(o, mv.disc, nil, mv.cell) then return true end
        end
        return false
    end
    local F = {}
    for d in pairs(Fown) do F[d] = true end
    for d in pairs(Fopp) do F[d] = true end
    local function rots(b0, conv)
        for d1 = 1, ND do
            if not F[d1] then
                for s1 = 1, 5 do
                    local o1 = copy(b0); rotateDisc(o1, d1, s1)
                    if visit(o1, d1, nil, conv) then return true end
                    for d2 = 1, ND do
                        if turn >= DBL_FROM and d2 ~= d1 and not F[d2] then
                            for s2 = 1, 5 do
                                local o2 = copy(o1); rotateDisc(o2, d2, s2)
                                if visit(o2, d1, d2, conv) then return true end
                            end
                        end
                    end
                end
            end
        end
        return false
    end
    if turn == 25 and CONV and p == 1 then
        for c = 1, N do
            if b[c] == 1 then
                local b1 = copy(b); b1[c] = 2
                if rots(b1, c) then return true end
            end
        end
        return false
    end
    return rots(b, nil)
end

-- 3수 읽기. Sl[p] = p 가 직전에 돌린 원판 집합. 반환: 고른 수 { o, d1, d2, cell }
local function search(b, p, turn, Sl)
    local q = 3 - p
    local cand, winAct = {}, nil
    acts(b, p, turn, Sl[p], Sl[q], function(o, d1, d2, ex)
        if fullDisc(o, p) then winAct = { o = o, d1 = d1, d2 = d2, ex = ex }; return true end
        if fullDisc(o, q) then return false end
        cand[#cand + 1] = { o = o, d1 = d1, d2 = d2, ex = ex, sc = evalB(ctx, o, p) + math.random() * 2 }
        return false
    end)
    if winAct then return winAct end
    if #cand == 0 then return nil end
    table.sort(cand, function(x, y) return x.sc > y.sc end)
    local best, bestV
    for i = 1, math.min(K1, #cand) do
        local c = cand[i]
        local Fp = lockSet(c.d1, c.d2)
        local lose, reps = false, {}
        acts(c.o, q, turn + 1, Sl[q], Fp, function(o2, e1, e2, ex2)
            if fullDisc(o2, q) then lose = true; return true end
            if fullDisc(o2, p) then return false end
            reps[#reps + 1] = { o = o2, d1 = e1, d2 = e2, sc = evalB(ctx, o2, q) }
            return false
        end)
        local v
        if lose then v = -1e9
        elseif #reps == 0 then v = evalB(ctx, c.o, p)
        else
            table.sort(reps, function(x, y) return x.sc > y.sc end)
            v = math.huge
            for j = 1, math.min(K2, #reps) do
                local r = reps[j]
                local Fq = lockSet(r.d1, r.d2)
                local top = -math.huge
                acts(r.o, p, turn + 2, Fp, Fq, function(o3, f1, f2)
                    if fullDisc(o3, p) then top = 1e9; return true end
                    if fullDisc(o3, q) then return false end
                    local e = evalB(ctx, o3, p)
                    if e > top then top = e end
                    return false
                end)
                if top == -math.huge then top = evalB(ctx, r.o, p) end
                if top < v then v = top end
            end
        end
        v = v + c.sc * 0.001
        if not bestV or v > bestV then best, bestV = c, v end
    end
    return best
end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    AI.elfBudget = 0.3; AI.proBudget = 0.1
    LOCK2 = spec.lock2 and true or false
    CONV = spec.conv ~= false
    K1, K2 = spec.K1 or 6, spec.K2 or 4
    DBL_FROM = spec.dblFrom or 25
    local b = {}
    for c = 1, N do b[c] = 0 end
    local lastRot = {}
    local Sl = { [1] = {}, [2] = {} }
    local winner, ending, n, fullTurn = 0, "draw50", 0, nil
    local dbl, ndec = { 0, 0 }, { 0, 0 }
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local q = 3 - p
        local o, d1, d2
        if turn < 24 then
            local mv
            if turn <= (spec.open or 0) then
                local ms = I.moves(ctx, b, p, lastRot[p], lastRot[q])
                mv = ms[math.random(#ms)]
            else
                local lv = (p == 1) and spec.a or spec.b
                mv = runCo(AI.think(geo, owners(b), p == 1 and "red" or "blue", lastRot[1], lastRot[2], lv, "two", { turn = turn }))
            end
            if not mv then ending = "stuck"; break end
            o = copy(b)
            if mv.cell then o[mv.cell] = p end
            if mv.disc then rotateDisc(o, mv.disc, mv.steps) end
            d1 = mv.disc
            lastRot[p] = mv.disc
            Sl[p] = d1 and { [d1] = true } or {}
        else
            if turn == 24 then
                Sl[1] = lastRot[1] and { [lastRot[1]] = true } or {}
                Sl[2] = lastRot[2] and { [lastRot[2]] = true } or {}
            end
            local r = search(b, p, turn, Sl)
            if not r then ending = "stuck"; break end
            o, d1, d2 = r.o, r.d1, r.d2
            Sl[p] = lockSet(d1, d2)
            if turn >= 25 then
                ndec[p] = ndec[p] + 1
                if d2 then dbl[p] = dbl[p] + 1 end
            end
        end
        n = turn
        b = o
        if not fullTurn then
            local e = 0
            for c = 1, N do if b[c] == 0 then e = e + 1 end end
            if e == 0 then fullTurn = turn end
        end
        local wp, wq = fullDisc(b, p), fullDisc(b, q)
        if wp or wq then
            winner = wp and p or q
            ending = wp and "bloom" or "gift"
            break
        end
    end
    return Json.encode({ a = spec.a, b = spec.b, seed = spec.seed, winner = winner, ending = ending, n = n, fullTurn = fullTurn or 0,
        dbl1 = dbl[1], dbl2 = dbl[2], dec1 = ndec[1], dec2 = ndec[2], tag = spec.tag })
end

function SP.playJson(str) return SP.playGame(Json.decode(str)) end

return SP
