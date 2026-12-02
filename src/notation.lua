-- src/notation.lua
-- ============================================================================
-- 기보 표기법 (순수 Lua, love 에 의존하지 않음 → lupa 로 시험). 자세한 설명: 기보_표기법.md
--
--   한 수 = [설치] - [회전]            예) 0b-3>2   0b   -3<1   0b-3>2#
--     설치  : 원판(0~6) + 칸(a~f)
--             원판 0 중앙, 1 상단, 2 우상, 3 우하, 4 하단, 5 좌하, 6 좌상 (중앙 다음 시계 방향)
--             칸 a 좌상, b 우상, c 좌, d 우, e 좌하, f 우하 (그 원판 안에서 글 읽는 순서)
--     회전  : 원판(0~6) + 방향(> 오른쪽=시계, < 왼쪽=반시계) + 칸 수(1~5, 한 칸 = 60도)
--     설치만 하면 회전을 생략, 돌리기만 하면 앞(설치)을 비움. 꽃을 피운 수는 끝에 #
--   같은 칸은 여러 원판에 걸쳐 있어 이름이 여러 개: 읽을 때는 모두 받고, 쓸 때는 번호가 가장 작은 원판 기준.
--   수순: 공백/쉼표로 이음. "1." 같은 번호는 무시. 선공은 빨강(PLAYER 1).
--   배치(퍼즐 판): "r:0a,0b,1c; b:2d,3e; lock:r3,b5; turn:r"
--   엔진의 원판 번호(disc id)는 1(중앙)~7 이고 표기법은 0~6. 엔진 id 순서는 우하→하단→좌하→좌상→상단→우상 (화면 y 가 아래로 커짐)이라
--   표기 번호와 다름: 아래 NUM_OF_ID / ID_OF_NUM 표로 바꿈
-- ============================================================================

local AI = require("src.ai")
local I = AI._internal

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local Notation = {}
Notation.__index = Notation

local LETTER_ANGLE = { a = 120, b = 60, c = 180, d = 0, e = 240, f = 300 }   -- 원판 중심 기준 칸의 각도(화면 위쪽이 90)
-- 엔진 원판 id ↔ 표기 번호 (표기: 0 중앙, 1 상단, 2 우상, 3 우하, 4 하단, 5 좌하, 6 좌상)
local NUM_OF_ID = { [1] = 0, [2] = 3, [3] = 4, [4] = 5, [5] = 6, [6] = 1, [7] = 2 }
local ID_OF_NUM = { [0] = 1, [1] = 6, [2] = 7, [3] = 2, [4] = 3, [5] = 4, [6] = 5 }
Notation.NUM_OF_ID, Notation.ID_OF_NUM = NUM_OF_ID, ID_OF_NUM
Notation.DISC_NAMES = { [0] = "중앙", "상단", "우상", "우하", "하단", "좌하", "좌상" }
Notation.LETTER_NAMES = { a = "좌상", b = "우상", c = "좌", d = "우", e = "좌하", f = "우하" }

