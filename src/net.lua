-- src/net.lua
-- 웹판 전용 통신 다리. LÖVE 는 웹에서 소켓을 못 써서, 브라우저(JS)가 WebSocket 을 맡고 Lua 와는 이렇게 주고받음:
--   Lua → JS : print("\1NET " .. json)           (web/bridge.js 가 가로챔)
--   JS → Lua : 저장 폴더 net/in_번호.txt 파일     (여기서 매 프레임 읽고 지움)
-- exe/안드로이드에서는 Net.web == false 이고 아무 일도 하지 않음 (온라인은 웹에서만).
local J = require("src.netjson")

local Net = { web = false, state = "idle", server = nil, handlers = {}, pending = {}, promptId = 0 }

function Net.init()
    Net.web = (love.system and love.system.getOS and love.system.getOS() == "Web") or false
    if not Net.web then return end
    love.filesystem.createDirectory("net")
    Net.cmd({ c = "init" })
end

function Net.cmd(t) if Net.web or Net.force then print("\1NET " .. J.encode(t)) end end

-- 서버로 보내기
function Net.send(t) Net.cmd({ c = "send", d = t }) end

function Net.connect()
    if not Net.web then return false end
    if not Net.server or Net.server == "" then Net.state = "error"; Net.errWhy = "서버 주소가 설정되지 않았어요"; return false end
    Net.state = "connecting"
    Net.cmd({ c = "connect", url = Net.server })
    return true
end

function Net.close() Net.cmd({ c = "close" }); Net.state = "idle" end

-- 브라우저에 작은 기록을 남김 (새로고침해도 유지). 값이 nil 이면 지움
function Net.store(k, v) Net.cmd({ c = "store", k = k, v = v }) end

function Net.copy(text) Net.cmd({ c = "copy", text = text }) end
function Net.openURL(url)
    if Net.web then Net.cmd({ c = "open", url = url })
    elseif love.system and love.system.openURL then love.system.openURL(url) end
end

-- 브라우저 입력 창 (한글 입력·붙여넣기가 되도록). cb(text|nil)
function Net.prompt(title, value, multi, hint, cb)
    Net.promptId = Net.promptId + 1
    local id = "p" .. Net.promptId
    Net.pending[id] = cb
    Net.cmd({ c = "prompt", id = id, title = title, value = value or "", multi = multi and true or false, hint = hint or "" })
end

-- 일: 이름 → 함수 (여러 화면이 필요할 때 붙였다 뗌)
function Net.on(name, fn) Net.handlers[name] = fn end

local function dispatch(m)
    local t = m.t
    if t == "config" then Net.server = m.server; Net.saved = m.saved; Net.tok = m.tok
    elseif t == "ws_open" then Net.state = "open"
    elseif t == "ws_close" then Net.state = "closed"
    elseif t == "ws_err" then if Net.state ~= "open" then Net.state = "error"; Net.errWhy = m.why end
    elseif t == "prompt" then
        local cb = Net.pending[m.id]; Net.pending[m.id] = nil
        if cb then cb(m.text) end
        return
    elseif t == "ws_msg" then                       -- 서버에서 온 소식: 안의 종류(t)에 맞는 일로
        local inner = m.m
        if type(inner) == "table" and inner.t then
            local h2 = Net.handlers[inner.t]
            if h2 then h2(inner) end
        end
        return
    elseif t == "paste" then
        if Net.onPaste then Net.onPaste(m.text or "") end
        return
    end
    local h = Net.handlers[t]
    if h then h(m) end
end
Net.dispatch = dispatch

local function num(name) return tonumber(name:match("^in_(%d+)%.txt$")) end

function Net.update()
    if not Net.web then return end
    local items = love.filesystem.getDirectoryItems("net")
    local files = {}
    for _, f in ipairs(items) do local n = num(f); if n then files[#files + 1] = { n = n, f = f } end end
    if #files == 0 then return end
    table.sort(files, function(a, b) return a.n < b.n end)
    for _, it in ipairs(files) do
        local path = "net/" .. it.f
        local s = love.filesystem.read(path)
        love.filesystem.remove(path)
        if s then
            local m = J.decode(s)
            if type(m) == "table" then
                local ok, e = pcall(dispatch, m)
                if not ok then print("net 오류: " .. tostring(e)) end
            end
        end
    end
end

return Net
