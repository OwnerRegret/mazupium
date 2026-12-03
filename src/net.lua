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
    Net.state = "connecting"; Net.connectAt = love.timer.getTime()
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

-- 게임 안 입력칸: 화면에 그린 입력칸의 위치(게임 픽셀)를 브라우저에 알려 두면, 그 칸을 눌렀을 때 키보드가 뜨고
-- 입력되는 글자가 Net.tfBind 로 묶어 둔 함수로 들어옴. (이름·방 이름·코드·채팅 모두 이걸 씀)
Net.tfNow, Net.tfSig, Net.tfBinds, Net.tfFocusId = {}, "", {}, nil
function Net.tfReg(id, x, y, w, h, value, max, hint)       -- 그릴 때마다 호출
    Net.tfNow[id] = { id = id, x = math.floor(x), y = math.floor(y), w = math.floor(w), h = math.floor(h), value = value or "", max = max or 40, hint = hint or "" }
end
function Net.tfBind(id, onChange, onEnd, onFocus) Net.tfBinds[id] = { change = onChange, done = onEnd, focus = onFocus } end
function Net.tfSet(id, value) Net.cmd({ c = "tset", id = id, value = value }) end
function Net.tfBlur() Net.cmd({ c = "tblur" }) end
function Net.typing() return Net.tfFocusId ~= nil end
local function tfFlush()
    local list, sig = {}, {}
    for id, f in pairs(Net.tfNow) do list[#list + 1] = f end
    table.sort(list, function(a, b) return a.id < b.id end)
    for _, f in ipairs(list) do sig[#sig + 1] = table.concat({ f.id, f.x, f.y, f.w, f.h, f.value, f.max }, "|") end
    sig = table.concat(sig, ";")
    Net.tfNow = {}
    if sig ~= Net.tfSig then Net.tfSig = sig; Net.cmd({ c = "tarm", fields = list }) end
end

-- 게임 종료: 웹은 탭을 닫으려 시도하고 안 닫히면 종료 화면을 보여 줌
function Net.quit()
    if Net.web then Net.cmd({ c = "quit" }) else love.event.quit() end
end

-- 일: 이름 → 함수 (여러 화면이 필요할 때 붙였다 뗌)
function Net.on(name, fn) Net.handlers[name] = fn end

local function dispatch(m)
    local t = m.t
    if t == "config" then Net.touch = m.touch; Net.server = m.server; Net.saved = m.saved; Net.tok = m.tok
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
    elseif t == "tffocus" then
        Net.tfFocusId = m.id
        local b = Net.tfBinds[m.id]; if b and b.focus then b.focus() end
        return
    elseif t == "tf" then
        local b = Net.tfBinds[m.id]; if b and b.change then b.change(m.text or "") end
        return
    elseif t == "tfend" then
        if Net.tfFocusId == m.id then Net.tfFocusId = nil end
        local b = Net.tfBinds[m.id]; if b and b.done then b.done(m.text or "", m.enter and true or false) end
        if m.enter then Net.tfBlur() end                 -- 엔터로 끝내면 키보드도 내림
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
    tfFlush()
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
