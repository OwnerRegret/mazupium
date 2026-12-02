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
local Flowers0 = require("src.flowers"); Flowers0.prewarm = function() end; Flowers0.drawFrame = function() end; Flowers0.draw = function() end
love.math.newRandomGenerator = function() return { random = function(_, a, b) return a or 0.5 end, setSeed = function() end } end
local Intro = require("src.intro")
local fin
local it = Intro.new(geo, { finish = function(f) fin = f end, exit = function() end })
it:open()
local labels, drags = {}, 0
for frame = 1, 4000 do
  it:update(0.016, 0, 0)
  if it.cur and it.cur.kind == "info" and it.say > 0.3 then print("info:", it.idx, (it.cur.text:gsub("%*", ""))); it:advance() end
  if it.garden.drag then drags = drags + 1 end
  labels[#labels + 1] = it.garden.p2Name
  if it.cur and it.cur.kind == "free" then break end
end
print("drag frames", drags, "last label", tostring(it.garden.p2Name), "gone", it.cloverGone)
''')
