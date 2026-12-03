-- src/online.lua
-- ============================================================================
-- 온라인 대전 (웹판 전용). "화원 입장하기" 화면 → 방(로비) 화면 → 대전(일반 play 화면 + 원격 상대) / 관전
--   서버는 방 코드로 사람들을 묶어 수·이모지·핑을 전달만 함 (server/server.js). 통신은 src/net.lua (JS 다리)
--   대전 중에는 game.online 이 켜지고, 상대(또는 방장의 인공지능)의 수는 aiplayer.lua 가 사람처럼 한 수씩 둠
-- ============================================================================
local Net      = require("src.net")
local J        = require("src.netjson")
local Fonts    = require("src.fonts")
local Flowers  = require("src.flowers")
local Records  = require("src.records")
local W        = require("src.widgets")
local Choice   = require("src.choicebox")
local Notation = require("src.notation")
local Importer = require("src.importer")
local AI       = require("src.ai")
local Info     = require("src.webinfo")
local P        = W.palette
local utf8     = require("utf8")

-- 글이 칸보다 길면 줄임 (tail=true 면 뒤쪽을 보여 줌: 입력 중)
local function fitText(font, text, maxw, tail)
    if font:getWidth(text) <= maxw then return text end
    local n = utf8.len(text) or #text
    while n > 1 do
        n = n - 1
        local o = tail and (utf8.offset(text, -n) or 1) or 1
        local e = tail and #text or ((utf8.offset(text, n + 1) or (#text + 1)) - 1)
        local t = (tail and "…" or "") .. text:sub(o, e) .. (tail and "" or "…")
        if font:getWidth(t) <= maxw then return t end
    end
    return "…"
