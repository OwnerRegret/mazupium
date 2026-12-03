-- src/records.lua
-- ============================================================================
-- 기록 저장소 : 게임 → 분기(branch) → 턴(turn) 트리 + 설정
--   저장 위치: LÖVE 저장 폴더의 records.lua  (Windows exe: %APPDATA%\mazupium, love.exe 로 실행: %APPDATA%\LOVE\mazupium)
--   game   = { id, created, flowers={red=꽃id, blue=꽃id}, branches={...}, nextBranchId }
--   branch = { id, parent={branch=id, turn=k} | nil, turns={...}, result={winner,turns,disc} | nil }
--   turn   = { n, player, cell, discId, steps, owners={[칸]="red"|"blue"}, bloom, inherited }
--            owners = 그 턴이 끝난 뒤의 보드 상태(스냅샷)
--   분기: 어떤 턴 k 에서 "여기서부터" 를 누르면 새 branch 가 만들어지고,
--         1~k 턴은 복사(inherited=true), 이전 branch 는 그대로 남는다.
-- ============================================================================

local Records = {}

local FILE = "records.lua"

Records.data = {
    version    = 1,
    settings   = { fullscreen = false },
    nextGameId = 1,
    games      = {},
}

-- ---------------------------------------------------------------------------
-- 직렬화
-- ---------------------------------------------------------------------------
local function ser(v)
    local t = type(v)
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "0" end
        return string.format("%.14g", v)
    elseif t == "string" then
        return string.format("%q", v)
    elseif t == "boolean" then
        return tostring(v)
    elseif t == "table" then
        local parts = {}
        local n = #v
        for i = 1, n do parts[#parts+1] = ser(v[i]) end
        for k, val in pairs(v) do
            if not (type(k) == "number" and k >= 1 and k <= n and k == math.floor(k)) then
                local ks
                if type(k) == "string" then ks = "[" .. string.format("%q", k) .. "]"
                else ks = "[" .. string.format("%.14g", k) .. "]" end
                parts[#parts+1] = ks .. "=" .. ser(val)
            end
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "nil"
end

local function hasTurns(g)
    for _, b in ipairs(g.branches) do
        if #b.turns > 0 then return true end
    end
    return false
end

local function hasFS() return love and love.filesystem and love.filesystem.write end

function Records.load()
    if not (hasFS() and love.filesystem.getInfo and love.filesystem.getInfo(FILE)) then return end
    local ok, chunk = pcall(love.filesystem.load, FILE)
    if not ok or not chunk then return end
    local ok2, d = pcall(chunk)
    if not ok2 or type(d) ~= "table" then return end
    d.settings   = d.settings or {}
    if d.settings.fullscreen == nil then d.settings.fullscreen = false end
    -- (예전에는 여기서 bloomMul = 1.0 을 채워 넣어서, 켤 때마다 꽃 크기가 1.0(크게)으로 덮어써졌음 → 없앰)
    d.games      = d.games or {}
    d.nextGameId = d.nextGameId or (#d.games + 1)
    Records.data = d
end

function Records.save()
    if not hasFS() then return end
    local d = Records.data
    local out = { version = 1, settings = d.settings, nextGameId = d.nextGameId, games = {} }
    for _, g in ipairs(d.games) do
        if hasTurns(g) then out.games[#out.games+1] = g end
    end
    pcall(love.filesystem.write, FILE, "return " .. ser(out))
end

-- ---------------------------------------------------------------------------
-- 생성
-- ---------------------------------------------------------------------------
function Records.newGame(flowerIdRed, flowerIdBlue)
    local d = Records.data
    local g = {
        id = d.nextGameId, created = os.time(),
        flowers = { red = flowerIdRed, blue = flowerIdBlue },
        branches = {}, nextBranchId = 2,
    }
    d.nextGameId = d.nextGameId + 1
    local b = { id = 1, parent = nil, turns = {} }
    g.branches[1] = b
    d.games[#d.games+1] = g
    return g, b
end

-- 지우기 (돌아보기). 분기가 하나뿐이면 게임째 지움
function Records.deleteGame(game)
    for i, g in ipairs(Records.data.games) do
        if g == game then table.remove(Records.data.games, i); break end
    end
    Records.save()
end
function Records.deleteBranch(game, branch)
    if #game.branches <= 1 then Records.deleteGame(game); return "game" end
    for i, b in ipairs(game.branches) do
        if b == branch then table.remove(game.branches, i); break end
    end
    Records.save()
    return "branch"
end

function Records.branchFrom(game, srcBranch, k)
    local nt = {}
    for i = 1, k do
        local c = {}
        for kk, v in pairs(srcBranch.turns[i]) do c[kk] = v end
        c.inherited = true
        c.bloom = nil
        nt[i] = c
    end
    local b = { id = game.nextBranchId, parent = { branch = srcBranch.id, turn = k }, turns = nt }
    game.nextBranchId = game.nextBranchId + 1
    game.branches[#game.branches+1] = b
    return b
end

-- ---------------------------------------------------------------------------
-- 기보 텍스트  (flowers = { red=꽃, blue=꽃 })
-- ---------------------------------------------------------------------------
function Records.describe(geo, flowers, t)
    local lines = {}
    local f = flowers[t.player]
    lines[1] = string.format("턴 %d · %s", t.n, f and f.name or t.player)
    if t.conv then lines[#lines + 1] = "이식: 칸 " .. t.conv .. " 의 내 말을 상대 말로 바꿈" end
    if not t.cell then lines[#lines + 1] = "말 설치: 없음 (판이 가득 참)"
    elseif t.broom then lines[#lines + 1] = "빗자루: 칸 " .. t.cell .. " 의 상대 말을 쓸어 냄"
    else lines[#lines + 1] = "말 설치: 칸 " .. tostring(t.cell) end
    local function rot(did, st, label)
        if did and st and st ~= 0 then
            local disc = geo.discs[did]
            local deg = st * 60
            lines[#lines + 1] = string.format("%s: %s(%s) %s %d칸 (%d°)", label, disc.name, disc.key,
                deg > 0 and "시계" or "반시계", math.abs(st), math.abs(deg))
            return true
        end
        return false
    end
    local r1 = rot(t.discId, t.steps, t.disc2 and "원판 회전 ①" or "원판 회전")
    local r2 = rot(t.disc2, t.steps2, "원판 회전 ②")
    if not r1 and not r2 then lines[#lines + 1] = "원판 회전: 없음" end
    if t.tools then
        local names = { fork = "쇠스랑", hoe = "호미", broom = "빗자루" }
        local used = {}
        for _, k in ipairs({ "fork", "hoe", "broom" }) do if t.tools[k] then used[#used + 1] = names[k] end end
        if #used > 0 then lines[#lines + 1] = "도구: " .. table.concat(used, ", ") end
    end
    if t.bloom then
        local bd = geo.discs[t.bloom]
        lines[#lines+1] = "꽃 피우기: " .. (bd and bd.name or "")
    end
    return lines
end

return Records
