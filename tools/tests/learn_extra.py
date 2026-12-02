# 기보 표기법 배우기 / 심화 배우기 단계표가 만들어지고 문구가 나오는지 확인
from harness import L, run_lua
run_lua(r'''
local Lessons = require("src.lessons")
local game = { owners = {}, getTurns = function() return {} end }
for _, id in ipairs({ "notation", "adv:a_place", 3, 5 }) do
    local opts = Lessons.opts({ current = function() return id end, solved = function() end })
    local self = { coach = coach }
    local steps = opts.build(self, game, geo)
    print(tostring(id), #steps)
    for i, s in ipairs(steps) do
        local t = type(s.text) == "function" and s.text() or s.text
        print("  ", i, s.kind, t)
    end
end
local N = coach.N
local mv = { cell = N:parseCell("0b"), disc = 3, steps = 2 }
print(N:format(mv))
local opts = Lessons.opts({ current = function() return "notation" end, solved = function() end })
local steps = opts.build({ coach = coach }, game, geo)
print(steps[5].praise({}, nil, mv))
print(steps[6].goal({}, nil, { cell = geo.discs[1].slots[1] }), steps[6].fail({}, nil, mv))
''')
