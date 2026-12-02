-- src/importer.lua
-- 기보 글(F9/F10 으로 복사한 것, 분기 표기법 포함)을 기록(Records)의 한 판으로 바꿔 넣기
--   Importer.parse(geo, text) → plan | nil, 오류 글, (몇 번째 수)
--   Importer.commit(plan)     → 게임 기록, 분기 수      (기록에 저장까지 함)
--   돌아보기의 [불러오기] 탭과 메인 메뉴 Ctrl+V 가 같이 씀
local Notation = require("src.notation")
local Flowers  = require("src.flowers")
local Records  = require("src.records")

local Importer = {}

local function flowerByName(name)
    if not name or name == "" then return nil end
    for _, f in ipairs(Flowers.list) do if f.name == name then return f end end
end

-- 복사한 글에는 맨 위에 보드 표기법 줄이 붙어 있을 수 있음 → 기보 머리(p1 꽃 p2 꽃)부터 읽음
local function gameText(text)
    local s = (text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    local at = s:find("p1[ \t]*[^%d%s%-;:]")
    if at then s = s:sub(at) end
    return s
end

function Importer.parse(geo, text)
    if not text or not text:find("%S") then return nil, "붙여넣은 글이 없어요" end
    local N = Notation.new(geo)
    local str = gameText(text)
    local g, err, at = N:parseGame(str)
    if not g then return nil, tostring(err) .. (at and (" (글자 " .. at .. " 근처)") or "") end
    if #g.moves == 0 then return nil, "수가 하나도 없어요" end
    local res, e2, at2 = N:playTree(str)
    if not res then return nil, tostring(e2) .. (at2 and (" (" .. at2 .. "번째 수)") or "") end
    local fa, fb = flowerByName(g.p1), flowerByName(g.p2)
    if not fa or fb == fa then fa = fa or Flowers.list[1] end
    if not fb or fb == fa then
        for _, f in ipairs(Flowers.list) do if f ~= fa then fb = f; break end end
    end
    -- 기보의 꽃 표시(#)는 true 일 뿐이라, 게임 기록처럼 '꽃이 핀 원판 번호'로 바꿔 둠
    local ctx = N.ctx
    local function fixBloom(turns)
        for _, t in ipairs(turns) do
            if t.bloom then
                local disc
                for d = 1, ctx.nd do
                    local ok = true
                    for i = 1, 6 do if t.owners[ctx.slots[d][i]] ~= t.player then ok = false; break end end
                    if ok then disc = d; break end
                end
                t.bloom = disc
            end
        end
    end
    fixBloom(res.main.turns)
    for _, b in ipairs(res.branches) do fixBloom(b.turns) end
    return { red = fa, blue = fb, parsed = g, res = res }
end

local function resultOf(pos, turns)
    if pos.ended and pos.winner then
        local last = turns[#turns]
        return { winner = pos.winner, turns = #turns, disc = last and (last.bloom or last.discId) or nil }
    end
    if #turns >= 50 then return { stalemate = true, turns = #turns } end
end

function Importer.commit(plan)
    local gameRec, mainRec = Records.newGame(plan.red.id, plan.blue.id)
    gameRec.imported = true
    mainRec.turns = plan.res.main.turns
    mainRec.result = resultOf(plan.res.main.pos, mainRec.turns)
    local byName = {}
    for _, b in ipairs(plan.res.branches) do
        local rec = { id = gameRec.nextBranchId, turns = b.turns }
        gameRec.nextBranchId = gameRec.nextBranchId + 1
        local par = b.parent and byName[b.parent] or mainRec
        local k = math.max(0, (b.to or 1) - 1)
        if k > 0 then rec.parent = { branch = par.id, turn = k } end
        for i = 1, math.min(k, #rec.turns) do rec.turns[i].inherited = true end
        if not b.name:match("^%d+$") then rec.name = b.name end
        rec.result = resultOf(b.pos, rec.turns)
        byName[b.name] = rec
        gameRec.branches[#gameRec.branches + 1] = rec
    end
    Records.save()
    return gameRec, #gameRec.branches - 1
end

return Importer
