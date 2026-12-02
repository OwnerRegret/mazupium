-- src/analysis.lua
-- ============================================================================
-- 돌아보기 [분석]: 한 분기의 모든 턴을 다시 읽어서
--   * 턴마다 승률 (PLAYER 1 기준, 0~1)
--   * 체스식 평가: !! 탁월 / ★ 최선 / ! 좋음 / ?! 아쉬움 / ? 실수 / ?? 블런더
--   * 플레이어별 정확도(%)
--   * 클로버의 최선 수: 고른 턴부터 양쪽이 가장 좋은 수만 둔 경로 → 새 분기로 저장
-- 계산은 코루틴으로 조금씩 (화면이 멈추지 않게). 형세 판단·수 만들기는 src/ai.lua 를 그대로 씀
-- ============================================================================

local AI      = require("src.ai")
local Records = require("src.records")
local I = AI._internal

local A = {}
A.TAGS = {
    brilliant = { mark = "!!", name = "탁월한 수", col = { 0.35, 0.85, 0.95 } },
    best      = { mark = "★",  name = "최선의 수", col = { 0.55, 0.90, 0.45 } },
    good      = { mark = "!",  name = "좋은 수",   col = { 0.75, 0.90, 0.60 } },
    inacc     = { mark = "?!", name = "아쉬움",    col = { 0.98, 0.85, 0.35 } },
    mistake   = { mark = "?",  name = "실수",      col = { 0.98, 0.60, 0.25 } },
    blunder   = { mark = "??", name = "블런더",    col = { 0.95, 0.30, 0.30 } },
}
A.ORDER = { "brilliant", "best", "good", "inacc", "mistake", "blunder" }

local WIN, LOSE = 1000, -1000

local function toB(ctx, owners)
    local b = {}
    local CODE = { red = 1, blue = 2, swept_red = 3, swept_blue = 4 }
    for c = 1, ctx.n do b[c] = CODE[owners[c]] or 0 end
    return b
end
local function toOwners(ctx, b)
    local o = {}
    local NAME = { "red", "blue", "swept_red", "swept_blue" }
    for c = 1, ctx.n do if b[c] ~= 0 then o[c] = NAME[b[c]] end end
    return o
end
local function pnum(pl) return (pl == "red") and 1 or 2 end
local function pname(n) return (n == 1) and "red" or "blue" end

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

-- 수를 둔 뒤 p 입장 점수: 이기면 WIN, 상대가 바로 이길 수 있으면 LOSE, 아니면 형세
local function scoreAfter(ctx, nb, p, lastQ, myDisc)
    local r = I.result(ctx, nb, p)
    if r == p then return WIN end
    if r == 3 - p then return LOSE end
    if I.canWinNow(ctx, nb, 3 - p, lastQ, myDisc) then return LOSE end
    return I.eval(ctx, nb, p)
end

local function sigmoid(x) return 1 / (1 + math.exp(-x / 45)) end

-- 한 분기 분석 (코루틴). res 에 차곡차곡 채움: res.turns[k] = { tag, loss, win (PLAYER1 승률), best = 수 }
function A.start(geo, branch)
    local res = { turns = {}, done = false, progress = 0, total = #branch.turns, acc = {}, counts = { red = {}, blue = {} } }
    res.co = coroutine.create(function()
        local ctx = I.makeCtx(geo)
        local turns = branch.turns
        local lossSum, nMoves = { red = 0, blue = 0 }, { red = 0, blue = 0 }
        for k, t in ipairs(turns) do
            local before = (k > 1) and turns[k - 1].owners or {}
            local b = toB(ctx, before)
            local p = pnum(t.player)
            local mine, theirs = locksBefore(turns, k, t.player)
            local ms = I.moves(ctx, b, p, mine, theirs, t.broom)
            -- 1) 모든 수의 형세 + 바로 이기는 수
            local cand, bestWin = {}, nil
            for i, mv in ipairs(ms) do
                local nb = I.apply(ctx, b, mv, p)
                if I.result(ctx, nb, p) == p then bestWin = mv; break end
                cand[#cand + 1] = { mv = mv, nb = nb, e = I.eval(ctx, nb, p) }
                if i % 120 == 0 then coroutine.yield() end
            end
            local best, bestMv
            if bestWin then best, bestMv = WIN, bestWin
            else
                -- 2) 형세가 좋은 순서로, 상대에게 바로 지지 않는 첫 수가 최선
                table.sort(cand, function(a, c) return a.e > c.e end)
                best = LOSE
                for i = 1, math.min(#cand, 40) do
                    local c = cand[i]
                    if not I.canWinNow(ctx, c.nb, 3 - p, theirs, c.mv.disc) then best, bestMv = c.e, c.mv; break end
                    if i % 4 == 0 then coroutine.yield() end
                end
                if not bestMv and cand[1] then bestMv = cand[1].mv end
            end
            -- 3) 실제로 둔 수
            local after = toB(ctx, t.owners)
            local actual = t.bloom and WIN or scoreAfter(ctx, after, p, theirs, t.discId)
            local beforeE = I.eval(ctx, b, p)
            local loss = math.max(0, best - actual)
            local tag
            if actual >= WIN then tag = (t.discId and beforeE < 60) and "brilliant" or "best"
            elseif best >= WIN or (actual <= LOSE and best > LOSE) then tag = "blunder"      -- 이길 수를 놓침 / 상대에게 바로 지는 수
            elseif loss <= 0.5 then tag = (t.discId and actual - beforeE > 30) and "brilliant" or "best"
            elseif loss <= 6 then tag = "good"
            elseif loss <= 20 then tag = "inacc"
            elseif loss <= 60 then tag = "mistake"
            else tag = "blunder" end
            -- 4) 승률 (PLAYER 1 = red 기준)
            local win
            if I.result(ctx, after, p) == p then win = (p == 1) and 1 or 0
            elseif actual <= LOSE then win = (p == 1) and 0.04 or 0.96
            else win = sigmoid(I.eval(ctx, after, 1)) end
            if t.bloom then win = (p == 1) and 1 or 0 end
            res.turns[k] = { tag = tag, loss = (best >= WIN and actual < WIN) and 200 or math.min(200, loss), win = win, best = bestMv }
            local pl = t.player
            res.counts[pl][tag] = (res.counts[pl][tag] or 0) + 1
            lossSum[pl] = lossSum[pl] + math.min(200, res.turns[k].loss); nMoves[pl] = nMoves[pl] + 1
            res.progress = k
            coroutine.yield()
        end
        for _, pl in ipairs({ "red", "blue" }) do
            res.acc[pl] = nMoves[pl] > 0 and math.floor(100 * math.exp(-(lossSum[pl] / nMoves[pl]) / 25) + 0.5) or nil
        end
        res.done = true
    end)
    return res
