-- src/configio.lua
-- ============================================================================
-- config 불러오기 / 내보내기
--   1) src/config.lua 의 예비값
--   2) config/default.json  (게임 폴더) ← 기본 config 파일
--   3) config/user.json     (LÖVE 저장 폴더) ← 게임 안 [세부 설정]에서 바꾼 값 (자동 저장)
--   내보내기: 저장 폴더 config/export_날짜.json + 클립보드
--   불러오기: config 폴더의 .json 목록 / 클립보드 / 창에 파일 끌어다 놓기
-- ============================================================================

local json   = require("src.json")
local Config = require("src.config")

local CIO = { DEFAULT = "config/default.json", USER = "config/user.json", onChange = nil, message = nil }

local function copyData(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do
        if type(x) ~= "function" then t[k] = copyData(x) end
    end
    return t
end

-- JSON 에 들어갈 값만 (함수 제외, font 제외)
function CIO.snapshot()
    local t = copyData(Config)
    t.font = nil
    return t
end

-- src 를 Config 에 합치기: 이미 있는 키만, 함수는 건드리지 않음
local function merge(dst, src, path, warn)
    for k, v in pairs(src) do
        local d = dst[k]
        local p = path .. "." .. tostring(k)
        if type(d) == "function" then
            -- 무시
        elseif d == nil then
            warn[#warn + 1] = p .. " (모르는 항목)"
        elseif type(d) == "table" and type(v) == "table" and not json.isArray(d) then
            merge(d, v, p, warn)
        elseif type(d) == type(v) or (type(d) == "string" and type(v) == "number") or (type(d) == "number" and type(v) == "string") then
            dst[k] = copyData(v)
        else
            warn[#warn + 1] = p .. " (형식이 다름)"
        end
    end
end

local pristine

-- 두 값이 같은가 (표는 안쪽까지)
local function same(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- cur 중 base 와 다른 것만 (user.json 에는 바꾼 값만 저장 → default.json 을 고치면 나머지는 그대로 따라감)
local function diff(cur, base)
    if type(cur) ~= "table" or type(base) ~= "table" or json.isArray(cur) then
        if same(cur, base) then return nil end
        return copyData(cur)
    end
    local out, any = {}, false
    for k, v in pairs(cur) do
        local d = diff(v, base[k])
        if d ~= nil then out[k] = d; any = true end
    end
    return any and out or nil
end

local function readFile(path)
    if not love.filesystem.getInfo(path) then return nil end
    return love.filesystem.read(path)
end

function CIO.applyText(text, label, fix)
    local data, err = json.decode(text or "")
    if type(data) ~= "table" then
        CIO.message = (label or "config") .. " 읽기 실패: " .. tostring(err)
        return false
    end
    local old = (data._format == nil)
    data._format = nil
    if fix then fix(data, old) end
    local warn = {}
    merge(Config, data, "", warn)
    CIO.message = (label or "config") .. " 불러옴" .. (#warn > 0 and (" (무시한 항목 " .. #warn .. "개)") or "")
    if CIO.onChange then CIO.onChange() end
    return true
end

local lastMod, watchT = nil, 0
local function userMod()
    local info = love.filesystem.getInfo(CIO.USER)
    return info and info.modtime or nil
end

function CIO.init()
    pristine = CIO.snapshot()
    local d = readFile(CIO.DEFAULT)
    if d then CIO.applyText(d, "default.json") end
    CIO.base = CIO.snapshot()          -- 기본값 (default.json 까지). 세부 설정에서 항목별 되돌리기·조절 단위에 씀
    local u = readFile(CIO.USER)
    if u then
        local ok, data = pcall(json.decode, u)
        if ok and type(data) == "table" and data._format == nil then
            -- 예전 user.json 은 모든 값을 통째로 저장해서, default.json 을 고쳐도 반영이 안 됐음
            -- (버그로 꽃 크기 bloom.mul 이 1.0 으로 들어가 있기도 했음) → 따로 보관하고 default.json 기준으로 새로 시작
            love.filesystem.write("config/user_old_backup.json", u)
            love.filesystem.write(CIO.USER, json.encode({ _format = 2 }))
        else
            CIO.applyText(u, "user.json")
        end
    end
    lastMod = userMod()
    CIO.message = nil
end

function CIO.saveUser()
    love.filesystem.createDirectory("config")
    local d = diff(CIO.snapshot(), CIO.base or {}) or {}
    d._format = 2                -- 바꾼 값만 들어 있는 새 형식
    love.filesystem.write(CIO.USER, json.encode(d))
    lastMod = userMod()          -- 내가 저장한 것은 '외부 편집'으로 착각하지 않게
end

-- 외부 편집기(메모장 등)에서 config/user.json 을 고쳐 저장하면 게임에 바로 반영
function CIO.watch(dt)
    watchT = watchT + dt
    if watchT < 0.5 then return end
    watchT = 0
    local m = userMod()
    if m and lastMod and m ~= lastMod then
        lastMod = m
        local t = readFile(CIO.USER)
        if t then CIO.applyText(t, "user.json (외부에서 고침)") end
    elseif m and not lastMod then
        lastMod = m
    end
end

-- 기본값으로: 예비값 → default.json, user.json 삭제
function CIO.reset()
    local warn = {}
    merge(Config, copyData(pristine), "", warn)
    local d = readFile(CIO.DEFAULT)
    if d then CIO.applyText(d, "default.json") end
    if love.filesystem.getInfo(CIO.USER) then love.filesystem.remove(CIO.USER) end
    CIO.message = "기본값(config/default.json)으로 되돌림"
    if CIO.onChange then CIO.onChange() end
end

function CIO.export(name)
    love.filesystem.createDirectory("config")
    name = name or ("export_" .. os.date("%Y%m%d_%H%M%S"))
    local rel = "config/" .. name .. ".json"
    local text = json.encode(CIO.snapshot())
    love.filesystem.write(rel, text)
    if love.system and love.system.setClipboardText then pcall(love.system.setClipboardText, text) end
    local full = love.filesystem.getSaveDirectory() .. "/" .. rel
    CIO.message = "내보냄: " .. full .. "  (클립보드에도 복사됨)"
    return full
end

function CIO.list()
    local out = {}
    local items = love.filesystem.getDirectoryItems("config") or {}
    table.sort(items)
    for _, f in ipairs(items) do
        if f:match("%.json$") then out[#out + 1] = "config/" .. f end
    end
    return out
end

function CIO.importFile(rel)
    local t = readFile(rel)
    if not t then CIO.message = rel .. " 을(를) 찾을 수 없음"; return false end
    local ok = CIO.applyText(t, rel)
    if ok then CIO.saveUser() end
    return ok
end

function CIO.importClipboard()
    local t = love.system and love.system.getClipboardText and love.system.getClipboardText() or ""
    local ok = CIO.applyText(t, "클립보드")
    if ok then CIO.saveUser() end
    return ok
end

-- 창에 끌어다 놓은 파일 (love.filedropped)
function CIO.importDropped(file)
    local ok = file:open("r")
    if not ok then CIO.message = "파일을 열 수 없음"; return false end
    local t = file:read()
    file:close()
    local name = (file:getFilename() or "파일"):match("[^/\\]+$") or "파일"
    local res = CIO.applyText(t, name)
    if res then CIO.saveUser() end
    return res
end

function CIO.openFolder()
    love.filesystem.createDirectory("config")
    if love.system and love.system.openURL then
        love.system.openURL("file://" .. love.filesystem.getSaveDirectory() .. "/config")
    end
end

return CIO
