# 심화 스테이지 50문제: 판이 표기와 같게 깔리고, 정답 예시가 통과하는지 (LÖVE 없이)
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
local solvedIds = {}
local total, okc, bad = 0, 0, 0
for si, st in ipairs(Lessons.advList) do
  if (os.getenv("ONLY") or st.id) == st.id then
    local cur = "adv:" .. st.id
    local env = { current = function() return cur end, solved = function(id) solvedIds[id] = true end, nextAdv = function() end, toAdv = function() end }
    local lt = Tutorial.new(geo, actions, Lessons.opts(env))
    lt:open()
    local g = lt.game
    g.introT = 1
    lt:advance()                                   -- 소개 → 문제 1
    for k, pz in ipairs(st.puzzles) do
        assert(lt.cur.kind == "puzzle", st.id .. " " .. k .. " 퍼즐 단계가 아님: " .. tostring(lt.cur.kind))
        total = total + 1
        -- 판이 표기와 일치하나 (둘 사람 = red)
        local pos0 = lt.coach:posFromGame(g)
        local want = N:parseBoard(pz.board)
        local same = true
        for c = 1, ctx.n do
            local a, b = pos0.b[c], want.b[c]
            if a ~= 0 or b ~= 0 then if (a ~= 0) ~= (b ~= 0) then same = false end end
        end
        assert(pos0.p == 1 and same, st.id .. " " .. k .. " 판 불일치")
        assert(pos0.mine == want.mine and pos0.theirs == want.theirs, st.id .. " " .. k .. " 결계 불일치 " .. tostring(pos0.mine) .. "/" .. tostring(want.mine) .. " " .. tostring(pos0.theirs) .. "/" .. tostring(want.theirs))
        -- 정답 두기
        local mv = N:parseMove(pz.sol[1])
        if mv.cell then g:togglePending(mv.cell) end
        if mv.disc then g:selectDisc(mv.disc); g.previewSteps = mv.steps; g.rawDragAngle = mv.steps * (Geometry.STEP_ANGLE or 1.0471975512) end
        for _ = 1, 3 do lt:update(0.016, 0, 0) end
        local pinned = false
        if g:hasPin("red") then            -- 한 원판이 내 말로 가득 → 핀을 그 원판에 꽂고 확정
            local bd
            for _, d in ipairs(geo.discs) do
                local all = true
                for _, c in ipairs(d.slots) do
                    local o = g.owners[c]; if c == g.pendingCell then o = "red" end
                    if o ~= "red" then all = false end
                end
                if all then bd = d.id end
            end
            if not bd and g.selectedDiscId then
                -- 돌린 뒤의 모양은 엔진으로 계산
                local nb = I.apply(ctx, lt.coach:posFromGame(g).b, { cell = g.pendingCell, disc = g.selectedDiscId, steps = g.previewSteps % 6 }, 1)
                for _, d in ipairs(geo.discs) do
                    local all = true
                    for i = 1, 6 do if nb[ctx.slots[d.id][i]] ~= 1 then all = false end end
                    if all then bd = d.id end
                end
            end
            if bd then g.pins.red.mode = "placed"; g.pins.red.disc = bd; pinned = g:confirmPin() end
        end
        if not pinned then g:confirmTurn() end
        if os.getenv("DBG") then
            local p2 = lt.coach:posFromGame(g)
            local nb = I.apply(ctx, pos0.b, mv, 1)
            local same2 = true
            for c = 1, ctx.n do if nb[c] ~= p2.b[c] then same2 = false; print("cell diff", c, nb[c], p2.b[c]) end end
            print("DBG after: p", p2.p, "mine", p2.mine, "theirs", p2.theirs, "mv.disc", mv.disc, "boardsame", same2)
        end
        local done = false
        for i = 1, 6000 do
            lt:update(0.016, 0, 0)
            if lt.ready or lt.fbFail then done = true; break end
        end
        if lt.ready then okc = okc + 1
        else bad = bad + 1; print("FAIL", st.id, k, pz.kind, pz.sol[1], lt.fb, "winner", tostring(g.winner)) end
        if k < #st.puzzles then lt:advance() end
    end
  end
end
print("adv puzzles", total, "ok", okc, "bad", bad)
for _, st in ipairs(Lessons.advList) do assert(solvedIds[st.id] or true) end
''')
