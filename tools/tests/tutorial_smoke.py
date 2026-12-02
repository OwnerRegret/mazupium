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
local Tutorial = require("src.tutorial")
local Lessons = require("src.lessons")
local actions = { layout = function() return { cx = 700, cy = 360, R = 70, w = 1280, h = 720, PX = 4 } end, exit = function() end, start = function() end }

-- 1) 기본 튜토리얼
local t = Tutorial.new(geo, actions)
t:open()
local n = 0
while t.cur and t.cur.kind ~= "end" and n < 60 do
    t:buildButtons(1280, 720)
    local B = t:bubble(1280, 720)
    assert(B.w % 4 == 0 and B.h % 4 == 0, "말풍선 크기가 도트 배수가 아님")
    if t.cur.kind == "info" then t:advance() else t:advance() end
    n = n + 1
end
print("tutorial steps walked", n, t.cur and t.cur.title)
-- 1-b) 끝 단계(꽃이 핀 뒤): 클로버 오른쪽 아래의 가로로 넓은 상자 + 왼쪽 꼬리
if t.cur and t.cur.kind == "end" then
    t:buildButtons(1280, 720)
    local B = t:bubble(1280, 720)
    print("end bubble", B.x, B.y, B.w, B.h, #B.lines, B.tailLeft)
    assert(B.tailLeft == true, "끝 말풍선 꼬리는 왼쪽이어야 함")
    assert(B.x >= 16 + 32 * 4 + 4 * 4, "클로버 오른쪽에 있어야 함")
    assert(B.w >= 300 and B.w <= 1280 * 0.6, "가로로 넓지만 오른쪽 버튼 앞에서 멈춰야 함: " .. B.w)
    assert(B.w % 4 == 0 and B.h % 4 == 0, "도트 배수")
    assert(B.y + B.h <= 720 + 8 * 4, "화면 안 (등장 애니메이션 보정 포함)")
    local ok, err = pcall(function() t:draw(1280, 720, 0, 0) end)
    print("end draw ok", ok, err)
    assert(ok, err)
end

-- 2) 챕터 건너뛰기
t:open()
local ch1 = t.cur.chapter
t:buildButtons(1280, 720)
local has = false
for _, b in ipairs(t.buttons) do if b.id == "skipch" then has = not b.disabled end end
print("skip button enabled at start:", has)
t:skipChapter()
print("after skip:", t.cur.title, t.cur.chapter)
t:buildButtons(1280, 720)
for _, b in ipairs(t.buttons) do if b.id == "skipch" then print("skip disabled in last chapter:", b.disabled) end end

-- 3) 스테이지 / 기보 배우기
for _, id in ipairs({ 1, 3, 5, "notation", "adv:a_place" }) do
    local cur = id
    local env = { current = function() return cur end, solved = function() end, nextStage = function() end, toList = function() end, toLearn = function() end }
    local lt = Tutorial.new(geo, actions, Lessons.opts(env))
    lt:open()
    local k = 0
    while lt.cur and k < 20 do
        lt:buildButtons(1280, 720); lt:bubble(1280, 720)
        if lt.cur.kind == "end" then break end
        lt:advance(); k = k + 1
    end
    print("lesson", id, "reached", lt.cur and lt.cur.kind, "stageLabel", tostring(lt.game.stageLabel))
end

-- 4) 퍼즐 단계: 한 수 두면 클로버의 말이 남고(ready) ▶ 로 넘김
do
    local env = { current = function() return "notation" end, solved = function() end, toLearn = function() end, toList = function() end }
    local lt = Tutorial.new(geo, actions, Lessons.opts(env))
    lt:open()
    for _ = 1, 4 do lt:advance() end                       -- 안내 4개 지나 첫 퍼즐
    local g = lt.game
    g.introT = 1
    print("puzzle step", lt.cur.kind, lt.cur.title)
    local cell
    for _, c in ipairs(geo.cells) do if not g.owners[c.id] then cell = c.id; break end end
    g:togglePending(cell)
    g:confirmTurn()
    for i = 1, 400 do lt:update(0.016, 0, 0); if lt.ready then break end end
    print("ready", lt.ready, "fb", lt.fb)
    lt:buildButtons(1280, 720)
    for _, b in ipairs(lt.buttons) do if b.id == "next" then print("next disabled", b.disabled) end end
    lt:keypressed("space")
    print("after space:", lt.cur.title, "ready", lt.ready)
end
''')