end

function A.step(res, budget)
    if not res or res.done or not res.co then return end
    local t0 = love.timer.getTime()
    while not res.done and coroutine.status(res.co) ~= "dead" and love.timer.getTime() - t0 < (budget or 0.008) do
        local ok, err = coroutine.resume(res.co)
        if not ok then print("분석 오류: " .. tostring(err)); res.done = true; res.err = err end
    end
end

-- 클로버의 최선 수: 분기 branch 의 턴 k 자리부터(그 턴을 대신해) 양쪽이 최선만 둔 경로 → 새 분기 (코루틴)
-- 클로버의 최선 수 한 수: extend 면 그 분기 끝에 한 턴을 더하고, 아니면 턴 k 앞에서 갈라진 새 분기에 턴 k 를 둠
function A.bestLine(geo, gameRec, branch, k, extend)
    local job = { done = false, plies = 0 }
    job.co = coroutine.create(function()
        local ctx = I.makeCtx(geo)
        local nb
        if extend then nb = branch
        else
            nb = Records.branchFrom(gameRec, branch, k - 1)
            nb.best = true                                  -- 돌아보기에서 "클로버의 최선 수"로 표시
            local used = {}
            for _, ob in ipairs(gameRec.branches) do if ob.name then used[ob.name] = true end end
            local no = 1
            while used["클로버의 조언 " .. no] do no = no + 1 end
            nb.name = "클로버의 조언 " .. no                 -- 분기 표기법에서 쓰는 이름
        end
        local turns = nb.turns
        k = #turns + 1
        local owners = (k > 1) and turns[k - 1].owners or {}
        local first = gameRec.first or "red"
        local second = (first == "red") and "blue" or "red"
        local saved = AI.elfBudget
        AI.elfBudget = 0.35                                 -- 한 수에 0.35초 (엘프 방식)
        for n = k, math.min(k, 50) do                       -- 한 수만
            local player = (n % 2 == 1) and first or second
            local mine, theirs = locksBefore(turns, n, player)
            local lastRed = (player == "red") and mine or theirs
            local lastBlue = (player == "blue") and mine or theirs
            local co = AI.think(geo, owners, player, lastRed, lastBlue, "elf", gameRec.rule, { turn = n })
            local mv
            while coroutine.status(co) ~= "dead" do
                local ok, v = coroutine.resume(co)
                if not ok then error(v) end
                if coroutine.status(co) == "dead" then mv = v else coroutine.yield() end
            end
            if not mv then break end
            local p = pnum(player)
            local b2 = I.apply(ctx, toB(ctx, owners), mv, p)
            owners = toOwners(ctx, b2)
            local r = I.result(ctx, b2, p)
            local bloom
            if r == p then
                for d = 1, ctx.nd do
                    local ok = true
                    for i = 1, 6 do if b2[ctx.slots[d][i]] ~= p then ok = false; break end end
                    if ok then bloom = d; break end
                end
            end
            local snap = {}
            for c, v in pairs(owners) do snap[c] = v end
            turns[#turns + 1] = { n = n, player = player, cell = mv.cell, discId = mv.disc, steps = mv.disc and mv.steps or 0,
                                  owners = snap, bloom = bloom, broom = mv.broom or nil }
            job.plies = job.plies + 1
            if r == p then nb.result = { winner = player, turns = #turns, disc = bloom }; break end
            if r then                                       -- 상대 원판이 꽉 참 → 상대가 자기 차례에 바로 꽃을 피움
                local q = pname(r)
                local disc
                for d = 1, ctx.nd do
                    local ok = true
                    for i = 1, 6 do if b2[ctx.slots[d][i]] ~= r then ok = false; break end end
                    if ok then disc = d; break end
                end
                nb.result = { winner = q, turns = #turns, disc = disc }
                break
            end
            if n == 50 then nb.result = { stalemate = true, turns = #turns } end
            coroutine.yield()
        end
        AI.elfBudget = saved
        Records.save()
        job.branch = nb
        job.done = true
    end)
    return job
end

return A
