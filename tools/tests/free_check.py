# 자유 보드(game.free) 로직 시험 (LÖVE 없이)
from harness import L, run_lua
run_lua(r'''
love.system = { getClipboardText = function() return "" end }
local Game = require("src.game")
local ok, g = pcall(Game.new, geo)
assert(ok, g)
g.flowers = { red = { name = "a", color = {1,1,1} }, blue = { name = "b", color = {1,1,1} } }
g.currentPlayer = "red"
g.introT = 1
g:freeStart()
assert(g.free)
g:freePlace(1); assert(g.owners[1] == "red")
g:freeSwitchPlayer(); assert(g.currentPlayer == "blue")
g:freePlace(2); assert(g.owners[2] == "blue")
g:freeRemove(1); assert(g.owners[1] == nil and #g.free.events == 3)
g:freeUndo(); assert(g.owners[1] == "red")
g:freeRedo(); assert(g.owners[1] == nil)
g:freeCycleLock(3); assert(g:getLockedDiscs("red")[3] == "theirs")
g:freeCycleLock(3); assert(g:getLockedDiscs("red")[3] == "mine")
g:freeCycleLock(3); assert(next(g:getLockedDiscs("red")) == nil)
local pos = N:parseBoard("1abd 2ae 3aCd p1-2")
g:freeLoad(pos)
assert(g.owners[pos.owners and next(pos.owners)] ~= nil)
assert(g:getLockedDiscs("red")[pos.mine] == "mine")
g.owners = { [5] = "red" }
g:freeStop(); assert(not g.free)
assert(g:canFree() ~= nil)
-- 켜기 전 판으로 복구되는지
local g2 = Game.new(geo); g2.flowers = g.flowers; g2.currentPlayer = "red"; g2.introT = 1; g2.owners = { [7] = "blue" }
g2:freeStart(); g2:freePlace(1); g2:freeRemove(7); g2:freeSwitchPlayer()
g2:freeStop()
assert(g2.owners[7] == "blue" and g2.owners[1] == nil and g2.currentPlayer == "red", "복구 실패")
print("free ok")
''')
