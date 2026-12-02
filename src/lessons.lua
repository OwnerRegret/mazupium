-- src/lessons.lua
-- ============================================================================
-- 학습하기 > 기본기 스테이지 (전통전만). 클로버가 설명하고, 퍼즐 판에서 직접 풀어 봄.
--   Lessons.list      스테이지 이름/설명 (선택 화면)
--   Lessons.opts(env) Tutorial.new 에 넘기는 옵션 { build, scene, endItems }
--     env = { current() -> 스테이지 번호, solved(id), nextStage(i), toList() }
--   판 고치기: 아래 BOARDS 표 (red/blue 칸 번호, lock = 내가 직전에 돌린 원판)
-- ============================================================================

local Flowers = require("src.flowers")
local AI      = require("src.ai")
local Notation = require("src.notation")

local Lessons = {}
local ADV = require("src.lessons_adv_data")           -- 심화 스테이지 (tools/adv_select.py 가 자기대국에서 뽑음)
Lessons.advList = ADV
local advById = {}
for _, st in ipairs(ADV) do advById[st.id] = st end

Lessons.list = {
    { id = "finish1", name = "한 줄 완성",   desc = "다섯 칸이 찬 원판,\n마지막 한 칸을 놓아 이겨요." },
    { id = "finish2", name = "돌려서 완성",  desc = "놓기만으론 모자라요.\n원판을 돌려야 완성돼요." },
    { id = "block1",  name = "막기: 놓기",   desc = "상대가 한 칸 남았어요.\n그 칸을 먼저 차지해요." },
    { id = "block2",  name = "막기: 돌리기", desc = "원판을 돌려\n상대 꽃밭을 흩뜨려요." },
    { id = "lock",    name = "잠긴 원판",    desc = "돌릴 수 없는 원판을\n읽고 계획을 세워요." },
    { id = "cross",   name = "교차칸의 힘",  desc = "여러 원판에 걸친 칸은\n한 수로 여러 일을 해요." },
    { id = "double",  name = "양수겸장",     desc = "두 원판을 동시에 노려\n막을 수 없게 해요." },
    { id = "full",    name = "가득 찬 판",   desc = "빈 칸이 없을 때는\n돌리기 싸움이에요." },
}

-- 학습하기의 별도 항목 (기본기 스테이지 목록에는 안 나옴)
Lessons.extra = {
    notation = { id = "notation", name = "기보 표기법 배우기" },
}
-- 현재 스테이지 항목: 숫자 = 기본기, "notation", "adv:<id>" = 심화
local function entry(i)
    if type(i) == "string" then
        local a = i:match("^adv:(.+)$")
        if a then return advById[a] end
        return Lessons.extra[i]
    end
    return Lessons.list[i]
end
function Lessons.advIndex(id) for k, st in ipairs(ADV) do if st.id == id then return k end end end

-- 진행 기록 (저장: Records.data.settings.learn = { done = { [id] = true } })
function Lessons.isDone(Records, id)
    local l = Records.data.settings.learn
    return l and l.done and l.done[id] or false
end
function Lessons.markDone(Records, id)
    local s = Records.data.settings
    s.learn = s.learn or { done = {} }
    s.learn.done = s.learn.done or {}
    s.learn.done[id] = true
    Records.save()
end

