-- src/aivariants.lua
-- ============================================================================
-- 이식전·이식전 라이트·창고전의 인공지능 (24턴부터).  1~23턴은 src/ai.lua 의 AI.think 가 둠.
--   시뮬레이터(tools/convsim.lua, tools/toolsim.lua)의 정책을 그대로 옮김:
--   내 수 → 상대 응수(상위 몇 개) → 내 수 를 읽어, 상대가 바로 이기는 수는 피하고 내가 이기는 수는 바로 둠.
--   레벨: novice/apprentice = 1수(눈앞 점수만, 약간 무작위), decent = 2수, 그 위 = 3수
--   반환: 코루틴 (resume 할 때마다 조금씩 생각, 끝나면 plan 을 돌려줌)
--     plan = { cell=놓을 칸, broom=true 면 그 칸은 상대 말을 쓸어 냄, conv=바꿀 내 말 칸,
--              tools={fork,hoe,broom}, rots={ {disc,steps}, {disc,steps} } }
-- ============================================================================
local AI = require("src.ai")

local V = {}
local I = AI._internal

local function copy(b, n) local o = {}; for i = 1, n do o[i] = b[i] end; return o end

function V.depthOf(level)
    if level == "novice" or level == "apprentice" then return 1 end
    if level == "decent" then return 2 end
    return 3
end

