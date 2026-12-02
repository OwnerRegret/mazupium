-- src/coach_text.lua
-- ============================================================================
-- 클로버의 말 (스크립트). coach.lua 가 모은 사실(fact)을 문장으로 바꿈. love 에 의존하지 않음.
--   * 문장 자체는 src/coach_pools.lua 의 풀에 있음 (자리표시 {D} {M} 등). 여기는 어떤 사실을 어떤 순서로 말할지만 정함.
--   * "*...*" 는 초록색 강조 (튜토리얼 말풍선과 같은 표기)
--   * 같은 사실도 문장이 여러 개: pick(pool) 이 턴 번호로 골라서, 한 턴 동안은 바뀌지 않고 턴마다 달라짐
--   * 반환 = { lines = {문장...}, focus = { {type="disc"|"cell", id=} ... } }
-- 새 상황을 가르치고 싶으면: coach.lua 의 facts() 에 사실을 추가 → coach_pools.lua 에 풀 추가 → 여기 R[코드] 에 연결
-- ============================================================================

local Pools = require("src.coach_pools")
local Text = {}

-- ---------------------------------------------------------------- 도우미
-- 한글 받침 여부로 조사 고르기: josa("원판", "을", "를") → "을"
local function hasBatchim(word)
    local last = word:match("[%z\1-\127\194-\244][\128-\191]*$")
    if not last then return false end
    local b1, b2, b3 = last:byte(1, 3)
    if b1 and b2 and b3 and b1 >= 0xEA and b1 <= 0xED then
        local code = (b1 % 16) * 4096 + (b2 % 64) * 64 + (b3 % 64)
        if code >= 0xAC00 and code <= 0xD7A3 then return (code - 0xAC00) % 28 ~= 0 end
    end
    return false
end
function Text.josa(word, withB, noB) return hasBatchim(word) and withB or noB end

-- 턴 번호와 자리(salt)로 풀에서 하나 고름 (31 은 풀 크기와 겹치지 않는 소수라 턴마다 골고루 돌아감)
Text.seedOffset = 0
local function pick(pool, info, salt)
    local t = (info and info.pos and info.pos.turn) or 1
    local i = ((t * 31 + (salt or 0) * 17 + Text.seedOffset) % #pool) + 1
    return pool[i]
end
local function fill(s, v) return (s:gsub("{(%w+)}", function(k) local x = v[k]; return x ~= nil and tostring(x) or "" end)) end
local function T(pool, info, salt, v) return fill(pick(pool, info, salt), v or {}) end

local function hl(s) return "*" .. s .. "*" end
local function D(co, d) return hl(co:discName(d)) end
local function names(co, list)
    local o = {}
    for _, d in ipairs(list) do o[#o + 1] = hl(co:discName(d)) end
    return table.concat(o, ", ")
end
local function focusDisc(f, d) if d then f[#f + 1] = { type = "disc", id = d } end end
local function focusCell(f, c) if c then f[#f + 1] = { type = "cell", id = c } end end
local function dedupe(f)
    local seen, o = {}, {}
    for _, x in ipairs(f) do
        local k = x.type .. x.id
        if not seen[k] then seen[k] = true; o[#o + 1] = x end
    end
    return o
end

local HEAD = Pools.HEAD

-- ---------------------------------------------------------------- 이유 문장 (fact 코드별)
-- 각 항목은 (info, fact, focus) → 문장 하나 (또는 nil). 아래 ORDER 순서대로 중요한 것부터 최대 3개를 말함
local R = {}

R.WIN_NOW = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.WIN_NOW, info, 1, { D = D(info.coach, f.disc) })
end

R.MISSED_WIN = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.disc); focusCell(fo, f.ex.cell); focusDisc(fo, f.ex.disc)
    return T(Pools.MISSED_WIN, info, 2, { D = D(co, f.disc), M = hl(co:moveName(f.ex)) })
end

R.GAVE_FULL = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.GAVE_FULL, info, 3, { D = D(info.coach, f.disc) })
end

R.GAVE_WIN = function(info, f, fo)
    local co, mv = info.coach, info.mv
    focusDisc(fo, f.disc); focusCell(fo, f.opp.cell); focusDisc(fo, f.opp.disc)
    local v = { D = D(co, f.disc), M = hl(co:moveName(f.opp)) }
    if f.viaPlace or not mv.disc then return T(Pools.GAVE_WIN_PLACE, info, 4, v) end
    focusDisc(fo, mv.disc)
    v.R = D(co, mv.disc)
    return T(Pools.GAVE_WIN_ROT, info, 5, v)
end

R.DID_NOT_BLOCK = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.preDisc or f.disc); focusDisc(fo, f.disc); focusCell(fo, f.opp.cell)
    local v = { P = D(co, f.preDisc or f.disc), D = D(co, f.disc), M = hl(co:moveName(f.opp)) }
    if f.other then return T(Pools.DNB_OTHER, info, 6, v) end
    if f.placedIn then return T(Pools.DNB_PLACED, info, 7, v) end
    return T(Pools.DNB_PLAIN, info, 8, v)
end

R.NO_DEFENSE = function(info) return T(Pools.NO_DEFENSE, info, 9) end

R.HAD_DEFENSE = function(info, f, fo)
    local co = info.coach
    focusCell(fo, f.mv.cell); focusDisc(fo, f.mv.disc)
    return T(Pools.HAD_DEFENSE, info, 10, { M = hl(co:moveName(f.mv)) })
end

-- 바로 지진 않지만 상대의 다음 수가 너무 좋은 경우 (막기는 했는데 평가가 나쁜 이유)
R.OPP_REPLY = function(info, f, fo)
    local co = info.coach
    for _, d in ipairs(f.discs) do focusDisc(fo, d) end
    local tb = info.have and info.have.THREAT_BLOCKED
    local lead = ""
    if tb then lead = D(co, tb.preDisc) .. "은 풀었지만, " end
    local v = { M = hl(co:moveName(f.mv)), DS = names(co, f.discs) }
    local pool = f.forced and Pools.OPP_FORCED or (f.double and Pools.OPP_DOUBLE or Pools.OPP_PLAIN)
    return lead .. T(pool, info, 11, v)
end

-- 막으면서(또는 흩뜨리면서) 내 꽃도 키운 수
R.COMBO = function(info) return T(Pools.COMBO, info, 14) end

R.THREAT_BLOCKED = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.preDisc)
    return T(f.viaPlace and Pools.BLOCK_PLACE or Pools.BLOCK_ROT, info, f.viaPlace and 12 or 13, { P = D(co, f.preDisc) })
