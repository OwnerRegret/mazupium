# 분기 표기법 시험: 쓰기→읽기→같은 구조, 오류 사례.  python tools/tests/branch_notation_check.py
from harness import L
L.execute(r'''
local fails = 0
local function check(name, cond, extra) if not cond then fails = fails + 1; print("실패:", name, extra or "") end end

-- 실제 판 만들기: 합법수를 위에서부터 골라 둠
local function playLegal(prefixTurns, count)
  local text = {}
  for _, t in ipairs(prefixTurns or {}) do text[#text + 1] = N:format(N:turnMove(t), t.bloom ~= nil) end
  local pos, turns = N:play(table.concat(text, " "))
  for k = 1, count do
    local p = pos.p
    local ms = I.moves(ctx, pos.b, p, pos.mine, pos.theirs)
    local mv = ms[(k * 7) % #ms + 1]
    text[#text + 1] = N:format(mv)
    pos, turns = N:play(table.concat(text, " "))
    if not pos then error("합법수 구성 실패") end
  end
  return turns
end

local main = playLegal(nil, 10)
-- 분기 2: 본선 6수 뒤에서 갈라져 3수 더 / 분기 3: 분기 2 에서 8번째 수에서 / 분기 '클로버의 조언 1': 본선 4번째 수에서
local function branchOf(parentTurns, k, more) local base = {} for i = 1, k do base[i] = parentTurns[i] end return playLegal(base, more) end
local t2 = branchOf(main, 6, 4)       -- 총 10수 (앞 6수 물려받음)
local t3 = branchOf(t2, 7, 2)         -- 분기 2 의 앞 7수 + 2수
local t4 = branchOf(main, 3, 3)
local function copyTurns(ts, k) local o = {} for i = 1, k do local c = {} for kk, v in pairs(ts[i]) do c[kk] = v end c.inherited = i <= k and nil; o[i] = c end return o end
local branches = {
  { id = 1, turns = main },
  { id = 2, parent = { branch = 1, turn = 6 }, turns = t2 },
  { id = 3, parent = { branch = 2, turn = 7 }, turns = t3 },
  { id = 4, name = "클로버의 조언 1", parent = { branch = 1, turn = 3 }, turns = t4 },
  { id = 5, name = "조언 'x'", parent = { branch = 4, turn = 5 }, turns = playLegal({ t4[1], t4[2], t4[3], t4[4], t4[5] }, 1) },   -- 이름에 ' 가 있어 번호로 대체
}
for _, short in ipairs({ false, true }) do
  local str = N:formatTree(branches, "살구꽃", "클로버", short)
  if not short then print(str) end
  local g, err, at = N:parseGame(str)
  check("읽기 " .. tostring(short), g, tostring(err) .. " @" .. tostring(at))
  if g then
    check("꽃 이름", g.p1 == "살구꽃" and g.p2 == "클로버")
    check("본선 수", #g.moves == 10, #g.moves)
    check("분기 수", #g.branches == 4, #g.branches)
    local byName = {}
    for _, b in ipairs(g.branches) do byName[b.name] = b end
    check("분기 2", byName["2"] and byName["2"].to == 7 and byName["2"].parent == nil and #byName["2"].moves == 4)
    check("분기 3", byName["3"] and byName["3"].to == 8 and byName["3"].parent == "2" and #byName["3"].moves == 2)
    check("분기 이름", byName["클로버의 조언 1"] and byName["클로버의 조언 1"].to == 4 and #byName["클로버의 조언 1"].moves == 3)
    check("이름 대체", byName["5"] and byName["5"].parent == "클로버의 조언 1" and byName["5"].to == 6, byName["5"] and byName["5"].to)
    local res, e2, at2 = N:playTree(str)
    check("전체 두기 " .. tostring(short), res, tostring(e2) .. " @" .. tostring(at2))
    if res then
      -- 분기마다 마지막 판이 원래 기록과 같은가
      local want = { ["2"] = t2, ["3"] = t3, ["클로버의 조언 1"] = t4 }
      for _, b in ipairs(res.branches) do
        local w = want[b.name]
        if w then
          check("판 일치 " .. b.name, #b.turns == #w)
          if #b.turns == #w then for c = 1, 24 do if b.turns[#w].owners[c] ~= w[#w].owners[c] then check("칸 일치 " .. b.name, false, c) break end end end
        end
      end
    end
  end
end

-- 분기 없는 판은 예전 방식 그대로
local plain = N:formatTree({ { id = 1, turns = main } }, "a", "b", true)
check("분기 없음 = formatGame", plain == N:formatGame(main, "a", "b", true), plain)
local g0 = N:parseGame(plain)
check("분기 없음 읽기", g0 and #g0.branches == 0 and #g0.moves == 10)

-- 부모를 찾을 수 없는 분기: 처음부터 다 적음
local orphan = N:formatTree({ { id = 1, turns = main }, { id = 7, parent = { branch = 6, turn = 3 }, turns = t4 } }, "a", "b", true)
local go = N:parseGame(orphan)
check("고아 분기", go and go.branches[1].to == 1 and #go.branches[1].moves == #t4, orphan:sub(1, 80))

-- 오류 사례
local base = "p1a p2b;" .. table.concat((function() local o = {} for i = 1, 6 do o[i] = N:format(N:turnMove(main[i])) end return o end)(), ";")
local function expectErr(name, tail, pat)
  local g, err = N:parseGame(base .. tail)
  check("오류 " .. name, g == nil and err and err:find(pat), tostring(err))
  print("  " .. name .. " →", err)
end
expectErr("따옴표 안 닫힘", ";:'안 1-4;", "따옴표")
expectErr("없는 부모", ";:3-9.2;", "존재하지 않는")
expectErr("번호 범위 위", ";:3-9;", "범위")
expectErr("번호 0", ";:3-0;", "범위")
expectErr("이름 1", ";:1-3;", "본선")
expectErr("이름 중복", ";:2-3;;:2-4;", "이미")
expectErr("머리 모양", ";:2;", "-")
expectErr("이름 안 작은따옴표", ";:'a'b'-3;", "-")
expectErr("본선 이름 부모 빠짐 .", ";:2-3.;", "수 번호")
local okN, why = Notation.checkBranchName("안 'x'")
check("이름 검사 '", okN == false and why)
check("이름 검사 1", Notation.checkBranchName("1") == false)
check("이름 검사 정상", Notation.checkBranchName("클로버의 조언 2") == true)
check("이름 검사 빈", Notation.checkBranchName("") == false)
-- 따옴표 안의 . 과 - 는 이름의 일부
local gq = N:parseGame(base .. ";:'a.b-c'-4;")
check("이름에 . - 포함", gq and gq.branches[1].name == "a.b-c" and gq.branches[1].to == 4)
print(fails == 0 and "분기 표기법 시험: 모두 통과" or ("분기 표기법 시험 실패 " .. fails))
''')