-- ---------------------------------------------------------------------------
-- 판 (red = 내 말, blue = 클로버 말, lock = 내가 직전에 돌려서 못 돌리는 원판)
-- ---------------------------------------------------------------------------
local BOARDS = {
    finish1 = { red = { 2, 7, 10, 13, 20, 22 }, blue = { 3, 8, 15, 17, 19, 24 }, fill1 = true },   -- 중앙 원판 5칸은 scene 에서 채움
    finish2 = { red = { 3, 4, 5, 6, 9, 14, 16, 17 }, blue = { 2, 7, 10, 11, 15, 18, 19, 21 } },
    block1  = { red = { 3, 4, 9, 13, 15, 17 }, blue = { 1, 5, 6, 20, 21, 22 } },
    block2  = { red = { 1, 7, 18, 20, 21, 22 }, blue = { 2, 3, 13, 14, 15, 16 } },
    lock    = { red = { 3, 4, 9, 13, 15, 17 }, blue = { 1, 5, 6, 20, 21, 22 }, lock = 6 },
    cross   = { red = { 1, 2, 3, 4 }, blue = { 16, 18, 19, 23 } },
    double  = { red = { 2, 4, 5, 10, 11, 12, 20 }, blue = { 7, 14, 15, 16, 17, 18, 22 } },
    notation = { red = { 1, 2, 3, 4 }, blue = { 16, 18, 19, 23 } },
    full    = { red = { 1, 4, 5, 7, 13, 14, 15, 16, 18, 19, 21, 23 }, blue = { 2, 3, 6, 8, 9, 10, 11, 12, 17, 20, 22, 24 } },
}
Lessons.BOARDS = BOARDS

local function copy(m) local o = {}; for k, v in pairs(m) do o[k] = v end; return o end

local function setBoard(game, geo, spec)
    local fl = Flowers.list
    local clover
    for _, f in ipairs(fl) do if f.key == "12_clover" then clover = f end end
    game.flowers.red, game.flowers.blue = fl[1], clover or fl[2]
    game:resetBoard(); game.state = "idle"; game.sandbox = true
    game.rule = "two"; game.pinFlip = true
    local owners, nr = {}, 0
    for _, c in ipairs(spec.red) do owners[c] = "red"; nr = nr + 1 end
    for _, c in ipairs(spec.blue) do owners[c] = "blue" end
    local nb = 0
    for _ in pairs(spec.blue) do nb = nb + 1 end
    local t = nr + nb + 1                                  -- 지금 턴 번호 (말 수 + 1)
    local turns = {}
    if spec.lock or spec.lock2 then
        turns[1] = { n = t - 2, player = "red", discId = spec.lock, steps = spec.lock and 1 or 0, owners = copy(owners) }
        turns[2] = { n = t - 1, player = "blue", discId = spec.lock2, steps = spec.lock2 and 1 or 0, owners = copy(owners) }
    end
    game.rec = { game = {}, branch = { turns = turns } }
    game.owners, game.turnCount, game.currentPlayer = owners, t, "red"
    game.pendingCell, game.selectedDiscId = nil, nil
end

