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

    -- ------------------------------------------------------------------ 서버로 보내기
    local function request(action)                 -- 연결이 되어 있으면 바로, 아니면 연결 뒤에
        if Net.state == "open" then Net.send(action); return end
        self.pending = action; self.stage = "connecting"
        self.msg = "서버에 연결하는 중…"
        Net.connect()
    end

    function self:create() request({ t = "create", name = self.name }) end
    function self:join() request({ t = "join", code = self.code, name = self.name }) end

    function self:leave()
        if self.room then Net.send({ t = "leave" }) end
        self.room, self.you, self.stage = nil, nil, "entry"
        self.pending, self.rc = nil, nil
        Net.store("room", nil)
        Net.close()
    end

    local function resetWhenDisconnected(text)
        self.room, self.you, self.stage = nil, nil, "entry"
        self.pending, self.rc = nil, nil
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
        self.feed, self.pings, self.emojiOpen, self.pingMode = {}, {}, false, 0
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
            Net.send({ t = "join", code = self.rc.code, name = self.rc.name })
            self.rc.joining, self.rc.timer = true, 10
            return
        end
        if self.pending then Net.send(self.pending); self.pending = nil end
    end)
    local function failedConnect(why)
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
        self.room, self.you = m.room, m.you
        if self.stage ~= "lobby" and not game.online then self.stage = "lobby" end
        if firstTime then Records.data.settings.onlineName = self.name; Records.save() end
        if self.justResumed then
            self.justResumed = false
            if self.rc then toast("다시 연결됐어요") else toast("같은 이름으로 이어서 들어왔어요") end
            self.rc = nil
            syncAfterResume(m.room)
        end
        Net.store("room", J.encode({ code = m.room.code, name = myName(), t = os.time() }))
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
    local function askName()
        Net.prompt("이름 (최대 12글자)", self.name, false, "정원사", function(t)
            if t and t:find("%S") then self.name = t:gsub("^%s+", ""):gsub("%s+$", ""); Records.data.settings.onlineName = self.name; Records.save() end
        end)
    end
    local function askCode()
        Net.prompt("화원 코드 (4글자)", self.code, false, "AB12", function(t)
            if t then self.code = t:upper():gsub("[^A-Z0-9]", ""):sub(1, 4) end
        end)
    end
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

    -- ------------------------------------------------------------------ 갱신
    function self:update(dt)
        for i = #self.toasts, 1, -1 do
            local t = self.toasts[i]; t.t = t.t + dt
            if t.t > 3.5 then table.remove(self.toasts, i) end
        end
        for i = #self.feed, 1, -1 do self.feed[i].t = self.feed[i].t + dt; if self.feed[i].t > 5 then table.remove(self.feed, i) end end
        for i = #self.pings, 1, -1 do self.pings[i].t = self.pings[i].t + dt; if self.pings[i].t > 2.2 then table.remove(self.pings, i) end end
        if self.rc then
            local rc = self.rc
            rc.elapsed, rc.timer = rc.elapsed + dt, rc.timer - dt
            if rc.elapsed > 600 then
                resetWhenDisconnected("연결이 오래 끊겨 있어서 화원에서 나왔어요."); Net.close()
            elseif rc.timer <= 0 then
                if Net.state == "open" then
                    if rc.joining then rc.joining = false; rc.timer = 1
                    else Net.send({ t = "join", code = rc.code, name = rc.name }); rc.joining, rc.timer = true, 10 end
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
        local b = {}
        local function add(t) b[#b + 1] = t; return t end
        if self.stage == "lobby" and self.room then
            local r = self.room
            local pad = 24
            add{ label = "나가기", font = f2, x = w - pad - 120, y = 20, w = 120, h = 44, onClick = function() self:leave() end }
            add{ label = "코드 복사", font = f2, x = w - pad - 120 - 10 - 150, y = 20, w = 150, h = 44,
                 onClick = function() Net.copy(r.code); toast("화원 코드를 복사했어요: " .. r.code) end }
            -- 자리 두 칸
            local sw = math.floor((w - pad * 3) / 2)
            local sy, sh = 92, 200
            self.seatRect = {}
            for i, side in ipairs({ "red", "blue" }) do
                local x = pad + (i - 1) * (sw + pad)
                self.seatRect[side] = { x = x, y = sy, w = sw, h = sh }
                local s = r.seats[side]
                local by = sy + sh - 62
                if not s then
                    add{ label = "앉기", font = f2, x = x + 26, y = by, w = 120, h = 40, green = true, disabled = r.playing,
                         onClick = function() Net.send({ t = "seat", side = side }) end }
                    if isHost() then
                        add{ label = "AI 넣기", font = f2, x = x + 156, y = by, w = 130, h = 40, disabled = r.playing, onClick = function()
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
                        add{ label = (s.k == "ai") and "AI 빼기" or (mine and "일어서기" or "내리기"), font = f2, x = x + 26, y = by, w = 150, h = 40, disabled = r.playing,
                             onClick = function()
                                 if s.k == "ai" then Net.send({ t = "ai", side = side })
                                 elseif mine then Net.send({ t = "seat", side = nil })
                                 else Net.send({ t = "seat", side = nil, id = s.id }) end
                             end }
                    end
                end
            end
            -- 정원사 목록 (왼쪽 아래)
            local ly = sy + sh + 20
            local lw = math.floor((w - pad * 3) * 0.46)
            self.listRect = { x = pad, y = ly, w = lw, h = h - ly - pad }
            local rowH = 44
            local visible = math.max(1, math.floor((self.listRect.h - 70) / rowH))
            self.scroll = math.max(0, math.min(math.max(0, #r.members - visible), self.scroll))
            for i = self.scroll + 1, math.min(#r.members, self.scroll + visible) do
                local m = r.members[i]
                local ry = ly + 58 + (i - self.scroll - 1) * rowH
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
            -- 설정 / 내 꽃 / 시작 (오른쪽 아래)
            local rx0 = pad * 2 + lw
            local rw = w - rx0 - pad
            self.setRect = { x = rx0, y = ly, w = rw, h = h - ly - pad }
            local y = ly + 58
            local S = r.settings
            local function row(label, text, fn)
                add{ label = label .. ": " .. text, font = f, x = rx0 + 26, y = y, w = rw - 52, h = 36, disabled = (not isHost()) or r.playing, onClick = fn }
                y = y + 42
            end
            row("선공", FIRST_LABEL[S.first] or "?", function() Net.send({ t = "settings", settings = { first = FIRST_NEXT[S.first] or "red" } }) end)
            row("관중 핑", S.pings and "허용" or "금지", function() Net.send({ t = "settings", settings = { pings = not S.pings } }) end)
            row("시작 판", (S.start ~= "" and S.start) and "지정됨" or "빈 판", askStart)
            -- 내 꽃
            self.flowerY = y + 24
            local me
            for _, m in ipairs(r.members) do if m.id == self.you then me = m end end
            local oppFlower
            local ms = mySeat()
            if ms then oppFlower = r.flowers[ms == "red" and "blue" or "red"] end
            local cols = 6
            local cell = math.min(48, math.floor((rw - 52) / cols))
            for i = 1, #Flowers.list do
                local cx = rx0 + 26 + ((i - 1) % cols) * cell
                local cy = self.flowerY + math.floor((i - 1) / cols) * cell
                add{ label = "", font = f, x = cx, y = cy, w = cell - 4, h = cell - 4, flowerId = i, active = (me and me.flower == i) or false,
                     disabled = r.playing or (oppFlower == i),
                     onClick = function() Net.send({ t = "flower", id = i }) end }
            end
            y = self.flowerY + 2 * cell + 10
            local sx = rx0 + 26
            if r.playing then
                add{ label = "관전하기", font = f2, x = sx, y = h - pad - 66, w = rw - 52, h = 48, green = true, onClick = function() self:resume() end }
            elseif isHost() then
                add{ label = "대전 시작", font = f2, x = sx, y = h - pad - 66, w = rw - 52, h = 48, green = true,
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
            local pw, ph = 600, 470
            local px, py = math.floor((w - pw) / 2), math.floor((h - ph) / 2)
            self.entry = { x = px, y = py, w = pw, h = ph }
            add{ label = "이름  " .. self.name, font = f2, x = px + 40, y = py + 90, w = pw - 80, h = 48, onClick = askName }
            add{ label = "새 화원 만들기", font = f2, x = px + 40, y = py + 156, w = pw - 80, h = 52, green = true,
                 disabled = self.stage == "connecting", onClick = function() self:create() end }
            add{ label = "코드  " .. (self.code ~= "" and self.code or "누르고 입력"), font = f2, x = px + 40, y = py + 236, w = 320, h = 48, onClick = askCode }
            add{ label = "입장하기", font = f2, x = px + 372, y = py + 236, w = pw - 412, h = 48, green = true,
                 disabled = #self.code ~= 4 or self.stage == "connecting", onClick = function() self:join() end }
            add{ label = "뒤로", font = f2, x = px + 40, y = py + ph - 76, w = 140, h = 48,
                 onClick = function() Net.close(); self.pending = nil; self.stage = "entry"; actions.back() end }
        end
        self.buttons = b
    end

    function self:draw(w, h, mx, my)
        local G = love.graphics
        local f, f2, f3 = Fonts.get(1), Fonts.get(2), Fonts.get(3)
        self:build(w, h)
        G.setColor(0.043, 0.071, 0.059, 1); G.rectangle("fill", 0, 0, w, h)
        local bg = require("src.assets").img and require("src.assets").img("title/bg.png")
        G.setColor(1, 1, 1, 1)
        if self.stage == "lobby" and self.room then
            local r = self.room
            G.setColor(0.93, 0.95, 1.0, 1); Fonts.print(f3, "화원", 24, 20)
            G.setColor(P.textMuted); Fonts.print(f, "코드", 150, 34)
            G.setColor(1, 0.95, 0.6, 1); Fonts.print(f3, r.code, 196, 20)
            for i, side in ipairs({ "red", "blue" }) do
                local R = self.seatRect[side]
                W.panel(R.x, R.y, R.w, R.h)
                G.setColor(P.textMuted); Fonts.print(f, "PLAYER " .. i .. (r.settings.first == side and "  · 선공" or ""), R.x + 28, R.y + 26)
                local s = r.seats[side]
                local fid = r.flowers[side]
                if s and fid then
                    G.setColor(1, 1, 1, 1); Flowers.draw(Flowers.byId(fid), "icon", R.x + 80, R.y + 98, 4, 1)
                    G.setColor(P.text); Fonts.print(f3, seatLabel(side), R.x + 150, R.y + 72)
                    G.setColor(P.textMuted); Fonts.print(f, Flowers.byId(fid).name, R.x + 150, R.y + 118)
                else
                    G.setColor(P.textMuted); Fonts.print(f2, "비어 있음", R.x + 28, R.y + 80)
                end
            end
            -- 목록
            local L = self.listRect
            W.panel(L.x, L.y, L.w, L.h)
            G.setColor(P.text); Fonts.print(f2, "정원사 " .. #r.members .. "명", L.x + 28, L.y + 24)
            local rowH = 44
            local visible = math.max(1, math.floor((L.h - 70) / rowH))
            for i = self.scroll + 1, math.min(#r.members, self.scroll + visible) do
                local m = r.members[i]
                local ry = L.y + 58 + (i - self.scroll - 1) * rowH
                G.setColor(1, 1, 1, 1); Flowers.draw(Flowers.byId(m.flower), "icon", L.x + 40, ry + 21, 1, 1)
                G.setColor(P.text)
                local tag = ""
                if m.id == r.host then tag = tag .. " [방장]" end
                if m.id == self.you then tag = tag .. " (나)" end
                if m.away then tag = tag .. " (끊김)" end
                local seat = (r.seats.red and r.seats.red.k == "p" and r.seats.red.id == m.id and "1") or (r.seats.blue and r.seats.blue.k == "p" and r.seats.blue.id == m.id and "2") or nil
                Fonts.print(f, m.name .. tag .. (seat and ("   · PLAYER " .. seat) or "   · 관전"), L.x + 64, ry + 12)
            end
            -- 설정
            local S = self.setRect
            W.panel(S.x, S.y, S.w, S.h)
            G.setColor(P.text); Fonts.print(f2, isHost() and "화원 설정" or "화원 설정 (방장만 바꿔요)", S.x + 28, S.y + 24)
            G.setColor(P.textMuted); Fonts.print(f, "내 꽃", S.x + 26, self.flowerY - 22)
            -- 꽃 단추에 꽃 그림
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
        else
            local E = self.entry
            G.setColor(0.93, 0.95, 1.0, 1)
            W.panel(E.x, E.y, E.w, E.h)
            G.setColor(P.text); Fonts.printAligned(f3, "화원 입장하기", E.x + E.w / 2, E.y + 30, "center")
            if self.msg then
                G.setColor(self.stage == "connecting" and P.textMuted or { 1, 0.65, 0.6, 1 })
                for i, ln in ipairs(W.wrap(f, self.msg, E.w - 80)) do Fonts.printAligned(f, ln, E.x + E.w / 2, E.y + 316 + (i - 1) * 22, "center") end
            end
            G.setColor(P.textMuted)
            Fonts.printAligned(f, "친구에게 코드를 알려 주면 같은 화원에서 대전하거나 관전할 수 있어요", E.x + E.w / 2, E.y + E.h - 120, "center")
        end
        for _, bt in ipairs(self.buttons) do if not bt.flowerId then W.drawButton(bt, mx, my) end end
        self:drawStatus(w, h)
        self:drawToasts(w, h)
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
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if not b.disabled and W.inRect(x, y, b) then b.onClick(); return end
        end
    end
    function self:wheel(x, y, wy)
        if self.listRect and W.inRect(x, y, self.listRect) then self.scroll = self.scroll - wy end
    end
    function self:keypressed(key)
        if key == "escape" then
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
        if button == 1 then
            for _, b in ipairs(overlayButtons(w, h)) do
                if W.inRect(x, y, b) then b.onClick(); return true end
            end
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
        -- 표정 기록 (왼쪽 아래)
        for i, e in ipairs(self.feed) do
            local a = math.max(0, math.min(1, (5 - e.t) / 1.2))
            G.setColor(0.05, 0.08, 0.06, 0.8 * a); G.rectangle("fill", 14, h - 130 - (#self.feed - i) * 34, f2:getWidth(e.text) + 24, 30, 6, 6)
            G.setColor(1, 1, 1, a); Fonts.print(f2, e.text, 26, h - 128 - (#self.feed - i) * 34)
        end
        for _, b in ipairs(overlayButtons(w, h)) do W.drawButton(b, mx, my) end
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