end

R.DOUBLE_THREAT = function(info, f, fo)
    local co = info.coach
    for _, d in ipairs(f.discs) do focusDisc(fo, d) end
    return T(Pools.DOUBLE_THREAT, info, 15, { DS = names(co, f.discs) })
end

R.THREAT_MADE = function(info, f, fo)
    local co = info.coach
    for _, d in ipairs(f.discs) do focusDisc(fo, d) end
    return T(Pools.THREAT_MADE, info, 16, { DS = names(co, f.discs) })
end

R.SCATTERED_OPP = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.d)
    return T(Pools.SCATTERED_OPP, info, 17, { D = D(co, f.d), O = f.o })
end

R.BUILT_MINE = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.d)
    return T(Pools.BUILT_MINE, info, 18, { D = D(co, f.d), A = f.a2, L = 6 - f.a2 })
end

R.BROKE_OWN = function(info, f, fo)
    local co = info.coach
    focusDisc(fo, f.d)
    local x = (f.o2 and f.o2 > 0) and pick(Pools.BROKE_OWN_X, info, 19) or ""
    return T(Pools.BROKE_OWN, info, 20, { D = D(co, f.d), A = f.a, X = x })
end

R.HELPED_OPP = function(info, f, fo)
    focusDisc(fo, f.d)
    return T(Pools.HELPED_OPP, info, 21, { D = D(info.coach, f.d), O = f.o2 })
end

R.PLACE_ON_BUILD = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.PLACE_ON_BUILD, info, 22, { D = D(info.coach, f.disc) })
end

R.PLACE_BLOCK = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.PLACE_BLOCK, info, 23, { D = D(info.coach, f.disc) })
end

R.PLACE_DEAD = function(info) return T(Pools.PLACE_DEAD, info, 24) end

R.PLACE_CELL = function(info, f, fo)
    focusCell(fo, f.cell)
    if f.kind == "cross3" then return T(Pools.CELL_CROSS3, info, 25) end
    if f.kind == "cross2" then return T(Pools.CELL_CROSS2, info, 26) end
    return T(Pools.CELL_EDGE, info, 27)
end

R.ROT_USELESS = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.ROT_USELESS, info, 28)
end

R.ROT_BAD = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.ROT_BAD, info, 29, { D = D(info.coach, f.disc) })
end

R.ROT_LOCKS_BUILD = function(info, f, fo)
    focusDisc(fo, f.disc)
    return T(Pools.ROT_LOCKS_BUILD, info, 30, { D = D(info.coach, f.disc) })
end

