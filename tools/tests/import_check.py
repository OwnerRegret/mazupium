# 불러오기·이름 바꾸기·글 입력 칸 시험.  python tools/tests/import_check.py   (LÖVE 없이 스텁으로)
from harness import L, run_lua
run_lua(r'''
local stub
stub = setmetatable({}, { __index = function(t, k) return stub end, __call = function() return stub end, __len = function() return 0 end,
    __concat = function(a, b) return "" end, __lt = function() return false end, __le = function() return false end })
local function fakeFont() return { getWidth = function(_, s) local n = 0 for _ in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end return n * 10 end,
    getHeight = function() return 20 end, getAscent = function() return 16 end, getLineHeight = function() return 1 end } end
local clip = ""
local down = {}
love = { timer = { getTime = os.clock, getDelta = function() return 0.016 end },
    graphics = setmetatable({ getDimensions = function() return 1280, 720 end, getDPIScale = function() return 1 end,
        newFont = function() return fakeFont() end, getWidth = function() return 1280 end, getHeight = function() return 720 end,
        getScissor = function() return nil end }, { __index = function() return function() return stub end end }),
    mouse = { isDown = function() return false end, getPosition = function() return 0, 0 end },
    keyboard = { isDown = function(...) for _, k in ipairs({ ... }) do if down[k] then return true end end return false end, setKeyRepeat = function() end },
    system = { getClipboardText = function() return clip end, setClipboardText = function(t) clip = t end },
    filesystem = setmetatable({}, { __index = function() return function() return nil end end }),
    event = {}, math = { random = math.random } }
package.loaded["src.fonts"] = { get = function() return fakeFont() end, getArt = function() return fakeFont() end,
    print = function() end, printAligned = function() end, printCentered = function() end, printOutlined = function() end }
package.loaded["src.assets"] = { img = function() return nil end, tiled = function() return nil end, reload = function() end }
package.loaded["src.renderer"] = { new = function() return setmetatable({ view = {}, update = function() end, draw = function() end, setView = function() end }, { __index = function() return function() end end }) end }
package.loaded["src.pixel"] = { PX = 4, w = 300, h = 200, update = function() end, art = function() return {} end, setScale = function() end, begin = function() end, finish = function() end }
package.loaded["src.records"] = nil
local Records = require("src.records")
local Flowers = require("src.flowers"); Flowers.draw = function() end
local fails = 0
local function check(name, cond, extra) if not cond then fails = fails + 1; print("실패:", name, extra or "") end end

-- ---------------- 글 입력 칸
local Textbox = require("src.textbox")
local f = fakeFont()
local tb = Textbox.new{ multiline = true }
tb:textinput("가나다"); tb:textinput("a")
check("입력", tb.text == "가나다a", tb.text)
tb:keypressed("backspace"); check("글자 지우기", tb.text == "가나다", tb.text)
tb:keypressed("backspace"); check("한글 한 글자씩", tb.text == "가나", tb.text)
tb:keypressed("left"); tb:textinput("X"); check("커서 이동 후 입력", tb.text == "가X나", tb.text)
tb:keypressed("return"); check("줄바꿈", tb.text == "가X\n나", tb.text)
down.lctrl = true
tb:keypressed("a"); tb:textinput("Z"); check("전체 선택 후 입력", tb.text == "Z" or tb.text == "가X\n나Z", tb.text)
tb:setText(""); clip = "p1 살구꽃 p2 클로버\r\n1.0a-3>2"
tb:keypressed("v"); check("붙여넣기(\\r 정리)", tb.text == "p1 살구꽃 p2 클로버\n1.0a-3>2", tb.text)
down.lctrl = false
local lines = tb:layout(f, 80)
check("줄 나눔", #lines >= 3, #lines)
tb:draw(0, 0, 200, 100, f, true)
check("클릭", tb:mousepressed(30, 10))
local one = Textbox.new{ multiline = false }
one:insert("a\nb"); check("한 줄 칸은 줄바꿈이 공백", one.text == "a b", one.text)

-- ---------------- 기보 → 기록
local Importer = require("src.importer")
local function playLegal(prefixTurns, count)
  local text = {}
  for _, t in ipairs(prefixTurns or {}) do text[#text + 1] = N:format(N:turnMove(t), t.bloom ~= nil) end
  local pos, turns = N:play(table.concat(text, " "))
  for k = 1, count do
    local ms = I.moves(ctx, pos.b, pos.p, pos.mine, pos.theirs)
    text[#text + 1] = N:format(ms[(k * 7) % #ms + 1])
    pos, turns = N:play(table.concat(text, " "))
  end
  return turns
end
local main = playLegal(nil, 9)
local function branchOf(parentTurns, k, more) local base = {} for i = 1, k do base[i] = parentTurns[i] end return playLegal(base, more) end
local t2 = branchOf(main, 5, 3)
local t3 = branchOf(t2, 6, 2)
local branches = {
  { id = 1, turns = main },
  { id = 2, name = "내 분기", parent = { branch = 1, turn = 5 }, turns = t2 },
  { id = 3, parent = { branch = 2, turn = 6 }, turns = t3 },
}
local tree = N:formatTree(branches, "살구꽃", "토끼풀", false)
local board = "살구꽃-토끼풀 1a 2B p1-2"
local plan, err = Importer.parse(geo, board .. "\n" .. tree)
check("읽기", plan, err)
local gameRec, nb
if plan then
  check("꽃 이름", plan.red.name == "살구꽃" and plan.blue.name == "토끼풀")
  gameRec, nb = Importer.commit(plan)
  check("분기 수", nb == 2, nb)
  local b1, b2, b3 = gameRec.branches[1], gameRec.branches[2], gameRec.branches[3]
  check("본선 수", #b1.turns == 9, #b1.turns)
  check("분기 이름", b2.name == "내 분기" and b3.name == nil, tostring(b2.name) .. "/" .. tostring(b3.name))
  check("부모", b2.parent and b2.parent.branch == 1 and b2.parent.turn == 5)
  check("분기 3 부모", b3.parent and b3.parent.branch == b2.id and b3.parent.turn == 6, b3.parent and b3.parent.turn)
  check("물려받음", b2.turns[5].inherited and not b2.turns[6].inherited)
  check("분기 길이", #b2.turns == 8 and #b3.turns == 8, #b2.turns .. "/" .. #b3.turns)
  check("기록에 들어감", Records.data.games[#Records.data.games] == gameRec)
end
local _, e1 = Importer.parse(geo, "아무 말이나")
check("엉터리 글은 거절", e1 ~= nil)
local _, e2 = Importer.parse(geo, "p1 살구꽃 p2 클로버\n1.0a-3>2\n2.0a-1>1")
check("둘 수 없는 수는 거절", e2 and e2:find("번째 수"), tostring(e2))
local _, e3 = Importer.parse(geo, "   ")
check("빈 글", e3 ~= nil)

-- ---------------- 돌아보기 화면
local Review = require("src.review")
local rv = Review.new(geo, require("src.renderer").new(), { back = function() end })
rv:open()
local ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end)
check("불러오기 탭 닫힘 그리기", ok, e)
-- 탭 열기
for _, b in ipairs(rv.buttons) do if b.label == "불러오기" and not b.green then b.onClick() end end
check("탭 열림", rv.loadTab)
rv.loadBox:setText(board .. "\n" .. tree)
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end)
check("불러오기 탭 그리기", ok, e)
rv.loadBox:setText("엉터리"); rv:doLoad()
check("실패 메시지", rv.loadMsg and rv.loadMsg.bad)
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end); check("실패 메시지 그리기", ok, e)
rv.loadBox:setText(board .. "\n" .. tree)
local before = #Records.data.games
rv:keypressed("a")           -- 글 칸이 받음 (탭 안에서는 다른 키가 새지 않음)
down.lctrl = true; rv:keypressed("return"); down.lctrl = false
check("Ctrl+Enter 로 불러옴", #Records.data.games == before + 1 and not rv.loadTab, #Records.data.games)
check("불러온 판 선택", rv.selGame == Records.data.games[#Records.data.games])
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end); check("불러온 뒤 그리기", ok, e)

-- ---------------- 이름 바꾸기
rv.selBranch = rv.selGame.branches[2]
rv:keypressed("f2")
check("F2 로 창", rv.rename ~= nil)
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end); check("이름 창 그리기", ok, e)
rv:textinput("새"); rv:textinput("이름")
check("기존 이름이 선택되어 대체", rv.rename.tb.text == "새이름", rv.rename.tb.text)
rv:keypressed("return")
check("이름 저장", rv.selGame.branches[2].name == "새이름" and rv.rename == nil, tostring(rv.selGame.branches[2].name))
rv:keypressed("f2"); rv.rename.tb:setText("12"); rv:commitRename()
check("숫자 이름 거절", rv.rename and rv.rename.msg)
rv.rename.tb:setText("a'b"); rv:commitRename(); check("작은따옴표 거절", rv.rename and rv.rename.msg and rv.selGame.branches[2].name == "새이름")
rv.rename.tb:setText("본선 아님"); rv:commitRename()
check("다른 이름 허용", rv.selGame.branches[2].name == "본선 아님" and not rv.rename)
rv.selBranch = rv.selGame.branches[3]
rv:keypressed("f2"); rv.rename.tb:setText("본선 아님"); rv:commitRename()
check("중복 거절", rv.rename and rv.rename.msg)
rv:keypressed("escape"); check("Esc 로 취소", rv.rename == nil)
rv.selBranch = rv.selGame.branches[1]; rv:keypressed("f2")
check("본선은 못 바꿈", rv.rename == nil and rv.toast ~= nil)
-- 우클릭 메뉴
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end)
local row2
for _, r in ipairs(rv.rows) do if r.col == 2 and r.item == rv.selGame.branches[2] then row2 = r end end
if row2 then
  rv:mousepressed(row2.x + 10, row2.y + 5, 2)
  check("우클릭 메뉴", rv.ctxMenu ~= nil)
  ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end); check("메뉴 그리기", ok, e)
  local m = rv.ctxMenu.btns[1]
  check("분기 메뉴 항목", #rv.ctxMenu.btns == 3, #rv.ctxMenu.btns)
  rv:mousepressed(m.x + 5, m.y + 5, 1)
  check("메뉴로 이름 창", rv.rename ~= nil and rv.ctxMenu == nil)
  rv:keypressed("escape")
else check("분기 줄 찾기", false, "분기 칸에 줄이 없음") end
-- 게임·턴 줄 우클릭 메뉴와 지우기
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end)
for _, r in ipairs(rv.rows) do if r.col == 1 and not rowg then rowg = r end if r.col == 3 and not rowt then rowt = r end end
rv:mousepressed(rowg.x + 10, rowg.y + 5, 2)
check("게임 메뉴", rv.ctxMenu and #rv.ctxMenu.btns == 2)
rv.ctxMenu = nil
rv:mousepressed(rowt.x + 10, rowt.y + 5, 2)
check("턴 메뉴", rv.ctxMenu and #rv.ctxMenu.btns == 3)
love.system.setClipboardText("")
rv.ctxMenu.btns[2].onClick()
check("턴 기보 복사", love.system.getClipboardText():find("p1"), love.system.getClipboardText())
local Choice = require("src.choicebox")
local gcount = #Records.data.games
rv:askDelete(1, rv.selGame, "x")
Choice.active.buttons[1].onClick(); Choice.close()
check("게임 지우기", #Records.data.games == gcount - 1, #Records.data.games)
ok, e = pcall(function() rv:draw(1280, 720, 0, 0) end); check("지운 뒤 그리기", ok, e)
print(fails == 0 and "모두 통과" or ("실패 " .. fails))
''')
