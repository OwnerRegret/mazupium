-- src/coach.lua
-- ============================================================================
-- 클로버의 두뇌 (전통전). AI 를 따로 부르지 않고, src/ai.lua 의 내부 계산(수 만들기·형세·바로 이기기)과
-- 정해진 스크립트(src/coach_text.lua)만으로 설명한다. love 에 의존하지 않아 lupa 로 시험할 수 있음.
--
--   판 표현: b[칸] = 0 빈칸 / 1 PLAYER 1(red) / 2 PLAYER 2(blue)   (빗자루전의 쓸어 낸 칸은 다루지 않음)
--   위치(pos) = { b = 판, p = 둘 차례(1|2), mine = p 가 직전 자기 턴에 돌린 원판, theirs = 상대가 방금 돌린 원판, turn = 턴 번호 }
--   수(mv)   = { cell = 칸 | nil, disc = 원판 | nil, steps = 1~5 (시계 방향 칸 수) }
--
--   Coach.new(geo)  →  coach
--   coach:rate(pos, mv)      수 평가 (돌아보기 분석과 같은 기준): { tag, loss, best, bestMv, actual, beforeE }
--   coach:facts(pos, mv, r)  그 수가 한 일(사실 코드 목록)
--   coach:explain(pos, mv)   → { tag, mark, name, lines, focus, bestMv, facts }   (사람이 읽는 해설)
--   coach:advise(pos)        내 차례 시작 때의 조언 → { lines, focus, kind }
--   coach:hint(pos, level)   힌트 (1 = 종류, 2 = 원판·칸 표시, 3 = 정확한 수)
--   coach:describeOpp(pos, mv)  상대가 둔 수를 짧게 해설
-- ============================================================================

local AI   = require("src.ai")
local Text = require("src.coach_text")
local Notation = require("src.notation")
local I    = AI._internal
local unpack = unpack or table.unpack

local Coach = {}
Coach.__index = Coach

local WIN, LOSE = 1000, -1000
Coach.WIN, Coach.LOSE = WIN, LOSE

-- 돌아보기 분석(src/analysis.lua)과 같은 태그
Coach.TAGS = {
    brilliant = { mark = "!!", name = "탁월한 수" },
    best      = { mark = "★",  name = "최선의 수" },
    good      = { mark = "!",  name = "좋은 수" },
    inacc     = { mark = "?!", name = "아쉬움" },
    mistake   = { mark = "?",  name = "실수" },
    blunder   = { mark = "??", name = "블런더" },
}

-- 비동기 모드: Coach.job 안에서만 켜짐. 반복문 중간중간 양보해서 화면(배경 등)이 멈추지 않게 함
local asyncOn = false
local function tick(k, every)
    if asyncOn and k % (every or 12) == 0 then coroutine.yield() end
end

-- 코치 계산을 코루틴으로 감쌈. 반환 job: job:step(budget) → 끝났으면 true, job.result
function Coach.job(fn)
    local job = { done = false }
    local co = coroutine.create(function() asyncOn = true; local r = fn(); asyncOn = false; return r end)
    function job:step(budget)
        local t0 = love.timer.getTime()
        while not self.done and love.timer.getTime() - t0 < (budget or 0.006) do
            local ok, r = coroutine.resume(co)
            if not ok then asyncOn = false; self.done, self.err = true, r; break end
            if coroutine.status(co) == "dead" then self.done, self.result = true, r end
        end
        return self.done
    end
    return job
end

function Coach.new(geo)
    local self = setmetatable({ geo = geo, ctx = I.makeCtx(geo) }, Coach)
    self.N = Notation.new(geo)
    return self
end

-- ---------------------------------------------------------------- 변환
-- owners(칸 → "red"|"blue") → 판
function Coach:toBoard(owners)
    local b, CODE = {}, { red = 1, blue = 2 }
    for c = 1, self.ctx.n do b[c] = CODE[owners[c]] or 0 end
    return b
end

-- 턴 k 를 두기 전, 둘 사람이 돌릴 수 없는 원판 (내 직전 / 상대 방금)
local function locksBefore(turns, k, player)
    local mine, theirs
    for i = k - 1, 1, -1 do
        local t = turns[i]
        if t.player == player then if mine == nil then mine = t.discId or false end
        elseif theirs == nil then theirs = t.discId or false end
        if mine ~= nil and theirs ~= nil then break end
    end
    return mine or nil, theirs or nil
end