R.PHASE_FULL = function(info) return T(Pools.PHASE_FULL, info, 31) end
R.PHASE_WITHER = function(info) return T(Pools.PHASE_WITHER, info, 32) end

-- 말하는 순서 (앞일수록 중요)
local ORDER = { "WIN_NOW", "GAVE_FULL", "GAVE_WIN", "MISSED_WIN", "DID_NOT_BLOCK", "OPP_REPLY", "NO_DEFENSE", "HAD_DEFENSE",
    "THREAT_BLOCKED", "COMBO", "DOUBLE_THREAT", "THREAT_MADE", "SCATTERED_OPP", "BROKE_OWN", "HELPED_OPP", "BUILT_MINE",
    "PLACE_BLOCK", "ROT_BAD", "ROT_LOCKS_BUILD", "PLACE_ON_BUILD", "PLACE_DEAD", "ROT_USELESS", "PLACE_CELL", "PHASE_WITHER", "PHASE_FULL" }

-- 태그별로 꼭 필요한 근거만 (너무 길어지지 않게)
local MAX_REASONS = { brilliant = 3, best = 2, good = 2, inacc = 2, mistake = 3, blunder = 3 }
-- 이 태그에서는 말하지 않을 근거 (예: 좋은 수에 '돌려도 소용없어요' 같은 건 불필요)
local SKIP = {
    brilliant = { ROT_USELESS = true, PLACE_DEAD = true },
    best = { PLACE_DEAD = true },
    blunder = { PLACE_CELL = true, PLACE_ON_BUILD = true, THREAT_MADE = true, DOUBLE_THREAT = true, BUILT_MINE = true, HAD_DEFENSE = true, ROT_USELESS = true },
    mistake = { PLACE_CELL = true, THREAT_MADE = true, DOUBLE_THREAT = true, HAD_DEFENSE = true, ROT_USELESS = true },
    inacc = { HAD_DEFENSE = true },
}

-- ---------------------------------------------------------------- 더 좋은 수 한 줄
local function whyBest(info)
    local B = info.bestBy
    if not B then return nil end
    local key = "default"
    if B.WIN_NOW then key = "win"
    elseif B.THREAT_BLOCKED then key = B.THREAT_BLOCKED.viaPlace and "blockP" or "blockR"
    elseif B.DOUBLE_THREAT then key = "double"
    elseif B.THREAT_MADE then key = "threat"
    elseif B.SCATTERED_OPP then key = "scatter"
    elseif B.BUILT_MINE then key = "build"
    elseif B.PLACE_BLOCK then key = "pblock" end
    return pick(Pools.WHY[key], info, 33)
end

local TIP = Pools.TIP

