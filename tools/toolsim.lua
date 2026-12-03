-- tools/toolsim.lua — "창고전(도구 세 개)" 시뮬레이터 (화면 없이, lupa 에서 사용)
--   1~23턴: 전통 규칙(AI.think). 24턴부터 이 파일의 정책(2수 또는 3수 읽기, spec.depth).
--   25턴부터 매 자기 턴 시작에 기력 충전(every=1 매 턴, every=2 이면 내 첫 턴부터 2턴마다 +1), 최대 cap, 시작 0.
--   도구(한 턴에 simult=true 면 셋 다 각각 최대 한 번까지 조합, false 면 하나만):
--     fork(쇠스랑): 이번 턴 모든 잠금을 무시하고 돌림
--     hoe(호미): 서로 다른 원판 두 개를 돌림 (안 쓰면 한 개)
--     broom(빗자루): 판에 내가 놓을 빈칸이 없을 때만. 상대 말 하나를 쓸어 그 칸을 '내가 다음 턴에 놓을 수 있는 칸'으로 만듦
--   보호: 돌린 원판은 전부(두 개면 두 개 다) 상대도 나도 다음 턴에 못 돌림.  판정: 꽃이 먼저 핀 쪽(내 수로 상대 꽃이 피면 상대 승)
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
    for c = 1, N do o[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or (b[c] == 3 and "swept_red") or (b[c] == 4 and "swept_blue") or nil end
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
local function hasPiece(o, d)
    local sl = slots[d]
    for i = 1, 6 do if o[sl[i]] ~= 0 then return true end end
    return false
end
local evalB = I.eval

local CFG = { every = 1, cap = 3, cost = { fork = 2, hoe = 2, broom = 1 }, simult = true, depth = 2, K1 = 8, K2 = 4, pen = 10, start = 25 }

local SUBS = {
    { f = false, h = false, b = false, n = 0 }, { f = true, h = false, b = false, n = 1 }, { f = false, h = true, b = false, n = 1 },
    { f = false, h = false, b = true, n = 1 }, { f = true, h = true, b = false, n = 2 }, { f = true, h = false, b = true, n = 2 },
    { f = false, h = true, b = true, n = 2 }, { f = true, h = true, b = true, n = 3 },
}
local function subCost(s)
    return (s.f and CFG.cost.fork or 0) + (s.h and CFG.cost.hoe or 0) + (s.b and CFG.cost.broom or 0)
end

-- 이번 턴 기력 (turn 번째 턴의 시작에 충전된 뒤)
local function tickE(st, turn)
    if turn < CFG.start then return st.e, st.tick end
    local tk = st.tick + 1
    local e = st.e
    if (tk - 1) % CFG.every == 0 then e = math.min(CFG.cap, e + 1) end
    return e, tk
end

local function broomTargets(b, p, quick)
    local q = 3 - p
    local t = {}
    for c = 1, N do
        if b[c] == q then
            local o = copy(b); o[c] = 2 + p
            t[#t + 1] = { c = c, v = evalB(ctx, o, p) }
        end
    end
    table.sort(t, function(x, y) return x.v > y.v end)
    local out = {}
    for i = 1, math.min(quick and 2 or 4, #t) do out[i] = t[i].c end
    return out
end

-- 한 턴에 가능한 수. visit(o, d1, d2, si, cost) 가 true 를 돌려주면 중단.
local function genActs(b, p, e, F0, visit, quick)
    local PL = {}
    for c = 1, N do if b[c] == 0 or b[c] == 2 + p then PL[#PL + 1] = c end end
    local anyEmpty = #PL > 0
    for si = 1, #SUBS do
        local S = SUBS[si]
        local cost = subCost(S)
        if cost <= e and (CFG.simult or S.n <= 1) and not (S.b and anyEmpty) then
            local F = S.f and {} or F0
            local bases = {}
            if S.b then
                for _, c in ipairs(broomTargets(b, p, quick)) do
                    local b1 = copy(b); b1[c] = 2 + p
                    bases[#bases + 1] = b1
                end
            elseif anyEmpty then
                for _, c in ipairs(PL) do local b1 = copy(b); b1[c] = p; bases[#bases + 1] = b1 end
            else
                bases[1] = b
            end
            for _, bb in ipairs(bases) do
                -- 말만 놓기 / 빗자루만 (돌리지 않음)
                if (S.n == 0 and anyEmpty) or (S.b and not S.h and not S.f) then
                    if visit(bb, nil, nil, si, cost) then return true end
                end
                for d1 = 1, ND do
                    if not F[d1] and hasPiece(bb, d1) then
                        for s1 = 1, 5 do
                            local o1 = copy(bb); rotateDisc(o1, d1, s1)
                            if not S.h then
                                if visit(o1, d1, nil, si, cost) then return true end
                            else
                                for d2 = 1, ND do
                                    if d2 ~= d1 and not F[d2] and hasPiece(o1, d2) then
                                        for s2 = 1, 5 do
                                            local o2 = copy(o1); rotateDisc(o2, d2, s2)
                                            if visit(o2, d1, d2, si, cost) then return true end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function unionSet(a, d1, d2)
    local t = {}
    for d in pairs(a) do t[d] = true end
    if d1 then t[d1] = true end
    if d2 then t[d2] = true end
    return t
end

-- 정책. S[p] = { e, tick, last = {원판 집합} }. 반환: 고른 수 { o, d1, d2, si, cost }
local function search(b, p, turn, S)
    local q = 3 - p
    local e, tk = tickE(S[p], turn)
    local F0 = unionSet(S[p].last); for d in pairs(S[q].last) do F0[d] = true end
    local cands, win = {}, nil
    genActs(b, p, e, F0, function(o, d1, d2, si, cost)
        if fullDisc(o, p) then
            if not win or cost < win.cost then win = { o = o, d1 = d1, d2 = d2, si = si, cost = cost, e = e, tk = tk } end
            return false
        end
        if fullDisc(o, q) then return false end
        local pen = (e < CFG.cap) and CFG.pen * cost or 0
        cands[#cands + 1] = { o = o, d1 = d1, d2 = d2, si = si, cost = cost, sc = evalB(ctx, o, p) - pen + math.random() * 2, pen = pen }
        return false
    end)
    if win then return win, e, tk end
    if #cands == 0 then return nil end
    table.sort(cands, function(x, y) return x.sc > y.sc end)
    local pick, seenSub = {}, {}
    for i, c in ipairs(cands) do
        if i <= CFG.K1 then pick[#pick + 1] = c; seenSub[c.si] = (seenSub[c.si] or 0) + 1
        elseif (seenSub[c.si] or 0) < 1 then pick[#pick + 1] = c; seenSub[c.si] = 1 end
    end
    local best, bestV
    local qe, qtk = tickE(S[q], turn + 1)
    for _, c in ipairs(pick) do
        local Fq = unionSet(S[q].last, c.d1, c.d2)
        local lose, worst, reps = false, math.huge, {}
        genActs(c.o, q, qe, Fq, function(o2, d1, d2, si, cost)
            if fullDisc(o2, q) then lose = true; return true end
            if fullDisc(o2, p) then return false end
            if CFG.depth >= 3 then
                local pq = (qe < CFG.cap) and CFG.pen * cost or 0
                reps[#reps + 1] = { o = o2, d1 = d1, d2 = d2, sc = evalB(ctx, o2, q) - pq }
            else
                local v = evalB(ctx, o2, p)
                if v < worst then worst = v end
            end
            return false
        end, true)
        local v
        if lose then v = -1e9
        elseif CFG.depth >= 3 and #reps > 0 then
            table.sort(reps, function(x, y) return x.sc > y.sc end)
            v = math.huge
            local pe, ptk = tickE({ e = e - c.cost, tick = tk }, turn + 2)
            for j = 1, math.min(CFG.K2, #reps) do
                local r = reps[j]
                local F3 = unionSet(c.d1 and { [c.d1] = true } or {}, c.d2)
                F3 = unionSet(F3, r.d1, r.d2)
                local top = -math.huge
                genActs(r.o, p, pe, F3, function(o3, d1, d2, si, cost)
                    if fullDisc(o3, p) then top = 1e9; return true end
                    if fullDisc(o3, q) then return false end
                    local pp = (pe < CFG.cap) and CFG.pen * cost * 0.5 or 0
                    local ev = evalB(ctx, o3, p) - pp
                    if ev > top then top = ev end
                    return false
                end, true)
                if top == -math.huge then top = evalB(ctx, r.o, p) end
                if top < v then v = top end
            end
        elseif worst == math.huge then v = evalB(ctx, c.o, p)
        else v = worst end
        v = v - c.pen + (c.sc - 0) * 0.001
        if not bestV or v > bestV then best, bestV = c, v end
    end
    return best or cands[1], e, tk
end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    AI.elfBudget = 0.3; AI.proBudget = 0.1
    CFG = {
        every = spec.every or 1, cap = spec.cap or 3, cost = spec.cost or { fork = 2, hoe = 2, broom = 1 },
        simult = spec.simult ~= false, depth = spec.depth or ((spec.seed or 0) % 2 == 0 and 2 or 3),
        K1 = spec.K1 or 8, K2 = spec.K2 or 4, pen = spec.pen or 10, start = 25,
    }
    local S = { [1] = { e = 0, tick = 0, last = {} }, [2] = { e = 0, tick = 0, last = {} } }
    local b = {}
    for c = 1, N do b[c] = 0 end
    local lastRot = {}
    local winner, ending, n = 0, "draw50", 0
    local uses, winSub = { fork = 0, hoe = 0, broom = 0 }, nil
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local q = 3 - p
        local o, d1, d2, si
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
            S[p].last = d1 and { [d1] = true } or {}
        else
            if turn == 24 then
                S[1].last = lastRot[1] and { [lastRot[1]] = true } or {}
                S[2].last = lastRot[2] and { [lastRot[2]] = true } or {}
            end
            local r, e, tk = search(b, p, turn, S)
            if not r then ending = "stuck"; break end
            o, d1, d2, si = r.o, r.d1, r.d2, r.si
            S[p].e = (e or 0) - (r.cost or 0)
            S[p].tick = tk or S[p].tick
            S[p].last = unionSet({}, d1, d2)
            local sb = SUBS[si]
            if sb.f then uses.fork = uses.fork + 1 end
            if sb.h then uses.hoe = uses.hoe + 1 end
            if sb.b then uses.broom = uses.broom + 1 end
        end
        n = turn
        b = o
        local wp, wq = fullDisc(b, p), fullDisc(b, q)
        if wp or wq then
            winner = wp and p or q
            ending = wp and "bloom" or "gift"
            if si and wp then
                local sb = SUBS[si]
                winSub = (sb.f and "쇠" or "") .. (sb.h and "호" or "") .. (sb.b and "빗" or "")
                if winSub == "" then winSub = "-" end
            end
            break
        end
    end
    return Json.encode({ a = spec.a, b = spec.b, seed = spec.seed, winner = winner, ending = ending, n = n, depth = CFG.depth,
        uses = uses, winSub = winSub, tag = spec.tag })
end

function SP.playJson(str) return SP.playGame(Json.decode(str)) end

return SP
