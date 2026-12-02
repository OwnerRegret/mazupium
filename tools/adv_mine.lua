-- 심화 스테이지 후보 찾기 (자기대국 기록의 국면을 분류). tools/adv_mine.py 가 불러 씀.
-- 판 b[칸]=0/1/2, pos = { b, p, mine, theirs }  (mine = p 가 직전에 돌린 원판, theirs = 상대가 방금 돌린 원판)
local I, N, ctx = ...
local M = {}

local function copy(b) local o = {} for i = 1, ctx.n do o[i] = b[i] end return o end
local function key(b) local t = {} for i = 1, ctx.n do t[i] = b[i] end return table.concat(t) end

-- 한 판의 수 문자열 목록 → 매 턴 두기 전 국면 목록
function M.replay(mvs, plist)
    local b, out = {}, {}
    for i = 1, ctx.n do b[i] = 0 end
    local last = { [1] = nil, [2] = nil }
    for t, s in ipairs(mvs) do
        local p = plist[t]
        local mv = N:parseMove(s)
        if not mv then return out end
        out[t] = { b = copy(b), p = p, mine = last[p], theirs = last[3 - p], n = t, mv = mv }
        b = I.apply(ctx, b, mv, p)
        last[p] = mv.disc                       -- 돌리지 않은 턴이면 '직전에 돌린 원판'이 없어짐 (게임 규칙과 같게)
    end
    return out
end

local function distinctAfter(list, b, p)
    local seen, c = {}, 0
    for _, m in ipairs(list) do local k = key(I.apply(ctx, b, m, p)); if not seen[k] then seen[k] = true; c = c + 1 end end
    return c
end

function M.classify(pos, wantFork)
    local b, p = pos.b, pos.p
    local q = 3 - p
    local ms = I.moves(ctx, b, p, pos.mine, pos.theirs)
    local full = true
    for c = 1, ctx.n do if b[c] == 0 then full = false; break end end
    local wins, safe, threatMv = {}, {}, {}
    local greedy = {}
    for _, mv in ipairs(ms) do
        local nb = I.apply(ctx, b, mv, p)
        if I.full(ctx, nb, p) then wins[#wins + 1] = mv
        else
            local lose = I.full(ctx, nb, q) or I.canWinNow(ctx, nb, q, pos.theirs, mv.disc)
            if not lose then
                safe[#safe + 1] = mv
                if I.canWinNow(ctx, nb, p, mv.disc, nil) then threatMv[#threatMv + 1] = mv end
            end
            greedy[#greedy + 1] = { mv = mv, e = I.eval(ctx, nb, p), lose = lose and true or false }
        end
    end
    local oppThreat = I.canWinNow(ctx, b, q, pos.theirs, nil) and true or false
    local res = { total = #ms, nWins = #wins, nSafe = #safe, oppThreat = oppThreat, full = full, cats = {} }
    local np = 0
    for c = 1, ctx.n do if b[c] ~= 0 then np = np + 1 end end
    res.pieces = np
    local function fmt(list, lim) local o = {} for i = 1, math.min(#list, lim or 8) do o[i] = N:format(list[i]) end return o end

    if #wins > 0 then
        local dw = distinctAfter(wins, b, p)
        local needRot, placeOnly = true, false
        for _, m in ipairs(wins) do if not m.disc then needRot = false; placeOnly = true end end
        local sub = full and "fullrot" or (needRot and "rot" or "place")
        res.cats[#res.cats + 1] = { cat = "win1", sub = sub, sol = fmt(wins, 8), n = dw, hard = dw }
    elseif oppThreat then
        if #safe > 0 then
            local ds = distinctAfter(safe, b, p)
            local allRot, anyPlaceOnly = true, false
            for _, m in ipairs(safe) do if not m.disc then allRot = false; anyPlaceOnly = true end end
            local sub = full and "fullrot" or (allRot and "rot" or "place")
            res.cats[#res.cats + 1] = { cat = "block", sub = sub, sol = fmt(safe, 8), n = ds, hard = ds }
            -- 잠금이 답을 바꾸는가: 잠금이 없으면 안전한 수가 더 많아짐
            if pos.mine or pos.theirs then
                local ms2 = I.moves(ctx, b, p, nil, nil)
                local cnt = 0
                for _, mv in ipairs(ms2) do
                    local nb = I.apply(ctx, b, mv, p)
                    if not I.full(ctx, nb, q) and not I.canWinNow(ctx, nb, q, pos.theirs, mv.disc) then cnt = cnt + 1 end
                end
                if cnt > #safe then
                    res.cats[#res.cats + 1] = { cat = "lockblock", sub = (pos.mine and "mine" or "theirs"), sol = fmt(safe, 8), n = ds, hard = ds, freed = cnt }
                end
            end
        else
            res.cats[#res.cats + 1] = { cat = "lost", sub = "", sol = {}, n = 0 }
        end
    else
        if #threatMv > 0 and #threatMv <= 10 then
            res.cats[#res.cats + 1] = { cat = "threat", sub = "", sol = fmt(threatMv, 8), n = #threatMv, hard = #threatMv }
        end
        table.sort(greedy, function(x, y) return x.e > y.e end)
        local topBad = 0
        for i = 1, math.min(3, #greedy) do if greedy[i].lose then topBad = topBad + 1 end end
        if topBad >= 1 and #safe >= 3 and greedy[1].lose then
            res.cats[#res.cats + 1] = { cat = "trap", sub = full and "fullrot" or "", sol = fmt(safe, 6), bad = N:format(greedy[1].mv), n = #safe, hard = #safe }
        end
        if wantFork and #threatMv > 0 then
            local forks = {}
            for _, mv in ipairs(threatMv) do
                local nb = I.apply(ctx, b, mv, p)
                local ok = true
                for _, r in ipairs(I.moves(ctx, nb, q, pos.theirs, mv.disc)) do
                    local nb2 = I.apply(ctx, nb, r, q)
                    if I.full(ctx, nb2, q) or I.full(ctx, nb2, p) then ok = false; break end
                    if not I.canWinNow(ctx, nb2, p, mv.disc, r.disc) then ok = false; break end
                end
                if ok then forks[#forks + 1] = mv end
            end
            if #forks > 0 and #forks <= 6 then
                res.cats[#res.cats + 1] = { cat = "fork", sub = full and "fullrot" or "", sol = fmt(forks, 8), n = #forks, hard = #forks }
            end
        end
    end
    return res
end

return M
