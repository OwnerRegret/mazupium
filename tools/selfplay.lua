-- tools/selfplay.lua — 화면 없이 AI 끼리 한 판 두고, 수마다 코치 평가·국면 서명을 남김 (lupa 에서 쓰는 순수 Lua)
-- 사용: tools/selfplay.py 가 불러 씀.  playGame(spec) -> JSON 문자열
--   spec = { a = 레벨(선공, 빨강), b = 레벨(후공), seed = 정수, pa = 인격, pb = 인격, analyze = true/false, elfBudget = 초 }
-- 레벨: novice apprentice decent pro artist elf.  규칙은 전통(두 원판 쉬기), 50턴 넘으면 무승부.

local Json     = require("src.json")
local Geometry = require("src.geometry")
local AI       = require("src.ai")
local Coach    = require("src.coach")

local SP = {}
local geo    = Geometry.new()
local I      = AI._internal
local coach  = Coach.new(geo)
local ctx, N = coach.ctx, coach.N

-- 바깥 여섯 원판의 둘레 순서 (엔진 id 2..7 이 시계 방향). 대칭 서명에 씀
local RING = { 2, 3, 4, 5, 6, 7 }
local RING_POS = {}
for i, d in ipairs(RING) do RING_POS[d] = i end

-- 판 구조가 정말 여섯 방향 대칭인지 점검 (이웃 원판끼리 겹치는 칸 수가 모두 같아야 함)
function SP.checkSymmetry()
    local function shared(d1, d2)
        local n = 0
        for _, c in ipairs(ctx.slots[d1]) do
            for _, c2 in ipairs(ctx.slots[d2]) do if c == c2 then n = n + 1 end end
        end
        return n
    end
    local out = {}
    for i = 1, 6 do out[#out + 1] = shared(RING[i], RING[i % 6 + 1]) end        -- 이웃 사이
    for i = 1, 6 do out[#out + 1] = shared(1, RING[i]) end                      -- 가운데와
    for i = 1, 6 do out[#out + 1] = shared(RING[i], RING[(i + 1) % 6 + 1]) end  -- 한 칸 건너
    return table.concat(out, ",")
end

-- ---------------------------------------------------------------- 국면 서명 (원판별 내 말/상대 말 수 + 잠금 + 위협, 대칭 12가지 중 가장 작은 것)
local function signature(pos)
    local b, p = pos.b, pos.p
    local q = 3 - p
    local sc = coach:scan(b, p)
    local best
    for refl = 0, 1 do
        for rot = 0, 5 do
            -- 새 틀의 i 번째 원판 = 원래 RING[(rot + (refl == 1 and -i or i)) mod 6 + 1]
            local parts, newIdx = { sc[1].a .. "." .. sc[1].o }, { [1] = "C" }
            for i = 1, 6 do
                local src = RING[((rot + (refl == 1 and -i or i)) % 6) + 1]
                parts[#parts + 1] = sc[src].a .. "." .. sc[src].o
                newIdx[src] = i
            end
            local function lock(d) if not d then return "-" end return tostring(newIdx[d]) end
            local s = table.concat(parts, " ") .. " L" .. lock(pos.mine) .. lock(pos.theirs)
            if not best or s < best then best = s end
        end
    end
    local mc, oc, ec = I.count(b, ctx.n, p), I.count(b, ctx.n, q), 0
    for c = 1, ctx.n do if b[c] == 0 then ec = ec + 1 end end
    local myWin = I.canWinNow(ctx, b, p, pos.mine, pos.theirs) and 1 or 0
    local oppWin = I.canWinNow(ctx, b, q, pos.theirs, nil) and 1 or 0
    return best .. " n" .. mc .. "." .. oc .. "." .. ec .. " W" .. myWin .. oppWin
end

local function copyB(b) local o = {}; for i = 1, ctx.n do o[i] = b[i] end; return o end
local function runCo(co)
    local ok, v
    repeat ok, v = coroutine.resume(co); assert(ok, v) until coroutine.status(co) == "dead"
    return v
end
local function sameMove(a, b)
    return a and b and a.cell == b.cell and a.disc == b.disc and ((a.steps or 0) % 6) == ((b.steps or 0) % 6)
end
local function mkey(mv) return tostring(mv.cell) .. "/" .. tostring(mv.disc) .. "/" .. tostring((mv.steps or 0) % 6) end
local function owners(b)
    local o = {}
    for c = 1, ctx.n do o[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or nil end
    return o
end
local function think(b, p, last, level, turn, extra)
    extra = extra or {}
    extra.turn = turn
    return runCo(AI.think(geo, owners(b), p == 1 and "red" or "blue", last[1], last[2], level, "two", extra))
end

-- ---------------------------------------------------------------- 상황 키 (서명보다 의미 중심. 세 단계로 점점 자세히)
--   k1 = 평가 태그 | 판의 단계 | 이유 코드 모음
--   k2 = k1 + 바로 이길 수 있나(나·상대) + 가장 모은 깨끗한 원판(나.상대) + 수의 종류(P 놓기 / R 돌리기 / PR 둘 다)
--   k3 = k2 + 둘째로 모은 원판 + 겹친 원판 수 + 직전에 돌린 원판(내·상대)의 상태
local function situation(pos, mv, tag, codes)
    local b, p = pos.b, pos.p
    local q = 3 - p
    local sc = coach:scan(b, p)
    local mp, op, cont, e = {}, {}, 0, 0
    for d = 1, ctx.nd do
        local s = sc[d]
        if s.a > 0 and s.o == 0 then mp[#mp + 1] = s.a
        elseif s.o > 0 and s.a == 0 then op[#op + 1] = s.o
        elseif s.a > 0 and s.o > 0 then cont = cont + 1 end
    end
    table.sort(mp, function(x, y) return x > y end)
    table.sort(op, function(x, y) return x > y end)
    for c = 1, ctx.n do if b[c] == 0 then e = e + 1 end end
    local phase = (e >= 17) and "O" or ((e >= 9) and "M" or ((e >= 1) and "L" or "F"))
    local function cls(d)
        local s = d and sc[d]
        if not s then return "-" end
        if s.a > 0 and s.o == 0 then return "m" elseif s.o > 0 and s.a == 0 then return "o" elseif s.a > 0 then return "x" end
        return "e"
    end
    local myW = I.canWinNow(ctx, b, p, pos.mine, pos.theirs) and 1 or 0
    local opW = I.canWinNow(ctx, b, q, pos.theirs, nil) and 1 or 0
    local kind = (mv.cell and mv.disc) and "PR" or (mv.disc and "R" or "P")
    local k1 = tag .. "|" .. phase .. "|" .. table.concat(codes, ",")
    local k2 = k1 .. "|W" .. myW .. opW .. "|t" .. (mp[1] or 0) .. "." .. (op[1] or 0) .. "|" .. kind
    local contB = (cont == 0 and 0) or (cont <= 2 and 1) or (cont <= 4 and 2) or 3
    local k3 = k2 .. "|u" .. (mp[2] or 0) .. "." .. (op[2] or 0) .. "|c" .. contB .. "|L" .. cls(pos.mine) .. cls(pos.theirs)
    return k1, k2, k3
end
local function codesOf(by)
    local codes = {}
    for k in pairs(by) do if k:sub(1, 1) ~= "_" then codes[#codes + 1] = k end end
    table.sort(codes)
    return codes
end

-- 드문 이유 (이게 나온 국면은 꼭 깊게 분석)
local RARE = { GAVE_WIN = 1, ROT_BAD = 1, ROT_LOCKS_BUILD = 1, HELPED_OPP = 1, BROKE_OWN = 1, DOUBLE_THREAT = 1,
               NO_ROT = 1, DID_NOT_BLOCK = 1, HAD_DEFENSE = 1, PHASE_WITHER = 1, WIN_NOW = 1 }

-- 이 수 뒤 판을 가볍게(1수 읽기 decent) 끝까지 둬 보기: 둔 사람 입장 결과 1 이김 / 0 비김 / -1 짐
local function rollout(b0, p, last0, turn0, seed)
    math.randomseed(seed)
    local b, last = copyB(b0), { last0[1], last0[2] }
    for turn = turn0 + 1, 50 do
        local cur = (turn % 2 == 1) and 1 or 2
        local mv = think(b, cur, last, "decent", turn, { shallow = true })
        if not mv then return 0 end
        b = I.apply(ctx, b, mv, cur)
        last[cur] = mv.disc
        local res = I.result(ctx, b, cur)
        if res then return (res == p) and 1 or -1 end
    end
    return 0
end

-- 한 국면 깊게 분석: 후보 수 여러 개(좋은 수·나쁜 수 고루)의 평가·이유·상황 키·읽은 수순, 최선과 둔 수의 갈림, 끝까지 둬 본 결과
local function deepAnalyze(pos, playedMv, spec)
    local b, p = pos.b, pos.p
    local q = 3 - p
    local st = { b = b, p = p, last = { [p] = pos.mine, [q] = pos.theirs }, broom = {} }
    local T, tc = {}, os.clock()
    local function lap(k) local x = os.clock(); T[k] = math.floor((x - tc) * 1000); tc = x end
    local D = I.deepSearch(ctx, st, math.random, { depth = 3, width = spec.deepWidth or 14, K = 6 })
    lap('deep3')
    local B1 = coach:best(pos)
    local ms = I.moves(ctx, b, p, pos.mine, pos.theirs)
    -- 후보 풀: 둔 수, 깊은 최선, 코치 최선, 형세 상위 6, 무작위 40
    local pool, seen = {}, {}
    local function add(mv) if mv and not seen[mkey(mv)] then seen[mkey(mv)] = true; pool[#pool + 1] = mv end end
    add(playedMv); add(D and D.mv); add(B1.mv)
    local byE = {}
    for _, mv in ipairs(ms) do byE[#byE + 1] = { mv = mv, e = I.eval(ctx, I.apply(ctx, b, mv, p), p) } end
    table.sort(byE, function(x, y) return x.e > y.e end)
    for i = 1, math.min(6, #byE) do add(byE[i].mv) end
    for _ = 1, 40 do add(ms[math.random(#ms)]) end
    local rated = {}
    lap('pool')
    for _, mv in ipairs(pool) do rated[#rated + 1] = { mv = mv, r = coach:rate(pos, mv) } end
    lap('rate')
    -- 고르기: 필수 3개 + 태그별 돌려가며
    local want = spec.cands or 20
    local chosen, took = {}, {}
    local function take(x) if not took[x] then took[x] = true; chosen[#chosen + 1] = x end end
    for _, x in ipairs(rated) do
        if sameMove(x.mv, playedMv) or (D and sameMove(x.mv, D.mv)) or sameMove(x.mv, B1.mv) then take(x) end
    end
    local order = { "blunder", "mistake", "inacc", "brilliant", "good", "best" }
    local per, progress = 0, true
    while #chosen < want and progress do
        progress = false
        per = per + 1
        for _, tg in ipairs(order) do
            local n = 0
            for _, x in ipairs(rated) do
                if x.r.tag == tg and not took[x] then
                    n = n + 1
                    if n == per then take(x); progress = true; break end
                end
            end
            if #chosen >= want then break end
        end
    end
    -- 읽기: 후보 전체 2수, 둔 수/최선은 3수
    local only = {}
    for i, x in ipairs(chosen) do only[i] = x.mv end
    local L2 = I.deepSearch(ctx, st, math.random, { depth = 2, only = only })
    lap('read2')
    local function fmtPv(pv) local o = {}; for i, m in ipairs(pv or {}) do o[i] = N:format(m) end; return o end
    local cands = {}
    for i, x in ipairs(chosen) do
        local F, by = coach:facts(pos, x.mv, x.r)
        local codes = codesOf(by)
        local k1, k2, k3 = situation(pos, x.mv, x.r.tag, codes)
        local l2 = L2.list[i]
        cands[i] = { mv = N:format(x.mv), tag = x.r.tag, loss = x.r.loss, e = x.r.actual, v2 = l2.value, pv2 = fmtPv(l2.pv),
                     by = codes, k1 = k1, k2 = k2, k3 = k3,
                     played = sameMove(x.mv, playedMv) and 1 or nil, best1 = sameMove(x.mv, B1.mv) and 1 or nil,
                     bestD = (D and sameMove(x.mv, D.mv)) and 1 or nil }
    end
    lap('facts')
    local three = I.deepSearch(ctx, st, math.random, { depth = 3, only = { playedMv, D and D.mv or playedMv } })
    local out = { playedV = three.list[1].value, playedPv = fmtPv(three.list[1].pv),
                  bestV = three.list[2].value, bestPv = fmtPv(three.list[2].pv),
                  bestMv = D and N:format(D.mv) or nil, sameDeep = (D and sameMove(D.mv, playedMv)) and 1 or 0 }
    -- 끝까지 둬 보기 (둔 수와 최선 수)
    local nr = spec.outcomes or 0
    if nr > 0 then
        local function ends(mv)
            local nb = I.apply(ctx, b, mv, p)
            local nl = {}
            nl[p] = mv.disc; nl[3 - p] = pos.theirs
            local sum = 0
            local res0 = I.result(ctx, nb, p)
            if res0 then return (res0 == p) and 1 or -1 end
            for k = 1, nr do sum = sum + rollout(nb, p, nl, pos.turn, 7000 + k * 31 + pos.turn) end
            return sum / nr
        end
        out.playedEnd = ends(playedMv)
        out.bestEnd = (D and not sameMove(D.mv, playedMv)) and ends(D.mv) or out.playedEnd
    end
    lap('end')
    out.ms = T
    out.cands = cands
    return out
end

function SP.playGame(spec)
    math.randomseed(spec.seed or 1)
    AI.elfBudget = spec.elfBudget or 0.3
    AI.proBudget = spec.proBudget or 0.3
    local b = {}
    for c = 1, ctx.n do b[c] = 0 end
    local last, turns, winner, ending = {}, {}, nil, "draw50"
    local t0 = os.clock()
    local aiTime = { 0, 0 }
    local prevCell
    -- 깊게 분석할 턴을 미리 몇 개 뽑아 둠 (+ 드문 이유·눈에 띄는 평가가 나오면 추가)
    local plan, nDeep, maxDeep = {}, 0, (spec.nsample or 0) * 2 + 2
    for _ = 1, (spec.nsample or 0) do plan[(spec.open or 0) + 2 + math.random(0, 22)] = true end
    for turn = 1, 50 do
        local p = (turn % 2 == 1) and 1 or 2
        local level = (p == 1) and spec.a or spec.b
        local persona = (p == 1) and spec.pa or spec.pb
        local style = (p == 1) and spec.sa or spec.sb
        if PROGRESS then PROGRESS(turn, 0) end                    -- (표본 수집기가 진행도 막대를 그리려고 부름)
        local ta = os.clock()
        local mv, isRand
        if turn <= (spec.open or 0) then                          -- 무작위 시작 (판이 비슷해지지 않게)
            local ms = I.moves(ctx, b, p, last[p], last[3 - p])
            mv = ms[math.random(#ms)]
            isRand = true
        else
            mv = think(b, p, last, level, turn, { persona = persona, oppCell = prevCell, style = style })
        end
        aiTime[p] = aiTime[p] + (os.clock() - ta)
        if not mv then ending = "stuck"; break end
        local rec = { n = turn, p = p, lv = level, sty = style, mv = N:format(mv), tm = os.clock() - ta, rnd = isRand and 1 or nil }
        if spec.analyze ~= false and not isRand then
            local pos = { b = copyB(b), p = p, mine = last[p], theirs = last[3 - p], turn = turn }
            local r = coach:rate(pos, mv)
            local F, by = coach:facts(pos, mv, r)
            local codes = codesOf(by)
            rec.tag, rec.loss, rec.bs, rec.as = r.tag, r.loss, r.best, r.actual
            rec.best = r.bestMv and N:format(r.bestMv) or nil
            rec.same = sameMove(mv, r.bestMv) and 1 or 0
            rec.by = codes
            rec.k1, rec.k2, rec.k3 = situation(pos, mv, r.tag, codes)
            rec.key = table.concat(pos.b) .. "|" .. tostring(pos.mine) .. "|" .. tostring(pos.theirs) .. "|" .. p
            local rare = false
            for _, c in ipairs(codes) do if RARE[c] then rare = true end end
            local odd = (r.tag == "brilliant" or r.tag == "mistake" or r.tag == "blunder" or r.tag == "inacc") and math.random() < 0.5
            if (spec.nsample or 0) > 0 and nDeep < maxDeep and (plan[turn] or rare or odd) then
                nDeep = nDeep + 1
                if PROGRESS then PROGRESS(turn, 1) end
                rec.deep = deepAnalyze(pos, mv, spec)
            end
        end
        turns[#turns + 1] = rec
        b = I.apply(ctx, b, mv, p)
        last[p] = mv.disc
        prevCell = mv.cell
        local res = I.result(ctx, b, p)
        if res then winner = res; ending = (res == p) and "bloom" or "gift"; rec.end_ = 1; break end
    end
    return Json.encode({ a = spec.a, b = spec.b, pa = spec.pa, pb = spec.pb, sa = spec.sa, sb = spec.sb, open = spec.open,
        seed = spec.seed, winner = winner or 0, ending = ending, n = #turns, sec = os.clock() - t0,
        aiSec1 = aiTime[1], aiSec2 = aiTime[2], turns = turns })
end

return SP
