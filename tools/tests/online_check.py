# 불러오기·이름 바꾸기·글 입력 칸 시험.  python tools/tests/import_check.py   (LÖVE 없이 스텁으로)
from harness import L, run_lua
run_lua(r'''
local stub
stub = setmetatable({}, { __index = function(t, k) return stub end, __call = function() return stub end, __len = function() return 0 end,
    __concat = function(a, b) return "" end, __lt = function() return false end, __le = function() return false end })
local function fakeFont() return { getWidth = function(_, s) local n = 0 for _ in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end return n * 10 end,
    getHeight = function() return 20 end, getAscent = function() return 16 end, getLineHeight = function() return 1 end } end
local clip = ""
local down = {}
love = { timer = { getTime = os.clock, getDelta = function() return 0.016 end },
    graphics = setmetatable({ getDimensions = function() return 1280, 720 end, getDPIScale = function() return 1 end,
        newFont = function() return fakeFont() end, getWidth = function() return 1280 end, getHeight = function() return 720 end,
        getScissor = function() return nil end }, { __index = function() return function() return stub end end }),
    mouse = { isDown = function() return false end, getPosition = function() return 0, 0 end },
    keyboard = { isDown = function(...) for _, k in ipairs({ ... }) do if down[k] then return true end end return false end, setKeyRepeat = function() end },
    system = { getClipboardText = function() return clip end, setClipboardText = function(t) clip = t end },
    filesystem = setmetatable({}, { __index = function() return function() return nil end end }),
    event = {}, math = { random = math.random } }
package.loaded["src.fonts"] = { get = function() return fakeFont() end, getArt = function() return fakeFont() end,
    print = function() end, printAligned = function() end, printCentered = function() end, printOutlined = function() end }
package.loaded["src.assets"] = { img = function() return nil end, tiled = function() return nil end, reload = function() end }
package.loaded["src.renderer"] = { new = function() return setmetatable({ view = {}, update = function() end, draw = function() end, setView = function() end }, { __index = function() return function() end end }) end }
package.loaded["src.pixel"] = { PX = 4, w = 300, h = 200, update = function() end, art = function() return {} end, setScale = function() end, begin = function() end, finish = function() end }
package.loaded["src.records"] = nil
local Records = require("src.records")
local Flowers = require("src.flowers"); Flowers.draw = function() end
local fails = 0
local function check(name, cond, extra) if not cond then fails = fails + 1; print("실패:", name, extra or "") end end


Net = require("src.net"); Net.web = true
local sent = {}
function Net.cmd(t) sent[#sent+1] = t end
Net.send = function(t) sent[#sent+1] = { c = "send", d = t } end
local function lastSend(tt) for i = #sent, 1, -1 do if sent[i].d and sent[i].d.t == tt then return sent[i].d end end end
local Game = require("src.game")
local geo2 = geo
local g = Game.new(geo2)
local AIPlayer = require("src.aiplayer")
local ap = AIPlayer.new(g, geo2)
local Online = require("src.online")
local went = {}
local on = Online.new({ geo = geo2, game = g, aiplayer = ap, actions = { back = function() went.back = true end, play = function() went.play = true end,
    lobby = function() went.lobby = true end, disconnected = function() went.disc = true end } })
check("웹이 아니면 열기 막힘", (function() Net.web = false; local r = on:open(); Net.web = true; return r == false end)())
check("웹이면 열림", on:open() == true)
on:build(1280, 720); on:draw(1280, 720, 0, 0)
-- 방 정보 도착 (나=m1 방장, 상대=m2)
local function room(playing)
  return { t = "room", you = "m1", room = { code = "AB12", host = "m1", playing = playing or false,
    members = { { id = "m1", name = "나", flower = 1 }, { id = "m2", name = "친구", flower = 2 } },
    seats = { red = { k = "p", id = "m1" }, blue = { k = "p", id = "m2" } },
    flowers = { red = 1, blue = 2 }, settings = { first = "red", pings = true, start = "" } } }
end
Net.dispatch(room())
check("로비", on.stage == "lobby" and on.room.code == "AB12")
on:build(1280, 720); on:draw(1280, 720, 0, 0)
check("로비 단추 있음", #on.buttons > 5, #on.buttons)
Net.dispatch({ t = "start", flowers = { red = 1, blue = 2 }, first = "red" })
check("대전 시작", went.play and g.online and g.online.drivers.red == nil and g.online.drivers.blue == "remote", tostring(g.online and g.online.drivers.blue))
check("선공 red", g.currentPlayer == "red", g.currentPlayer)
-- 상대(red=m2) 쪽에서 온 수를 내가(blue=m1) 받는 흐름
went = {}
local function seatsRoom(you)
  local r = room(); r.you = you; return r
end
Net.dispatch({ t = "ended", reason = "end" })
on:detach()
local r2 = room(); r2.you = "m1"; r2.room.seats = { red = { k = "p", id = "m2" }, blue = { k = "p", id = "m1" } }; r2.room.host = "m2"
Net.dispatch(r2)
Net.dispatch({ t = "start", flowers = { red = 2, blue = 1 }, first = "red" })
check("blue 로 시작", g.online and g.online.drivers.red == "remote" and g.online.drivers.blue == nil)
local pos = N:play("")
local ms = I.moves(ctx, pos.b, pos.p, pos.mine, pos.theirs)
local text = N:format(ms[3])
sent = {}
Net.dispatch({ t = "move", by = "m2", side = "red", n = 1, mv = text })
check("큐에 쌓임", #g.online.queue == 1)
g.introT = 1
for i = 1, 600 do ap:update(0.05); g:update(0.05, 0, 0, { w=1280, h=720, cx=640, cy=360, R=100, PX=4 }) if g.currentPlayer == "blue" and #g.online.queue == 0 and not ap.phase then break end end
check("상대 수 반영(턴 넘어감)", g.currentPlayer == "blue", g.currentPlayer .. " turn=" .. tostring(g.turnCount))
check("받은 수는 되돌려 보내지 않음", lastSend("move") == nil)

-- ---- 연결이 끊겼다 돌아오기
sent = {}
Net.state = "open"
Net.dispatch({ t = "ws_close" })
check("끊겨도 방을 떠나지 않음", on.room ~= nil and on.rc ~= nil and not went.disc, tostring(on.rc))
Net.state = "closed"; Net.server = "wss://x"
on:update(0.5)
check("다시 연결 시도", (function() for _, c in ipairs(sent) do if c.c == "connect" then return true end end return false end)(), #sent)
Net.state = "open"
Net.dispatch({ t = "ws_open" })
local j = lastSend("join")
check("같은 이름으로 다시 입장", j and j.code == "AB12" and j.name == "나", j and j.name)
-- 못 보낸 내 수 보관
g.online.outbox[3] = { t = "move", side = "blue", n = 3, mv = "x" }
g.online.lastN = 3
sent = {}
Net.dispatch({ t = "resumed" })
local r3 = room(true); r3.you = "m1"; r3.room.seats = { red = { k = "p", id = "m2" }, blue = { k = "p", id = "m1" } }
r3.room.game = { next = "blue", n = 3, moves = { { side = "red", n = 1, mv = ms[3] and N:format(ms[3]) or "" } }, flowers = { red = 2, blue = 1 }, first = "red" }
Net.dispatch(r3)
check("복귀 뒤 재연결 상태 해제", on.rc == nil)
check("못 보낸 수를 다시 보냄", lastSend("move") and lastSend("move").n == 3, lastSend("move") and lastSend("move").n)
-- 끊김 표시
r3.room.members[2].away = true
Net.dispatch(r3)
on:build(1280, 720); on:draw(1280, 720, 0, 0); on:drawOverlay(1280, 720, { R = 100, cx = 0, cy = 0 }, 0, 0)
-- 다른 기기가 이어받으면 이 화면은 나옴
Net.dispatch({ t = "replaced" })
check("이어받히면 방에서 나옴", on.room == nil and went.disc)
Net.dispatch({ t = "ws_close" })
check("나온 뒤 끊김은 재연결 안 함", on.rc == nil)

-- ---- 채팅·공개 화원
local on2 = Online.new({ geo = geo2, game = g, aiplayer = ap, actions = { back = function() end, play = function() end, lobby = function() end, disconnected = function() end } })
on2:open(); on2:browse()
check("둘러보기 시작", on2.stage == "browse")
Net.dispatch({ t = "ws_msg", m = { t = "list", rooms = { { code = "ZZ99", host = "봄", n = 2, playing = false, open = 1, rule = "two" } } } })
on2:build(1280, 720); on2:draw(1280, 720, 0, 0)
local joinBtn
for _, bt in ipairs(on2.buttons) do if bt.label == "입장" then joinBtn = bt end end
check("목록에 입장 단추", joinBtn ~= nil)
sent = {}; Net.state = "open"
joinBtn.onClick()
check("공개 화원 입장 요청", lastSend("join") and lastSend("join").code == "ZZ99")
local r5 = room(); r5.room.chat = { { from = "m2", name = "친구", text = "안녕", at = 1 } }
Net.dispatch(r5)
check("방 들어오면 최근 채팅", #on2.chatLog == 1 and on2.chatLog[1].text == "안녕", #on2.chatLog)
Net.dispatch({ t = "ws_msg", m = { t = "chat", line = { from = "m2", name = "친구", text = "반가워요", at = 2 } } })
check("채팅 받음", #on2.chatLog == 2 and on2.unread >= 1, on2.unread)
on2:openChat(); on2:draw(1280, 720, 0, 0)
check("채팅창 열면 안 읽음 0", on2.unread == 0 and on2.chatOpen)
sent = {}
on2:mousepressed(1, 1, 1)
check("채팅창 열린 동안 뒤쪽 단추 안 눌림", #sent == 0)
on2.chatOpen = false

print(fails == 0 and '온라인 시험: 모두 통과' or ('실패 '..fails))
''')
