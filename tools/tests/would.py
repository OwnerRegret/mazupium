# [너라면?] 계산: 실수한 수 앞의 판에서 클로버의 최선 수와 설명이 나오는지
from harness import L, run_lua
run_lua(r'''
local Lessons = require("src.lessons")
local B = Lessons.BOARDS.block1
local function names(t) local o = {} for _, c in ipairs(t) do o[#o+1] = N:cellName(c) end return table.concat(o, ",") end
local pos = N:setup("r:" .. names(B.red) .. "; b:" .. names(B.blue) .. "; turn:r")
local job = Coach.job(function() return { B = coach:best(pos), h = coach:hint(pos, 3) } end)
while not job:step(1) do end
local r = job.result
print(N:format(r.B.mv), table.concat(r.h.lines, " "))
''')
