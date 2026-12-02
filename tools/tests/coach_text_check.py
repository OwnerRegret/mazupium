# 코치 문장 풀 점검: 실제 자기대국 국면에서 해설·상대 수·조언·힌트를 뽑아 빈 자리표시/빈 문장이 없는지, 문장이 얼마나 다양한지 확인
import json, random
from harness import L, run_lua
games = [json.loads(l) for l in open('selfplay/run1/games.jsonl', encoding='utf-8')][:60]
L.globals().GAMES = L.table_from([L.table_from([L.table_from({'mv': t['mv'], 'p': t['p']}) for t in g['turns']]) for g in games])
run_lua(r'''
local M = loadfile("tools/adv_mine.lua")(I, N, ctx)
local seen, bad, n = {}, 0, 0
local tags = {}
local function chk(tag, lines)
    for _, s in ipairs(lines or {}) do
        n = n + 1
        seen[s] = true
        if s == "" or s:find("[{}]") or s:find("nil") or s:find("%s%s%s") then bad = bad + 1; print("BAD", tag, s) end
    end
end
for gi, g in ipairs(GAMES) do
    local mvs, ps = {}, {}
    for t, x in ipairs(g) do mvs[t] = x.mv; ps[t] = x.p end
    local poss = M.replay(mvs, ps)
    for t = 3, #mvs, 2 do
        local pos = poss[t]
        if pos then
            local P = { b = pos.b, p = pos.p, mine = pos.mine, theirs = pos.theirs, turn = t, owners = {} }
            local ok, e = pcall(function()
                local ex = coach:explain(P, pos.mv, false); ex.name = ex.name or (ex.rate and ex.rate.tag)
                tags[ex.name or "?"] = (tags[ex.name or "?"] or 0) + 1
                chk("explain", ex.lines)
                chk("hint1", coach:hint(P, 1).lines); chk("hint3", coach:hint(P, 3).lines)
                chk("advise", coach:advise(P).lines)
                local nx = poss[t + 1]
                if nx then chk("opp", (function() local q = { b = nx.b, p = nx.p, mine = nx.mine, theirs = nx.theirs, turn = t + 1, owners = {} }; return coach:describeOpp(q, nx.mv).lines end)()) end
            end)
            if not ok then bad = bad + 1; print("ERR", e) end
        end
    end
    if gi >= 25 then break end
end
local c = 0; for _ in pairs(seen) do c = c + 1 end
print("lines", n, "distinct", c, "bad", bad)
for k, v in pairs(tags) do print(k, v) end
''')