-- 기록(turns)의 턴 k 를 두기 직전 위치와 그 턴의 수
function Coach:posFromTurns(turns, k)
    local t = turns[k]
    local owners = (k > 1) and turns[k - 1].owners or {}
    local p = (t.player == "red") and 1 or 2
    local mine, theirs = locksBefore(turns, k, t.player)
    local pos = { b = self:toBoard(owners), p = p, mine = mine, theirs = theirs, turn = t.n or k }
    local mv = { cell = t.cell, disc = t.discId, steps = t.discId and (t.steps or 0) or nil }
    if mv.disc and (mv.steps or 0) % 6 == 0 then mv.disc, mv.steps = nil, nil end
    return pos, mv
end

-- 기록의 턴 k 를 둔 직후의 위치 (k = 0 이면 빈 판). 다음에 둘 사람 기준
function Coach:posAfter(turns, k)
    if k <= 0 or not turns[k] then return { b = self:toBoard({}), p = 1, turn = 1 } end
    local t = turns[k]
    local nextName = (t.player == "red") and "blue" or "red"
    local mine, theirs = locksBefore(turns, k + 1, nextName)
    return { b = self:toBoard(t.owners or {}), p = (nextName == "red") and 1 or 2, mine = mine, theirs = theirs, turn = k + 1 }
end

-- 지금 게임의 위치 (내가 둘 차례)
function Coach:posFromGame(game)
    local p = (game.currentPlayer == "red") and 1 or 2
    return { b = self:toBoard(game.owners), p = p, mine = game:getBlockedDisc(game.currentPlayer),
             theirs = game:getBlockedDisc(p == 1 and "blue" or "red"), turn = game.turnCount }
end

-- ---------------------------------------------------------------- 국면 읽기
-- 원판마다 { a = 내 말, o = 상대 말, e = 빈 칸 }
function Coach:scan(b, p)
    local ctx, out = self.ctx, {}
    for d = 1, ctx.nd do
        local a, o, sl = 0, 0, ctx.slots[d]
        for i = 1, 6 do
            local v = b[sl[i]]
            if v == p then a = a + 1 elseif v == 3 - p then o = o + 1 end
        end
        out[d] = { a = a, o = o, e = 6 - a - o }
    end
    return out
end

-- 가장 모은 깨끗한 원판: who = "mine"(상대 말이 없고 내 말이 가장 많은) / "opp"
function Coach:bestDisc(sc, who)
    local bd, bn = nil, 0
    for d = 1, self.ctx.nd do
        local s = sc[d]
        local n, clean
        if who == "mine" then n, clean = s.a, s.o == 0 else n, clean = s.o, s.a == 0 end
        if clean and n > bn then bd, bn = d, n end
    end
    return bd, bn
end

function Coach:isFull(b)
    for c = 1, self.ctx.n do if b[c] == 0 then return false end end
    return true
end