end
local function trim(t) return (tostring(t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local Online = {}

local EMOJI = {   -- 서버의 이모지 이름 → 말풍선 글
    { "smile", "^^" }, { "heart", "♥" }, { "clap", "짝짝짝" }, { "wow", "오!" },
    { "sad", "ㅠㅠ" }, { "gg", "GG" }, { "think", "흠…" }, { "bad", "아차!" },
}
local EMOJI_TEXT = {}
for _, e in ipairs(EMOJI) do EMOJI_TEXT[e[1]] = e[2] end
local PING_KINDS = { "look", "here", "no" }
local PING_LABEL = { look = "보자", here = "여기", no = "안돼" }
local PING_COLOR = { look = { 1, 0.9, 0.3 }, here = { 0.4, 1, 0.5 }, no = { 1, 0.4, 0.4 } }
local FIRST_LABEL = { red = "PLAYER 1", blue = "PLAYER 2", random = "랜덤" }
local FIRST_NEXT = { red = "blue", blue = "random", random = "red" }

-- deps = { geo, game, aiplayer, actions = { back = fn (타이틀로), play = fn (대전 화면으로), lobby = fn (로비 화면으로) } }
function Online.new(deps)
    local geo, game, actions = deps.geo, deps.game, deps.actions
    local self = {
        stage = "entry",                 -- entry(입장) / connecting / lobby
        name = (Records.data.settings.onlineName or "정원사"),
        code = "", room = nil, you = nil,
        msg = nil, toasts = {}, scroll = 0, buttons = {},
        pending = nil, feed = {}, pings = {}, emojiOpen = false, pingMode = 0,
        chatLog = {}, chatOpen = false, chatText = "", unread = 0, rooms = nil, listT = 0,
    }
    local N = Notation.new(geo)

    local function toast(text, bad) self.toasts[#self.toasts + 1] = { text = text, t = 0, bad = bad } end
    self.toast = toast

    local function memberName(id)
        if self.room then for _, m in ipairs(self.room.members) do if m.id == id then return m.name end end end
        return "?"
    end
    local function mySeat()
        if not self.room then return nil end
        for _, side in ipairs({ "red", "blue" }) do
            local s = self.room.seats[side]
            if s and s.k == "p" and s.id == self.you then return side end
        end
    end
    local function isHost() return self.room and self.room.host == self.you end
    self.isHost, self.mySeat = isHost, mySeat

    function self:open()
        if not Net.web then
            Choice.open{ title = "온라인 대전은 웹에서만 해요",
                text = "웹 버전에서 화원 코드를 만들어 친구와 대전하고 관전할 수 있어요. 인공지능과 플레이, 학습하기도 웹에서 그대로 쓸 수 있어요.",
                buttons = { { label = "웹 주소 열기", green = true, onClick = function() Net.openURL(Info.WEB_URL) end }, { label = "닫기" } } }
            return false
        end
        if self.room then self.stage = "lobby" else self.stage = "entry" end
        self.msg = nil
        if not self.room and not self.hintShown and Net.saved and Net.saved ~= "" then      -- 새로고침·앱 전환 뒤에 이전 화원으로 돌아가기
            local ok, sv = pcall(J.decode, Net.saved)
            if ok and type(sv) == "table" and sv.code and (os.time() - (tonumber(sv.t) or 0)) < 3600 then
                self.code, self.name = tostring(sv.code), tostring(sv.name or self.name)
                self.msg = "아까 있던 화원 " .. self.code .. " 에 [입장]으로 다시 들어갈 수 있어요 (같은 이름이면 이어서 해요)"
            end
            self.hintShown = true
        end
        return true
    end

    -- 무료 서버는 한동안 안 쓰면 잠들어서 처음 연결에 15초쯤 걸림: 기다리는 동안 안내
    local function wakeMsg()
        if Net.state ~= "connecting" or not Net.connectAt then return nil end
        local el = math.floor(love.timer.getTime() - Net.connectAt)
        if el < 15 then return "잠든 서버를 깨우는 중… 약 15초 (" .. el .. "초)" end
        return "서버가 아직 일어나는 중이에요… 조금만 더 기다려 주세요 (" .. el .. "초)"
    end

    -- ------------------------------------------------------------------ 서버로 보내기
    local function request(action)                 -- 연결이 되어 있으면 바로, 아니면 연결 뒤에
        if Net.state == "open" then Net.send(action); return end
        self.pending = action; self.stage = "connecting"
        Net.connect(); self.msg = wakeMsg() or "서버에 연결하는 중…"
    end

    -- 공개 화원 둘러보기
    local function refreshList()
        self.listT = 0
        if Net.state == "open" then Net.send({ t = "list" })
        else self.pending = { t = "list" }; Net.connect() end
    end
    function self:browse()
        self.stage, self.rooms, self.msg = "browse", nil, nil
        refreshList()
    end

    function self:create() request({ t = "create", name = self.name, tok = Net.tok }) end
    function self:join() request({ t = "join", code = self.code, name = self.name, tok = Net.tok }) end

    function self:leave()
        if self.room then Net.send({ t = "leave" }) end
        self.room, self.you, self.stage = nil, nil, "entry"
        self.pending, self.rc = nil, nil
        self.chatLog, self.chatOpen, self.unread = {}, false, 0
        Net.store("room", nil)
        Net.close()
    end

    local function resetWhenDisconnected(text)
        self.room, self.you, self.stage = nil, nil, "entry"
        self.pending, self.rc = nil, nil
        self.chatLog, self.chatOpen, self.unread = {}, false, 0
        Net.store("room", nil)
        self.msg = text
        if game.online then actions.disconnected() end
    end

    -- ------------------------------------------------------------------ 대전 시작/관전 (모든 클라이언트가 같은 방법으로 판을 만듦)
    local function seatDriver(side)
        local s = self.room.seats[side]
        if not s then return "remote", "?" end
        if s.k == "ai" then
            return (isHost() and "ai" or "remote"), AI.name(s.level), s.level
        end
        if s.id == self.you then return nil, memberName(s.id) end
        return "remote", memberName(s.id)
    end

    function self:startGame(msg)
        local room = self.room
        if not room or not room.seats.red or not room.seats.blue then return end
        local g = game
        local on = { drivers = {}, levels = {}, personas = {}, names = {}, queue = {}, applying = false, dead = false,
                     you = self.you, endSent = false, lastN = (tonumber(msg.n) or 1) - 1, outbox = {} }
        for _, side in ipairs({ "red", "blue" }) do
            local kind, nm, level = seatDriver(side)
            on.drivers[side], on.names[side] = kind, nm
            if kind == "ai" then
                on.levels[side] = level
                if level == "artist" then on.personas[side] = love.math.random(1, #AI.ARTISTS) end
            end
        end
        local fr, fb = Flowers.byId(msg.flowers.red), Flowers.byId(msg.flowers.blue)
        -- 진행 중인 판에 늦게 들어왔거나 시작 판이 있으면: 그 수순을 한 번에 기록으로 만들어 이어서 둠
        local tokens = {}
        for _, m in ipairs(msg.moves or {}) do tokens[#tokens + 1] = m.mv end
        local start = room.settings.start or ""
        g.online = on
        g.aiLevel, g.aiPersona = nil, nil
        g.rule, g.timerId, g.timerExtra, g.sandbox, g.coachMode, g.pinFlip = "two", nil, nil, false, false, false
        g.firstPlayer = msg.first or "red"
        if start ~= "" or #tokens > 0 then
            local text = start
            if #tokens > 0 then text = (text ~= "" and (text .. ";") or "") .. table.concat(tokens, ";") end
            local plan = Importer.parse(geo, text)
            if plan then
                local rec = Importer.commit(plan)
                rec.flowers = { red = fr.id, blue = fb.id }
                rec.rule, rec.first, rec.online = "two", "red", true
                g.firstPlayer = "red"
                g:attachBranch(rec, rec.branches[1])
            else
                g:startPlay(fr, fb)
            end
        else
            g:startPlay(fr, fb)
        end
        g.flowers.red, g.flowers.blue = fr, fb
        g.onCommit = function(turn)
            if on.applying then return end
            local out = { t = "move", side = turn.player, n = turn.n, mv = N:format(N:turnMove(turn), turn.bloom ~= nil), bd = turn.bloom }
            on.outbox[turn.n] = out                            -- 연결이 끊겨 있으면 못 보냈을 수 있어서, 돌아오면 다시 보냄
            on.lastN = math.max(on.lastN, turn.n)
            Net.send(out)
        end
        g.onBloom = function(player, d) if not on.applying then Net.send({ t = "bloom", side = player, d = d }) end end
        self.feed, self.pings, self.emojiOpen, self.pingMode, self.chatOpen = {}, {}, false, 0, false
        if deps.aiplayer then deps.aiplayer:reset() end
        actions.play()
    end

    function self:detach()                        -- 온라인이 아닌 판을 시작할 때 (main 이 부름)
        if game.online then
            game.online, game.onCommit, game.onBloom = nil, nil, nil
            if deps.aiplayer then deps.aiplayer:reset() end
            game.aiLock = false
        end
    end

    -- 대전 화면에서 화원(방)으로. 진행 중인 판을 떠나면 확인
    function self:fromGame()
        local on = game.online
        if not on then return end
        local function go()
            if mySeat() and game.state ~= "gameover" and not on.ended then Net.send({ t = "end" }) end
            self:detach()
            self.stage = "lobby"
            actions.lobby()
        end
        if mySeat() and game.state ~= "gameover" and not on.ended and not on.dead then
            Choice.open{ title = "대전을 끝낼까요?", text = "지금 나가면 이 대전은 끝나요.",
                buttons = { { label = "계속 두기", green = true }, { label = "나가기", onClick = go } } }
        else go() end
    end

    function self:resume()                        -- 로비에서 [관전하기]
        local r = self.room
        if r and r.playing and r.game then
            self:startGame({ flowers = r.game.flowers, first = r.game.first or "red", moves = r.game.moves, n = r.game.n })
        end
    end

    -- ------------------------------------------------------------------ 서버 소식
    -- 연결이 끊기면 방을 떠나지 않고 같은 이름으로 다시 들어가 봄 (서버가 자리를 잠시 지켜 줌)
    local function myName()
        if self.room then for _, m in ipairs(self.room.members) do if m.id == self.you then return m.name end end end
        return self.name
    end
    local function startReconnect()
        if self.rc or not self.room then return end
        self.rc = { elapsed = 0, timer = 0.3, tries = 0, joining = false, code = self.room.code, name = myName() }
    end
    Net.on("ws_open", function()
        if self.rc then
            Net.send({ t = "join", code = self.rc.code, name = self.rc.name, tok = Net.tok })
            self.rc.joining, self.rc.timer = true, 10
            return
        end
        if self.pending then Net.send(self.pending); self.pending = nil end
    end)
    local function failedConnect(why)
        if self.stage == "browse" then self.msg = "서버에 연결하지 못했어요. 잠시 뒤에 [새로고침]을 눌러 주세요." end
        if self.stage == "connecting" then
            self.stage = "entry"; self.pending = nil
            self.msg = "서버에 연결하지 못했어요. 잠시 뒤에 다시 시도해 주세요."
        end
    end
    Net.on("ws_err", function() failedConnect() end)
    Net.on("ws_close", function()
        if self.rc then self.rc.joining = false
        elseif self.room then startReconnect()
        else failedConnect() end
    end)
    Net.on("replaced", function() resetWhenDisconnected("다른 기기에서 같은 이름으로 들어와서 이 화면은 나왔어요.") end)
    Net.on("resumed", function() self.justResumed = true end)
    Net.on("hb", function() end)
    -- 새로고침·탭 복구: 이 탭의 토큰과 마지막 화원이 남아 있으면 온라인 화면으로 가서 바로 다시 들어감 (서버가 토큰으로 알아보고 진행 중인 판으로 보냄)
    Net.on("config", function(m)
        if not Net.web or not m.saved or m.saved == "" or not m.tok or m.tok == "" then return end
        local ok, sv = pcall(J.decode, m.saved)
        if not (ok and type(sv) == "table" and sv.code and sv.tok == m.tok and (os.time() - (tonumber(sv.t) or 0)) < 600) then return end
        self.code, self.name = tostring(sv.code), tostring(sv.name or self.name)
        self.hintShown = true
        if actions.toOnline then actions.toOnline() end
        self.stage = "entry"
        self:join()
        self.msg = "이전 화원 " .. self.code .. " 에 다시 들어가는 중…"
    end)
    Net.on("list", function(m) self.rooms = m.rooms or {}; self.msg = nil end)
    Net.on("chat", function(m)
        local l = m.line
        if type(l) ~= "table" then return end
        self.chatLog[#self.chatLog + 1] = l
        if #self.chatLog > 60 then table.remove(self.chatLog, 1) end
        if game.online then       -- 대전 중: 표정 기록 자리(왼쪽 아래)에 떠오름. 내 말도 같이
            self.feed[#self.feed + 1] = { text = tostring(l.name) .. ": " .. tostring(l.text), t = 0, life = 8, chat = true, mine = (l.from == self.you) }
            if #self.feed > 8 then table.remove(self.feed, 1) end
        elseif not self.chatOpen and l.from ~= self.you then
            self.unread = self.unread + 1
            toast(tostring(l.name) .. ": " .. tostring(l.text))
        end
    end)
    -- 돌아온 뒤: 못 받은 수를 채우고, 못 보낸 내 수를 다시 보냄
    local function syncAfterResume(room)
        local on = game.online
        local g = room.game
        if on and not on.ended then
            if not room.playing or not g then
                on.ended = true; on.leftPending = true
                toast("자리를 비운 사이에 대전이 끝났어요")
            else
                for _, mv in ipairs(g.moves or {}) do
                    if mv.n > on.lastN then
                        local parsed = N:parseMove(mv.mv)
                        if parsed then on.queue[#on.queue + 1] = { kind = "move", side = mv.side, n = mv.n, mv = parsed, bd = mv.bd } end
                        on.lastN = mv.n
                    end
                end
                local n = g.n
                while on.outbox[n] do Net.send(on.outbox[n]); n = n + 1 end
            end
        elseif not on and room.playing and g then
            self:resume()                                      -- 새 기기(또는 새로고침)에서 돌아옴: 진행 중인 판으로 바로
        end
    end
    Net.on("room", function(m)
        local firstTime = (self.room == nil)
        if firstTime or self.justResumed then self.chatLog = m.room.chat or {}; self.unread = 0 end
        self.room, self.you = m.room, m.you
        if self.stage ~= "lobby" and not game.online then self.stage = "lobby" end
        if firstTime then Records.data.settings.onlineName = self.name; Records.save() end
        if self.justResumed then
            self.justResumed = false
            if self.rc then toast("다시 연결됐어요") else toast("같은 이름으로 이어서 들어왔어요") end
            self.rc = nil
            syncAfterResume(m.room)
        end
        Net.store("room", J.encode({ code = m.room.code, name = myName(), t = os.time(), tok = Net.tok }))
    end)
    Net.on("start", function(m)
        if self.room then self.room.playing = true end
        self:startGame({ flowers = m.flowers, first = m.first, moves = {}, n = m.n })
    end)
    Net.on("ended", function(m)
        local on = game.online
        if self.room then self.room.playing = false end
        if not on then return end
        on.ended = true
        if m.reason == "left" and game.state ~= "gameover" then
            local side = m.side
            toast((side and on.names[side] or "상대") .. "님이 나가서 대전이 끝났어요")
            on.leftPending = true
        end
    end)
    Net.on("move", function(m)
        local on = game.online
        if on then on.lastN = math.max(on.lastN or 0, m.n or 0) end
        if not on or m.by == self.you then return end
        local mv = N:parseMove(m.mv)
        if not mv then return end
        on.queue[#on.queue + 1] = { kind = "move", side = m.side, n = m.n, mv = mv, bd = m.bd }
    end)
    Net.on("bloom", function(m)
        local on = game.online
        if not on or m.by == self.you then return end
        on.queue[#on.queue + 1] = { kind = "bloom", side = m.side, d = m.d }
    end)
    Net.on("emoji", function(m)
        if not game.online then return end
        self.feed[#self.feed + 1] = { text = memberName(m.from) .. "  " .. (EMOJI_TEXT[m.e] or "?"), t = 0 }
        if #self.feed > 6 then table.remove(self.feed, 1) end
    end)
    Net.on("ping", function(m)
        if not game.online then return end
        self.pings[#self.pings + 1] = { cell = m.cell, k = m.k, t = 0, name = memberName(m.from) }
    end)
    Net.on("err", function(m)
        if self.rc then
            if m.code == "noroom" then resetWhenDisconnected("화원이 사라져서 돌아갈 수 없어요.") end
            return
        end
        toast(m.msg or "오류가 났어요", true)
        if self.stage == "connecting" then self.stage = "entry"; self.pending = nil; self.msg = nil end
        if m.code == "noroom" then self.stage = "entry"; self.msg = m.msg end
    end)
    Net.on("kicked", function() resetWhenDisconnected("방장이 내보냈어요."); Net.close() end)
    Net.on("left", function() end)

    -- ------------------------------------------------------------------ 입력 창 (브라우저 입력 창이 한글도 받음)
    -- 화면 안 글자 입력칸 (이름·코드·방 이름·채팅). 칸 위치는 그릴 때마다 Net.tfReg 로 알림 → 브라우저가 입력을 받아 줌
    local function normName()
        local n = trim(self.name)
        if n == "" then n = "정원사" end
        self.name = n
        Records.data.settings.onlineName = n; Records.save()
    end
    self.normName = normName
    local function sendChat()
        local t = trim(self.chatText)
        if t ~= "" then Net.send({ t = "chat", text = t }) end
        self.chatText = ""
        Net.tfSet("chat", ""); Net.tfBlur()
    end
    Net.tfBind("name", function(t) self.name = t end, function() normName() end)
    Net.tfBind("code", function(t)
        local c = t:upper():gsub("[^A-Z0-9]", ""):sub(1, 4)
        self.code = c
        if c ~= t then Net.tfSet("code", c) end
    end, function(t, enter) if enter and #self.code == 4 and self.stage == "entry" then self:join() end end)
    Net.tfBind("title", function(t) self.titleDraft = t end, function()
        local d = self.titleDraft
        self.titleDraft = nil
        if d and self.room and isHost() and d ~= (self.room.settings.title or "") then Net.send({ t = "settings", settings = { title = d } }) end
    end)
    Net.tfBind("chat", function(t) self.chatText = t end, function(t, enter)
        if enter then self.chatText = t; sendChat() end
        if game.online then self.chatOpen = false end
    end, function() self.chatOpen = true; self.unread = 0; self.emojiOpen = false; self.chatFocusT = love.timer.getTime() end)
    function self:toggleChat()
        if self.chatOpen then
            if Net.tfFocusId == "chat" and love.timer.getTime() - (self.chatFocusT or -9) < 0.6 then return end     -- 같은 터치로 막 열린 것
            self.chatOpen = false; Net.tfBlur()
        else
            self.chatOpen = true; self.unread = 0; self.emojiOpen = false
        end
    end
    self.sendChat = sendChat
    -- 칸 하나 그리고 (editable 이면) 입력칸으로 등록
    local function field(id, x, y, w, h, value, max, hint, editable, label, mx, my)
        local G = love.graphics
        local f = Fonts.get(2)
        local focus = editable and Net.tfFocusId == id
        G.setColor(0.05, 0.08, 0.06, 0.92); G.rectangle("fill", x, y, w, h, 6, 6)
        if focus then G.setColor(1, 0.95, 0.6, 1) elseif editable then G.setColor(0.55, 0.7, 0.6, 1) else G.setColor(0.35, 0.42, 0.38, 1) end
        G.rectangle("line", x, y, w, h, 6, 6)
        local tx = x + 12
        if label then G.setColor(P.textMuted); Fonts.print(f, label, tx, y + (h - f:getHeight()) / 2); tx = tx + f:getWidth(label) + 14 end
        local shown = value ~= "" and value or hint
        G.setColor(value ~= "" and P.text or P.textMuted)
        local room = x + w - 12 - tx
        shown = fitText(f, shown, room, focus and value ~= "")
        Fonts.print(f, shown, tx, y + (h - f:getHeight()) / 2)
        if focus and math.floor(love.timer.getTime() * 2) % 2 == 0 then
            local cx = tx + (value ~= "" and f:getWidth(shown) or 0) + 2
            G.setColor(1, 0.95, 0.6, 1); G.rectangle("fill", cx, y + 6, 2, h - 12)
        end
        if editable then local s = self.vs or 1; Net.tfReg(id, x * s, y * s, w * s, h * s, value, max, hint) end
    end
    self.field = field
    local function askStart()
        local cur = self.room and self.room.settings.start or ""
        Net.prompt("시작 판 (기보 표기법)", cur, true, "비우면 빈 판에서 시작해요. F10 으로 복사한 기보를 붙여넣어도 돼요.", function(t)
            if t == nil then return end
            if not t:find("%S") then Net.send({ t = "settings", settings = { start = "" } }); return end
            local plan, err = Importer.parse(geo, t)
            if not plan then toast("기보를 읽지 못했어요: " .. tostring(err), true); return end
            local turns = plan.res.main.turns
            if #turns >= 50 or plan.res.main.pos.ended then toast("이미 끝난 판은 시작 판으로 쓸 수 없어요", true); return end
            local norm = N:formatGame(turns, plan.red.name, plan.blue.name, true)      -- 분기는 빼고 본선만
            Net.send({ t = "settings", settings = { start = norm } })
            toast("시작 판을 지정했어요 (" .. #turns .. "수)")
        end)
    end

    -- ------------------------------------------------------------------ 채팅 (대기실: 목록 자리에 채팅창 / 대전: 위쪽 입력줄 + 왼쪽 아래 말풍선)
    function self:openChat() self.chatOpen = true; self.unread = 0; self.emojiOpen = false end
    local function chatLines(f, width)
        local lines = {}
        for _, l in ipairs(self.chatLog) do
            for i, ln in ipairs(W.wrap(f, tostring(l.name) .. ": " .. tostring(l.text), width)) do
                lines[#lines + 1] = { text = ln, mine = (l.from == self.you), head = (i == 1) }
            end
        end
        return lines
    end
    function self:drawLobbyChat(R, mx, my)
        local G = love.graphics
        local f, f2 = Fonts.get(1), Fonts.get(2)
        W.panel(R.x, R.y, R.w, R.h)
        G.setColor(P.text); Fonts.print(f2, "채팅", R.x + 28, R.y + 20)
        local lines = chatLines(f, R.w - 64)
        local lh = f:getHeight() + 6
        local top, bottom = R.y + 62, R.y + R.h - 72
        local maxLines = math.max(1, math.floor((bottom - top) / lh))
        local first = math.max(1, #lines - maxLines + 1)
        if #lines == 0 then G.setColor(P.textMuted); Fonts.print(f, "아직 아무 말도 없어요. 첫 인사를 건네 보세요", R.x + 28, top + 4) end
        for i = first, #lines do
            local ln = lines[i]
            G.setColor(ln.mine and { 0.7, 1, 0.75, 1 } or P.text)
            Fonts.print(f, (ln.head and "" or "   ") .. ln.text, R.x + 30, top + (i - first) * lh)
        end
        local I = self.chatBox
        self.field("chat", I.x, I.y, I.w, I.h, self.chatText, 200, "하고 싶은 말을 적어 주세요", true, nil, mx, my)
    end

    -- ------------------------------------------------------------------ 갱신
    function self:update(dt)
        if self.stage == "connecting" and Net.state == "connecting" then self.msg = wakeMsg() or self.msg end
        for i = #self.toasts, 1, -1 do
            local t = self.toasts[i]; t.t = t.t + dt
            if t.t > 3.5 then table.remove(self.toasts, i) end
        end
        for i = #self.feed, 1, -1 do self.feed[i].t = self.feed[i].t + dt; if self.feed[i].t > (self.feed[i].life or 5) then table.remove(self.feed, i) end end
        for i = #self.pings, 1, -1 do self.pings[i].t = self.pings[i].t + dt; if self.pings[i].t > 2.2 then table.remove(self.pings, i) end end
        if self.stage == "browse" then
            self.listT = self.listT + dt
            if self.listT > 6 and Net.state == "open" then refreshList() end
        end
        if self.rc then
            local rc = self.rc
            rc.elapsed, rc.timer = rc.elapsed + dt, rc.timer - dt
            if rc.elapsed > 600 then
                resetWhenDisconnected("연결이 오래 끊겨 있어서 화원에서 나왔어요."); Net.close()
            elseif rc.timer <= 0 then
                if Net.state == "open" then
                    if rc.joining then rc.joining = false; rc.timer = 1
                    else Net.send({ t = "join", code = rc.code, name = rc.name, tok = Net.tok }); rc.joining, rc.timer = true, 10 end
                elseif Net.state ~= "connecting" then
                    rc.tries = rc.tries + 1
                    Net.connect()
                    rc.timer = math.min(8, 1 + rc.tries * 1.5)
                else rc.timer = 2 end
            end
        end
        local on = game.online
        if on then
            if game.state == "gameover" and not on.endSent then
                on.endSent = true
                if mySeat() or isHost() then Net.send({ t = "end" }) end
            end
            if on.leftPending and #on.queue == 0 and not (deps.aiplayer and deps.aiplayer.phase) then on.dead = true; on.leftPending = false end
            if on.dead and game.state ~= "gameover" then game.aiLock = true end      -- 상대가 나가 버린 판은 더 못 둠
        end
    end

    -- ------------------------------------------------------------------ 로비/입장 화면 만들기·그리기
    local function seatLabel(side)
        local s = self.room.seats[side]
        if not s then return "비어 있음" end
        if s.k == "ai" then return AI.name(s.level) .. " (AI)" end
        return memberName(s.id)
    end

    function self:build(w, h)
        local f, f2 = Fonts.get(1), Fonts.get(2)
        local port = self.port
        local c = port or h < 640              -- 낮은 화면(폰 가로)·세로 화면용 촘촘한 배치
        self.compact = c
        local b = {}
        local function add(t) b[#b + 1] = t; return t end
        self.chatBtn, self.setRect, self.titleRect = nil, nil, nil
        if self.stage == "lobby" and self.room then
            local r = self.room
            local pad = 24
            local chatLabel = "채팅" .. (self.unread > 0 and (" " .. self.unread) or "")
            local function chatAdd(x, y, bw)
                self.chatBtn = add{ label = chatLabel, font = f2, x = x, y = y, w = bw, h = 44, green = self.unread > 0, active = self.chatOpen,
                                    onClick = function() self:toggleChat() end }
            end
            local function copyAdd(x, y)
                add{ label = "코드 복사", font = f2, x = x, y = y, w = 150, h = 44, onClick = function() Net.copy(r.code); toast("화원 코드를 복사했어요: " .. r.code) end }
            end
            if port then      -- 세로 화면: 화원·코드 줄 아래 한 칸, 왼쪽부터
                chatAdd(pad, 66, 110); copyAdd(pad + 120, 66)
                add{ label = "나가기", font = f2, x = pad + 280, y = 66, w = 120, h = 44, onClick = function() self:leave() end }
            else
                add{ label = "나가기", font = f2, x = w - pad - 120, y = 20, w = 120, h = 44, onClick = function() self:leave() end }
                chatAdd(w - pad - 120 - 10 - 150 - 10 - 110, 20, 110)
                copyAdd(w - pad - 120 - 10 - 150, 20)
            end
            -- 자리 두 칸
            local sw = math.floor((w - pad * 3) / 2)
            local sy, sh = port and 122 or (c and 72 or 92), c and 150 or 200
            self.seatRect = {}
            local ox = port and 14 or 26
            for i, side in ipairs({ "red", "blue" }) do
                local x = pad + (i - 1) * (sw + pad)
                self.seatRect[side] = { x = x, y = sy, w = sw, h = sh }
                local s = r.seats[side]
                local by = sy + sh - (c and 52 or 62)
                if not s then
                    add{ label = "앉기", font = f2, x = x + ox, y = by, w = port and 90 or 120, h = 40, green = true, disabled = r.playing,
                         onClick = function() Net.send({ t = "seat", side = side }) end }
                    if isHost() then
                        add{ label = "AI 넣기", font = f2, x = x + (port and 110 or 156), y = by, w = port and 100 or 130, h = 40, disabled = r.playing, onClick = function()
                            local bs = {}
                            for _, l in ipairs(AI.LEVELS) do
                                bs[#bs + 1] = { label = l.name, onClick = function() Net.send({ t = "ai", side = side, level = l.id }) end }
                            end
                            bs[#bs + 1] = { label = "취소" }
                            Choice.open{ title = "AI 를 앉혀요", text = "방장의 컴퓨터가 AI 수를 계산해요.", buttons = bs }
                        end }
                    end
                else
                    local mine = (s.k == "p" and s.id == self.you)
                    if mine or isHost() then
                        add{ label = (s.k == "ai") and "AI 빼기" or (mine and "일어서기" or "내리기"), font = f2, x = x + ox, y = by, w = port and 120 or 150, h = 40, disabled = r.playing,
                             onClick = function()
                                 if s.k == "ai" then Net.send({ t = "ai", side = side })
                                 elseif mine then Net.send({ t = "seat", side = nil })
                                 else Net.send({ t = "seat", side = nil, id = s.id }) end
                             end }
                    end
                end
            end
            -- 정원사 목록 (또는 채팅창)
            local ly = sy + sh + (c and 16 or 20)
            local lw = port and (w - pad * 2) or math.floor((w - pad * 3) * 0.46)
            local rowH = c and 38 or 44
            local listH
            if port and not self.chatOpen then
                local nrows = math.max(2, math.min(#r.members, 3))
                listH, self.listVis = 52 + nrows * rowH, nrows
            else
                listH = h - ly - pad
                self.listVis = math.max(1, math.floor((listH - 70) / rowH))
            end
            self.listRect = { x = pad, y = ly, w = lw, h = listH }
            self.scroll = math.max(0, math.min(math.max(0, #r.members - self.listVis), self.scroll))
            if self.chatOpen then
                local R = self.listRect
                self.chatBox = { x = R.x + 20, y = R.y + R.h - 58, w = R.w - 40 - 100, h = 42 }
                add{ label = "보내기", font = f2, x = R.x + R.w - 20 - 92, y = R.y + R.h - 58, w = 92, h = 42, green = true, onClick = self.sendChat }
            else
                for i = self.scroll + 1, math.min(#r.members, self.scroll + self.listVis) do
                    local m = r.members[i]
                    local ry = ly + (c and 44 or 58) + (i - self.scroll - 1) * rowH
                    local rx = pad + lw - 26
                    if isHost() and m.id ~= self.you then
                        rx = rx - 70
                        add{ label = "강퇴", font = f, x = rx, y = ry + 4, w = 64, h = 34, onClick = function() Net.send({ t = "kick", id = m.id }) end }
                    end
                    if isHost() and not r.playing then
                        for k = 2, 1, -1 do
                            local side = (k == 1) and "red" or "blue"
                            rx = rx - 46
                            add{ label = tostring(k == 1 and "1" or "2"), font = f, x = rx, y = ry + 4, w = 40, h = 34,
                                 onClick = function() Net.send({ t = "seat", side = side, id = m.id }) end }
                        end
                    end
                end
            end
            -- 설정 / 내 꽃 / 시작 (가로: 오른쪽 아래, 세로: 목록 아래. 세로에서 채팅을 열면 설정은 가려짐)
            if port and self.chatOpen then self.buttons = b; return end
            local rx0 = port and pad or (pad * 2 + lw)
            local rw = port and (w - pad * 2) or (w - rx0 - pad)
            local sY = port and (ly + listH + 16) or ly
            local S = r.settings
            local y
            if port then
                self.titleRect = { x = rx0 + 26, y = sY + 54, w = rw - 52, h = 34 }
                y = sY + 54 + 34 + 8
            else
                local tx = 28 + f2:getWidth("화원 설정") + 14
                self.titleRect = { x = rx0 + tx, y = sY + (c and 10 or 16), w = rw - 26 - tx, h = c and 30 or 34 }
                y = sY + (c and 44 or 58)
            end
            self.setRect = { x = rx0, y = sY, w = rw, h = h - sY - pad }
            local step, rh = c and 38 or 42, c and 34 or 36
            local function row(label, text, fn)
                add{ label = label .. ": " .. text, font = f, x = rx0 + 26, y = y, w = rw - 52, h = rh, disabled = (not isHost()) or r.playing, onClick = fn }
                y = y + step
            end
            row("선공", FIRST_LABEL[S.first] or "?", function() Net.send({ t = "settings", settings = { first = FIRST_NEXT[S.first] or "red" } }) end)
            do   -- 한 줄에 두 칸: 관중 핑 / 공개·비밀
                local hw = math.floor((rw - 52 - 8) / 2)
                local dis = (not isHost()) or r.playing
                add{ label = "관중 핑: " .. (S.pings and "허용" or "금지"), font = f, x = rx0 + 26, y = y, w = hw, h = rh, disabled = dis,
                     onClick = function() Net.send({ t = "settings", settings = { pings = not S.pings } }) end }
                add{ label = "화원: " .. (S.public and "공개" or "비밀"), font = f, x = rx0 + 26 + hw + 8, y = y, w = hw, h = rh, disabled = dis, green = S.public or false,
                     onClick = function() Net.send({ t = "settings", settings = { public = not S.public } }) end }
                y = y + step
            end
            row("시작 판", (S.start ~= "" and S.start) and "지정됨" or "빈 판", askStart)
            -- 내 꽃
            self.flowerY = y + (c and 22 or 24)
            local me
            for _, m in ipairs(r.members) do if m.id == self.you then me = m end end
            local oppFlower
            local ms = mySeat()
            if ms then oppFlower = r.flowers[ms == "red" and "blue" or "red"] end
            local cols = 6
            local cell = math.min(c and 38 or 48, math.floor((rw - 52) / cols))
            for i = 1, #Flowers.list do
                local cx = rx0 + 26 + ((i - 1) % cols) * cell
                local cy = self.flowerY + math.floor((i - 1) / cols) * cell
                add{ label = "", font = f, x = cx, y = cy, w = cell - 4, h = cell - 4, flowerId = i, active = (me and me.flower == i) or false,
                     disabled = r.playing or (oppFlower == i),
                     onClick = function() Net.send({ t = "flower", id = i }) end }
            end
            y = self.flowerY + 2 * cell + 10
            local sx = rx0 + 26
            local btnH = c and 44 or 48
            local btnY = port and y or (h - pad - (c and 52 or 66))
            if port then self.setRect.h = btnY + btnH + 20 - sY end
            if r.playing then
                add{ label = "관전하기", font = f2, x = sx, y = btnY, w = rw - 52, h = btnH, green = true, onClick = function() self:resume() end }
            elseif isHost() then
                add{ label = "대전 시작", font = f2, x = sx, y = btnY, w = rw - 52, h = btnH, green = true,
                     disabled = not (r.seats.red and r.seats.blue),
                     onClick = function()
                         local a = { t = "start" }
                         if S.start and S.start ~= "" then
                             local plan = Importer.parse(geo, S.start)
                             if not plan then toast("시작 판을 읽지 못했어요", true); return end
                             local k = #plan.res.main.turns
                             a.next, a.n = (k % 2 == 0) and "red" or "blue", k + 1
                         end
                         Net.send(a)
                     end }
            else
                self.waitText = "방장이 시작하기를 기다리고 있어요"
            end
        else
            local m = port and 24 or 40
            local pw = port and (w - 32) or 600
            local ph = port and 480 or 470
            local px, py = math.floor((w - pw) / 2), math.floor((h - ph) / 2)
            self.entry = { x = px, y = py, w = pw, h = ph, msgY = py + (port and 326 or 316) }
            if self.stage ~= "browse" then
                if port then
                    self.nameRect = { x = px + m, y = py + 84, w = pw - m * 2, h = 48 }
                    add{ label = "새 화원 만들기", font = f2, x = px + m, y = py + 142, w = pw - m * 2, h = 52, green = true,
                         disabled = self.stage == "connecting", onClick = function() self:create() end }
                    self.codeRect = { x = px + m, y = py + 208, w = pw - m * 2, h = 48 }
                    add{ label = "입장하기", font = f2, x = px + m, y = py + 264, w = pw - m * 2, h = 48, green = true,
                         disabled = #self.code ~= 4 or self.stage == "connecting", onClick = function() self:join() end }
                else
                    self.nameRect = { x = px + 40, y = py + 90, w = pw - 80, h = 48 }
                    add{ label = "새 화원 만들기", font = f2, x = px + 40, y = py + 156, w = pw - 80, h = 52, green = true,
                         disabled = self.stage == "connecting", onClick = function() self:create() end }
                    self.codeRect = { x = px + 40, y = py + 236, w = 320, h = 48 }
                    add{ label = "입장하기", font = f2, x = px + 372, y = py + 236, w = pw - 412, h = 48, green = true,
                         disabled = #self.code ~= 4 or self.stage == "connecting", onClick = function() self:join() end }
                end
            end
            if self.stage == "browse" then
                local rows = self.rooms or {}
                for i = 1, math.min(5, #rows) do
                    local r = rows[i]
                    add{ label = "입장", font = f, x = px + pw - m - 90, y = py + 86 + (i - 1) * 56, w = 90, h = 42, green = true,
                         onClick = function() self.code = r.code; self:join() end }
                end
                add{ label = "새로고침", font = f2, x = px + pw - m - 160, y = py + ph - 76, w = 160, h = 48, onClick = function() refreshList() end }
                add{ label = "뒤로", font = f2, x = px + m, y = py + ph - 76, w = 140, h = 48, onClick = function() self.stage = "entry"; self.msg = nil end }
            else
                add{ label = "공개 화원 둘러보기", font = f2, x = px + 196, y = py + ph - 76, w = pw - 196 - m, h = 48,
                     disabled = self.stage == "connecting", onClick = function() self:browse() end }
                add{ label = "뒤로", font = f2, x = px + m, y = py + ph - 76, w = 140, h = 48,
                     onClick = function() Net.close(); self.pending = nil; self.stage = "entry"; actions.back() end }
            end
        end
        self.buttons = b
    end

    function self:draw(w, h, mx, my)
        self.vs = nil
        local k = 1
        local port = h > w * 1.15
        if port then
            if w < 520 then k = w / 520 end                     -- 폰 세로: 폭 520 기준으로 배치하고 통째로 줄임
        else
            if h < 600 then k = h / 600 end                     -- 낮은 화면(폰 가로): 600 높이 기준
            if w / k < 700 then k = w / 700 end                 -- 좁은 화면: 폭 700 기준
        end
        if k < 1 then
            self.vs = k; w, h = math.floor(w / k), math.floor(h / k); mx, my = mx / k, my / k
        end
        self.port = port
        self.lastW, self.lastH = w, h
        local G = love.graphics
        if self.vs then G.push(); G.scale(self.vs, self.vs); Fonts.smooth(true) end
        local f, f2, f3 = Fonts.get(1), Fonts.get(2), Fonts.get(3)
        self:build(w, h)
        G.setColor(0.043, 0.071, 0.059, 1); G.rectangle("fill", 0, 0, w, h)
        G.setColor(1, 1, 1, 1)
        if self.stage == "lobby" and self.room then
            local r = self.room
            G.setColor(0.93, 0.95, 1.0, 1); Fonts.print(f3, "화원", 24, 20)
            G.setColor(P.textMuted); Fonts.print(f, "코드", 150, 34)
            G.setColor(1, 0.95, 0.6, 1); Fonts.print(f3, r.code, 196, 20)
            for i, side in ipairs({ "red", "blue" }) do
                local R = self.seatRect[side]
                W.panel(R.x, R.y, R.w, R.h)
                local c = self.compact
                G.setColor(P.textMuted); Fonts.print(f, "PLAYER " .. i .. (r.settings.first == side and "  · 선공" or ""), R.x + 28, R.y + (c and 14 or 26))
                local s = r.seats[side]
                local fid = r.flowers[side]
                if s and fid then
                    local tx = R.x + (c and 120 or 150)
                    G.setColor(1, 1, 1, 1); Flowers.draw(Flowers.byId(fid), "icon", R.x + (c and 64 or 80), R.y + (c and 62 or 98), c and 3 or 4, 1)
                    local sf = self.port and f2 or f3
                    G.setColor(P.text); Fonts.print(sf, fitText(sf, seatLabel(side), R.x + R.w - 10 - tx), tx, R.y + (c and 40 or 72) + (self.port and 4 or 0))
                    G.setColor(P.textMuted); Fonts.print(f, Flowers.byId(fid).name, tx, R.y + (c and 82 or 118))
                else
                    G.setColor(P.textMuted); Fonts.print(f2, "비어 있음", R.x + 28, R.y + (c and 50 or 80))
                end
            end
            -- 목록 (또는 채팅)
            local L = self.listRect
            if self.chatOpen then
                self:drawLobbyChat(L, mx, my)
            else
                W.panel(L.x, L.y, L.w, L.h)
                G.setColor(P.text); Fonts.print(f2, "정원사 " .. #r.members .. "명", L.x + 28, L.y + 24)
                local rowH = self.compact and 38 or 44
                for i = self.scroll + 1, math.min(#r.members, self.scroll + self.listVis) do
                    local m = r.members[i]
                    local ry = L.y + (self.compact and 44 or 58) + (i - self.scroll - 1) * rowH
                    G.setColor(1, 1, 1, 1); Flowers.draw(Flowers.byId(m.flower), "icon", L.x + 40, ry + 21, 1, 1)
                    G.setColor(P.text)
                    local tag = ""
                    if m.id == r.host then tag = tag .. " [방장]" end
                    if m.id == self.you then tag = tag .. " (나)" end
                    if m.away then tag = tag .. " (끊김)" end
                    local seat = (r.seats.red and r.seats.red.k == "p" and r.seats.red.id == m.id and "1") or (r.seats.blue and r.seats.blue.k == "p" and r.seats.blue.id == m.id and "2") or nil
                    Fonts.print(f, m.name .. tag .. (seat and ("   · PLAYER " .. seat) or "   · 관전"), L.x + 64, ry + 12)
                end
            end
            -- 설정
            local S = self.setRect
            if S then
                W.panel(S.x, S.y, S.w, S.h)
                G.setColor(P.text); Fonts.print(f2, "화원 설정", S.x + 28, S.y + ((self.compact and not self.port) and 10 or 24))
                local T = self.titleRect
                local edit = isHost() and not r.playing
                local shown = (Net.tfFocusId == "title" and self.titleDraft) or r.settings.title or ""
                self.field("title", T.x, T.y, T.w, T.h, shown, 20, edit and "방 이름 (최대 20글자)" or "방 이름 없음", edit, nil, mx, my)
                G.setColor(P.textMuted); Fonts.print(f, "내 꽃", S.x + 26, self.flowerY - 22)
                for _, bt in ipairs(self.buttons) do
                    if bt.flowerId then
                        W.drawButton(bt, mx, my)
                        G.setColor(1, 1, 1, bt.disabled and 0.35 or 1)
                        Flowers.draw(Flowers.byId(bt.flowerId), "icon", bt.x + bt.w / 2, bt.y + bt.h / 2, 1, bt.disabled and 0.4 or 1)
                    end
                end
                if self.waitText and not isHost() and not r.playing then
                    G.setColor(P.textMuted); Fonts.printAligned(f, self.waitText, S.x + S.w / 2, S.y + S.h - 54, "center")
                end
            end
        else
            local E = self.entry
            G.setColor(0.93, 0.95, 1.0, 1)
            W.panel(E.x, E.y, E.w, E.h)
            G.setColor(P.text); Fonts.printAligned(f3, self.stage == "browse" and "공개 화원" or "화원 입장하기", E.x + E.w / 2, E.y + 30, "center")
            if self.stage == "browse" then
                local m = self.port and 24 or 40
                local rows = self.rooms
                if rows and #rows == 0 then G.setColor(P.textMuted); Fonts.printAligned(f, "지금 열려 있는 공개 화원이 없어요. 새 화원을 만들어 [공개]로 바꿔 보세요", E.x + E.w / 2, E.y + 150, "center") end
                if not rows and not self.msg then G.setColor(P.textMuted); Fonts.printAligned(f, wakeMsg() or "불러오는 중…", E.x + E.w / 2, E.y + 150, "center") end
                for i = 1, math.min(5, rows and #rows or 0) do
                    local r = rows[i]
                    local y = E.y + 86 + (i - 1) * 56
                    local title = (r.title and r.title ~= "") and r.title or (tostring(r.host) .. "의 화원")
                    G.setColor(P.text); Fonts.print(f2, fitText(f2, title, E.w - m * 2 - 100), E.x + m, y - 2)
                    G.setColor(P.textMuted)
                    Fonts.print(f, fitText(f, tostring(r.host) .. " · " .. r.n .. "명" .. (r.playing and " · 대전 중" or ""), E.w - m * 2 - 100), E.x + m, y + 26)
                end
            else
                local editable = self.stage == "entry"
                local N, C = self.nameRect, self.codeRect
                self.field("name", N.x, N.y, N.w, N.h, self.name, 12, "정원사", editable, "이름", mx, my)
                self.field("code", C.x, C.y, C.w, C.h, self.code, 4, "AB12", editable, "코드", mx, my)
            end
            if self.msg then
                G.setColor(self.stage == "connecting" and P.textMuted or { 1, 0.65, 0.6, 1 })
                for i, ln in ipairs(W.wrap(f, self.msg, E.w - 80)) do Fonts.printAligned(f, ln, E.x + E.w / 2, E.msgY + (i - 1) * 22, "center") end
            end
            G.setColor(P.textMuted)
            if not self.vs and not self.port then Fonts.printAligned(f, "친구에게 코드를 알려 주면 같은 화원에서 대전하거나 관전할 수 있어요", E.x + E.w / 2, E.y + E.h - 120, "center") end
        end
        for _, bt in ipairs(self.buttons) do if not bt.flowerId then W.drawButton(bt, mx, my) end end
        -- 채팅 단추: 닫혀 있으면 누르는 순간 바로 글쓰기 칸이 되도록 입력칸으로도 등록 (브라우저가 같은 터치 안에서 키보드를 띄워야 함)
        if self.stage == "lobby" and self.chatBtn and not self.chatOpen then
            local B, s = self.chatBtn, self.vs or 1
            Net.tfReg("chat", B.x * s, B.y * s, B.w * s, B.h * s, self.chatText, 200, "하고 싶은 말을 적어 주세요")
        end
        self:drawStatus(w, h)
        self:drawToasts(w, h)
        if self.vs then Fonts.smooth(false); G.pop() end
    end

    -- 위쪽 가운데 안내: 내 연결이 끊겼거나, 자리에 앉은 사람의 연결이 끊겼을 때
    function self:drawStatus(w, h)
        local G = love.graphics
        local f = Fonts.get(1)
        local lines = {}
        if self.rc then
            lines[#lines + 1] = { "연결이 끊겼어요. 다시 연결하는 중… (" .. math.floor(self.rc.elapsed) .. "초)", { 1, 0.8, 0.45, 1 } }
        elseif self.room then
            for _, m in ipairs(self.room.members) do
                if m.away then
                    local seated = false
                    for _, side in ipairs({ "red", "blue" }) do local s = self.room.seats[side]; if s and s.k == "p" and s.id == m.id then seated = true end end
                    if seated then lines[#lines + 1] = { m.name .. "님의 연결이 끊겼어요. 돌아오길 기다리는 중…", { 1, 0.85, 0.55, 1 } } end
                end
            end
        end
        for i, ln in ipairs(lines) do
            local tw = f:getWidth(ln[1]) + 36
            local x, y = math.floor((w - tw) / 2), 8 + (i - 1) * 34
            G.setColor(0.05, 0.08, 0.06, 0.9); G.rectangle("fill", x, y, tw, 30, 8, 8)
            G.setColor(ln[2]); G.rectangle("line", x, y, tw, 30, 8, 8)
            Fonts.print(f, ln[1], x + 18, y + 5)
        end
    end

    function self:drawToasts(w, h)
        local G = love.graphics
        local f = Fonts.get(2)
        for i, t in ipairs(self.toasts) do
            local tw = f:getWidth(t.text) + 40
            local x, y = math.floor((w - tw) / 2), h - 70 - (#self.toasts - i) * 54
            G.setColor(0.05, 0.08, 0.06, 0.92); G.rectangle("fill", x, y, tw, 44, 8, 8)
            if t.bad then G.setColor(0.9, 0.45, 0.4, 1) else G.setColor(0.55, 0.85, 0.55, 1) end
            G.rectangle("line", x, y, tw, 44, 8, 8)
            G.setColor(P.text); Fonts.print(f, t.text, x + 20, y + 8)
        end
    end

    function self:mousepressed(x, y, button)
        if button ~= 1 then return end
        if self.vs then x, y = x / self.vs, y / self.vs end
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if not b.disabled and W.inRect(x, y, b) then b.onClick(); return end
        end
    end
    function self:wheel(x, y, wy)
        if self.vs then x, y = x / self.vs, y / self.vs end
        if self.listRect and W.inRect(x, y, self.listRect) then self.scroll = self.scroll - wy end
    end
    function self:keypressed(key)
        if Net.typing() then return end
        if key == "escape" then
            if self.chatOpen then self.chatOpen = false; return end
            if self.stage == "browse" then self.stage = "entry"; self.msg = nil; return end
            if self.stage == "lobby" then self:leave() else Net.close(); self.pending = nil; actions.back() end
        end
    end

    -- ------------------------------------------------------------------ 대전 화면 위 덧그림 (이모지·핑·이름표)
    local function overlayButtons(w, h)
        local f = Fonts.get(1)
        local b = {}
        local x0, y0 = 16, h - 60
        b[#b + 1] = { id = "emoji", label = "표정", font = f, x = x0, y = y0, w = 88, h = 44, active = self.emojiOpen,
                      onClick = function() self.emojiOpen = not self.emojiOpen end }
        local pl = (self.pingMode > 0) and ("핑 " .. PING_LABEL[PING_KINDS[self.pingMode]]) or "핑"
        b[#b + 1] = { id = "chat", label = "채팅", font = f, x = x0 + 212, y = y0, w = 100, h = 44,
                      active = self.chatOpen, onClick = function() self:toggleChat() end }
        if self.chatOpen then       -- 위쪽 입력줄 (보드는 가리지 않게 얇게)
            local bw = math.min(w - 24, 560)
            local bx = math.floor((w - bw) / 2)
            self.chatBar = { x = bx, y = 62, w = bw - 100, h = 44, all = { x = bx, y = 62, w = bw, h = 44 } }
            b[#b + 1] = { id = "chatsend", label = "보내기", font = f, x = bx + bw - 92, y = 62, w = 92, h = 44, green = true, onClick = self.sendChat }
        end
        b[#b + 1] = { id = "ping", label = pl, font = f, x = x0 + 96, y = y0, w = 108, h = 44, active = self.pingMode > 0,
                      onClick = function() self.pingMode = (self.pingMode + 1) % (#PING_KINDS + 1) end }
        if self.emojiOpen then
            for i, e in ipairs(EMOJI) do
                local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
                b[#b + 1] = { id = "e_" .. e[1], label = e[2], font = f, x = x0 + col * 76, y = y0 - 52 - (1 - row) * 0 - (1 - row) * 52 + 0, w = 70, h = 44,
                              onClick = function() Net.send({ t = "emoji", e = e[1] }); self.emojiOpen = false end }
            end
        end
        return b
    end

    function self:overlayMouse(x, y, button, L, w, h)
        self.lastW, self.lastH = w, h
        if button == 1 then
            for _, b in ipairs(overlayButtons(w, h)) do
                if W.inRect(x, y, b) then b.onClick(); return true end
            end
            if self.chatOpen and self.chatBar and W.inRect(x, y, self.chatBar) then return true end     -- 입력줄을 눌러도 보드는 안 눌림
        end
        local function ping(kind)
            local c = geo:pickCell(x, y, L)
            if c then Net.send({ t = "ping", cell = c, k = kind }); return true end
        end
        if button == 3 then return ping("here") end
        if button == 1 and self.pingMode > 0 then
            local k = PING_KINDS[self.pingMode]
            return ping(k)
        end
        return false
    end

    function self:drawOverlay(w, h, L, mx, my)
        local G = love.graphics
        local on = game.online
        if not on then return end
        local f, f2 = Fonts.get(1), Fonts.get(2)
        -- 이름표 (왼쪽 위): 누가 어느 쪽인지, 차례 표시
        for i, side in ipairs({ "red", "blue" }) do
            local y = 124 + (i - 1) * 30
            local turn = (game.currentPlayer == side and game.state ~= "gameover")
            if turn then G.setColor(1, 0.95, 0.5, 1); Fonts.print(f, "▶", 12, y + 4) end
            G.setColor(1, 1, 1, 1)
            local fl = game.flowers[side]
            if fl then Flowers.draw(fl, "icon", 44, y + 12, 1, 1) end
            G.setColor(turn and { 1, 1, 0.8, 1 } or P.textMuted)
            local kindTag = (on.drivers[side] == nil) and " (나)" or ""
            Fonts.print(f, "P" .. i .. "  " .. tostring(on.names[side]) .. kindTag, 62, y + 4)
        end
        -- 표정·채팅 기록 (왼쪽 아래): 채팅은 줄바꿈해서 여러 줄로
        self.vs = nil
        do
            local fw = math.min(w - 28, 460)
            local yb = h - 98
            for i = #self.feed, 1, -1 do
                local e = self.feed[i]
                local life = e.life or 5
                local a = math.max(0, math.min(1, (life - e.t) / 1.2))
                local lines = W.wrap(f2, e.text, fw - 24)
                local bw = 0
                for _, ln in ipairs(lines) do bw = math.max(bw, f2:getWidth(ln)) end
                local bh = #lines * 28 + 4
                yb = yb - bh - 4
                G.setColor(0.05, 0.08, 0.06, 0.8 * a); G.rectangle("fill", 14, yb, bw + 24, bh, 6, 6)
                if e.mine then G.setColor(0.75, 1, 0.8, a) else G.setColor(1, 1, 1, a) end
                for j, ln in ipairs(lines) do Fonts.print(f2, ln, 26, yb + 2 + (j - 1) * 28) end
            end
        end
        local ob = overlayButtons(w, h)
        for _, b in ipairs(ob) do W.drawButton(b, mx, my) end
        if self.chatOpen and self.chatBar then
            local C = self.chatBar
            self.field("chat", C.x, C.y, C.w, C.h, self.chatText, 200, "채팅 (Enter 로 보내기)", true, nil, mx, my)
        else
            for _, b in ipairs(ob) do
                if b.id == "chat" then Net.tfReg("chat", b.x, b.y, b.w, b.h, self.chatText, 200, "채팅 (Enter 로 보내기)") end
            end
        end
        -- 핑: 번지는 고리
        for _, p in ipairs(self.pings) do
            local cell = geo.cells[p.cell]
            if cell then
                local sx, sy = geo:toScreen(cell.x, cell.y, L)
                local c = PING_COLOR[p.k] or PING_COLOR.look
                local u = p.t / 2.2
                for k = 0, 2 do
                    local uu = (u * 2 - k * 0.22) % 1
                    if u * 2 - k * 0.22 >= 0 and u < 1 then
                        G.setColor(c[1], c[2], c[3], (1 - uu) * (1 - u) * 1.2)
                        G.setLineWidth(4); G.circle("line", sx, sy, L.R * (0.25 + 0.7 * uu)); G.setLineWidth(1)
                    end
                end
                G.setColor(c[1], c[2], c[3], 1 - u)
                Fonts.printAligned(f, p.name .. " · " .. (PING_LABEL[p.k] or ""), sx, sy - L.R * 1.1, "center")
            end
        end
        self:drawStatus(w, h)
        self:drawToasts(w, h)
    end

    return self
end

return Online
