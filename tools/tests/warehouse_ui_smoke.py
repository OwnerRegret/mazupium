# 창고전 화면(warehouse_ui) 연기 시험: 그리기 호출을 흉내 내어 build/draw 가 오류 없이 도는지 본다
from harness import L, run_lua
run_lua(r'''
local noop = function() end
local calls = 0
love.graphics = setmetatable({ draw = function() calls = calls + 1 end, getDimensions = function() return 1080, 2222 end,
    getDPIScale = function() return 1 end }, { __index = function() return noop end })
love.filesystem = { getInfo = function() return {} end }
love.mouse = { isDown = function() return false end }
love.timer = { getTime = function() return 1.0 end }
package.loaded["src.assets"] = { img = function(rel) return { getWidth = function() return 24 end, getHeight = function() return 32 end } end }
package.loaded["src.fonts"] = { get = function() return { getHeight = function() return 14 end, getWidth = function() return 10 end } end,
    print = noop, printAligned = noop, printOutlined = noop, printCentered = noop }
package.loaded["src.flowers"] = { draw = function() end, borderColor = function() return {1,1,1} end }
package.loaded["src.widgets"] = { wrap = function(f, s, w) return { s } end, panel = noop, palette = { text = {1,1,1}, textMuted = {1,1,1} }, inRect = function() return false end }
local Game = require("src.game")
local WUI = require("src.warehouse_ui")
local Pixel = require("src.pixel")
for _, dims in ipairs({ { 1080, 2222 }, { 1280, 720 } }) do
    local w, h = dims[1], dims[2]
    Pixel.PX = (h > w) and 7 or 4
    local g = Game.new(geo)
    g.flowers = { red = { id = "a", name = "a", color = {1,1,1} }, blue = { id = "b", name = "b", color = {1,1,1} } }
    g.rule = "warehouse"; g.rec = { game = { rule = "warehouse" }, branch = { turns = {} } }
    g:resetBoard(); g.introT = 1; g.state = "idle"
    local Lyt = { cx = w / 2, cy = h * 0.5, R = (h > w) and 190 or 120, PX = Pixel.PX, w = w, h = h }
    local ui = { }
    local btns = {}
    WUI.build(ui, g, w, h, Lyt, btns)                          -- 25턴 전: [?] 만
    assert(#btns == 1 and btns[1].icon == "question")
    g.turnCount = 25; g.whAnim = { t = 0 }
    btns = {}; WUI.build(ui, g, w, h, Lyt, btns)
    for _, t in ipairs({ 0, 0.5, 1.2, 1.8, 2.4, 3.0 }) do g.whAnim.t = t; WUI.draw(ui, g, w, h, 100, 100) end
    g.whAnim = nil; g.energy.red = 2
    btns = {}; WUI.build(ui, g, w, h, Lyt, btns)
    local n = 0; for _, b in ipairs(btns) do if b.tool then n = n + 1 end end
    assert(n == 3, "도구 버튼 3개: " .. n)
    for _, b in ipairs(btns) do if b.tool then assert(b.x >= 0 and b.x + b.w <= w and b.y >= 0, "화면 안: " .. b.tool .. " " .. b.x .. "," .. b.y .. " " .. w .. "x" .. h) end end
    g.tools.fork = true; WUI.draw(ui, g, w, h, 300, 300)
    g.currentPlayer = 'blue'; WUI.draw(ui, g, w, h, 300, 300); love.timer.getTime = function() return 1.3 end; WUI.draw(ui, g, w, h, 300, 300)   -- 턴 바뀜: 두 줄이 돎
    g.currentPlayer = 'red'
    ui.whHelp = true; btns = {}; WUI.build(ui, g, w, h, Lyt, btns); WUI.drawHelp(ui, g, w, h)
    assert(btns[1].id == "wh_help_bg")
    print(w .. "x" .. h .. " ok", calls)
end
''')
