-- tools/sacsim.lua — "희생 빗자루" 규칙 시뮬레이터 (화면 없이, lupa 에서 사용)
--   한 턴에 행동은 둘까지: 빗자루 / 말 놓기 / 돌리기 중에서 (allow3 이면 셋 다)
--     빗자루 = 내 말 sac 개(기본 2)를 희생해 상대 말 하나를 없앰. 비운 칸은 그냥 빈칸.
--     보통 턴 = 말 놓기(+돌리기). 판이 가득 차면 돌리기만.
--     빗자루 턴 = 빗자루 + (말 놓기 | 돌리기)
--   전통 규칙: 내가 직전 턴에 돌린 원판과 상대가 방금 돌린 원판은 못 돌림. 50턴 안에 꽃이 안 피면 무승부.
--   모든 턴을 이 파일의 정책(형세 평가 + 상대 즉시 승리 방어 + 2수 읽기)으로 둠 (무작위 시작 수 몇 개 뒤부터).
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
local function evalB(b, p) return I.eval(ctx, b, p) end

-- act = { cell, rot = {d,s}, broom = { t = 상대 말 칸, a, b = 희생 칸... } }
local function applyAct(b, act, p)
    local o = copy(b)
    if act.broom then
        o[act.broom.t] = 0
        for _, c in ipairs(act.broom.sac) do o[c] = 0 end
    end
    if act.cell then o[act.cell] = p end
    if act.rot then rotateDisc(o, act.rot.d, act.rot.s) end
    return o
end

