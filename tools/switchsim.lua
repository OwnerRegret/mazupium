-- tools/switchsim.lua — "스위치전" 시뮬레이터 (화면 없이, lupa 에서 사용)
--   전통 규칙(말 놓기 + 원판 한 번 돌리기 선택, 24턴에 판이 가득 차면 돌리기만, 직전 원판 잠금) 그대로.
--   period 턴마다(5, 10, 15, … 턴을 둔 직후) 판 위의 두 색 말이 전부 서로 바뀜. 판을 먼저 판정(꽃)한 뒤에 바꿈.
--     (플레이어는 자기 색을 그대로 쓰고, 말의 색만 뒤바뀜 → 내가 쌓던 말이 상대 것이 되고 상대가 쌓은 말이 내 것이 됨)
--   정책(양쪽 동일): 3수 읽기 = 내 수 → 상대 응수 → 내 수. 상위 K1 수만 깊이, 상대 응수는 상위 K2 만.
--     aware=true 면 읽는 도중 스위치를 반영하고, 잎 평가에서 곧 있을 스위치(1~3턴 앞)를 가중해 '상대 말 조합'도 봄.
--     aware=false 면 스위치를 모르고 전통전처럼 읽음 (비교용).
local Json     = require("src.json")
local Geometry = require("src.geometry")
local AI       = require("src.ai")

local SP = {}
local geo = Geometry.new()
local I   = AI._internal
local ctx = I.makeCtx(geo)
local N, ND = ctx.n, ctx.nd
local slots = ctx.slots

local function copy(b) local o = {}; for i = 1, N do o[i] = b[i] end; return o end
local function fullDisc(b, p)
    for d = 1, ND do
        local sl = slots[d]
        if b[sl[1]] == p and b[sl[2]] == p and b[sl[3]] == p and b[sl[4]] == p and b[sl[5]] == p and b[sl[6]] == p then return d end
    end
    return nil
end
local function swapB(b)
    local o = {}
    for i = 1, N do local v = b[i]; o[i] = (v == 1 and 2) or (v == 2 and 1) or v end
    return o
end
local evalB = I.eval

local PERIOD, SWAP, AWARE = 5, true, true
local K1, K2 = 6, 4
local WT = { [1] = 0.75, [2] = 0.5, [3] = 0.25 }

-- t 번째 턴을 둔 직후의 판(스위치가 있으면 바뀐 판)
local function after(o, t)
    if SWAP and AWARE and t % PERIOD == 0 then return swapB(o) end
    return o
end
-- t 번째 턴 직후 판 b 를 p 입장에서 평가. 곧 스위치가 있으면 swap 된 모습(= 상대 형세)을 가중.
local function leaf(b, p, t)
    local v = evalB(ctx, b, p)
    if SWAP and AWARE then
        local rem = PERIOD - (t % PERIOD)
        local w = WT[rem]
        if w and (t % PERIOD ~= 0) then v = (1 - w) * v + w * evalB(ctx, b, 3 - p) end
    end
    return v
end

local function search(b, p, t, lastRot)
    local q = 3 - p
    local cand, winMv = {}, nil
    for _, mv in ipairs(I.moves(ctx, b, p, lastRot[p], lastRot[q])) do
        local o = I.apply(ctx, b, mv, p)
        if fullDisc(o, p) then winMv = { mv = mv, o = o }; break end
        if not fullDisc(o, q) then
            local ob = after(o, t)
            cand[#cand + 1] = { mv = mv, o = o, ob = ob, sc = leaf(ob, p, t) + math.random() * 2 }
        end
    end
    if winMv then return winMv end
    if #cand == 0 then return nil end
    table.sort(cand, function(x, y) return x.sc > y.sc end)
    local best, bestV
    for i = 1, math.min(K1, #cand) do
        local c = cand[i]
        local lose, reps = false, {}
        for _, rm in ipairs(I.moves(ctx, c.ob, q, lastRot[q], c.mv.disc)) do
            local o2 = I.apply(ctx, c.ob, rm, q)
            if fullDisc(o2, q) then lose = true; break end
            if not fullDisc(o2, p) then
                local ob2 = after(o2, t + 1)
                reps[#reps + 1] = { mv = rm, ob = ob2, sc = leaf(ob2, q, t + 1) }
            end
        end
        local v
        if lose then v = -1e9
        elseif #reps == 0 then v = leaf(c.ob, p, t)
        else
            table.sort(reps, function(x, y) return x.sc > y.sc end)
            v = math.huge
            for j = 1, math.min(K2, #reps) do
                local r = reps[j]
                local top = -math.huge
                for _, m3 in ipairs(I.moves(ctx, r.ob, p, c.mv.disc, r.mv.disc)) do
                    local o3 = I.apply(ctx, r.ob, m3, p)
                    if fullDisc(o3, p) then top = 1e9; break end
                    if not fullDisc(o3, q) then
                        local e = leaf(after(o3, t + 2), p, t + 2)
                        if e > top then top = e end
                    end
                end
                if top == -math.huge then top = leaf(r.ob, p, t + 1) end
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
    PERIOD = spec.period or 5
    SWAP = spec.swap ~= false
    AWARE = spec.aware ~= false
    K1, K2 = spec.K1 or 6, spec.K2 or 4
    local b = {}
    for c = 1, N do b[c] = 0 end
    local lastRot = {}
    local winner, ending, n, fullTurn, swaps = 0, "draw50", 0, nil, 0
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local q = 3 - p
        local mv, o
        if turn <= (spec.open or 0) then
            local ms = I.moves(ctx, b, p, lastRot[p], lastRot[q])
            mv = ms[math.random(#ms)]
            if mv then o = I.apply(ctx, b, mv, p) end
        else
            local r = search(b, p, turn, lastRot)
            if r then mv, o = r.mv, r.o end
        end
        if not mv then ending = "stuck"; break end
        n = turn
        lastRot[p] = mv.disc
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
        if SWAP and turn % PERIOD == 0 then b = swapB(b); swaps = swaps + 1 end
    end
    return Json.encode({ a = spec.a, b = spec.b, seed = spec.seed, winner = winner, ending = ending, n = n, fullTurn = fullTurn or 0,
        swaps = swaps, tag = spec.tag })
end

function SP.playJson(str) return SP.playGame(Json.decode(str)) end

return SP
