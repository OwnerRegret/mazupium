# 튜토리얼/스테이지 엔진이 LÖVE 없이(만능 스텁) 열리고, 단계 이동·버튼 만들기·말풍선 계산이 오류 없이 되는지 확인
from harness import L, run_lua
run_lua(r'''
local stub
stub = setmetatable({}, { __index = function(t, k) return stub end,
    __call = function() return stub end,
    __len = function() return 0 end,
    __concat = function(a, b) return "" end,
    __lt = function() return false end, __le = function() return false end })
local function fakeFont() return { getWidth = function(_, s) return #tostring(s) * 12 end, getHeight = function() return 24 end,
    getAscent = function() return 20 end, getLineHeight = function() return 1 end } end
love = { timer = { getTime = os.clock, getDelta = function() return 0.016 end },
    graphics = setmetatable({ getDimensions = function() return 1280, 720 end, getDPIScale = function() return 1 end,
        newFont = function() return fakeFont() end, getWidth = function() return 1280 end, getHeight = function() return 720 end }, { __index = function() return function() return stub end end }),
    mouse = { isDown = function() return false end, getPosition = function() return 0, 0 end },
    filesystem = setmetatable({}, { __index = function() return function() return nil end end }),
    event = {}, math = { random = math.random } }
package.loaded["src.fonts"] = { get = function() return fakeFont() end, getArt = function() return fakeFont() end,
    print = function() end, printAligned = function() end, printCentered = function() end, printOutlined = function() end }
package.loaded["src.assets"] = { img = function() return nil end, tiled = function() return nil end, reload = function() end }
package.loaded["src.renderer"] = { new = function() return setmetatable({ view = {}, update = function() end, draw = function() end, setView = function() end }, { __index = function() return function() end end }) end }
package.loaded["src.pixel"] = { PX = 4, w = 300, h = 200, update = function() end, art = function() return {} end }
local Game = require("src.game")
local Flowers = require("src.flowers")
love.system = { getClipboardText = function() return "" end }
local CoachUI = require("src.coach_ui")
local game = Game.new(geo)
game.flowers = { red = Flowers.list[1], blue = Flowers.list[2] }
game.introT = 1
local ui = CoachUI.new(game, geo, { layout = function() return { cx = 700, cy = 360, R = 70, w = 1280, h = 720, PX = 4 } end })
game.coachMode = true
ui:start()
ui.log = {}; ui.nTurns = 0
for _, t in ipairs({ "best", "good", "inacc" }) do ui.log[#ui.log + 1] = t end
game.state, game.winner, game.turnCount = "gameover", "red", 18
game.bloomT = 99
ui.sig = nil
for i = 1, 400 do ui:update(0.016) end
print("feed", #ui.feed, "insight", tostring(ui.insight))
local ok, err = pcall(function() ui:draw(1280, 720, 0, 0) end)
print("draw", ok, err)
assert(ok, err)
for i, m in ipairs(ui.feed) do print(i, m.kind, m.text) end

-- [너라면?] 보기
game.state, game.winner = "idle", nil
local k = 0
ui.myExTurn = 2
ui.coach = ui.coach
local turns = game:getTurns()
game.getTurns = function() return { { owners = { [5] = "blue" }, player = "blue", discId = 3 }, { owners = {}, player = "red" } } end
game.turnCount = 3
ui.wv_tc = 3
ui:startWouldView({ after = { [1] = 1, [2] = 2 }, B = { mv = { cell = 3, disc = 2, steps = 1 } } })
print("view", ui.wouldView ~= nil, game.coachView and game.coachView.idx)
ui.feed[#ui.feed + 1] = { text = "저라면 A1 을 뒀어요.", kind = "would", age = 1, y = 300, h = 96 }
local ok2, e2 = pcall(function() ui:draw(1280, 720, 0, 0) end)
print("draw2", ok2, e2)
local ids = {}
for _, b in ipairs(ui.buttons) do ids[#ids + 1] = b.id end
print(table.concat(ids, ","))
ui:update(1.2)
print("idx", game.coachView and game.coachView.idx)
ui:endWould()
print("ended", game.coachView == nil)
''')