-- p 가 이번 턴에 바로 이기는 수들 [{ mv, disc }]
function Coach:winMoves(b, p, mine, theirs, limit)
    local ctx, out = self.ctx, {}
    for k, mv in ipairs(I.moves(ctx, b, p, mine, theirs)) do
        tick(k, 40)
        local d = I.full(ctx, I.apply(ctx, b, mv, p), p)
        if d then
            out[#out + 1] = { mv = mv, disc = d }
            if limit and #out >= limit then break end
        end
    end
    return out
end

-- 수를 둔 뒤 p 입장 점수: 이기면 WIN, 상대가 바로 이길 수 있으면 LOSE, 아니면 형세
function Coach:scoreAfter(nb, p, lastQ, myDisc)
    local ctx = self.ctx
    local r = I.result(ctx, nb, p)
    if r == p then return WIN end
    if r == 3 - p then return LOSE end
    if I.canWinNow(ctx, nb, 3 - p, lastQ, myDisc) then return LOSE end
    return I.eval(ctx, nb, p)
end

-- 최선의 수 (analysis.lua 와 같은 방식): 바로 이기는 수 > 형세가 좋으면서 상대가 바로 못 이기는 수
function Coach:best(pos)
    if pos._best then return pos._best end
    local ctx, b, p = self.ctx, pos.b, pos.p
    local ms = I.moves(ctx, b, p, pos.mine, pos.theirs)
    local cand, bestWin = {}, nil
    for k, mv in ipairs(ms) do
        tick(k, 40)
        local nb = I.apply(ctx, b, mv, p)
        if I.result(ctx, nb, p) == p then bestWin = mv; break end
        cand[#cand + 1] = { mv = mv, nb = nb, e = I.eval(ctx, nb, p) }
    end
    local score, bestMv
    if bestWin then score, bestMv = WIN, bestWin
    else
        table.sort(cand, function(x, y) return x.e > y.e end)
        score = LOSE
        for i = 1, math.min(#cand, 40) do
            tick(i, 4)
            local c = cand[i]
            if not I.canWinNow(ctx, c.nb, 3 - p, pos.theirs, c.mv.disc) then score, bestMv = c.e, c.mv; break end
        end
        if not bestMv and cand[1] then bestMv = cand[1].mv end
    end
    pos._best = { score = score, mv = bestMv, count = #ms }
    return pos._best
end

-- 평가: 태그·손실 (analysis.lua 의 기준과 같음)
function Coach:rate(pos, mv, bloom)
    local ctx, b, p = self.ctx, pos.b, pos.p
    local nb = I.apply(ctx, b, mv, p)
    local B = self:best(pos)
    local actual = bloom and WIN or self:scoreAfter(nb, p, pos.theirs, mv.disc)
    local beforeE = I.eval(ctx, b, p)
    local loss = math.max(0, B.score - actual)
    local tag
    if actual >= WIN then tag = (mv.disc and beforeE < 60) and "brilliant" or "best"
    elseif B.score >= WIN or (actual <= LOSE and B.score > LOSE) then tag = "blunder"
    elseif loss <= 0.5 then tag = (mv.disc and actual - beforeE > 30) and "brilliant" or "best"
    elseif loss <= 6 then tag = "good"
    elseif loss <= 20 then tag = "inacc"
    elseif loss <= 60 then tag = "mistake"
    else tag = "blunder" end
    return { tag = tag, loss = (B.score >= WIN and actual < WIN) and 200 or math.min(200, loss), best = B.score,
             bestMv = B.mv, actual = actual, beforeE = beforeE, after = nb }
end

-- p 가 이 수를 두지 않고 넘겼다면 상대가 바로 이길 수 있나 (이미 있는 위협)
function Coach:oppThreat(pos)
    return I.canWinNow(self.ctx, pos.b, 3 - pos.p, pos.theirs, nil)
end

-- 상대가 바로 이기지 못하게 하는 수들 (안전한 수), 형세 순
function Coach:safeMoves(pos, limit)
    local ctx, b, p = self.ctx, pos.b, pos.p
    local out = {}
    for k, mv in ipairs(I.moves(ctx, b, p, pos.mine, pos.theirs)) do
        tick(k, 30)
        local nb = I.apply(ctx, b, mv, p)
        local r = I.result(ctx, nb, p)
        if r == p then out[#out + 1] = { mv = mv, e = WIN, nb = nb }
        elseif r == nil and not I.canWinNow(ctx, nb, 3 - p, pos.theirs, mv.disc) then
            out[#out + 1] = { mv = mv, e = I.eval(ctx, nb, p), nb = nb }
        end
    end
    table.sort(out, function(x, y) return x.e > y.e end)
    if limit then while #out > limit do out[#out] = nil end end
    return out
end

-- ---------------------------------------------------------------- 이름 붙이기
-- 엔진 원판 id 순서: 중앙, 우하, 하단, 좌하, 좌상, 상단, 우상 (geometry 좌표 기준. 화면 y 가 아래로 커짐)
local DISC_NAME = { "중앙 원판", "우하 원판", "하단 원판", "좌하 원판", "좌상 원판", "상단 원판", "우상 원판" }
function Coach:discName(d) return DISC_NAME[d] or ("원판 " .. tostring(d)) end

-- 칸을 말로: 몇 개의 원판에 걸쳐 있는지로 설명
function Coach:cellName(c)
    local ds = self.ctx.cellDiscs[c] or {}
    local names = {}
    for _, d in ipairs(ds) do names[#names + 1] = ((DISC_NAME[d] or ""):gsub("%s*원판$", "")) end
    local n = #ds
    if n >= 3 then return table.concat(names, "·") .. " 원판이 모두 만나는 칸", "cross3"
    elseif n == 2 then return names[1] .. Text.josa(names[1], "과", "와") .. " " .. names[2] .. " 원판이 겹치는 칸", "cross2"
    else return (DISC_NAME[ds[1]] or "원판") .. " 바깥쪽 칸", "edge" end
end

-- 시계 방향 칸 수 → 말
function Coach:stepsName(steps)
    if steps == 1 then return "시계 방향으로 한 칸"
    elseif steps == 2 then return "시계 방향으로 두 칸"
    elseif steps == 3 then return "반 바퀴(세 칸)"
    elseif steps == 4 then return "반시계 방향으로 두 칸"
    else return "반시계 방향으로 한 칸" end
end

-- 수 이름: 기보 (예: 0b-3>2). 풀어 쓴 말은 moveLong
function Coach:moveName(mv)
    if not mv then return "(수 없음)" end
    return self.N:format(mv)
end

function Coach:moveLong(mv)
    if not mv then return "(수 없음)" end
    local parts = {}
    if mv.cell then parts[#parts + 1] = (self:cellName(mv.cell)) .. "에 말을 놓고" end
    if mv.disc then parts[#parts + 1] = self:discName(mv.disc) .. "을 " .. self:stepsName(mv.steps) .. " 돌리기"
    elseif mv.cell then parts[#parts] = parts[#parts]:gsub("놓고$", "놓기") end
    return table.concat(parts, " ")
end

-- ---------------------------------------------------------------- 사실(fact) 모으기
local function set(list) local s = {}; for _, v in ipairs(list) do s[v] = true end; return s end
local function keys(s) local o = {}; for k in pairs(s) do o[#o + 1] = k end; table.sort(o); return o end

function Coach:facts(pos, mv, r)
    local ctx, b, p = self.ctx, pos.b, pos.p
    local q = 3 - p
    r = r or self:rate(pos, mv)
    local nb = r.after
    local F, byCode = {}, {}
    local function add(code, t)
        t = t or {}; t.code = code
        F[#F + 1] = t; byCode[code] = t
    end
    local pre, post = self:scan(b, p), self:scan(nb, p)
    local res = I.result(ctx, nb, p)
    local empties = 0
    for c = 1, ctx.n do if b[c] == 0 then empties = empties + 1 end end

    -- 국면
    if empties == 0 then add("PHASE_FULL") end
    if (pos.turn or 1) >= 46 then add("PHASE_WITHER", { turn = pos.turn }) end
    if (pos.turn or 99) <= 4 then add("PHASE_OPENING", { turn = pos.turn }) end

    -- 승부
    local wins = self:winMoves(b, p, pos.mine, pos.theirs)
    if res == p then add("WIN_NOW", { disc = I.full(ctx, nb, p) })
    elseif #wins > 0 then add("MISSED_WIN", { ex = wins[1].mv, disc = wins[1].disc, n = #wins }) end

    local oppWin
    if res == q then add("GAVE_FULL", { disc = I.full(ctx, nb, q) }); oppWin = true
    elseif res ~= p then oppWin = I.canWinNow(ctx, nb, q, pos.theirs, mv.disc) end
    local preThreat = (res ~= p) and self:oppThreat(pos) or nil
    if oppWin and res ~= q then
        local oppMv = oppWin
        local filled = I.full(ctx, I.apply(ctx, nb, oppMv, q), q)
        if preThreat then
            local preDisc = I.full(ctx, I.apply(ctx, b, preThreat, q), q)
            local placedIn = false
            if mv.cell and preDisc then
                for _, d in ipairs(ctx.cellDiscs[mv.cell] or {}) do if d == preDisc then placedIn = true end end
            end
            add("DID_NOT_BLOCK", { opp = oppMv, disc = filled, preDisc = preDisc, placedIn = placedIn, other = (preDisc ~= nil and filled ~= nil and filled ~= preDisc) })
        else
            -- 놓기만 해도 허용했나, 돌려서 허용했나
            local viaPlace = true
            if mv.disc then
                local nbp = I.apply(ctx, b, { cell = mv.cell }, p)
                viaPlace = I.canWinNow(ctx, nbp, q, pos.theirs, nil) and true or false
            end
            add("GAVE_WIN", { opp = oppMv, disc = filled, viaPlace = viaPlace })
        end
        -- 막을 방법이 있었나
        local safe = self:safeMoves(pos, 3)
        if #safe == 0 then add("NO_DEFENSE") else add("HAD_DEFENSE", { mv = safe[1].mv }) end
    elseif preThreat and res ~= q and res ~= p then
        -- 상대의 위협을 막았나
        local viaPlace = not I.canWinNow(ctx, I.apply(ctx, b, { cell = mv.cell }, p), q, pos.theirs, nil)
        add("THREAT_BLOCKED", { preDisc = I.full(ctx, I.apply(ctx, b, preThreat, q), q), viaPlace = viaPlace })
    end

    -- 바로 지진 않지만, 상대의 다음 수가 너무 좋은 경우 (막기는 했는데 블런더/실수로 평가되는 이유)
    if not oppWin and res == nil and (r.tag == "inacc" or r.tag == "mistake" or r.tag == "blunder") then
        local best
        local qmoves = I.moves(ctx, nb, q, pos.theirs, mv.disc)
        local cand = {}
        for k, m in ipairs(qmoves) do
            tick(k, 40)
            local nb2 = I.apply(ctx, nb, m, q)
            cand[#cand + 1] = { mv = m, nb = nb2, e = I.eval(ctx, nb2, q) }
        end
        table.sort(cand, function(x, y) return x.e > y.e end)
        for i = 1, math.min(#cand, 14) do
            tick(i, 1)
            local c = cand[i]
            local th = self:winMoves(c.nb, q, c.mv.disc, nil)
            local ds = {}
            for _, t in ipairs(th) do ds[t.disc] = true end
            local dl = keys(ds)
            local pos2 = { b = c.nb, p = p, mine = mv.disc, theirs = c.mv.disc, turn = (pos.turn or 1) + 1 }
            local nsafe = (#dl > 0) and #self:safeMoves(pos2, 3) or 99
            local score = (#dl > 0 and 100 or 0) + #dl * 100 + (nsafe == 0 and 1000 or 0) + c.e / 1000
            if not best or score > best.score then best = { score = score, mv = c.mv, discs = dl, forced = (#dl > 0 and nsafe == 0), n = #dl } end
        end
        if best and best.n > 0 then
            add("OPP_REPLY", { mv = best.mv, discs = best.discs, forced = best.forced, double = best.n >= 2 })
        end
    end

    -- 내 위협 (다음 턴에 바로 이길 자리)
    if not oppWin and res ~= p then
        local th = self:winMoves(nb, p, mv.disc, nil)
        if #th > 0 then
            local ds = {}
            for _, t in ipairs(th) do ds[t.disc] = true end
            local dl = keys(ds)
            add("THREAT_MADE", { n = #th, discs = dl })
            if #dl >= 2 then add("DOUBLE_THREAT", { discs = dl }) end
        end
    end

    -- 원판 구조 변화
    local brokeD, brokeW
    local scatD, scatW
    local builtD, builtW
    local helpD, helpW
    for d = 1, ctx.nd do
        local a, o, a2, o2 = pre[d].a, pre[d].o, post[d].a, post[d].o
        if o == 0 and a >= 3 and (a2 <= a - 2 or o2 > 0) then
            local w = a * 2 - a2 + ((o2 > 0) and 1 or 0)
            if not brokeW or w > brokeW then brokeD, brokeW = d, w; brokeD = d end
            if brokeD == d then byCode._broke = { d = d, a = a, a2 = a2, o2 = o2 } end
        end
        if a == 0 and o >= 3 and (o2 <= o - 2 or a2 > 0) then
            local w = o * 2 - o2 + ((a2 > 0) and 1 or 0)
            if not scatW or w > scatW then scatD, scatW = d, w; byCode._scat = { d = d, o = o, o2 = o2, a2 = a2 } end
        end
        if o == 0 and a2 > a and a2 >= 3 then
            if not builtW or a2 > builtW then builtD, builtW = d, a2; byCode._built = { d = d, a = a, a2 = a2 } end
        end
        if a == 0 and o2 > o and o2 >= 3 then   -- (뒤의 post 는 내 입장이라 o2 = 상대 말 수)
            if not helpW or o2 > helpW then helpD, helpW = d, o2; byCode._help = { d = d, o = o, o2 = o2 } end
        end
    end
    if brokeD then add("BROKE_OWN", byCode._broke) end
    if scatD then add("SCATTERED_OPP", byCode._scat) end
    if builtD then add("BUILT_MINE", byCode._built) end
    if helpD then add("HELPED_OPP", byCode._help) end

    -- 놓은 자리
    if mv.cell then
        local ds = ctx.cellDiscs[mv.cell] or {}
        local _, kind = self:cellName(mv.cell)
        add("PLACE_CELL", { cell = mv.cell, kind = kind, n = #ds })
        local onBuild, onBlock, dead = nil, nil, true
        for _, d in ipairs(ds) do
            local s = pre[d]
            if s.o == 0 and s.a >= 1 then onBuild = onBuild or d end
            if s.a == 0 and s.o >= 3 then onBlock = onBlock or d end
            if s.a == 0 or s.o == 0 then dead = false end
        end
        if onBuild then add("PLACE_ON_BUILD", { disc = onBuild, a = pre[onBuild].a }) end
        if onBlock then add("PLACE_BLOCK", { disc = onBlock, o = pre[onBlock].o }) end
        if dead and #ds > 0 then add("PLACE_DEAD") end
    end

    -- 돌리기
    if mv.disc then
        add("ROT", { disc = mv.disc, steps = mv.steps })
        local nbp = I.apply(ctx, b, { cell = mv.cell }, p)
        local gain = I.eval(ctx, nb, p) - I.eval(ctx, nbp, p)
        if math.abs(gain) < 1 and not byCode.THREAT_MADE and not byCode.THREAT_BLOCKED and not byCode.SCATTERED_OPP and not byCode.BUILT_MINE then
            add("ROT_USELESS", { disc = mv.disc })
        elseif gain <= -20 then add("ROT_BAD", { disc = mv.disc, gain = gain }) end
        -- 내가 돌린 원판은 다음 내 턴에 못 돌림: 거기에 모은 말이 많으면 알려 줌
        if post[mv.disc].a >= 4 and post[mv.disc].o == 0 then add("ROT_LOCKS_BUILD", { disc = mv.disc }) end
    else
        add("NO_ROT")
    end
    return F, byCode
end

-- ---------------------------------------------------------------- 해설
function Coach:explain(pos, mv, bloom, opts)
    local r = self:rate(pos, mv, bloom)
    local F, by = self:facts(pos, mv, r)
    local info = { tag = r.tag, facts = F, by = by, rate = r, coach = self, pos = pos, mv = mv, quiet = opts and opts.quiet }
    -- 더 좋은 수가 있었으면 그 수가 한 일도 (짧게)
    if r.bestMv and not (r.bestMv.cell == mv.cell and r.bestMv.disc == mv.disc and r.bestMv.steps == mv.steps) then
        local bp = { b = pos.b, p = pos.p, mine = pos.mine, theirs = pos.theirs, turn = pos.turn, _best = pos._best }
        local bF, bBy = self:facts(bp, r.bestMv, self:rate(bp, r.bestMv))
        info.bestFacts, info.bestBy = bF, bBy
    end
    local out = Text.explain(info)
    out.tag, out.mark, out.name = r.tag, Coach.TAGS[r.tag].mark, Coach.TAGS[r.tag].name
    out.rate, out.facts, out.bestMv = r, F, r.bestMv
    return out
end

-- 상대가 둔 수 해설 (짧게)
function Coach:describeOpp(pos, mv)
    local r = self:rate(pos, mv)
    local F, by = self:facts(pos, mv, r)
    return Text.opp({ tag = r.tag, facts = F, by = by, rate = r, coach = self, pos = pos, mv = mv })
end

-- ---------------------------------------------------------------- 조언 (내 차례 시작)
function Coach:advise(pos)
    local ctx, b, p = self.ctx, pos.b, pos.p
    local q = 3 - p
    local info = { coach = self, pos = pos }
    local sc = self:scan(b, p)
    info.scan = sc
    info.empties = 0
    for c = 1, ctx.n do if b[c] == 0 then info.empties = info.empties + 1 end end
    info.myCount, info.oppCount = I.count(b, ctx.n, p), I.count(b, ctx.n, q)
    info.wins = self:winMoves(b, p, pos.mine, pos.theirs, 6)
    info.oppThreat = (#info.wins == 0) and self:oppThreat(pos) or nil
    if info.oppThreat then
        info.safe = self:safeMoves(pos, 4)
        info.oppDisc = I.full(ctx, I.apply(ctx, b, info.oppThreat, q), q)
    end
    info.myBestDisc, info.myBestN = self:bestDisc(sc, "mine")
    info.oppBestDisc, info.oppBestN = self:bestDisc(sc, "opp")
    return Text.advise(info)
end

-- ---------------------------------------------------------------- 힌트
-- level 1: 어떤 종류의 수인지 / 2: 어느 원판·칸 / 3: 정확한 수
function Coach:hint(pos, level)
    local B = self:best(pos)
    if not B.mv then return { lines = { "둘 수 있는 수가 없어요." }, focus = {} } end
    local r = self:rate(pos, B.mv)
    local F, by = self:facts(pos, B.mv, r)
    return Text.hint({ coach = self, pos = pos, mv = B.mv, facts = F, by = by, rate = r, level = level or 1 })
end

return Coach