function Notation.new(geo)
    local self = setmetatable({ geo = geo, ctx = I.makeCtx(geo) }, Notation)
    self.slotOf, self.nameOf = {}, {}          -- slotOf[원판번호][글자] = 칸 id,  nameOf[칸 id] = { "0b", "1d", ... }
    for di, d in ipairs(geo.discs) do
        local n = NUM_OF_ID[di]
        self.slotOf[n] = {}
        for _, c in ipairs(d.slots) do
            local cell = geo.cells[c]
            local ang = math.deg(atan2(-(cell.y - d.y), cell.x - d.x)) % 360
            for letter, target in pairs(LETTER_ANGLE) do
                local diff = math.abs(((ang - target + 180) % 360) - 180)
                if diff < 10 then
                    self.slotOf[n][letter] = c
                    self.nameOf[c] = self.nameOf[c] or {}
                    self.nameOf[c][#self.nameOf[c] + 1] = n .. letter
                end
            end
        end
    end
    for _, t in pairs(self.nameOf) do table.sort(t) end
    return self
end

-- ---------------------------------------------------------------- 칸
function Notation:cellName(cell)            -- 쓸 때: 번호가 가장 작은 원판 기준
    local t = self.nameOf[cell]
    return t and t[1] or nil
end
function Notation:cellNames(cell) return self.nameOf[cell] or {} end

function Notation:parseCell(s)
    local d, l = s:match("^([0-6])([a-f])$")
    if not d then return nil, "칸 표기가 아니에요: " .. tostring(s) end
    return self.slotOf[tonumber(d)][l]
end

-- ---------------------------------------------------------------- 한 수
-- mv = { cell = 칸 id|nil, disc = 엔진 원판 id|nil, steps = 1~5 (시계 방향 칸 수) }
local function rotText(disc, steps)
    local n = NUM_OF_ID[disc]
    if steps <= 3 then return n .. ">" .. steps end
    return n .. "<" .. (6 - steps)
end
Notation.rotText = rotText

function Notation:format(mv, bloom)
    local place = mv.cell and self:cellName(mv.cell) or ""
    local rot = ""
    if mv.disc and mv.steps and mv.steps % 6 ~= 0 then rot = rotText(mv.disc, mv.steps % 6) end
    local s = (rot == "") and place or (place .. "-" .. rot)
    if s == "" then s = "-" end
    return s .. (bloom and "#" or "")
end

function Notation:parseMove(tok)
    local bloom = tok:sub(-1) == "#"
    local s = bloom and tok:sub(1, -2) or tok
    local placeS, rotS = s:match("^([^-]*)%-(.*)$")
    if not placeS then placeS, rotS = s, "" end
    local mv = { bloom = bloom or nil }
    if placeS ~= "" then
        local c, err = self:parseCell(placeS)
        if not c then return nil, err or ("없는 칸: " .. placeS) end
        mv.cell = c
    end
    if rotS ~= "" then
        local d, dir, k = rotS:match("^([0-6])([<>])([1-5])$")
        if not d then return nil, "회전 표기가 아니에요: " .. rotS end
        k = tonumber(k)
        mv.disc = ID_OF_NUM[tonumber(d)]
        mv.steps = (dir == ">") and k or (6 - k) % 6
        if mv.steps == 0 then mv.disc, mv.steps = nil, nil end
    end
    if not mv.cell and not mv.disc then return nil, "빈 수: " .. tok end
    return mv
end

-- "1. 0b-3>2, 1c 2. -3<1" → { mv, ... }  (실패하면 nil, 오류, 몇 번째 수)
function Notation:parseMoves(str)
    local out = {}
    for tok in str:gsub(",", " "):gmatch("%S+") do
        if not tok:match("^%d+%.$") then
            local mv, err = self:parseMove(tok)
            if not mv then return nil, err, #out + 1 end
            out[#out + 1] = mv
        end
    end
    return out
end

function Notation:formatMoves(moves)
    local out = {}
    for i, mv in ipairs(moves) do
        local t = self:format(mv, mv.bloom)
        out[#out + 1] = (i % 2 == 1) and (math.floor((i + 1) / 2) .. ". " .. t) or t
    end
    return table.concat(out, " ")
end

-- ---------------------------------------------------------------- 판 만들기
local NAME = { "red", "blue" }
local function boardToOwners(ctx, b)
    local o = {}
    for c = 1, ctx.n do if b[c] ~= 0 then o[c] = NAME[b[c]] end end
    return o
end

-- 수순을 처음부터 두어 보기. 반환: pos(코치 형식), turns(게임 기록 형식)  /  실패: nil, 오류, 몇 번째 수
function Notation:play(str)
    local moves, err, at = self:parseMoves(str)
    if not moves then return nil, err, at end
    local ctx = self.ctx
    local b = {}
    for c = 1, ctx.n do b[c] = 0 end
    local last = {}                                -- 각자 직전 턴에 돌린 원판
    local turns, p, ended, winner = {}, 1, false, nil
    for i, mv in ipairs(moves) do
        if ended then return nil, "꽃이 핀 뒤에는 둘 수 없어요", i end
        local q = 3 - p
        local legal = false
        for _, m in ipairs(I.moves(ctx, b, p, last[p], last[q])) do
            if m.cell == mv.cell and m.disc == mv.disc and m.steps == mv.steps then legal = true; break end
        end
        if not legal then return nil, "둘 수 없는 수예요: " .. self:format(mv), i end
        b = I.apply(ctx, b, mv, p)
        last[p] = mv.disc
        turns[#turns + 1] = { n = i, player = NAME[p], cell = mv.cell, discId = mv.disc, steps = mv.disc and mv.steps or 0,
                              owners = boardToOwners(ctx, b), bloom = mv.bloom }
        local rr = I.result(ctx, b, p)
        if mv.bloom or rr then ended = true; winner = NAME[mv.bloom and p or rr] end
        p = q
    end
    local nextP = (#turns % 2 == 0) and 1 or 2
    return { b = b, p = nextP, mine = last[nextP], theirs = last[3 - nextP], turn = #turns + 1,
             owners = boardToOwners(ctx, b), ended = ended, winner = winner }, turns
end

-- ---------------------------------------------------------------- 배치
-- "r:0a,0b; b:2d; lock:r3,b5; turn:b" → pos
function Notation:setup(str)
    local ctx = self.ctx
    local b = {}
    for c = 1, ctx.n do b[c] = 0 end
    local lockR, lockB, p = nil, nil, 1
    for part in (str .. ";"):gmatch("%s*([^;]-)%s*;") do
        local key, body = part:match("^(%a+)%s*:%s*(.*)$")
        if key then
            if key == "r" or key == "b" then
                for tok in body:gsub(",", " "):gmatch("%S+") do
                    local c, err = self:parseCell(tok)
                    if not c then return nil, err or ("없는 칸: " .. tok) end
                    if b[c] ~= 0 then return nil, "같은 칸에 두 번: " .. tok end
                    b[c] = (key == "r") and 1 or 2
                end
            elseif key == "lock" then
                for tok in body:gsub(",", " "):gmatch("%S+") do
                    local who, d = tok:match("^([rb])([0-6])$")
                    if not who then return nil, "잠금 표기가 아니에요: " .. tok end
                    if who == "r" then lockR = ID_OF_NUM[tonumber(d)] else lockB = ID_OF_NUM[tonumber(d)] end
                end
            elseif key == "turn" then
                p = body:match("^b") and 2 or 1
            else
                return nil, "모르는 항목: " .. key
            end
        end
    end
    local mine, theirs = lockR, lockB
    if p == 2 then mine, theirs = lockB, lockR end
    local cnt = 0
    for c = 1, ctx.n do if b[c] ~= 0 then cnt = cnt + 1 end end
    return { b = b, p = p, mine = mine, theirs = theirs, turn = cnt + 1, owners = boardToOwners(ctx, b) }
end

-- pos → 배치 문자열 (setup 의 반대)
function Notation:formatSetup(pos)
    local r, bl = {}, {}
    for c = 1, self.ctx.n do
        if pos.b[c] == 1 then r[#r + 1] = self:cellName(c) elseif pos.b[c] == 2 then bl[#bl + 1] = self:cellName(c) end
    end
    local parts = { "r:" .. table.concat(r, ","), "b:" .. table.concat(bl, ",") }
    local lockR, lockB = pos.mine, pos.theirs
    if pos.p == 2 then lockR, lockB = pos.theirs, pos.mine end
    local lk = {}
    if lockR then lk[#lk + 1] = "r" .. NUM_OF_ID[lockR] end
    if lockB then lk[#lk + 1] = "b" .. NUM_OF_ID[lockB] end
    if #lk > 0 then parts[#parts + 1] = "lock:" .. table.concat(lk, ",") end
    if pos.p == 2 then parts[#parts + 1] = "turn:b" end
    return table.concat(parts, "; ")
end

-- ---------------------------------------------------------------------------
-- 보드 표기법 (손실 방지형): "살구꽃-클로버 1abcdeF 2aCE 3Ad 4C 5ACEF 6abdE 0aBD p-0"
--   꽃 이름 : 앞(선공, 소문자) - 뒤(후공, 대문자). 생략 가능
--   원판별  : 원판 번호 + 말이 있는 칸 글자. 소문자 = 선공 말, 대문자 = 후공 말
--             여러 원판에 걸친 칸은 걸친 원판마다 적혀서 서로 검산이 됨 (일부만 적어도 읽힘)
--   결계    : p손상-온전   p  /  p1  /  p-2  /  p1-2   (손상 = 다음에 둘 사람이 직전에 돌린 원판, 온전 = 상대가 직전에 돌린 원판)
-- parseBoard → pos, warns  (warns: 서로 어긋난 칸 / 말 수 이상)
function Notation:parseBoard(str)
    local ctx, votes, warns = self.ctx, {}, {}
    local dmg, intact
    for tok in str:gmatch("%S+") do
        local d = tok:match("^([0-6])%a+$")
        if d then
            for ch in tok:sub(2):gmatch(".") do
                local c = self:parseCell(d .. ch:lower())
                if not c then warns[#warns + 1] = "알 수 없는 칸: " .. d .. ch
                else
                    local who = ch:match("%l") and 1 or 2
                    local v = votes[c]
                    if not v then v = { 0, 0, names = {} }; votes[c] = v end
                    v[who] = v[who] + 1
                    v.names[#v.names + 1] = d .. ch
                end
            end
        elseif tok:match("^p") then
            local a, b = tok:match("^p(%d?)%-?(%d?)$")
            if a == nil then warns[#warns + 1] = "결계 표기를 읽지 못했어요: " .. tok
            else
                if a ~= "" then dmg = ID_OF_NUM[tonumber(a)] end
                if b ~= "" then intact = ID_OF_NUM[tonumber(b)] end
            end
        end
    end
    local b, n1, n2 = {}, 0, 0
    for c = 1, ctx.n do
        local v = votes[c]
        b[c] = 0
        if v then
            if v[1] > 0 and v[2] > 0 then
                warns[#warns + 1] = "칸이 어긋나요: " .. table.concat(v.names, " ")
            end
            if v[1] > v[2] then b[c] = 1 elseif v[2] > v[1] then b[c] = 2 end
        end
        if b[c] == 1 then n1 = n1 + 1 elseif b[c] == 2 then n2 = n2 + 1 end
    end
    if not (n1 == n2 or n1 == n2 + 1) then warns[#warns + 1] = ("말 수가 이상해요: 선공 %d, 후공 %d"):format(n1, n2) end
    local p = (n1 == n2) and 1 or 2
    return { b = b, p = p, mine = dmg, theirs = intact, turn = n1 + n2 + 1, owners = boardToOwners(ctx, b) }, warns
end

-- pos → 보드 표기법 (flowerA, flowerB 는 꽃 이름. 없으면 생략)
function Notation:formatBoard(pos, flowerA, flowerB)
    local ctx, parts = self.ctx, {}
    if flowerA and flowerB then parts[1] = flowerA .. "-" .. flowerB end
    local order = { 1, 2, 3, 4, 5, 6, 0 }
    for _, d in ipairs(order) do
        local ls = {}
        for c = 1, ctx.n do
            if pos.b[c] ~= 0 then
                for _, nm in ipairs(self:cellNames(c)) do
                    if nm:sub(1, 1) == tostring(d) then
                        local ch = nm:sub(2)
                        ls[#ls + 1] = (pos.b[c] == 1) and ch or ch:upper()
                    end
                end
            end
        end
        table.sort(ls, function(x, y) return x:lower() < y:lower() end)
        if #ls > 0 then parts[#parts + 1] = d .. table.concat(ls) end
    end
    parts[#parts + 1] = "p" .. (pos.mine and NUM_OF_ID[pos.mine] or "") .. ((pos.theirs and "-" .. NUM_OF_ID[pos.theirs]) or "")
    return table.concat(parts, " ")
end

-- ---------------------------------------------------------------------------
-- 기보 (한 판 전체) : 꽃 이름 + 수순
--   정식:  p1 살구꽃 p2 클로버
--          1.0a-3>2
--          2.0b-2<1
--   약식:  p1살구꽃p2클로버;0a-3>2;0b-2<1     (띄어쓰기는 읽을 때 무시)
-- turns = 게임 기록의 turns (cell / discId / steps / bloom)
function Notation:turnMove(t)
    local mv = { cell = t.cell, disc = t.discId, steps = t.discId and ((t.steps or 0) % 6) or nil }
    if mv.disc and mv.steps == 0 then mv.disc, mv.steps = nil, nil end
    return mv
end

function Notation:formatGame(turns, nameA, nameB, short, upto)
    local n = math.min(upto or #turns, #turns)
    local ms = {}
    for i = 1, n do ms[i] = self:format(self:turnMove(turns[i]), turns[i].bloom ~= nil) end
    local head = "p1" .. (short and "" or " ") .. (nameA or "") .. (short and "" or " ") .. "p2" .. (short and "" or " ") .. (nameB or "")
    if short then return head .. ";" .. table.concat(ms, ";") end
    local lines = { head }
    for i, m in ipairs(ms) do lines[#lines + 1] = i .. "." .. m end
    return table.concat(lines, "\n")
end

-- ---------------------------------------------------------------------------
-- 분기 (기보 표기법 확장. 문법은 00 md/계획/분기_표기법_계획.md)
--   :이름-부모.to;   이름·부모는 숫자(따옴표 없이)나 '문자열', 부모가 본선이면 생략 (:이름-to;)
--   to = 새 분기의 첫 수 번호 (부모 세계의 앞 to-1 수를 물려받음). 번호는 갈라진 뒤에도 원래 번호대로 이어짐.
--   머리 다음에 그 분기가 새로 둔 수들이 이어지고, 다음 머리가 나오면 그 분기는 끝남. 본선은 머리 없이 맨 앞.
--   예)  p1살구꽃p2클로버;0a-3>2;0b-2<1;0c-1>1;:2-2;0d-1>1;:'클로버의 조언 1'-2.3;0e-2>1
-- ---------------------------------------------------------------------------
local function quoteName(nm) if nm:match("^%d+$") then return nm end return "'" .. nm .. "'" end

-- 분기 이름을 지을 때 쓰는 검사 → true | false, 이유
function Notation.checkBranchName(name)
    if type(name) ~= "string" or name == "" then return false, "분기 이름이 비어 있어요." end
    if name:find("'", 1, true) then return false, "분기 이름에는 작은따옴표(')를 쓸 수 없어요." end
    if name:find("%c") then return false, "분기 이름에 줄바꿈 같은 제어 문자는 쓸 수 없어요." end
    if name == "1" then return false, "1 은 본선 이름이에요." end
    return true
end

-- 기록(Records)의 분기들 → 분기 표기를 붙인 한 판 기보.
--   branches = { {id, name?, parent={branch=id, turn=k}|nil, turns={...}}, ... }  (id 1 = 본선)
--   이름은 b.name (없거나 쓸 수 없거나 다른 분기 번호와 겹치면 번호). 부모를 찾을 수 없는 분기는 처음부터 다 적음(:이름-1;)
function Notation:formatTree(branches, nameA, nameB, short)
    local byId = {}
    for _, b in ipairs(branches) do byId[b.id] = b end
    local main = byId[1] or branches[1]
    if not main then return "" end
    local reserved, nameOf, usedCustom = {}, {}, {}
    for _, b in ipairs(branches) do reserved[tostring(b.id)] = true end
    for _, b in ipairs(branches) do
        if b ~= main then
            local nm = b.name
            if nm and Notation.checkBranchName(nm) and not reserved[nm] and not usedCustom[nm] then usedCustom[nm] = true
            else nm = tostring(b.id) end
            nameOf[b] = nm
        end
    end
    local order, done = {}, {}
    local function emit(b)
        if done[b] then return end
        done[b] = true
        local par = b.parent and byId[b.parent.branch]
        if par and par ~= b then emit(par) end
        order[#order + 1] = b
    end
    emit(main)
    local sorted = {}
    for _, b in ipairs(branches) do sorted[#sorted + 1] = b end
    table.sort(sorted, function(a, c) return a.id < c.id end)
    for _, b in ipairs(sorted) do emit(b) end

    local items = {}
    for _, b in ipairs(order) do
        local from = 0
        if b ~= main then
            local par = b.parent and byId[b.parent.branch]
            local k = b.parent and b.parent.turn or 0
            if par and par ~= b and k <= #par.turns then
                from = k
                items[#items + 1] = ":" .. quoteName(nameOf[b]) .. "-" .. ((par == main) and "" or (quoteName(nameOf[par]) .. ".")) .. (k + 1)
            else
                items[#items + 1] = ":" .. quoteName(nameOf[b]) .. "-1"
            end
        end
        for i = from + 1, #b.turns do
            local t = b.turns[i]
            items[#items + 1] = (short and "" or (i .. ".")) .. self:format(self:turnMove(t), t.bloom ~= nil)
        end
    end
    local sp = short and "" or " "
    local head = "p1" .. sp .. (nameA or "") .. sp .. "p2" .. sp .. (nameB or "")
    if short then return head .. ";" .. table.concat(items, ";") end
    local lines = { head }
    for _, it in ipairs(items) do lines[#lines + 1] = (it:sub(1, 1) == ":") and (it .. ";") or it end
    return table.concat(lines, "\n")
end

-- → { p1, p2, moves = { mv... }, text = { "0a-3>2", ... },            (본선)
--     branches = { { name, parent = 이름|nil(본선), to, moves, text (이 분기가 새로 둔 수), full (앞 to-1 수 + 새 수 기보 글자) } ... } } | nil, 오류, 위치
function Notation:parseGame(str)
    local s = (str:gsub("\r", ""))
    local i, n = 1, #s
    local p1, p2
    if s:match("^%s*p1") then
        local line = s:match("^[^;\n]*")
        local a, b = line:match("^%s*p1%s*(.-)%s*p2%s*(.-)%s*$")
        if a then p1, p2, i = a, b, #line + 1 end
    end
    local out = { p1 = p1, p2 = p2, moves = {}, text = {}, branches = {} }
    out.full = out.text
    local cur, byName = out, {}
    local function fail(msg, at) return nil, msg, at end
    while i <= n do
        local c = s:sub(i, i)
        if c == ";" or c == "," or c:match("%s") then
            i = i + 1
        elseif c == ":" then
            local at = i
            i = i + 1
            local function readName(what)
                if s:sub(i, i) == "'" then
                    local j = s:find("'", i + 1, true)
                    if not j then return nil, "따옴표가 닫히지 않았어요 (" .. what .. ")" end
                    local nm = s:sub(i + 1, j - 1)
                    if nm == "" then return nil, what .. " 이(가) 비어 있어요" end
                    i = j + 1
                    return nm
                end
                local d = s:match("^%d+", i)
                if not d then return nil, what .. " 이(가) 필요해요 (숫자, 또는 작은따옴표로 닫은 글자)" end
                i = i + #d
                return d
            end
            local name, e = readName("분기 이름")
            if not name then return fail(e, at) end
            if s:sub(i, i) ~= "-" then return fail("분기 이름 뒤에는 - 가 와야 해요: " .. name, at) end
            i = i + 1
            local parent, to
            if s:sub(i, i) == "'" then
                local pn, e2 = readName("부모 이름")
                if not pn then return fail(e2, at) end
                if s:sub(i, i) ~= "." then return fail("부모 이름 뒤에는 .(갈라지는 수 번호)가 와야 해요", at) end
                i = i + 1
                local d = s:match("^%d+", i)
                if not d then return fail("갈라지는 수 번호가 필요해요", at) end
                i = i + #d
                parent, to = pn, tonumber(d)
            else
                local d = s:match("^%d+", i)
                if not d then return fail("부모 이름이나 갈라지는 수 번호가 필요해요", at) end
                i = i + #d
                if s:sub(i, i) == "." then
                    i = i + 1
                    local d2 = s:match("^%d+", i)
                    if not d2 then return fail("갈라지는 수 번호가 필요해요", at) end
                    i = i + #d2
                    parent, to = d, tonumber(d2)
                else
                    to = tonumber(d)
                end
            end
            local nx = s:sub(i, i)
            if nx == ";" then i = i + 1 elseif nx ~= "" and not nx:match("%s") then return fail("분기 머리 끝에는 ; 가 와야 해요", at) end
            if name == "1" then return fail("분기 이름 1 은 본선이에요", at) end
            if byName[name] then return fail("같은 이름의 분기가 이미 있어요: " .. name, at) end
            local par
            if parent == nil or parent == "1" then par = out
            else
                par = byName[parent]
                if not par then return fail("존재하지 않는 부모 분기예요: " .. parent, at) end
            end
            local plen = (par == out) and #out.moves or ((par.to - 1) + #par.moves)
            if to < 1 or to > plen + 1 then
                return fail(string.format("갈라지는 수 번호 %d 이(가) 부모 수 범위(1~%d)를 벗어났어요: %s", to, plen + 1, name), at)
            end
            local b = { name = name, parent = (par ~= out) and par.name or nil, to = to, moves = {}, text = {}, full = {} }
            for k = 1, to - 1 do b.full[k] = par.full[k] end
            byName[name] = b
            out.branches[#out.branches + 1] = b
            cur = b
        else
            local tok = s:match("^[^;,%s]+", i)
            i = i + #tok
            if not tok:match("^%d+%.$") then
                local mt = (tok:gsub("^%d+%.", ""))
                local mv, e = self:parseMove(mt)
                if not mv then return nil, (cur ~= out and ("분기 " .. cur.name .. ": ") or "") .. tostring(e), #cur.moves + 1 end
                cur.moves[#cur.moves + 1] = mv
                cur.text[#cur.text + 1] = mt
                if cur ~= out then cur.full[#cur.full + 1] = mt end
            end
        end
    end
    return out
end

-- 한 판 기보를 처음 판부터 그대로 둬 보며 검증 (본선만) → pos, turns | nil, 오류, 몇 번째 수
function Notation:playGame(str)
    local g, err, at = self:parseGame(str)
    if not g then return nil, err, at end
    return self:play(table.concat(g.text, " "))
end

-- 본선과 모든 분기를 각각 처음 판부터 두어 검증
--   → { main = { pos, turns }, branches = { { name, parent, to, pos, turns }, ... } } | nil, 오류, 위치
function Notation:playTree(str)
    local g, err, at = self:parseGame(str)
    if not g then return nil, err, at end
    local pos, turns, at1 = self:play(table.concat(g.text, " "))     -- 실패하면 nil, 오류 글, 몇 번째 수
    if not pos then return nil, "본선: " .. tostring(turns), at1 end
    local res = { main = { pos = pos, turns = turns }, branches = {} }
    for _, b in ipairs(g.branches) do
        local bp, bt, bat = self:play(table.concat(b.full, " "))
        if not bp then return nil, "분기 " .. b.name .. ": " .. tostring(bt), bat end
        res.branches[#res.branches + 1] = { name = b.name, parent = b.parent, to = b.to, pos = bp, turns = bt }
    end
    return res
end

return Notation
