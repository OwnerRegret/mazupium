-- src/ai.lua
-- ============================================================================
-- 인공지능 상대 (생각만 함: 수를 고름). 실제로 말을 놓고 원판을 돌리는 연출은 src/aiplayer.lua
--   수 = { cell = 칸, disc = 원판 or nil, steps = 1~5 (시계 방향 칸 수) }
--   레벨
--     novice  초보 정원사 : 대충 둠. 바로 이길 수도 가끔 놓침
--     pro     프로 정원사 : 바로 이기는 수는 꼭 두고, 상대가 바로 이기게 되는 수는 피함 + 형세 판단 1수
--     artist  아티스트    : 프로 + 상대의 최선 응수까지 2수 읽기, 비슷하면 멋 부린 수(원판 돌리기)를 좋아함
--     elf     엘프        : 진심. 위험한 수를 모두 걸러낸 뒤 몬테카를로 트리 탐색(MCTS)으로 수천 판을 끝까지 둬 보고 고름
--   계산은 코루틴으로 나눠서 함 (게임 화면이 멈추지 않게): AI.think(...) → coroutine, resume 할 때마다 조금씩
-- ============================================================================

local AI = {}
local TWO = true      -- 규칙 '두 원판 쉬기': 상대가 방금 돌린 원판도 못 돌림 (AI.think 에서 정함)

-- 아티스트의 인격: 게임마다 하나가 무작위로 정해짐 (game.aiPersona). 성향(params)이 수 고르기에 섞임
--   rot: 원판을 돌리는 수 가산 / cross: 여러 원판에 걸친 칸 가산 / collect: 한 원판에 모으기 가산
--   defend: 상대 형세를 더 무겁게 / mirror: 상대가 방금 둔 칸의 맞은편(점대칭)을 좋아함
--   gamble: 거의 최선인 수 중 아무거나 / tol: 멋을 위해 양보하는 형세 점수 / width: 2수 읽기 후보 수 / noise: 흔들림
AI.ARTISTS = {
    { name = "무용수 에리히",     style = "원판 돌리기를 사랑해요. 말을 놓을 때마다 꼭 한 바퀴 춤을 춰요.", rot = 18, tol = 10, noise = 3 },
    { name = "화가 몬드리안",     style = "여러 원판이 겹친 칸만 골라 그려요. 길목을 쥐면 판이 보인대요.", cross = 9, tol = 10, noise = 3 },
    { name = "수집가 윌슨",       style = "한 원판에 말을 차곡차곡 모아요. 한 송이만 피우면 된대요.", collect = 6, tol = 10, noise = 3 },
    { name = "조각가 카미유",     style = "상대의 꽃밭부터 깎아 내요. 지지 않는 게 먼저래요.", defend = 1.4, tol = 6, noise = 2 },
    { name = "시인 보르헤스",     style = "상대가 둔 자리의 맞은편에 운을 맞춰 둬요.", mirror = true, tol = 12, noise = 3 },
    { name = "일곱 얼굴 피에로",  style = "5턴마다 얼굴을 바꿔요. 어떤 얼굴이 나올지는 피에로도 몰라요.", gamble = true, tol = 14, noise = 4, faces = true },
    { name = "그랜드마스터 칼슨", style = "말없이 판 전체를 그려 보는 진지한 예술가. 아티스트 중 가장 강해요.", width = 40, tol = 0, noise = 0 },
}
AI.PIERROT, AI.CARLSEN = 6, 7
-- 피에로가 꺼낼 얼굴: 일곱 인격 중 하나 (피에로 자신과 칼슨은 조금 더 자주)
function AI.pierrotFace(rnd)
    local wts, total = {}, 0
    for i = 1, #AI.ARTISTS do
        local wv = (i == AI.PIERROT or i == AI.CARLSEN) and 1.6 or 1
        wts[i] = wv; total = total + wv
    end
    local r = (rnd and rnd() or love.math.random()) * total
    for i, wv in ipairs(wts) do r = r - wv; if r <= 0 then return i end end
    return #AI.ARTISTS
end

