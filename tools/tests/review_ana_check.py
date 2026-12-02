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
local Review = require("src.review")
local Flowers = require("src.flowers")
Flowers.draw = function() end
local rv = Review.new(geo, { setView = function() end, view = {} }, {})
rv.analysis = true
local turns = { { player = "red", owners = {} }, { player = "blue", owners = {} } }
rv.selBranch = { id = 1, turns = turns }
rv.ana = { total = 2, progress = 2, done = true,
  turns = { { win = 0.5, tag = "best" }, { win = 0.4, tag = "blunder", best = { cell = 3 } } },
  acc = { red = 80, blue = 70 }, counts = { red = { best = 1 }, blue = { blunder = 1 } } }
local pfl = { red = Flowers.list[1], blue = Flowers.list[2] }
rv.noteRect = { x = 712, y = 580, w = 548, h = 200 }
rv.cloverK = 4; rv.cloverRect = { x = 462, y = 652, w = 128, h = 128 }
rv.say = { text = "이렇게 두는 게 가장 좋아요! 저를 또 누르면 다음 수를 보여 드릴게요. 직접 둬도 돼요.", t = 0 }
local ok, err = pcall(function() rv:drawAnalysis(1280, 800, 0, 0, 2, pfl) end)
print("analysis", ok, err, rv.anaBottom)
assert(ok, err)
local ok2, err2 = pcall(function() rv:drawFinal({ x = 712, y = 580, w = 548, h = 200 }, 24, pfl) end)
print("final", ok2, err2)
assert(ok2, err2)
''')
