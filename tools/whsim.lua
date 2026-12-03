-- tools/whsim.lua — "창고 개방" 규칙 시뮬레이터 (화면 없이, lupa 에서 사용)
--   25턴부터 매 자기 턴 시작에 기력 +1 (최대 cap), 도구 한 턴에 하나:
--     fork(쇠스랑)  : 잠긴 원판을 돌릴 수 있게 (mode "own" = 내가 직전에 돌린 원판만, "any" = 상대가 방금 돌린 것도)
--     hoe(호미)     : 서로 다른 원판 두 개를 (차례대로) 돌림 — 같은 원판을 두 번 돌리는 건 한 번 돌리는 것과 같아서 뺌
--     scythe(낫)    : 원판 하나 통째로 비우기. 기력이 cap 일 때만, 쓰면 scyFreeze 턴 동안 기력이 안 참
--     broom(빗자루) : 상대 말 하나를 쓸어 내 쓴 사람만 다음 턴에 놓을 수 있는 칸으로 (+ 원판 돌리기 선택)
--     shovel(삽)    : 원판 하나를 뒤집음(거울 반전, 방향은 6가지 중 하나)
--   판이 가득 찬 24턴부터 AI(decent) 말고 이 파일의 정책(형세 평가 + 상대 즉시 승리 방어 + 2수 읽기)으로 둠.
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
    for c = 1, N do
        o[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or (b[c] == 3 and "swept_red") or (b[c] == 4 and "swept_blue") or nil
    end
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
local function flipDisc(o, d, k)
    local sl, old = slots[d], {}
    for i = 1, 6 do old[i] = o[sl[i]] end
    for i = 1, 6 do o[sl[((k - i) % 6) + 1]] = old[i] end
end
local function hasPiece(o, d, extra)
    local sl = slots[d]
    for i = 1, 6 do local x = sl[i]; if x == extra or o[x] ~= 0 then return true end end
    return false
end

-- ------------------------------------------------------------ 수 만들기
-- act = { cell, broom, rots = { {t="r",d,s} | {t="f",d,k} }, clear = d, tool }
local function applyAct(b, act, p)
    local o = copy(b)
    if act.clear then
        local sl = slots[act.clear]
        for i = 1, 6 do o[sl[i]] = 0 end
    end
    if act.cell then o[act.cell] = act.broom and (2 + p) or p end
    if act.rots then
        for _, r in ipairs(act.rots) do
            if r.t == "r" then rotateDisc(o, r.d, r.s) else flipDisc(o, r.d, r.k) end
        end
    end
    return o
end

local LOCK2 = false   -- true: 두 번 돌렸을 때 두 번째로 돌린 원판만 보호
local function touched(act)
    local t = {}
    if act.rots then
        if LOCK2 then t[act.rots[#act.rots].d] = true
        else for _, r in ipairs(act.rots) do t[r.d] = true end end
    end
    return t
end

-- visit(act) 가 true 를 돌려주면 중단. 반환: 중단됐나
-- st = 그 사람 상태 { e = 이번 턴 기력, last = {집합}, cap }, F = 못 돌리는 원판 집합, cfg = 규칙, oppLast = 상대가 방금 돌린 원판 집합
local function enumerate(b, p, st, cfg, oppLast, active, visit)
    local q = 3 - p
    local F = {}
    for d in pairs(st.last) do F[d] = true end
    for d in pairs(oppLast) do F[d] = true end
    local PL = {}
    for c = 1, N do if b[c] == 0 or b[c] == 2 + p then PL[#PL + 1] = c end end
    local anyEmpty = #PL > 0
    local cost = cfg.cost

    local function singleRots(base, Fx, tool, onlyNew, emitBase)
        -- base 만, 그리고 base + 원판 한 번 돌리기
        if emitBase then
            base.tool = tool
            if visit(base) then return true end
        end
        for d = 1, ND do
            if not Fx[d] and (not onlyNew or onlyNew[d]) and hasPiece(b, d, base.cell) then
                for s = 1, 5 do
                    if visit({ cell = base.cell, broom = base.broom, clear = base.clear, rots = { { t = "r", d = d, s = s } }, tool = tool }) then return true end
                end
            end
        end
        return false
    end

    -- 보통 수
    if anyEmpty then
        for _, c in ipairs(PL) do if singleRots({ cell = c }, F, nil, nil, true) then return true end end
    else
        if singleRots({}, F, nil, nil, false) then return true end
    end
    if not active then return false end

    -- 쇠스랑: 풀리는 원판만
    if cfg.on.fork and st.e >= cost.fork then
        local freed, any = {}, false
        for d in pairs(st.last) do freed[d] = true; any = true end
        if cfg.forkMode == "any" then for d in pairs(oppLast) do freed[d] = true; any = true end end
        if any then
            local F2 = {}
            if cfg.forkMode == "any" then F2 = {}
            else for d in pairs(oppLast) do F2[d] = true end end
            if anyEmpty then
                for _, c in ipairs(PL) do if singleRots({ cell = c }, F2, "fork", freed, false) then return true end end
            else
                if singleRots({}, F2, "fork", freed, false) then return true end
            end
        end
    end

    -- 호미: 서로 다른 원판 둘 (차례대로)
    if cfg.on.hoe and st.e >= cost.hoe then
        local bases = anyEmpty and PL or { false }
        for _, c in ipairs(bases) do
            for d1 = 1, ND do
                if not F[d1] and hasPiece(b, d1, c or nil) then
                    for s1 = 1, 5 do
                        local o1 = copy(b)
                        if c then o1[c] = p end
                        rotateDisc(o1, d1, s1)
                        for d2 = 1, ND do
                            if d2 ~= d1 and not F[d2] and hasPiece(o1, d2, nil) then
                                for s2 = 1, 5 do
                                    if visit({ cell = c or nil, rots = { { t = "r", d = d1, s = s1 }, { t = "r", d = d2, s = s2 } }, tool = "hoe" }) then return true end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 낫: 원판 비우기 (기력이 cap 일 때만)
    if cfg.on.scythe and st.e >= st.cap then
        for d = 1, ND do
            local base = { clear = d, tool = "scythe" }
            if visit(base) then return true end
            if cfg.scyExtra == "rot" then
                for d2 = 1, ND do
                    if d2 ~= d and not F[d2] and hasPiece(b, d2, nil) then
                        for s = 1, 5 do
                            if visit({ clear = d, rots = { { t = "r", d = d2, s = s } }, tool = "scythe" }) then return true end
                        end
                    end
                end
            elseif cfg.scyExtra == "place" then
                for i = 1, 6 do
                    local c = slots[d][i]
                    if visit({ clear = d, cell = c, tool = "scythe" }) then return true end
                end
            end
        end
    end

    -- 빗자루
    if cfg.on.broom and st.e >= cost.broom and (cfg.broomAny or not anyEmpty) then
        for c = 1, N do
            if b[c] == q then
                if singleRots({ cell = c, broom = true }, F, "broom", nil, true) then return true end
            end
        end
    end

    -- 삽: 원판 뒤집기
    if cfg.on.shovel and st.e >= cost.shovel then
        local bases = anyEmpty and PL or { false }
        for _, c in ipairs(bases) do
            for d = 1, ND do
                if (not F[d] or cfg.shovelFree) and hasPiece(b, d, c or nil) then
                    for k = 0, (cfg.shovelDirs or 6) - 1 do
                        if visit({ cell = c or nil, rots = { { t = "f", d = d, k = k } }, tool = "shovel" }) then return true end
                    end
                end
            end
        end
    end
    return false
end

-- 기력 계산: 자기 턴 시작에 한 번
local function startTurn(st, turn, cfg)
    if turn >= cfg.start then
        st.tick = (st.tick or 0) + 1
        if st.freeze > 0 then st.freeze = st.freeze - 1
        elseif (st.tick - 1) % (cfg.every or 1) == 0 then st.e = math.min(st.cap, st.e + 1) end
    end
end
local function spend(st, act, cfg)
    if not act.tool then return end
    if act.tool == "scythe" then
        st.e = st.e - (cfg.scyCost or st.cap)
        if st.e < 0 then st.e = 0 end
        st.freeze = cfg.scyFreeze
    else
        st.e = st.e - cfg.cost[act.tool]
    end
end

-- q 가 (이 판에서 자기 턴에) 바로 이길 수 있나
local function canWinNext(b, q, stNext, cfg, oppLast, active)
    local won = false
    enumerate(b, q, stNext, cfg, oppLast, active, function(act)
        local o = applyAct(b, act, q)
        if fullDisc(o, q) then won = true; return true end
        return false
    end)
    return won
end


-- ------------------------------------------------------------ 파이 규칙을 아는 정책 (마지막 pieW 턴)
--   V(b) = 빨강 형세 - 파랑 형세. 후공(자리 선택권자)은 |V| 가 큰 판을, 선공은 |V| 가 작은 판을 만들려고 함.
local function pieV(b) return I.eval(ctx, b, 1) - I.eval(ctx, b, 2) end
local function movesAct(b, p, lp, lq)
    local out = {}
    for _, mv in ipairs(I.moves(ctx, b, p, lp, lq)) do
        out[#out + 1] = { act = { cell = mv.cell, rots = mv.disc and { { t = "r", d = mv.disc, s = mv.steps } } or nil }, disc = mv.disc }
    end
    return out
end
local PIE_CHOOSER = 2
local function pieMove(b, p, turn, lastRot)
    local q = 3 - p
    local cands = {}
    for _, m in ipairs(movesAct(b, p, lastRot[p], lastRot[q])) do
        local b1 = applyAct(b, m.act, p)
        if fullDisc(b1, p) then return m.act end
        if not fullDisc(b1, q) then
            cands[#cands + 1] = { act = m.act, b = b1, disc = m.disc, own = I.eval(ctx, b1, p) + math.random() * 2 }
        end
    end
    if #cands == 0 then return nil end
    table.sort(cands, function(x, y) return x.own > y.own end)
    local best, bestV
    for i = 1, math.min(10, #cands) do
        local c = cands[i]
        local score
        if turn >= 24 then
            score = math.abs(pieV(c.b))
        else
            local lo, hi = math.huge, 0
            for _, r in ipairs(movesAct(c.b, q, lastRot[q], c.disc)) do
                local b2 = applyAct(c.b, r.act, q)
                if fullDisc(b2, q) then c.lose = true; break end
                local a = math.abs(pieV(b2))
                if a < lo then lo = a end
                if a > hi then hi = a end
            end
            if lo == math.huge then lo, hi = 0, 0 end
            -- 후공(2)은 선공의 응수에서 |V| 가 작아지는 쪽(lo)을 기대, 선공(1)은 후공의 응수에서 |V| 가 커지는 쪽(hi)을 피함
            score = (p == PIE_CHOOSER) and lo or hi
        end
        if p ~= PIE_CHOOSER then score = -score end
        score = score + 0.02 * c.own
        if c.lose then score = -1e12 end
        if not bestV or score > bestV then best, bestV = c.act, score end
    end
    return best
end

-- ------------------------------------------------------------ 정책
local function pickAction(b, p, turn, S, cfg, K)
    local q = 3 - p
    local st, stq = S[p], S[q]
    local active = turn >= cfg.start
    -- 후보와 점수 (1수)
    local cands = {}
    enumerate(b, p, st, cfg, S[q].last, active, function(act)
        local o = applyAct(b, act, p)
        local w = fullDisc(o, p)
        local g = fullDisc(o, q)
        if g and not w then return false end              -- 상대에게 꽃을 선물하는 수는 제외
        local sc = I.eval(ctx, o, p)
        local pen = 0
        if act.tool then
            local c = (act.tool == "scythe") and (cfg.scyCost or st.cap) or cfg.cost[act.tool]
            if st.e < st.cap then pen = (cfg.pen or 10) * c end
        end
        local jit = math.random() * 2
        cands[#cands + 1] = { act = act, b = o, win = w ~= nil, sc = sc - pen + jit, pen = pen, jit = jit, tool = act.tool }
        return false
    end)
    if #cands == 0 then return nil end
    -- 이기는 수: 도구 안 쓰는 것, 그다음 싼 것
    local bestWin
    for _, c in ipairs(cands) do
        if c.win then
            local w = c.tool and (cfg.cost[c.tool] or cfg.scyCost or st.cap) or 0
            if not bestWin or w < bestWin.w then bestWin = { c = c, w = w } end
        end
    end
    if bestWin then return bestWin.c.act end
    table.sort(cands, function(x, y) return x.sc > y.sc end)
    -- 읽을 후보: 점수 상위 K + 도구별 상위 몇 개
    local pick, seen, per = {}, {}, {}
    for i, c in ipairs(cands) do
        local key = c.tool or "none"
        if i <= K or ((per[key] or 0) < 2 and key ~= "none") then
            pick[#pick + 1] = c; per[key] = (per[key] or 0) + 1
        end
    end
    -- 상대 입장: 다음 자기 턴 기력과 못 돌리는 원판
    local best, bestV
    for _, c in ipairs(pick) do
        local act = c.act
        local stN = { e = stq.e, freeze = stq.freeze, cap = stq.cap, last = stq.last, tick = stq.tick }
        startTurn(stN, turn + 1, cfg)
        local myT = touched(act)
        local active2 = (turn + 1) >= cfg.start
        -- 내 수 뒤 상대가 바로 이기면 탈락, 아니면 상대 최선(나에게 가장 나쁜) 응수 기준 평가
        local lose, worst = false, math.huge
        enumerate(c.b, q, stN, cfg, myT, active2, function(ra)
            local o = applyAct(c.b, ra, q)
            if fullDisc(o, q) then lose = true; return true end
            if fullDisc(o, p) then return false end    -- 자기 판에 내 꽃이 피게 하는 수는 안 둠
            local v = I.eval(ctx, o, p)
            if v < worst then worst = v end
            return false
        end)
        if not lose then
            local v = ((worst == math.huge) and I.eval(ctx, c.b, p) or worst) - c.pen + c.jit
            if not bestV or v > bestV then best, bestV = act, v end
        end
    end
    if best then return best end
    return cands[1].act        -- 어떤 수로도 진다면 그냥 최선
end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    LOCK2 = spec.lock2 and true or false
    PIE_CHOOSER = spec.pieChooser or 2
    AI.elfBudget = 0.3; AI.proBudget = 0.1
    local cfg = {
        start = spec.start or 25, every = spec.every or 1,
        on = spec.on or { fork = true, hoe = true, scythe = true, broom = true, shovel = true },
        cost = spec.cost or { fork = 1, hoe = 1, scythe = 1, broom = 1, shovel = 1 },
        forkMode = spec.forkMode or "any", scyFreeze = spec.scyFreeze or 2, scyCost = spec.scyCost, scyExtra = spec.scyExtra or "none",
        broomAny = spec.broomAny, shovelDirs = spec.shovelDirs or 6, shovelFree = spec.shovelFree, pen = spec.pen or 10,
    }
    local cap = spec.cap or 3
    local S = {
        [1] = { e = spec.e0p1 or spec.e0 or 0, freeze = 0, cap = cap, last = {} },
        [2] = { e = spec.e0p2 or spec.e0 or 0, freeze = 0, cap = cap, last = {} },
    }
    local K = spec.K or 8
    local b = {}
    for c = 1, N do b[c] = 0 end
    local winner, ending, n, fullTurn = 0, "draw50", 0, nil
    local uses = { fork = 0, hoe = 0, scythe = 0, broom = 0, shovel = 0 }
    local winTool, lastTool = nil, nil
    local swapped = false
    local lastRotSingle = { [1] = nil, [2] = nil }
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local q = 3 - p
        if spec.pie and turn == 25 then
            -- 파이 규칙: 판이 가득 찬 뒤 후공이 '빨강으로 25턴을 먼저 둘지 / 파랑으로 받을지' 고름 (자리 교환)
            local a1 = pickAction(b, 1, 25, S, cfg, K)
            if a1 then
                local b1 = applyAct(b, a1, 1)
                local v = fullDisc(b1, 1) and 1e9 or (I.eval(ctx, b1, 1) - I.eval(ctx, b1, 2))
                if PIE_CHOOSER == 1 then swapped = v <= 0 else swapped = v > 0 end
            end
        end
        startTurn(S[p], turn, cfg)
        local act
        if spec.pieAware and turn >= 25 - (spec.pieW or 6) and turn <= 24 then
            act = pieMove(b, p, turn, lastRotSingle)
        elseif turn < 24 then
            if turn <= (spec.open or 0) then
                local ms = I.moves(ctx, b, p, lastRotSingle[p], lastRotSingle[q])
                local mv = ms[math.random(#ms)]
                if mv then act = { cell = mv.cell, rots = mv.disc and { { t = "r", d = mv.disc, s = mv.steps } } or nil } end
            else
                local lv = (p == 1) and spec.a or spec.b
                local mv = runCo(AI.think(geo, owners(b), p == 1 and "red" or "blue", lastRotSingle[1], lastRotSingle[2], lv, "two", { turn = turn }))
                if mv then act = { cell = mv.cell, rots = mv.disc and { { t = "r", d = mv.disc, s = mv.steps } } or nil } end
            end
        else
            act = pickAction(b, p, turn, S, cfg, K)
        end
        if not act then ending = "stuck"; break end
        n = turn
        b = applyAct(b, act, p)
        spend(S[p], act, cfg)
        if act.tool then uses[act.tool] = uses[act.tool] + 1; lastTool = act.tool end
        S[p].last = touched(act)
        local single
        for d in pairs(S[p].last) do single = d end
        lastRotSingle[p] = single
        if not fullTurn then
            local empty = 0
            for c = 1, N do if b[c] == 0 or b[c] == 3 or b[c] == 4 then empty = empty + 1 end end
            if empty == 0 then fullTurn = turn end
        end
        local wp, wq = fullDisc(b, p), fullDisc(b, q)
        if wp or wq then
            winner = wp and p or q
            ending = wp and "bloom" or "gift"
            winTool = act.tool
            break
        end
    end
    return Json.encode({ a = spec.a, b = spec.b, seed = spec.seed, winner = winner, ending = ending, n = n, fullTurn = fullTurn or 0,
        uses = uses, winTool = winTool, tag = spec.tag, pie = spec.pie and 1 or 0, swapped = swapped and 1 or 0,
        seatWinner = (winner == 0) and 0 or (((winner == 1) ~= swapped) and 1 or 2) })
end

function SP.playJson(str)
    return SP.playGame(Json.decode(str))
end

return SP