AI.LEVELS = {
    { id = "novice",     name = "풀자르개",     desc = "초보 인공지능입니다." },
    { id = "apprentice", name = "견습 정원사",  desc = "자격 있는 인공지능입니다." },
    { id = "decent",     name = "그래도 정원사", desc = "좀 치는 인공지능입니다." },
    { id = "pro",        name = "프로 정원사",  desc = "고수 인공지능입니다." },
    { id = "artist",     name = "아티스트",     desc = "재밌는 인공지능입니다.\n" .. #AI.ARTISTS .. "개의 인격 중 하나가 랜덤하게 선택됩니다." },
    { id = "elf",        name = "엘프",         desc = "숲의 권위자.\n이기면 당신이 인공지능입니다." },
}
-- persona: 아티스트면 인격 번호 (있으면 그 이름 — 아티스트를 고르면 이름이 곧 인격)
function AI.name(id, persona)
    if id == "artist" and persona and AI.ARTISTS[persona] then return AI.ARTISTS[persona].name end
    for _, l in ipairs(AI.LEVELS) do if l.id == id then return l.name end end
    return "인공지능"
end

-- ---------------------------------------------------------------- 판 표현
-- b[칸] = 0 빈칸 / 1 / 2.  ctx = { slots = { [원판] = {칸 6개} }, n = 칸 수 }
local function makeCtx(geo)
    local ctx = { slots = {}, n = #geo.cells, cellDiscs = {} }
    for d, disc in ipairs(geo.discs) do
        local sl = {}
        for i = 1, 6 do sl[i] = disc.slots[i] end
        ctx.slots[d] = sl
        for _, c in ipairs(disc.slots) do
            ctx.cellDiscs[c] = ctx.cellDiscs[c] or {}
            table.insert(ctx.cellDiscs[c], d)
        end
    end
    ctx.nd = #ctx.slots
    -- 점대칭(맞은편) 칸 (거울 시인)
    ctx.mirror = {}
    for _, c in ipairs(geo.cells) do
        for _, o in ipairs(geo.cells) do
            if math.abs(o.x + c.x) < 1e-4 and math.abs(o.y + c.y) < 1e-4 then ctx.mirror[c.id] = o.id end
        end
    end
    return ctx
end

local function copy(b, n) local o = {}; for i = 1, n do o[i] = b[i] end; return o end

-- 수를 둔 새 판
local function apply(ctx, b, mv, p)
    local o = copy(b, ctx.n)
    if mv.cell then o[mv.cell] = mv.broom and (2 + p) or p end   -- (판이 가득 차면 돌리기만 / 빗자루면 상대 말을 쓸어 냄 → 2+p: p 만 다음 턴에 놓을 수 있는 빈칸)
    if mv.disc then
        local sl = ctx.slots[mv.disc]
        local old = {}
        for i = 1, 6 do old[i] = o[sl[i]] end
        for i = 1, 6 do o[sl[((i - 1 + mv.steps) % 6) + 1]] = old[i] end
    end
    return o
end

-- p 의 말로 꽉 찬 원판이 있나
local function full(ctx, b, p)
    for d = 1, ctx.nd do
        local sl, ok = ctx.slots[d], true
        for i = 1, 6 do if b[sl[i]] ~= p then ok = false; break end end
        if ok then return d end
    end
    return nil
end

-- 수를 둔 뒤 결과: p 승(내 원판이 참) / 상대 승(상대 원판이 참: 상대 차례에 바로 꽃을 피움) / nil
local function result(ctx, b, p)
    if full(ctx, b, p) then return p end
    local q = 3 - p
    if full(ctx, b, q) then return q end
    return nil
end

-- 둘 수 있는 수 전부. lastDisc = p 가 직전 자기 턴에 돌린 원판, oppDisc = 상대가 방금 돌린 원판 (둘 다 이번에는 못 돌림)
-- 판이 가득 차면: 원판 돌리기만 (broom 이 있으면 상대 말 하나를 내 말로 바꾸는 수도)
local function rotations(ctx, b, c, lastDisc, oppDisc, out, base)
    for d = 1, ctx.nd do
        if d ~= lastDisc and d ~= oppDisc then
            -- 말을 놓은 뒤 이 원판에 말이 하나도 없으면 돌려도 같음 → 건너뜀
            local sl, any = ctx.slots[d], false
            for i = 1, 6 do local x = sl[i]; if x == c or b[x] ~= 0 then any = true; break end end
            if any then for s = 1, 5 do out[#out + 1] = { cell = base.cell, broom = base.broom, disc = d, steps = s } end end
        end
    end
end
local function moves(ctx, b, p, lastDisc, oppDisc, broom)
    if not TWO then oppDisc = nil end
    local out, anyEmpty = {}, false
    for c = 1, ctx.n do
        if b[c] == 0 or b[c] == 2 + p then                         -- 빈칸, 또는 내가 쓸어 낸 칸
            anyEmpty = true
            out[#out + 1] = { cell = c }
            rotations(ctx, b, c, lastDisc, oppDisc, out, { cell = c })
        end
    end
    if not anyEmpty then
        rotations(ctx, b, nil, lastDisc, oppDisc, out, {})            -- 돌리기만
        if broom then
            local q = 3 - p
            for c = 1, ctx.n do
                if b[c] == q then
                    out[#out + 1] = { cell = c, broom = true }
                    rotations(ctx, b, c, lastDisc, oppDisc, out, { cell = c, broom = true })
                end
            end
        end
    end
    return out
end

local function count(b, n, p) local k = 0; for i = 1, n do if b[i] == p then k = k + 1 end end; return k end

-- 상대 q 가 다음 수에 바로 이길 수 있나 (q 의 말이 5개 미만이면 불가능)
local function canWinNow(ctx, b, q, lastDisc, oppDisc, broom)
    if count(b, ctx.n, q) < 5 and not broom then return false end
    for _, mv in ipairs(moves(ctx, b, q, lastDisc, oppDisc, broom)) do
        if full(ctx, apply(ctx, b, mv, q), q) then return mv end
    end
    return false
end

-- 형세 판단 (p 입장). 원판마다: 상대 말이 없으면 내 말 수만큼 가산, 내 말이 없으면 감점
local WT = { [0] = 0, 1, 4, 13, 40, 120, 1000 }
local function eval(ctx, b, p)
    local q, s = 3 - p, 0
    for d = 1, ctx.nd do
        local sl, a, o = ctx.slots[d], 0, 0
        for i = 1, 6 do local v = b[sl[i]]; if v == p then a = a + 1 elseif v == q then o = o + 1 end end
        if o == 0 then s = s + WT[a] end
        if a == 0 then s = s - WT[o] * 1.15 end
    end
    return s
end

local function shuffle(t, rnd) for i = #t, 2, -1 do local j = rnd(1, i); t[i], t[j] = t[j], t[i] end end

-- 수 두는 성격 (자기대국용 · 네 단계에 붙음. st.style 이 없으면 아무 영향 없음)
--   atk: 내가 쌓은 형세를 더 크게 봄 / dfd: 상대가 쌓은 형세를 더 무겁게 봄 (음수면 가볍게 봄) / rot·cross·collect: 아티스트와 같은 가산
AI.STYLES = {
    balance = nil,                                   -- 균형형: 성향 없음 (그 단계의 기본)
    attack  = { atk = 1.2, dfd = -0.9 },
    defense = { dfd = 1.8 },
    rot     = { rot = 10 },
    cross   = { cross = 14 },
    collect = { collect = 25 },
}
local function evalOwn(ctx, b, p)
    local q, s = 3 - p, 0
    for d = 1, ctx.nd do
        local sl, a, o = ctx.slots[d], 0, 0
        for i = 1, 6 do local v = b[sl[i]]; if v == p then a = a + 1 elseif v == q then o = o + 1 end end
        if o == 0 then s = s + WT[a] end
    end
    return s
end
-- 형세 + 성격. 성격이 없으면 eval 과 똑같음 (난수도 쓰지 않음)
local function sEval(ctx, st, mv, b)
    local S, p = st.style, st.p
    local v = eval(ctx, b, p)
    if not S then return v end
    local q = 3 - p
    if S.dfd then v = v - S.dfd * evalOwn(ctx, b, q) end
    if S.atk then v = v + S.atk * evalOwn(ctx, b, p) end
    if S.rot and mv.disc then                         -- 회전형: 돌려서 말이 많이 움직이는 수를 좋아함
        local moved = 0
        for c = 1, ctx.n do if st.b[c] ~= b[c] then moved = moved + 1 end end
        v = v + S.rot * math.max(0, moved - 1)
    end
    if S.cross and mv.cell then v = v + S.cross * (#(ctx.cellDiscs[mv.cell] or {}) - 1) end
    if S.collect then
        local most = 0
        for d = 1, ctx.nd do
            local sl, a, o = ctx.slots[d], 0, 0
            for i = 1, 6 do local x = b[sl[i]]; if x == p then a = a + 1 elseif x == q then o = o + 1 end end
            if o == 0 and a > most then most = a end
        end
        v = v + S.collect * most
    end
    return v
end

-- ---------------------------------------------------------------- 레벨별
-- st = { b, p, last = { [1] = 원판|nil, [2] = 원판|nil } }
local function pickNovice(ctx, st, rnd)
    local ms = moves(ctx, st.b, st.p, st.last[st.p], st.last[3 - st.p], st.broom[st.p])
    if #ms == 0 then return nil end
    if rnd() < 0.55 then
        for _, mv in ipairs(ms) do if result(ctx, apply(ctx, st.b, mv, st.p), st.p) == st.p then return mv end end
    end
    if rnd() < 0.55 then return ms[rnd(1, #ms)] end
    local best, bs = nil, -1e9
    for _, mv in ipairs(ms) do
        local v = sEval(ctx, st, mv, apply(ctx, st.b, mv, st.p)) + rnd() * 30
        if v > bs then best, bs = mv, v end
    end
    return best
end

-- 바로 이기는 수 / 안전한 수(상대가 바로 못 이김) 목록. 코루틴 안에서 조금씩 양보
local function tactical(ctx, st, yieldEvery)
    local b, p, q = st.b, st.p, 3 - st.p
    local ms = moves(ctx, b, p, st.last[p], st.last[q], st.broom[p])
    if #ms == 0 then return nil, {} end
    local safe, k = {}, 0
    for _, mv in ipairs(ms) do
        local nb = apply(ctx, b, mv, p)
        local r = result(ctx, nb, p)
        if r == p then return mv, nil end
        if r ~= q then
            local nextLast = mv.disc
            if not canWinNow(ctx, nb, q, st.last[q], mv.disc, st.broom[q]) then
                safe[#safe + 1] = { mv = mv, b = nb, last = nextLast }
            end
        end
        k = k + 1
        if yieldEvery and k % yieldEvery == 0 then coroutine.yield() end
    end
    if #safe == 0 and ms[1] then safe[1] = { mv = ms[1], b = apply(ctx, b, ms[1], p), last = ms[1].disc } end   -- 다 지는 수면 아무거나
    return nil, safe
end

-- 견습 정원사: 바로 이기는 수는 꼭 두고, 절반쯤은 상대가 바로 이기는 수도 피함. 형세 판단은 거칠게
local function pickApprentice(ctx, st, rnd)
    local ms = moves(ctx, st.b, st.p, st.last[st.p], st.last[3 - st.p], st.broom[st.p])
    if #ms == 0 then return nil end
    for _, mv in ipairs(ms) do if result(ctx, apply(ctx, st.b, mv, st.p), st.p) == st.p then return mv end end
    local pool = ms
    if rnd() < 0.5 then
        local _, safe = tactical(ctx, st, 60)
        if safe and #safe > 0 then pool = {}; for i, x in ipairs(safe) do pool[i] = x.mv end end
    end
    local best, bs = nil, -1e9
    for _, mv in ipairs(pool) do
        local v = sEval(ctx, st, mv, apply(ctx, st.b, mv, st.p)) + rnd() * 25
        if v > bs then best, bs = mv, v end
    end
    return best
end

-- ---------------------------------------------------------------- 프로 정원사의 형세 (eval + 갈림길)
-- 갈림길: 빈 칸 하나가 상대 말 없는 두 원판에 걸쳐 있고 둘 다 내 말이 3개 이상이면, 거기에 놓아 두 원판을 한꺼번에 키울 수 있음
--   (둘 다 5개가 되면 상대가 한 번에 못 막는 겹 위협). 그런 칸의 가치를 내 쪽은 더하고 상대 쪽은 뺌
AI.FORK_W = 1.0
local FORK = { [6] = 4, [7] = 14, [8] = 50, [9] = 110, [10] = 220 }       -- 두 원판의 말 수 합 → 값
local function forkScore(ctx, b, p)
    local q, a, o = 3 - p, {}, {}
    for d = 1, ctx.nd do
        local sl, x, y = ctx.slots[d], 0, 0
        for i = 1, 6 do local v = b[sl[i]]; if v == p then x = x + 1 elseif v == q then y = y + 1 end end
        a[d], o[d] = x, y
    end
    local total = 0
    for c = 1, ctx.n do
        if b[c] == 0 then
            local ds = ctx.cellDiscs[c]
            if #ds >= 2 then
                local m1, m2 = 0, 0
                for _, d in ipairs(ds) do
                    if o[d] == 0 and a[d] >= 3 then
                        if a[d] > m1 then m1, m2 = a[d], m1 elseif a[d] > m2 then m2 = a[d] end
                    end
                end
                if m2 >= 3 then total = total + (FORK[m1 + m2] or 0) end
            end
        end
    end
    return total
end
local function evalPro(ctx, b, p)
    return eval(ctx, b, p) + AI.FORK_W * (forkScore(ctx, b, p) - 1.15 * forkScore(ctx, b, 3 - p))
end

-- ---------------------------------------------------------------- 깊이 읽기 (그래도 정원사는 절반쯤, 프로 정원사는 늘)
-- 내 수 → 상대 응수(2수 읽기) → 내 다음 수(3수 읽기). 형세는 eval, 이기는 수/지는 수는 BIG.
--   opts: depth(2|3) width(루트 후보 수) K(3수 읽기에서 따져 볼 상대 응수 수) noise(최종 흔들림) only(수 목록: 이 수들만 평가)
--         yield(true 면 코루틴 안에서 조금씩 양보)
--   반환: { mv, value, pv = {내 수, 상대 응수, 내 다음 수}, list = {각 후보 {mv,value,pv,cut}} }  (후보가 없으면 nil)
local BIG = 1e6
local function deepSearch(ctx, st, rnd, opts)
    local p, q = st.p, 3 - st.p
    local depth, width, K, noise = opts.depth or 2, opts.width or 24, opts.K or 6, opts.noise or 0
    local ev = opts.eval or eval
    local cnt = 0
    local function tick() cnt = cnt + 1; if opts.yield and cnt % 120 == 0 then coroutine.yield() end end
    local root = {}
    if opts.only then
        for _, mv in ipairs(opts.only) do root[#root + 1] = { mv = mv, b = apply(ctx, st.b, mv, p) } end
    else
        local win, safe = tactical(ctx, st, opts.yield and 60 or nil)
        if win then return { mv = win, value = BIG, pv = { win }, list = {} } end
        if not safe or #safe == 0 then return nil end
        for _, x in ipairs(safe) do x.e = ev(ctx, x.b, p) end
        table.sort(safe, function(a, c) return a.e > c.e end)
        for i = 1, math.min(width, #safe) do root[i] = { mv = safe[i].mv, b = safe[i].b } end
    end
    local list, bestRec, bestTotal = {}, nil, -BIG * 10
    for _, c in ipairs(root) do
        local mv, nb = c.mv, c.b
        local bias = st.style and (sEval(ctx, st, mv, nb) - eval(ctx, nb, p)) or 0
        local nz = (noise > 0) and rnd() * noise or 0
        local r0 = result(ctx, nb, p)
        local value, pv, cut = nil, { mv }, false
        if r0 == p then value = BIG
        elseif r0 == q then value = -BIG
        else
            local replies = moves(ctx, nb, q, st.last[q], mv.disc, st.broom[q])
            if #replies == 0 then value = ev(ctx, nb, p)
            else
                local curMin, argR, pv3 = BIG, nil, nil
                local scored = {}
                for _, rmv in ipairs(replies) do
                    tick()
                    local nb2 = apply(ctx, nb, rmv, q)
                    local r2 = result(ctx, nb2, q)
                    local v
                    if r2 == q then v = -BIG
                    elseif r2 == p then v = BIG
                    else v = ev(ctx, nb2, p) end
                    if depth >= 3 and v > -BIG and v < BIG then scored[#scored + 1] = { v = v, mv = rmv, b = nb2 }
                    elseif v < curMin then curMin, argR = v, rmv end
                    if curMin <= -BIG then break end
                    if depth < 3 and not opts.only and curMin + bias + nz <= bestTotal then cut = true; break end
                end
                if depth >= 3 and curMin > -BIG then
                    table.sort(scored, function(a, d) return a.v < d.v end)
                    for i = 1, math.min(K, #scored) do
                        local sc = scored[i]
                        local mx, mArg = -BIG, nil
                        local mine = moves(ctx, sc.b, p, mv.disc, sc.mv.disc, st.broom[p])
                        if #mine == 0 then mx = sc.v end
                        for _, m3 in ipairs(mine) do
                            tick()
                            local nb3 = apply(ctx, sc.b, m3, p)
                            local r3 = result(ctx, nb3, p)
                            local v3 = (r3 == p) and BIG or ((r3 == q) and -BIG or ev(ctx, nb3, p))
                            if v3 > mx then mx, mArg = v3, m3 end
                            if mx >= curMin then break end
                        end
                        if mx < curMin then curMin, argR, pv3 = mx, sc.mv, mArg end
                        if curMin <= -BIG then break end
                        if not opts.only and curMin + bias + nz <= bestTotal then cut = true; break end
                    end
                    if not argR and scored[1] then argR = scored[1].mv; curMin = math.min(curMin, scored[1].v) end
                end
                value = curMin
                if argR then pv[2] = argR end
                if pv3 then pv[3] = pv3 end
            end
        end
        local rec = { mv = mv, value = value, pv = pv, cut = cut }
        list[#list + 1] = rec
        local total = value + bias + nz
        if not cut and total > bestTotal then bestTotal, bestRec = total, rec end
    end
    if not bestRec then bestRec = list[1] end
    return { mv = bestRec.mv, value = bestRec.value, pv = bestRec.pv, list = list }
end
AI.PRO_DEEP3 = 0.3          -- 프로 정원사가 3수까지 읽는 비율
local function deepPick(ctx, st, rnd, depth, width, K, noise, evf)
    local r = deepSearch(ctx, st, rnd, { depth = depth, width = width, K = K, noise = noise, yield = true, eval = evf })
    return r and r.mv or nil
end

-- 그래도 정원사: 전술은 프로처럼 확실히, 형세 판단은 조금 흔들림 (가끔 상위 몇 수 중 아무거나)
local function pickDecent(ctx, st, rnd)
    if not st.shallow and rnd() < 0.5 then                         -- 절반쯤은 상대 응수까지 2수 읽기
        local mv = deepPick(ctx, st, rnd, 2, 14, 0, 10)
        if mv then return mv end
    end
    local win, safe = tactical(ctx, st, 60)
    if win then return win end
    if not safe or #safe == 0 then return nil end
    for _, x in ipairs(safe) do x.e = sEval(ctx, st, x.mv, x.b) + rnd() * 18 end
    table.sort(safe, function(a, c) return a.e > c.e end)
    if rnd() < 0.2 then return safe[rnd(1, math.min(5, #safe))].mv end
    return safe[1].mv
end

local function pickPro(ctx, st, rnd)
    if not st.shallow then                                         -- 늘 2수 읽기, 가끔(AI.PRO_DEEP3) 3수 읽기
        local mv
        if rnd() < AI.PRO_DEEP3 then mv = deepPick(ctx, st, rnd, 3, 10, 6, 3, evalPro) end
        mv = mv or deepPick(ctx, st, rnd, 2, 24, 0, 3, evalPro)
        if mv then return mv end
    end
    local win, safe = tactical(ctx, st, 60)
    if win then return win end
    local best, bs = nil, -1e9
    for _, s in ipairs(safe or {}) do
        local v = sEval(ctx, st, s.mv, s.b) + rnd() * 6
        if v > bs then best, bs = s.mv, v end
    end
    return best
end

-- 아티스트: 실력은 2수 읽기(상대 최선 응수까지)로 갖추고, 인격(AI.ARTISTS)은 '거의 최선인 수들' 사이에서만 고름
--   tol: 최선보다 이만큼(형세 점수)까지 못한 수는 멋을 위해 둘 수 있음. 칼슨은 0 (최선만)
local function pickArtist(ctx, st, rnd, persona)
    local A = AI.ARTISTS[persona or 1] or AI.ARTISTS[1]
    local win, safe = tactical(ctx, st, 60)
    if win then return win end
    if not safe or #safe == 0 then return nil end
    local p, q = st.p, 3 - st.p
    local function ev(b)                                     -- 형세 (조각가는 상대 쪽을 조금 더 무겁게)
        if not A.defend then return eval(ctx, b, p) end
        return eval(ctx, b, p) - (A.defend - 1) * math.max(0, eval(ctx, b, q))
    end
    local function bonus(s)
        local v = 0
        if A.rot and s.mv.disc then v = v + A.rot end
        if A.cross and s.mv.cell then v = v + A.cross * (#(ctx.cellDiscs[s.mv.cell] or {}) - 1) end
        if A.collect then
            local most = 0
            for d = 1, ctx.nd do
                local sl, a, o = ctx.slots[d], 0, 0
                for i = 1, 6 do local x = s.b[sl[i]]; if x == p then a = a + 1 elseif x == q then o = o + 1 end end
                if o == 0 and a > most then most = a end
            end
            v = v + A.collect * most
        end
        if A.mirror and st.oppCell and s.mv.cell == ctx.mirror[st.oppCell] then v = v + 30 end
        return v
    end
    -- 후보: 형세 상위 width 수 + 인격이 좋아하는 수 몇 개 (멋 부릴 거리)
    for _, x in ipairs(safe) do x.e = ev(x.b); x.bo = bonus(x) end
    table.sort(safe, function(a, c) return a.e > c.e end)
    local cands, seen = {}, {}
    for i = 1, math.min(#safe, A.width or 24) do cands[#cands + 1] = safe[i]; seen[safe[i]] = true end
    if (A.tol or 0) > 0 then
        local byBonus = {}
        for _, x in ipairs(safe) do if x.bo > 0 and not seen[x] then byBonus[#byBonus + 1] = x end end
        table.sort(byBonus, function(a, c) return a.bo + a.e * 0.2 > c.bo + c.e * 0.2 end)
        for i = 1, math.min(6, #byBonus) do cands[#cands + 1] = byBonus[i] end
    end
    -- 2수 읽기: 상대의 최선 응수 뒤 형세
    local top = -1e9
    for _, s in ipairs(cands) do
        local worst = 1e9
        for k, rmv in ipairs(moves(ctx, s.b, q, st.last[q], s.mv.disc, st.broom[q])) do
            local nb = apply(ctx, s.b, rmv, q)
            local r = result(ctx, nb, q)
            local v = (r == q) and -1e6 or ((r == p) and 1e6 or ev(nb))
            if v < worst then worst = v end
            if k % 150 == 0 then coroutine.yield() end
        end
        s.v = worst + rnd() * (A.noise or 0)
        if s.v > top then top = s.v end
    end
    -- 최선에서 tol 안쪽인 수들 중 인격 점수가 가장 높은 수 (피에로 자기 얼굴: 그중 아무거나)
    local tol = A.tol or 0
    local pool = {}
    for _, s in ipairs(cands) do if s.v >= top - tol then pool[#pool + 1] = s end end
    if A.gamble then return pool[rnd(1, #pool)].mv end
    local best, bs = nil, -1e9
    for _, s in ipairs(pool) do
        local v = s.v + s.bo
        if v > bs then best, bs = s.mv, v end
    end
    return best
end

-- 엘프: 안전한 후보를 1수 형세로 추린 뒤 UCT(MCTS) — 각 후보에서 끝까지 둬 보는 판을 수천 번
local function rollout(ctx, b, p, last, rnd, maxPly)
    local cur = p
    for _ = 1, maxPly do
        -- 이 판에서 cur 가 말 하나만 놓아도 이기는 칸이 있으면 둠 (빠른 전술)
        -- 말 하나로 이기는 칸이 있으면 두고, 상대가 그런 칸을 가졌으면 막음 (빠른 전술)
        local winCell, blockCell
        for d = 1, ctx.nd do
            local sl, a, o, e = ctx.slots[d], 0, 0, nil
            for i = 1, 6 do local v = b[sl[i]]; if v == cur then a = a + 1 elseif v == 0 or v == 2 + cur then e = sl[i] else o = o + 1 end end
            if a == 5 and e then winCell = e; break end
            if o == 5 and e then blockCell = e end
        end
        local mv
        if winCell then mv = { cell = winCell }
        elseif blockCell and rnd() < 0.85 then mv = { cell = blockCell }
        else
            local empties = {}
            for c = 1, ctx.n do if b[c] == 0 or b[c] == 2 + cur then empties[#empties + 1] = c end end
            local full = (#empties == 0)
            mv = { cell = (not full) and empties[rnd(1, #empties)] or nil }
            if full or rnd() < 0.6 then
                local d = rnd(1, ctx.nd)
                if d ~= last[cur] and not (TWO and d == last[3 - cur]) then mv.disc = d; mv.steps = rnd(1, 5) end
            end
            if not mv.cell and not mv.disc then mv = nil end
        end
        if mv then
            b = apply(ctx, b, mv, cur)
            last[cur] = mv.disc
            local r = result(ctx, b, cur)
            if r then return r end
        end
        cur = 3 - cur
    end
    return 0.5
end

local function pickElf(ctx, st, rnd, budget)
    local win, safe = tactical(ctx, st, 40)
    if win then return win end
    if not safe or #safe == 0 then return nil end
    local p, q = st.p, 3 - st.p
    -- 후보 추리기: 1수 형세 상위 + 상대의 바로 이기는 위협을 남기지 않는 것은 이미 걸러짐
    for _, s in ipairs(safe) do s.e = eval(ctx, s.b, p) end
    table.sort(safe, function(a, c) return a.e > c.e end)
    local cands = {}
    for i = 1, math.min(#safe, 48) do
        local s = safe[i]
        cands[#cands + 1] = { mv = s.mv, b = s.b, last = s.last, n = 0, w = 0 }
    end
    if #cands == 1 then return cands[1].mv end
    local t0 = love and love.timer and love.timer.getTime() or os.clock()
    local now = function() return love and love.timer and love.timer.getTime() or os.clock() end
    local total, batch = 0, 0
    while now() - t0 < budget do
        -- UCB1 로 후보 고르기
        local best, bu = nil, -1e9
        for _, c in ipairs(cands) do
            local u
            if c.n == 0 then u = 1e9 + c.n
            else u = c.w / c.n + 1.2 * math.sqrt(math.log(total + 1) / c.n) end
            if u > bu then best, bu = c, u end
        end
        local last = { [1] = st.last[1], [2] = st.last[2] }
        last[p] = best.last
        local r = rollout(ctx, copy(best.b, ctx.n), q, last, rnd, math.max(0, math.min(30, st.left - 1)))   -- 50턴이 지나면 무승부
        best.n = best.n + 1
        best.w = best.w + ((r == p) and 1 or ((r == 0.5) and 0.5 or 0))
        total = total + 1
        batch = batch + 1
        if batch >= 60 then batch = 0; coroutine.yield() end
    end
    local pick, pn = cands[1], -1
    for _, c in ipairs(cands) do if c.n > pn then pick, pn = c, c.n end end      -- 가장 많이 둬 본(=가장 유망한) 수
    AI.lastStats = { rollouts = total, cands = #cands, rate = pick.n > 0 and pick.w / pick.n or 0 }
    return pick.mv
end

-- ---------------------------------------------------------------- 공개
-- game/geo 의 현재 판으로 생각 시작. 반환: coroutine (resume 할 때마다 조금씩 생각, 끝나면 수를 돌려줌)
-- extra = { broomRed, broomBlue, turn }  (빗자루 보유, 지금 턴 번호)
function AI.think(geo, owners, player, lastRed, lastBlue, level, rule, extra)
    TWO = true                                -- 전통·빗자루전 모두 두 원판 쉬기
    extra = extra or {}
    local ctx = makeCtx(geo)
    local b = {}
    for c = 1, ctx.n do
        local v = owners[c]
        b[c] = (v == "red") and 1 or ((v == "blue") and 2 or ((v == "swept_red") and 3 or ((v == "swept_blue") and 4 or 0)))
    end
    local st = { b = b, p = (player == "red") and 1 or 2, last = { [1] = lastRed, [2] = lastBlue },
                 broom = { [1] = extra.broomRed, [2] = extra.broomBlue }, left = 50 - (extra.turn or 1) + 1,
                 oppCell = extra.oppCell, style = extra.style and AI.STYLES[extra.style] or nil, shallow = extra.shallow }
    local rng = love and love.math and love.math.newRandomGenerator(os.time() + math.floor((os.clock() * 1000) % 1000)) or nil
    local rnd = function(a, c)
        if rng then if a then return rng:random(a, c) end; return rng:random() end
        if a then return math.random(a, c) end; return math.random()
    end
    return coroutine.create(function()
        if level == "novice" then return pickNovice(ctx, st, rnd)
        elseif level == "apprentice" then return pickApprentice(ctx, st, rnd)
        elseif level == "decent" then return pickDecent(ctx, st, rnd)
        elseif level == "pro" then
            if st.shallow then return pickPro(ctx, st, rnd) end
            return pickElf(ctx, st, rnd, AI.proBudget or 0.3)         -- 프로 정원사: 엘프와 같은 방식을 짧게 (한 수 약 0.3초)
        elseif level == "pro2" then return pickPro(ctx, st, rnd)          -- (시험용) 예전 프로: 2~3수 읽기
        elseif level == "artist" then return pickArtist(ctx, st, rnd, extra.persona)
        else return pickElf(ctx, st, rnd, AI.elfBudget or 2.2) end
    end)
end

-- 시험용
AI._internal = { evalPro = evalPro, forkScore = forkScore, deepSearch = deepSearch, tactical = tactical, makeCtx = makeCtx, apply = apply, moves = moves, result = result, eval = eval, canWinNow = canWinNow, full = full, count = count }

return AI