-- ---------------------------------------------------------------- 공개: 해설
function Text.explain(info)
    local lines, focus = {}, {}
    local tag = info.tag
    if not info.quiet then lines[#lines + 1] = pick(HEAD[tag], info, 34) end
    local skip = {}
    for k, v in pairs(SKIP[tag] or {}) do skip[k] = v end
    local have = {}
    for _, f in ipairs(info.facts) do have[f.code] = f end
    info.have = have
    if (tag == "brilliant" or tag == "best" or tag == "good") and (have.THREAT_BLOCKED or have.SCATTERED_OPP or have.PLACE_BLOCK)
        and (have.THREAT_MADE or have.BUILT_MINE or have.DOUBLE_THREAT or have.PLACE_ON_BUILD) then
        have.COMBO = { code = "COMBO" }
    end
    if have.OPP_REPLY and have.THREAT_BLOCKED then skip.THREAT_BLOCKED = true end
    -- 서로 모순되거나 겹치는 말은 정리: 이긴 수·놓친 승리·허용한 패배가 있으면 그 얘기가 중심
    local drop = {}
    if have.WIN_NOW then
        for _, c in ipairs({ "BUILT_MINE", "THREAT_MADE", "DOUBLE_THREAT", "PLACE_CELL", "PLACE_ON_BUILD", "ROT_USELESS", "SCATTERED_OPP", "PLACE_BLOCK" }) do drop[c] = true end
    end
    if have.OPP_REPLY then
        for _, c in ipairs({ "SCATTERED_OPP", "PLACE_BLOCK", "BUILT_MINE", "THREAT_MADE", "DOUBLE_THREAT", "PLACE_ON_BUILD", "PLACE_CELL", "ROT_USELESS" }) do drop[c] = true end
    end
    if have.MISSED_WIN then
        for _, c in ipairs({ "BUILT_MINE", "THREAT_MADE", "DOUBLE_THREAT", "PLACE_CELL", "PLACE_ON_BUILD", "ROT_USELESS", "SCATTERED_OPP", "PLACE_BLOCK", "ROT_BAD" }) do drop[c] = true end
    end
    if have.GAVE_WIN or have.GAVE_FULL or have.DID_NOT_BLOCK then
        for _, c in ipairs({ "SCATTERED_OPP", "PLACE_BLOCK", "BUILT_MINE", "THREAT_BLOCKED", "THREAT_MADE", "DOUBLE_THREAT", "PLACE_CELL", "PLACE_ON_BUILD", "ROT_USELESS" }) do drop[c] = true end
    end
    for c in pairs(drop) do skip[c] = true end
    local used = 0
    local maxn = MAX_REASONS[tag] or 2
    for _, code in ipairs(ORDER) do
        local f = have[code]
        if f and R[code] and not skip[code] and used < maxn then
            local s = R[code](info, f, focus)
            if s then lines[#lines + 1] = s; used = used + 1 end
        end
    end
    -- 더 좋은 수 (평가가 좋지 않을 때)
    local mvx, bmx = info.mv, info.rate.bestMv
    local same = bmx and mvx and bmx.cell == mvx.cell and bmx.disc == mvx.disc and bmx.steps == mvx.steps
    if not info.quiet and (tag == "inacc" or tag == "mistake" or tag == "blunder") and bmx and not (same or (have.MISSED_WIN and bmx.cell == mvx.cell)) then
        local co, bm = info.coach, info.rate.bestMv
        local why = whyBest(info)
        lines[#lines + 1] = T(Pools.BETTER, info, 35, { M = hl(co:moveName(bm)), W = why and (" — " .. why .. ".") or "." })
        focusCell(focus, bm.cell); focusDisc(focus, bm.disc)
    end
    -- 한 줄 팁
    if info.quiet and #lines == 0 then lines[1] = pick(Pools.QUIET_FAIL, info, 36) end
    if used == 0 and (tag == "best" or tag == "good") then
        lines[#lines + 1] = pick(Pools.NO_SPECIAL, info, 37)
    end
    if not info.quiet and (tag == "blunder" or tag == "mistake") then
        lines[#lines + 1] = pick(TIP.general, info, 38)
    end
    return { lines = lines, focus = dedupe(focus) }
end

-- ---------------------------------------------------------------- 공개: 상대 수 짧은 해설
function Text.opp(info)
    local lines, focus = {}, {}
    local co, mv, by = info.coach, info.mv, info.by
    local O = Pools.OPP
    local head
    if by.WIN_NOW then head = pick(O.WIN_NOW, info, 50)
    elseif by.GAVE_FULL then head = pick(O.GAVE_FULL, info, 51)
    elseif by.DOUBLE_THREAT then head = pick(O.DOUBLE_THREAT, info, 52)
    elseif by.THREAT_MADE then head = pick(O.THREAT_MADE, info, 53)
    elseif by.THREAT_BLOCKED then head = pick(O.THREAT_BLOCKED, info, 54)
    elseif by.SCATTERED_OPP then head = pick(O.SCATTERED_OPP, info, 55)
    elseif by.BUILT_MINE then head = pick(O.BUILT_MINE, info, 56)
    elseif by.GAVE_WIN or by.DID_NOT_BLOCK then head = pick(O.GAVE_WIN, info, 57)
    end                                                          -- 특별한 게 없는 수는 군말 없이 수 이름만
    if head then lines[#lines + 1] = head end
    if by.THREAT_MADE then for _, d in ipairs(by.THREAT_MADE.discs) do focusDisc(focus, d) end end
    if by.GAVE_WIN then focusDisc(focus, by.GAVE_WIN.disc) end
    if by.DID_NOT_BLOCK then focusDisc(focus, by.DID_NOT_BLOCK.preDisc) end
    lines[#lines + 1] = "상대의 수: " .. hl(co:moveName(mv)) .. "."
    return { lines = lines, focus = dedupe(focus) }
end

-- ---------------------------------------------------------------- 공개: 조언 (내 차례 시작)
function Text.advise(info)
    local co, pos = info.coach, info.pos
    local lines, focus, kind = {}, {}, "plan"

    if #info.wins > 0 then
        kind = "win"
        local w = info.wins[1]
        focusDisc(focus, w.disc)
        lines[#lines + 1] = T(Pools.ADV_WIN, info, 40, { D = D(co, w.disc) })
        lines[#lines + 1] = "막히면 [힌트]를 눌러 보세요."
    elseif info.oppThreat then
        kind = "danger"
        local d = info.oppDisc
        focusDisc(focus, d)
        lines[#lines + 1] = T(Pools.ADV_DANGER, info, 41, { D = D(co, d) })
        if #info.safe == 0 then
            lines[#lines + 1] = pick(Pools.ADV_NODEF, info, 44)
        else
            local empty = {}
            local sl = co.ctx.slots[d]
            for i = 1, 6 do if pos.b[sl[i]] == 0 then empty[#empty + 1] = sl[i] end end
            if #empty > 0 then
                for _, c in ipairs(empty) do focusCell(focus, c) end
                lines[#lines + 1] = pick(Pools.ADV_DEFEND, info, 45)
            else
                lines[#lines + 1] = "빈 칸이 없으니 원판을 돌려서 상대 말을 흩뜨려야 해요."
            end
        end
    elseif not pos.b or info.empties == 0 then
        kind = "full"
        lines[#lines + 1] = pick(Pools.ADV_FULL, info, 46)
        if info.myBestDisc then
            focusDisc(focus, info.myBestDisc)
            lines[#lines + 1] = T(Pools.ADV_FULL_MINE, info, 47, { D = D(co, info.myBestDisc), A = info.myBestN })
        end
        if info.oppBestDisc and info.oppBestN >= 4 then
            focusDisc(focus, info.oppBestDisc)
            lines[#lines + 1] = T(Pools.ADV_FULL_OPP, info, 48, { D = D(co, info.oppBestDisc), A = info.oppBestN })
        end
    elseif info.myCount == 0 and info.oppCount == 0 then
        kind = "open"
        for _, c in ipairs(co.geo.cells) do
            if #(co.ctx.cellDiscs[c.id] or {}) >= 3 and #focus < 3 and pos.b[c.id] == 0 then focusCell(focus, c.id) end
        end
        lines[#lines + 1] = T(Pools.ADV_OPEN, info, 42)
    else
        kind = "plan"
        local told = false
        if info.oppBestDisc and info.oppBestN >= 3 and (not info.myBestDisc or info.oppBestN >= info.myBestN) then
            focusDisc(focus, info.oppBestDisc)
            lines[#lines + 1] = T(Pools.ADV_PLAN_OPP, info, 58, { D = D(co, info.oppBestDisc), A = info.oppBestN })
            told = true
        end
        if info.myBestDisc and info.myBestN >= 3 then
            focusDisc(focus, info.myBestDisc)
            lines[#lines + 1] = T(Pools.ADV_PLAN_MINE, info, 59, { D = D(co, info.myBestDisc), A = info.myBestN })
            told = true
        end
        if not told then lines[#lines + 1] = T(Pools.ADV_PLAN_NONE, info, 43) end
    end

    -- 잠금 알림
    local lk = {}
    if pos.mine then lk[#lk + 1] = D(co, pos.mine) .. " (내가 직전에 돌림)" end
    if pos.theirs and pos.theirs ~= pos.mine then lk[#lk + 1] = D(co, pos.theirs) .. " (상대가 방금 돌림)" end
    if #lk > 0 then lines[#lines + 1] = T(Pools.ADV_LOCK, info, 60, { L = table.concat(lk, ", ") }) end
    if (pos.turn or 0) >= 46 and kind ~= "win" then lines[#lines + 1] = R.PHASE_WITHER(info) end
    return { lines = lines, focus = dedupe(focus), kind = kind }
end

-- ---------------------------------------------------------------- 공개: 힌트
function Text.hint(info)
    local co, mv, by, level = info.coach, info.mv, info.by, info.level
    local lines, focus = {}, {}
    local H = Pools.HINT
    local pool
    if by.WIN_NOW then pool = H.win
    elseif by.THREAT_BLOCKED then pool = H.block
    elseif by.DOUBLE_THREAT then pool = H.double
    elseif by.THREAT_MADE then pool = H.threat
    elseif by.SCATTERED_OPP then pool = H.scatter
    elseif by.BUILT_MINE then pool = H.build
    elseif by.PLACE_BLOCK then pool = H.pblock
    else pool = H.default end
    lines[#lines + 1] = pick(pool, info, 61)
    if level >= 2 then
        focusCell(focus, mv.cell); focusDisc(focus, mv.disc)
        if mv.cell then lines[#lines + 1] = pick(Pools.HINT_CELL, info, 62) end
        if mv.disc then lines[#lines + 1] = pick(Pools.HINT_DISC, info, 63) else lines[#lines + 1] = pick(Pools.HINT_NODISC, info, 64) end
    end
    if level >= 3 then lines[#lines + 1] = T(Pools.HINT_ANS, info, 65, { M = hl(co:moveName(mv)) }) end
    return { lines = lines, focus = dedupe(focus) }
end

return Text
