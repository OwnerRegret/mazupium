#!/usr/bin/env python3
# 성격 층 점검: (1) 성격 없음/균형형은 기존과 같은 수, (2) 각 성격이 실제로 수를 바꾸는 비율
import os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
os.chdir(ROOT)
import lupa
L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
unpack = unpack or table.unpack
package.path = "./?.lua;./tools/?.lua;" .. package.path
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
love = { timer = { getTime = function() return os.clock() end } }
local AI = require("src.ai"); local Geometry = require("src.geometry")
local geo = Geometry.new(); local I = AI._internal; local ctx = I.makeCtx(geo)
local function run(co) local ok, v; repeat ok, v = coroutine.resume(co); assert(ok, v) until coroutine.status(co) == "dead"; return v end
local function key(mv) return mv and ((mv.cell or "-") .. "/" .. (mv.disc or "-") .. "/" .. ((mv.steps or 0) % 6)) or "nil" end
local function think(b, p, last, level, seed, style, turn)
    local owners = {}
    for c = 1, ctx.n do owners[c] = (b[c] == 1 and "red") or (b[c] == 2 and "blue") or nil end
    math.randomseed(seed)
    return run(AI.think(geo, owners, p == 1 and "red" or "blue", last[1], last[2], level, "two", { turn = turn, style = style }))
end
-- 국면 모으기: decent 끼리 두 판
local snaps = {}
for g = 1, 3 do
    math.randomseed(100 + g)
    local b = {}; for c = 1, ctx.n do b[c] = 0 end
    local last = {}
    for turn = 1, 30 do
        local p = (turn % 2 == 1) and 1 or 2
        local mv = think(b, p, last, "decent", turn * 7 + g, nil, turn)
        if not mv then break end
        if turn >= 3 and turn % 2 == 0 then
            local cp = {}; for c = 1, ctx.n do cp[c] = b[c] end
            snaps[#snaps + 1] = { b = cp, p = p, last = { last[1], last[2] }, turn = turn }
        end
        b = I.apply(ctx, b, mv, p); last[p] = mv.disc
        if I.result(ctx, b, p) then break end
    end
end
local out = { "snaps=" .. #snaps }
local styles = { "balance", "attack", "defense", "rot", "cross", "collect" }
for _, lv in ipairs({ "novice", "apprentice", "decent", "pro2" }) do
    local diff, base_same = {}, 0
    for _, s in ipairs(styles) do diff[s] = 0 end
    for i, sn in ipairs(snaps) do
        local m0 = key(think(sn.b, sn.p, sn.last, lv, 1000 + i, nil, sn.turn))
        for _, s in ipairs(styles) do
            local m = key(think(sn.b, sn.p, sn.last, lv, 1000 + i, s, sn.turn))
            if m ~= m0 then diff[s] = diff[s] + 1 end
        end
    end
    local row = lv
    for _, s in ipairs(styles) do row = row .. " " .. s .. "=" .. diff[s] end
    out[#out + 1] = row
end
RESULT = table.concat(out, "\n")
''')
print(L.eval('RESULT'))