-- 빗자루 후보 조합: 상대 말(좋은 순 상위 TN) x 희생할 내 말(손해가 적은 순 상위 SN 중 sac 개 조합)
local function sacCombos(b, p, cfg, TN, SN)
    local q = 3 - p
    local mine, opp = {}, {}
    for c = 1, N do if b[c] == p then mine[#mine + 1] = c elseif b[c] == q then opp[#opp + 1] = c end end
    if #mine < cfg.sac or #opp < 1 then return {} end
    -- 말 하나를 없앴을 때의 형세
    local function without(c) local o = copy(b); o[c] = 0; return evalB(o, p) end
    local tg = {}
    for _, c in ipairs(opp) do tg[#tg + 1] = { c = c, v = without(c) } end
    table.sort(tg, function(x, y) return x.v > y.v end)
    local sa = {}
    for _, c in ipairs(mine) do sa[#sa + 1] = { c = c, v = without(c) } end
    table.sort(sa, function(x, y) return x.v > y.v end)
    local out = {}
    local sn = math.min(SN, #sa)
    local pairsList = {}
    if cfg.sac == 1 then
        for i = 1, sn do pairsList[#pairsList + 1] = { sa[i].c } end
    elseif cfg.sac == 2 then
        for i = 1, sn do for j = i + 1, sn do pairsList[#pairsList + 1] = { sa[i].c, sa[j].c } end end
    else
        for i = 1, sn do for j = i + 1, sn do for k = j + 1, sn do pairsList[#pairsList + 1] = { sa[i].c, sa[j].c, sa[k].c } end end end
    end
    for i = 1, math.min(TN, #tg) do
        for _, pr in ipairs(pairsList) do out[#out + 1] = { t = tg[i].c, sac = pr } end
    end
    return out
end

-- 이기는 빗자루 수 (정확): 한 원판에 내 말 5 + 상대 말 1 → 그 칸을 비우고 내 말을 놓음 (희생은 그 원판 밖의 내 말)
local function broomWin(b, p, cfg)
    local q = 3 - p
    local mineTot = 0
    for c = 1, N do if b[c] == p then mineTot = mineTot + 1 end end
    for d = 1, ND do
        local sl, a, t = slots[d], 0, nil
        for i = 1, 6 do
            local v = b[sl[i]]
            if v == p then a = a + 1 elseif v == q then t = sl[i] end
        end
        if a == 5 and t and mineTot - 5 >= cfg.sac then
            local inD = {}
            for i = 1, 6 do inD[sl[i]] = true end
            local sac = {}
            for c = 1, N do if b[c] == p and not inD[c] then sac[#sac + 1] = c; if #sac == cfg.sac then break end end end
            if #sac == cfg.sac then return { cell = t, broom = { t = t, sac = sac } } end
        end
    end
    return nil
end

local function broomAllowed(st, turn, cfg)
    if turn < cfg.from then return false end
    if cfg.maxUses and st.uses >= cfg.maxUses then return false end
    if cfg.cooldown and st.lastBroom and turn - st.lastBroom < cfg.cooldown then return false end
    return true
end

-- visit(act) 가 true 를 돌려주면 중단
local function enumerate(b, p, lastP, lastQ, broomOK, cfg, visit, quick)
    local E = {}
    for c = 1, N do if b[c] == 0 then E[#E + 1] = c end end
    local function rotOpts(bb, base, extra)
        for d = 1, ND do
            if d ~= lastP and d ~= lastQ and hasPiece(bb, d) then
                for s = 1, 5 do
                    local a = { cell = base.cell, broom = base.broom, rot = { d = d, s = s } }
                    if visit(a) then return true end
                end
            end
        end
        return false
    end
    -- 보통
    if #E > 0 then
        for _, c in ipairs(E) do
            if visit({ cell = c }) then return true end
            local bb = copy(b); bb[c] = p
            if rotOpts(bb, { cell = c }) then return true end
        end
    else
        if rotOpts(b, {}) then return true end
    end
    if not broomOK then return false end
    -- 빗자루 (+ 말 놓기 | 돌리기)
    local w = broomWin(b, p, cfg)
    if w and visit(w) then return true end
    local combos = sacCombos(b, p, cfg, quick and 3 or 5, quick and 4 or 6)
    for _, cb in ipairs(combos) do
        local bb = copy(b)
        bb[cb.t] = 0
        for _, c in ipairs(cb.sac) do bb[c] = 0 end
        local base = { broom = cb }
        -- 빗자루 + 말 놓기
        for c = 1, N do
            if bb[c] == 0 then
                if visit({ cell = c, broom = cb }) then return true end
                if cfg.allow3 then
                    local b3 = copy(bb); b3[c] = p
                    if rotOpts(b3, { cell = c, broom = cb }) then return true end
                end
            end
        end
        -- 빗자루 + 돌리기
        if rotOpts(bb, base) then return true end
    end
    return false
end

local function pickAction(b, p, turn, S, last, cfg, K)
    local q = 3 - p
    local st = S[p]
    local okP = broomAllowed(st, turn, cfg)
    local cands = {}
    enumerate(b, p, last[p], last[q], okP, cfg, function(act)
        local o = applyAct(b, act, p)
        local w = fullDisc(o, p)
        local g = fullDisc(o, q)
        if g and not w then return false end
        if w then cands[#cands + 1] = { act = act, b = o, win = true, sc = 1e9 }; return true end
        local jit = math.random() * 2
        local pen = act.broom and (cfg.pen or 0) or 0
        cands[#cands + 1] = { act = act, b = o, sc = evalB(o, p) - pen + jit, pen = pen, jit = jit }
        return false
    end)
    if #cands == 0 then return nil end
    for _, c in ipairs(cands) do if c.win then return c.act end end
    table.sort(cands, function(x, y) return x.sc > y.sc end)
    local pick, per = {}, {}
    for i, c in ipairs(cands) do
        local key = c.act.broom and "b" or "n"
        if i <= K or ((per[key] or 0) < 3 and key == "b") then pick[#pick + 1] = c; per[key] = (per[key] or 0) + 1 end
    end
    local best, bestV
    local stq = S[q]
    for _, c in ipairs(pick) do
        local lastP2 = c.act.rot and c.act.rot.d or nil
        local okQ = broomAllowed({ uses = stq.uses, lastBroom = stq.lastBroom }, turn + 1, cfg)
        local lose = false
        if okQ and broomWin(c.b, q, cfg) then lose = true end
        local worst = math.huge
        if not lose then
            enumerate(c.b, q, last[q], lastP2, okQ, cfg, function(ra)
                local o = applyAct(c.b, ra, q)
                if fullDisc(o, q) then lose = true; return true end
                if fullDisc(o, p) then return false end
                local v = evalB(o, p)
                if v < worst then worst = v end
                return false
            end, true)
        end
        if not lose then
            local v = ((worst == math.huge) and evalB(c.b, p) or worst) - c.pen + c.jit
            if not bestV or v > bestV then best, bestV = c.act, v end
        end
    end
    if best then return best end
    return cands[1].act
end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    local cfg = {
        from = spec.from or 1, sac = spec.sac or 2, allow3 = spec.allow3, maxUses = spec.maxUses, cooldown = spec.cooldown,
        pen = spec.pen or 0, on = spec.on ~= false,
    }
    if spec.on == false then cfg.from = 999 end
    local S = { [1] = { uses = 0 }, [2] = { uses = 0 } }
    local last = {}
    local K = spec.K or 8
    local b = {}
    for c = 1, N do b[c] = 0 end
    local winner, ending, n, fullTurn = 0, "draw50", 0, nil
    local firstBroom, brooms = nil, 0
    local winBroom = false
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local q = 3 - p
        local act
        if turn <= (spec.open or 0) then
            local ms = I.moves(ctx, b, p, last[p], last[q])
            local mv = ms[math.random(#ms)]
            if mv then act = { cell = mv.cell, rot = mv.disc and { d = mv.disc, s = mv.steps } or nil } end
        else
            act = pickAction(b, p, turn, S, last, cfg, K)
        end
        if not act then ending = "stuck"; break end
        n = turn
        b = applyAct(b, act, p)
        if act.broom then
            S[p].uses = S[p].uses + 1; S[p].lastBroom = turn
            brooms = brooms + 1; firstBroom = firstBroom or turn
        end
        last[p] = act.rot and act.rot.d or nil
        if not fullTurn then
            local e = 0
            for c = 1, N do if b[c] == 0 then e = e + 1 end end
            if e == 0 then fullTurn = turn end
        end
        local wp, wq = fullDisc(b, p), fullDisc(b, q)
        if wp or wq then
            winner = wp and p or q
            ending = wp and "bloom" or "gift"
            winBroom = act.broom ~= nil
            break
        end
    end
    local cnt = { 0, 0 }
    for c = 1, N do if b[c] == 1 then cnt[1] = cnt[1] + 1 elseif b[c] == 2 then cnt[2] = cnt[2] + 1 end end
    return Json.encode({ a = spec.a, b = spec.b, seed = spec.seed, winner = winner, ending = ending, n = n, fullTurn = fullTurn or 0,
        brooms = brooms, firstBroom = firstBroom or 0, winBroom = winBroom and 1 or 0, uses1 = S[1].uses, uses2 = S[2].uses,
        left = cnt[1] + cnt[2], tag = spec.tag })
end

function SP.playJson(str) return SP.playGame(Json.decode(str)) end

return SP