-- 심화 퍼즐 → setBoard 용 spec (보드 표기법을 읽어, 둘 사람이 항상 내 말(red)이 되게 색을 맞춤)
local function advSpec(N, pz)
    local pos = N:parseBoard(pz.board)
    local red, blue = {}, {}
    for c, v in pairs(pos.b) do
        if v == pos.p then red[#red + 1] = c elseif v ~= 0 then blue[#blue + 1] = c end
    end
    table.sort(red); table.sort(blue)
    return { red = red, blue = blue, lock = pos.mine, lock2 = pos.theirs }
end

-- ---------------------------------------------------------------------------
-- 판정
-- ---------------------------------------------------------------------------
local function wonNow(self) return self.game and false end

-- 이번 턴 뒤 상대(클로버)가 바로 이길 수 있나

-- 막기 계열: 바로 지지 않더라도 평가가 블런더/실수면 통과시키지 않음
local function goodTag(self2, pos, mv)
    if not pos or not mv or not mv.cell and not mv.disc then return true end
    local r = self2.coach:rate(pos, mv)
    return r.tag ~= "blunder" and r.tag ~= "mistake"
end
local function blockFail(self2, pos, mv)
    if not pos or not mv then return nil end
    local r = self2.coach:rate(pos, mv)
    if r.tag ~= "blunder" and r.tag ~= "mistake" then return nil end
    local ex = self2.coach:explain(pos, mv, false, { quiet = true })
    return (ex.lines and ex.lines[1] or "아직 부족해요.") .. " 조금 더 좋은 방법은 없을까요?"
end

local function oppCanWin(self)
    local co = self.coach
    local pos2 = co:posFromGame(self.game)
    return #co:winMoves(pos2.b, pos2.p, pos2.mine, pos2.theirs, 1) > 0
end

local function filledButNoPin(self, pos, mv)
    local I, co = AI._internal, self.coach
    local nb = I.apply(co.ctx, pos.b, mv, pos.p)
    if I.full(co.ctx, nb, pos.p) then
        return "여섯 칸이 모두 찼는데 핀을 꽂지 않고 턴을 넘겼어요. 칸이 다 차면 나타나는 핀을 원판 가운데에 꽂아야 꽃이 펴요."
    end
end

-- ---------------------------------------------------------------------------
-- 단계표
-- ---------------------------------------------------------------------------
local function stageSteps(self, game, geo, id, env)
    local S = {}
    local function add(s) S[#S + 1] = s end
    local solved = function() env.solved(id) end

    local function puzzle(t) t.kind = "puzzle"; t.onSolved = solved; add(t) end
    local function goalWin(tt) return tt end

    if id == "notation" then
        local N = self.coach.N
        local target
        add { kind = "info", title = "기보란", text = "한 수는 *놓은 칸*과 *돌린 원판*을 이어서 적어요. 이렇게요: *0b-3>2*. 이 기록을 기보라고 해요." }
        add { kind = "info", title = "원판 번호", text = "원판에는 번호가 있어요. *0*은 가운데, 위에서 시계 방향으로 *1* 상단, *2* 우상, *3* 우하, *4* 하단, *5* 좌하, *6* 좌상이에요." }
        add { kind = "info", title = "칸 글자", text = "원판 안의 여섯 칸은 글 읽는 순서로 *a b / c d / e f*예요. 그러니 *0b*는 가운데 원판의 오른쪽 위 칸이에요." }
        add { kind = "info", title = "돌리기", text = "돌린 원판은 번호 뒤에 방향과 칸 수를 붙여요. *3>2*는 3번 원판을 오른쪽(시계)으로 두 칸, *3<1*은 왼쪽(반시계)으로 한 칸이에요. 놓기만 했다면 *0b*, 돌리기만 했다면 *-3<1*이라고 적어요." }
        puzzle { title = "내 수를 기보로", text = "아무 수나 두고 [턴 확정]을 눌러 보세요. 제가 기보로 적어 드릴게요.",
                 goal = function() return true end,
                 praise = function(self2, pos, mv) return "방금 수는 *" .. N:format(mv) .. "* 라고 적어요." end }
        puzzle { title = "기보대로 두기", text = function()
                     if not target then
                         local D = geo.discs[1]
                         for _, c in ipairs(D.slots) do if not game.owners[c] then target = c; break end end
                     end
                     return "기보 *" .. (target and N:cellName(target) or "0a") .. "* 가 가리키는 칸에 말을 놓고, 돌리지 말고 [턴 확정]을 눌러 보세요."
                 end,
                 goal = function(self2, pos, mv) return mv.cell == target and not mv.disc end,
                 fail = function(self2, pos, mv) return "방금 수는 *" .. N:format(mv) .. "* 예요. 칸 글자를 다시 읽어 볼까요?" end,
                 praise = "맞아요! 이렇게 기보를 읽고 쓸 수 있으면, 돌아보기에서 수를 정확히 짚을 수 있어요. 게임 중 *F10*을 누르면 판과 기보가 복사돼요." }
    elseif id == "finish1" then
        add { kind = "info", title = "한 줄 완성", text = "꽃을 피우는 가장 기본은 한 원판을 *내 말 여섯 개*로 채우는 거예요. 여기 중앙 원판에는 내 말이 다섯 개 있어요." }
        puzzle { title = "마지막 한 칸", text = "남은 한 칸에 말을 놓고 [턴 확정]을 눌러 보세요. 칸이 다 차면 핀이 나타나요. 핀을 원판 가운데에 꽂으면 꽃이 피어요!",
                 hold = 3.2,
                 goal = function(_, pos, mv) return game.winner == "red" end,
                 fail = filledButNoPin,
                 focus = function() return { { type = "disc", id = 1 } } end }
    elseif id == "finish2" then
        add { kind = "info", title = "돌려서 완성", text = "말을 놓기만으론 모자랄 때가 있어요. 원판을 돌리면 다른 칸의 말이 옮겨 와서 원판이 채워지기도 해요." }
        add { kind = "info", title = "생각하기", text = "한 수로 이길 방법이 하나 있어요. 말을 어디에 놓고 어느 원판을 돌리면 한 원판이 *내 말 여섯 개*가 될까요? 막히면 [힌트]를 눌러요." }
        puzzle { title = "이길 수 있어요", text = "놓고, 돌리고, [턴 확정]! 그다음 핀을 꽂아요.",
                 hold = 3.2,
                 goal = function(_, pos, mv) return game.winner == "red" end,
                 fail = filledButNoPin }
    elseif id == "block1" then
        add { kind = "info", title = "막기", text = "내 꽃만 피우는 게임이 아니에요. 방해해볼까요? *클클*. 상대 말이 한 원판에 다섯 개나 모여 있어요. 지금 두지 않으면 *다음 턴에 져요*." }
        puzzle { title = "빈 칸을 막아요", text = "상대의 위협을 막는 수를 두고 [턴 확정]을 눌러 보세요. 원판에 내 말이 한 개라도 있으면 상대는 그 원판을 채울 수 없어요.",
                 hold = 2.6,
                 goal = function(self2, pos, mv) return not oppCanWin(self2) and goodTag(self2, pos, mv) end,
                 fail = blockFail }
    elseif id == "block2" then
        add { kind = "info", title = "흩뜨리기", text = "이번엔 칸을 막는 것만으론 부족해요. 상대는 원판을 돌려서도 채울 수 있거든요. 그럴 땐 *원판을 돌려* 상대 말을 흩뜨려요." }
        puzzle { title = "돌려서 막아요", text = "상대가 다음 턴에 이기지 못하도록 막아 보세요. 놓기와 돌리기를 함께 생각해요.",
                 hold = 2.6,
                 goal = function(self2, pos, mv) return not oppCanWin(self2) and goodTag(self2, pos, mv) end,
                 fail = blockFail }
    elseif id == "lock" then
        add { kind = "info", title = "잠긴 원판", text = "자물쇠가 걸린 원판은 이번 턴에 돌릴 수 없어요. *내가 직전에 돌린 원판*과 *상대가 방금 돌린 원판*이에요." }
        puzzle { title = "돌릴 수 없다면", text = "상대가 노리는 원판은 내가 직전에 돌려서 돌릴 수 없어요. 다른 방법으로 막아 보세요.",
                 hold = 2.6,
                 goal = function(self2, pos, mv) return not oppCanWin(self2) and goodTag(self2, pos, mv) end,
                 fail = blockFail }
    elseif id == "cross" then
        add { kind = "info", title = "교차칸", text = "원판이 겹치는 칸에 놓으면 *한 수가 두 원판, 세 원판*에 도움이 돼요. 바깥쪽 칸은 한 원판에만 도움이 되죠." }
        puzzle { title = "겹치는 칸 찾기", text = "여러 원판에 걸친 칸 중에서 좋은 자리를 골라 말을 놓아 보세요.",
                 hold = 2.6,
                 goal = function(self2, pos, mv)
                     local ds = self2.coach.ctx.cellDiscs[mv.cell] or {}
                     local r = self2.coach:rate(pos, mv)
                     return #ds >= 3 and (r.tag == "best" or r.tag == "brilliant" or r.tag == "good")
                 end,
                 fail = function(self2, pos, mv)
                     local ds = self2.coach.ctx.cellDiscs[mv.cell] or {}
                     if #ds < 3 then return "그 칸은 걸쳐 있는 원판이 적어요. 세 원판이 만나는 칸이 가장 힘이 세요." end
                 end }
    elseif id == "double" then
        add { kind = "info", title = "양수겸장", text = "한 원판만 노리면 상대가 막아 버려요. 하지만 *두 원판을 한꺼번에* 노리면 한 번에 둘을 막을 수 없어요." }
        puzzle { title = "두 곳을 노려요", text = "한 수로 두 원판을 동시에 노리는 자리를 찾아 보세요.",
                 hold = 2.6,
                 goal = function(self2, pos, mv)
                     local co = self2.coach
                     local r = co:rate(pos, mv)
                     local _, by = co:facts(pos, mv, r)
                     return (by.DOUBLE_THREAT or by.WIN_NOW) and r.tag ~= "blunder" and r.tag ~= "mistake"
                 end }
    elseif id == "full" then
        add { kind = "info", title = "가득 찬 판", text = "판이 가득 차면 말을 놓을 수 없어요. 이제는 원판을 돌리는 싸움이에요. 돌려서 원판이 한 색으로 모이면 이겨요." }
        puzzle { title = "돌려서 이겨요", text = "원판을 돌려서 한 원판을 내 말로 채워 보세요. 핀을 꽂는 것도 잊지 마세요.",
                 hold = 3.2,
                 praise = "판이 가득 차도 끝이 아니에요. 원판을 돌려서 꽃을 피웠어요!",
                 goal = function() return game.winner == "red" end,
                 fail = filledButNoPin }
    end

    add { kind = "end", title = "끝", noVictory = (id ~= "finish1" and id ~= "finish2" and id ~= "full"),
          text = (Lessons.extra[id] and "수고했어요! 여기까지예요." or "잘했어요! 이 스테이지는 여기까지예요. 다음으로 넘어갈까요?") }
    return S
end


-- ---------------------------------------------------------------------------
-- 심화 스테이지: 문제 여러 개를 이어서 (src/lessons_adv_data.lua). 문제마다 판을 새로 깔고 정답은 종류별로 판정
-- ---------------------------------------------------------------------------
local ADV_INTRO = {
    a_finish = "이번엔 실제 대국에서 나온 판이에요. 이길 수 있는 수가 *딱 하나뿐*일 때가 많으니, 놓기와 돌리기를 모두 따져 봐요.",
    a_place  = "상대가 다음 턴에 이길 것 같은 판이에요. 실전에서는 막는 방법이 여러 가지라서, 그중 *내게 가장 덜 손해인 수*를 찾는 연습이에요.",
    a_rot    = "말을 놓는 것만으로는 막을 수 없는 판이에요. 원판을 돌려서 상대의 줄을 끊어야 해요. 방금 돌린 원판은 못 돌린다는 것도 잊지 마요.",
    a_full   = "빈 칸이 없는 판에서는 돌리기만 남아요. 이길 수 있으면 이기고, 아니면 상대가 이기는 돌리기를 막아요.",
    a_lock   = "잠긴 원판 때문에 쓸 수 있는 수가 크게 줄어든 판이에요. 잠금을 먼저 읽고, 남은 수 중에서 안전한 수를 찾아요.",
    a_threat = "막기만 하면 계속 끌려다녀요. 상대에게 바로 지지 않으면서, 다음 턴에 *내가 이길 수 있는 위협*을 만들어 봐요.",
    a_trap   = "가장 눈에 띄는 수가 사실은 지는 수일 수 있어요. 둔 다음에 상대가 바로 이길 길이 없는지 꼭 확인해요.",
    a_fork   = "한 수로 두 곳을 동시에 노리면 상대는 하나밖에 막지 못해요. 실제 대국에서 나온 양수겸장 자리를 찾아 봐요.",
    a_deep   = "겉보기엔 비슷한 수가 여럿이지만 끝까지 읽으면 *이기는 수는 하나뿐*이에요. 깊이 읽어 봐요.",
}
local ADV_TEXT = {
    win       = "이길 수 있는 수를 찾아요. 놓고, 돌리고, [턴 확정] 뒤에 핀을 꽂아요.",
    block     = "상대가 다음 턴에 이기지 못하게 막아 보세요.",
    lockblock = "잠긴 원판은 돌릴 수 없어요. 쓸 수 있는 수로 상대가 이기지 못하게 막아 보세요.",
    threat    = "상대에게 바로 지지 않으면서, 다음 턴에 내가 이길 수 있게 만드는 수를 찾아 보세요.",
    trap      = "상대가 바로 이기지 못하는 안전한 수를 찾아 보세요. 눈에 띄는 수가 함정일 수 있어요.",
    exact     = "이기는 수는 하나뿐이에요. 한 수를 두고 [턴 확정]을 눌러 보세요.",
}

local function advSteps(self, game, geo, L, env)
    local S = {}
    local co, N, I = self.coach, self.coach.N, AI._internal
    local n = #L.puzzles
    local function bkey(b) local t = {}; for i = 1, co.ctx.n do t[i] = b[i] end; return table.concat(t) end
    S[#S + 1] = { kind = "info", title = L.name, text = ADV_INTRO[L.id] or L.desc }
    for k, pz in ipairs(L.puzzles) do
        local st = { kind = "puzzle", title = ("문제 %d / %d"):format(k, n), text = ADV_TEXT[pz.kind] or ADV_TEXT.block,
                     hold = 2.6, fail = nil }
        local kind = pz.kind
        local label = ("ADV%d (%d/%d)"):format(Lessons.advIndex(L.id) or 0, k, n)
        st.setup = function() game.stageLabel = label end          -- 'TURN n' 아래 표시. 문제마다 갱신
        if kind == "win" then
            st.goal = function() return game.winner == "red" end
            st.fail = filledButNoPin
            st.hold = 3.2
            st.praise = "정확해요! 꽃이 활짝 피었어요."
        elseif kind == "threat" then
            st.goal = function(self2, pos, mv)
                if game.winner == "red" then return true end
                local nb = I.apply(co.ctx, pos.b, mv, pos.p)
                local q = 3 - pos.p
                if I.full(co.ctx, nb, q) or I.canWinNow(co.ctx, nb, q, pos.theirs, mv.disc) then return false end
                return I.canWinNow(co.ctx, nb, pos.p, mv.disc, nil) and true or false
            end
            st.fail = function(self2, pos, mv)
                local nb = I.apply(co.ctx, pos.b, mv, pos.p)
                local q = 3 - pos.p
                if I.full(co.ctx, nb, q) or I.canWinNow(co.ctx, nb, q, pos.theirs, mv.disc) then
                    return "그 수는 상대가 바로 이길 수 있게 돼요."
                end
                return "안전하긴 한데, 다음 턴에 내가 이길 길이 생기지 않았어요."
            end
            st.praise = "좋아요! 상대는 막아야 하고, 나는 한 걸음 앞서 있어요."
        elseif kind == "exact" then
            st.goal = function(self2, pos, mv)
                if game.winner == "red" then return true end
                local nb = I.apply(co.ctx, pos.b, mv, pos.p)
                for _, sol in ipairs(pz.sol) do
                    local m2 = N:parseMove(sol)
                    if m2 and bkey(I.apply(co.ctx, pos.b, m2, pos.p)) == bkey(nb) then return true end
                end
                return false
            end
            st.fail = function() return "그 수로는 이기지 못해요. 끝까지 읽으면 이기는 수가 하나 있어요." end
            st.praise = "정답이에요! 끝까지 읽어야 보이는 수였어요."
        else      -- block / lockblock / trap
            st.goal = function(self2, pos, mv) return not oppCanWin(self2) and goodTag(self2, pos, mv) end
            st.fail = blockFail
        end
        -- 힌트: 정답 예시를 단계별로
        local sol1 = pz.sol and pz.sol[1] and N:parseMove(pz.sol[1])
        if sol1 and (kind == "exact" or kind == "win") then
            st.hint = function(_, level)
                local ds = {}
                if sol1.cell then ds[#ds + 1] = "말을 놓고" end
                if sol1.disc then ds[#ds + 1] = "원판을 돌리는" end
                if level <= 1 then return "이기는 수는 " .. table.concat(ds, " ") .. " 수예요." end
                if level == 2 then
                    if sol1.disc then return "돌려야 하는 원판은 " .. (Notation.DISC_NAMES[Notation.NUM_OF_ID[sol1.disc]] or "?") .. " 원판이에요." end
                    return "말을 놓는 칸은 *" .. N:cellName(sol1.cell) .. "* 예요."
                end
                return "정답은 *" .. N:format(sol1) .. "* 예요."
            end
        end
        if k < n then
            local nxt = L.puzzles[k + 1]
            st.leave = function() setBoard(game, geo, advSpec(N, nxt)) end
        end
        S[#S + 1] = st
    end
    -- 마지막 문제를 풀면 완료로 기록
    S[#S].onSolved = function() env.solved(L.id) end
    -- 마지막 문제에서 꽃이 피었으면 일반 승리 화면(○○가 먼저 피었습니다 + 목록), 아니면 꽃 없는 단순 끝 화면
    local endStep
    endStep = { kind = "end", title = "끝", noVictory = true, text = "수고했어요! 이 스테이지를 마쳤어요.",
                setup = function() endStep.noVictory = (game.winner == nil) end }
    S[#S + 1] = endStep
    return S
end

function Lessons.opts(env)
    return {
        build = function(self, game, geo)
            local L = entry(env.current())
            self.lessonId = L.id
            if L.puzzles then return advSteps(self, game, geo, L, env) end
            return stageSteps(self, game, geo, L.id, env)
        end,
        scene = function(self, game, geo)
            local L = entry(env.current())
            local spec = L.puzzles and advSpec(self.coach.N, L.puzzles[1]) or copy(BOARDS[L.id])
            if spec.fill1 then
                -- 중앙 원판 5칸을 내 말로 (나머지 말은 바깥)
                local D = geo.discs[1]
                local red = {}
                for s = 1, 5 do red[#red + 1] = D.slots[s] end
                local blue = {}
                local skip = {}
                for _, c in ipairs(D.slots) do skip[c] = true end
                for _, c in ipairs(spec.blue) do if not skip[c] then blue[#blue + 1] = c end end
                for _, c in ipairs(spec.red) do if not skip[c] and #red < #blue then red[#red + 1] = c end end
                while #blue > #red do blue[#blue] = nil end
                spec = { red = red, blue = blue }
            end
            setBoard(game, geo, spec)
            game.stageLabel = (type(env.current()) == "number") and ("STAGE " .. env.current())
                or (L.puzzles and ("ADV" .. Lessons.advIndex(L.id) .. " (1/" .. #L.puzzles .. ")")) or nil      -- 'TURN n' 아래에 표시
        end,
        endItems = function(self)
            local i = env.current()
            if type(i) == "string" and i:match("^adv:") then
                local k = Lessons.advIndex(i:sub(5))
                local items = {}
                if k and ADV[k + 1] then items[#items + 1] = { "다음 스테이지", true, function() env.nextAdv(ADV[k + 1].id) end } end
                items[#items + 1] = { "다시 해 보기", not (k and ADV[k + 1]), function() self:open() end }
                items[#items + 1] = { "목록으로", false, function() env.toAdv() end }
                return items
            end
            if type(i) == "string" then
                return { { "다시 해 보기", false, function() self:open() end }, { "돌아가기", true, function() env.toLearn() end } }
            end
            local items = {}
            if Lessons.list[i + 1] then items[#items + 1] = { "다음 스테이지", true, function() env.nextStage(i + 1) end } end
            items[#items + 1] = { "다시 해 보기", not Lessons.list[i + 1], function() self:open() end }
            items[#items + 1] = { "목록으로", false, function() env.toList() end }
            return items
        end,
    }
end

return Lessons