-- spec = { rule, p(1|2), turn, b(칸 배열 0/1/2/3/4), first(선공 1|2), locks={[1]=집합,[2]=집합},
--          energy={[1],[2]}, tick={[1],[2]}, level }
function V.plan(geo, spec)
    local ctx = I.makeCtx(geo)
    local N, ND, slots = ctx.n, ctx.nd, ctx.slots
    local evalB = I.eval
    local rule = spec.rule
    local depth = V.depthOf(spec.level)
    local CAN_YIELD = coroutine.running() ~= nil
    local work = 0
    local function tick()
        work = work + 1
        if CAN_YIELD and work % 400 == 0 then coroutine.yield() end
    end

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
    local function unionSet(a, d1, d2)
        local t = {}
        for d in pairs(a or {}) do t[d] = true end
        if d1 then t[d1] = true end
        if d2 then t[d2] = true end
        return t
    end
    local function plain(b) return copy(b, N) end

    -- ==================================================================
    -- 이식전 / 이식전 라이트
    -- ==================================================================
    local LOCK2 = (rule == "convlite")
    local function lockSet(d1, d2)
        local t = {}
        if d1 then
            if LOCK2 then t[d2 or d1] = true else t[d1] = true; if d2 then t[d2] = true end end
        end
        return t
    end
    -- visit(o, d1, s1, d2, s2, conv) 가 true 면 중단
    local function convActs(b, p, turn, Fown, Fopp, visit)
        if turn <= 24 then
            local lp, lq = next(Fown), next(Fopp)
            for _, mv in ipairs(I.moves(ctx, b, p, lp, lq)) do
                tick()
                local o = copy(b, N)
                if mv.cell then o[mv.cell] = p end
                if mv.disc then rotateDisc(o, mv.disc, mv.steps) end
                if visit(o, mv.disc, mv.steps, nil, nil, nil, mv.cell) then return true end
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
                        tick()
                        local o1 = copy(b0, N); rotateDisc(o1, d1, s1)
                        if visit(o1, d1, s1, nil, nil, conv) then return true end
                        for d2 = 1, ND do
                            if d2 ~= d1 and not F[d2] then
                                for s2 = 1, 5 do
                                    local o2 = copy(o1, N); rotateDisc(o2, d2, s2)
                                    if visit(o2, d1, s1, d2, s2, conv) then return true end
                                end
                            end
                        end
                    end
                end
            end
            return false
        end
        if turn == 25 and p == spec.first then
            for c = 1, N do
                if b[c] == p then
                    local b1 = copy(b, N); b1[c] = 3 - p
                    if rots(b1, c) then return true end
                end
            end
            return false
        end
        return rots(b, nil)
    end

    local function convSearch(b, p, turn, Sl)
        local q = 3 - p
        local K1, K2 = 6, 4
        local cand, winAct, gifts = {}, nil, {}
        convActs(b, p, turn, Sl[p], Sl[q], function(o, d1, s1, d2, s2, conv, cell)
            local a = { o = o, d1 = d1, s1 = s1, d2 = d2, s2 = s2, conv = conv, cell = cell }
            if fullDisc(o, p) then winAct = a; return true end
            if fullDisc(o, q) then gifts[#gifts + 1] = a; return false end
            a.sc = evalB(ctx, o, p) + math.random() * 2
            cand[#cand + 1] = a
            return false
        end)
        if winAct then return winAct end
        if #cand == 0 then return gifts[1] end
        table.sort(cand, function(x, y) return x.sc > y.sc end)
        if depth <= 1 then
            local top = math.min(3, #cand)
            return cand[math.random(top)]
        end
        local best, bestV
        for i = 1, math.min(K1, #cand) do
            local c = cand[i]
            local Fp = lockSet(c.d1, c.d2)
            local lose, reps = false, {}
            convActs(c.o, q, turn + 1, Sl[q], Fp, function(o2, e1, _, e2)
                if fullDisc(o2, q) then lose = true; return true end
                if fullDisc(o2, p) then return false end
                reps[#reps + 1] = { o = o2, d1 = e1, d2 = e2, sc = evalB(ctx, o2, q) }
                return false
            end)
            local v
            if lose then v = -1e9
            elseif #reps == 0 then v = evalB(ctx, c.o, p)
            elseif depth == 2 then
                local worst = math.huge
                for _, r in ipairs(reps) do local e = evalB(ctx, r.o, p); if e < worst then worst = e end end
                v = worst
            else
                table.sort(reps, function(x, y) return x.sc > y.sc end)
                v = math.huge
                for j = 1, math.min(K2, #reps) do
                    local r = reps[j]
                    local Fq = lockSet(r.d1, r.d2)
                    local top = -math.huge
                    convActs(r.o, p, turn + 2, Fp, Fq, function(o3)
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

    -- ==================================================================
    -- 창고전
    -- ==================================================================
    local WH = require("src.rules").WH
    local COST, CAP, EVERY = WH.COST, WH.CAP, WH.EVERY
    local K1, K2, PEN = 8, 4, 10
    local SUBS = {
        { f = false, h = false, b = false, n = 0 }, { f = true, h = false, b = false, n = 1 }, { f = false, h = true, b = false, n = 1 },
        { f = false, h = false, b = true, n = 1 }, { f = true, h = true, b = false, n = 2 }, { f = true, h = false, b = true, n = 2 },
        { f = false, h = true, b = true, n = 2 }, { f = true, h = true, b = true, n = 3 },
    }
    local function subCost(s) return (s.f and COST.fork or 0) + (s.h and COST.hoe or 0) + (s.b and COST.broom or 0) end
    -- 다음 턴 시작에 충전된 뒤의 기력 (e = 지금 가진 기력, tk = 지금까지 센 내 턴 수)
    local function tickE(e, tk, turn)
        if turn < WH.START then return e, tk end
        tk = tk + 1
        if (tk - 1) % EVERY == 0 then e = math.min(CAP, e + 1) end
        return e, tk
    end
    local function broomTargets(b, p, quick)
        local q = 3 - p
        local t = {}
        for c = 1, N do
            if b[c] == q then
                local o = copy(b, N); o[c] = 2 + p
                t[#t + 1] = { c = c, v = evalB(ctx, o, p) }
            end
        end
        table.sort(t, function(x, y) return x.v > y.v end)
        local out = {}
        for i = 1, math.min(quick and 2 or 4, #t) do out[i] = t[i].c end
        return out
    end
    -- visit(o, d1, s1, d2, s2, si, cost, cell, sweep) true 면 중단
    local function whActs(b, p, e, F0, visit, quick)
        local PL = {}
        for c = 1, N do if b[c] == 0 or b[c] == 2 + p then PL[#PL + 1] = c end end
        local anyEmpty = #PL > 0
        for si = 1, #SUBS do
            local S = SUBS[si]
            local cost = subCost(S)
            if cost <= e and not (S.b and anyEmpty) then
                local F = S.f and {} or F0
                local bases = {}
                if S.b then
                    for _, c in ipairs(broomTargets(b, p, quick)) do
                        local b1 = copy(b, N); b1[c] = 2 + p
                        bases[#bases + 1] = { b = b1, cell = c, sweep = true }
                    end
                elseif anyEmpty then
                    for _, c in ipairs(PL) do local b1 = copy(b, N); b1[c] = p; bases[#bases + 1] = { b = b1, cell = c } end
                else
                    bases[1] = { b = b }
                end
                for _, base in ipairs(bases) do
                    local bb = base.b
                    if (S.n == 0 and anyEmpty) or (S.b and not S.h and not S.f) then
                        if visit(bb, nil, nil, nil, nil, si, cost, base.cell, base.sweep) then return true end
                    end
                    for d1 = 1, ND do
                        if not F[d1] and hasPiece(bb, d1) then
                            for s1 = 1, 5 do
                                tick()
                                local o1 = copy(bb, N); rotateDisc(o1, d1, s1)
                                if not S.h then
                                    if visit(o1, d1, s1, nil, nil, si, cost, base.cell, base.sweep) then return true end
                                else
                                    for d2 = 1, ND do
                                        if d2 ~= d1 and not F[d2] and hasPiece(o1, d2) then
                                            for s2 = 1, 5 do
                                                local o2 = copy(o1, N); rotateDisc(o2, d2, s2)
                                                if visit(o2, d1, s1, d2, s2, si, cost, base.cell, base.sweep) then return true end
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

    local function whSearch(b, p, turn)
        local q = 3 - p
        local e, tk = spec.energy[p], spec.tick[p]            -- (게임이 이미 이번 턴 충전을 마침)
        local F0 = unionSet(spec.locks[p]); for d in pairs(spec.locks[q]) do F0[d] = true end
        local cands, win, gifts = {}, nil, {}
        whActs(b, p, e, F0, function(o, d1, s1, d2, s2, si, cost, cell, sweep)
            local a = { o = o, d1 = d1, s1 = s1, d2 = d2, s2 = s2, si = si, cost = cost, cell = cell, sweep = sweep }
            if fullDisc(o, p) then
                if not win or cost < win.cost then win = a end
                return false
            end
            if fullDisc(o, q) then gifts[#gifts + 1] = a; return false end
            local pen = (e < CAP) and PEN * cost or 0
            a.pen = pen
            a.sc = evalB(ctx, o, p) - pen + math.random() * 2
            cands[#cands + 1] = a
            return false
        end)
        if win then return win end
        if #cands == 0 then return gifts[1] end
        table.sort(cands, function(x, y) return x.sc > y.sc end)
        if depth <= 1 then
            local top = math.min(3, #cands)
            return cands[math.random(top)]
        end
        local pick, seenSub = {}, {}
        for i, c in ipairs(cands) do
            if i <= K1 then pick[#pick + 1] = c; seenSub[c.si] = (seenSub[c.si] or 0) + 1
            elseif (seenSub[c.si] or 0) < 1 then pick[#pick + 1] = c; seenSub[c.si] = 1 end
        end
        local best, bestV
        local qe, qtk = tickE(spec.energy[q], spec.tick[q], turn + 1)
        for _, c in ipairs(pick) do
            local Fq = unionSet(spec.locks[q], c.d1, c.d2)
            local lose, worst, reps = false, math.huge, {}
            whActs(c.o, q, qe, Fq, function(o2, d1, s1, d2, s2, si, cost)
                if fullDisc(o2, q) then lose = true; return true end
                if fullDisc(o2, p) then return false end
                if depth >= 3 then
                    local pq = (qe < CAP) and PEN * cost or 0
                    reps[#reps + 1] = { o = o2, d1 = d1, d2 = d2, sc = evalB(ctx, o2, q) - pq }
                else
                    local v = evalB(ctx, o2, p)
                    if v < worst then worst = v end
                end
                return false
            end, true)
            local v
            if lose then v = -1e9
            elseif depth >= 3 and #reps > 0 then
                table.sort(reps, function(x, y) return x.sc > y.sc end)
                v = math.huge
                local pe = tickE(e - c.cost, tk, turn + 2)
                for j = 1, math.min(K2, #reps) do
                    local r = reps[j]
                    local F3 = unionSet(unionSet({}, c.d1, c.d2), r.d1, r.d2)
                    local top = -math.huge
                    whActs(r.o, p, pe, F3, function(o3, _, _, _, _, _, cost)
                        if fullDisc(o3, p) then top = 1e9; return true end
                        if fullDisc(o3, q) then return false end
                        local pp = (pe < CAP) and PEN * cost * 0.5 or 0
                        local ev = evalB(ctx, o3, p) - pp
                        if ev > top then top = ev end
                        return false
                    end, true)
                    if top == -math.huge then top = evalB(ctx, r.o, p) end
                    if top < v then v = top end
                end
            elseif worst == math.huge then v = evalB(ctx, c.o, p)
            else v = worst end
            v = v - c.pen + c.sc * 0.001
            if not bestV or v > bestV then best, bestV = c, v end
        end
        return best or cands[1]
    end

    -- ==================================================================
    local b = plain(spec.b)
    local p, turn = spec.p, spec.turn
    local a
    if rule == "warehouse" then
        if turn >= WH.START then a = whSearch(b, p, turn)
        else a = convSearch(b, p, turn, spec.locks) end            -- 24턴: 전통과 같은 (말 놓기 + 한 번 돌리기)
    else
        a = convSearch(b, p, turn, spec.locks)
    end
    if not a then return nil end
    local plan = { cell = a.cell, conv = a.conv, rots = {}, tools = { fork = false, hoe = false, broom = false } }
    if a.d1 then plan.rots[1] = { disc = a.d1, steps = a.s1 } end
    if a.d2 then plan.rots[2] = { disc = a.d2, steps = a.s2 } end
    if a.si then
        local S = SUBS[a.si]
        plan.tools = { fork = S.f, hoe = S.h, broom = S.b }
        plan.broom = a.sweep or nil
    end
    return plan
end

-- 코루틴으로 감쌈 (AI.think 와 같은 모양: resume 하다가 dead 가 되면 마지막 resume 의 값이 plan)
function V.think(geo, spec)
    return coroutine.create(function() return V.plan(geo, spec) or false end)
end

return V
