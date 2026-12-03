-- src/review.lua
-- ============================================================================
-- 돌아보기: 저장된 기록을 게임 → 분기 → 턴 트리로 탐색
--   턴 위에 마우스를 올리면 그때 보드와 기보, 클릭하면 고정 → [여기서부터 이어하기]
--   게임/분기 줄 위에 올려도 그 게임·분기의 마지막 보드가 미리보기로 뜸 (클릭하면 선택)
-- ============================================================================

local Fonts   = require("src.fonts")
local Flowers = require("src.flowers")
local Records = require("src.records")
local W       = require("src.widgets")
local Config  = require("src.config")
local Pixel   = require("src.pixel")
local Assets  = require("src.assets")
local Ana     = require("src.analysis")
local Coach   = require("src.coach")
local Geometry = require("src.geometry")
local Game     = require("src.game")
local Textbox  = require("src.textbox")
local Importer = require("src.importer")
local Notation = require("src.notation")
local Choice   = require("src.choicebox")

local P = W.palette

local Review = {}

-- 열 배치. v = 0: 게임 칸을 넣음(분기·턴이 넓어짐) / 1: 세 칸 / 2: 게임만 한 줄로 넓게
local function lerp(a, b, t) return a + (b - a) * t end
local SHAPE = {
    [0] = { { x = 20, w = 0 },   { x = 20, w = 330 },  { x = 362, w = 330 } },
    [1] = { { x = 20, w = 250 }, { x = 282, w = 230 }, { x = 524, w = 170 } },
    [2] = { { x = 20, w = 672 }, { x = 692, w = 0 },   { x = 692, w = 0 } },
}
-- 분석을 켜면: 세 칸일 때 크기 그대로 게임 칸만 빠지고 분기·턴이 왼쪽으로, 그 자리(444~692)에 분석 패널
local SHAPE_A = { { x = 20, w = 0 }, { x = 20, w = 230 }, { x = 262, w = 170 } }
local ANA_X, ANA_W = 444, 390
local PAGE = 50                         -- 게임 목록: 50개씩 쪽 나눔
local function columns(v, analysis)
    if analysis then
        local out = {}
        for i = 1, 3 do out[i] = { x = SHAPE_A[i].x, w = SHAPE_A[i].w } end
        out[1].rowH, out[2].rowH, out[3].rowH = 44, 44, 30
        return out
    end
    local from, to, t
    if v <= 1 then from, to, t = SHAPE[0], SHAPE[1], v else from, to, t = SHAPE[1], SHAPE[2], v - 1 end
    t = math.max(0, math.min(1, t))
    local out = {}
    for i = 1, 3 do
        out[i] = { x = math.floor(lerp(from[i].x, to[i].x, t) + 0.5), w = math.floor(lerp(from[i].w, to[i].w, t) + 0.5) }
    end
    -- 칸이 넓으면 글씨와 줄 높이를 키움
    out[1].large = out[1].w >= 400; out[1].rowH = out[1].large and 76 or 44
    out[2].large = out[2].w >= 300; out[2].rowH = out[2].large and 62 or 44
    out[3].large = out[3].w >= 300; out[3].rowH = out[3].large and 44 or 30
    return out
end

-- 이 분기에서 새로 진행한 턴 범위 ("1-14"). 갈라진 분기는 갈라진 다음 턴부터
local function ownRange(b)
    local from = b.parent and (b.parent.turn + 1) or 1
    local to = #b.turns
    if to < from then return "-" end
    return from .. "-" .. to
end
local TOP = 96

-- actions = { back = fn, resume = fn(gameRec, branchRec, k) }
function Review.new(geo, renderer, actions)
    local self = {
        geo = geo, renderer = renderer, actions = actions,
        selGame = nil, selBranch = nil,
        scroll = { 0, 0, 0 }, pinned = nil, hover = nil,
        buttons = {}, rows = {},
        v = 1, vt = 1,                  -- 게임 칸 상태(현재 / 목표). 0 = 숨김, 1 = 세 칸, 2 = 게임만
        ghost = false,                  -- 잔상: 그 턴에 놓은 말이 빛나고, 돌린 원판과 각도가 남음
        analysis = false,               -- 분석 패널 (게임 칸과 동시에 못 켬)
        page = 1, delArm = nil,
        loadTab = false, loadBox = Textbox.new{ multiline = true }, loadMsg = nil,       -- [불러오기] 탭 (기보 글을 붙여넣어 기록으로)
        rename = nil, ctxMenu = nil,                                                    -- 분기 이름 바꾸기 창 / 우클릭 메뉴
    }

    local function visibleGames()
        local list = {}
        for _, g in ipairs(Records.data.games) do
            for _, b in ipairs(g.branches) do
                if #b.turns > 0 then list[#list+1] = g; break end
            end
        end
        return list
    end

    function self:open(rec)
        local games = visibleGames()
        self.selGame = games[#games]
        self.selBranch = self.selGame and self.selGame.branches[1] or nil
        if rec and rec.game and #rec.branch.turns > 0 then          -- 방금 끝난 판을 바로 보여줌
            self.selGame, self.selBranch = rec.game, rec.branch
        end
        self.scroll = { math.max(0, #games - 8), 0, 0 }
        self.pinned = nil; self.hover = nil
        self.v, self.vt = 1, 1
        self.analysis, self.ana, self.job, self.say = false, nil, nil, nil
        self.loadTab, self.loadMsg, self.rename, self.ctxMenu = false, nil, nil, nil
        self.page = math.max(1, math.ceil(#games / PAGE))          -- 가장 최근 쪽 (고른 게임이 있는 쪽)
        for i, g in ipairs(games) do if g == self.selGame then self.page = math.ceil(i / PAGE) end end
        self.delArm = nil
        self.cols = columns(1)
        self.renderer:setView(nil)
    end

    local function flowersOf(g)
        return { red = Flowers.byId(g.flowers.red), blue = Flowers.byId(g.flowers.blue) }
    end

    function self:build(w, h)
        local rows, btns = {}, {}
        local bottom = h - 20
        local all = visibleGames()
        local pages = math.max(1, math.ceil(#all / PAGE))
        self.page = math.max(1, math.min(pages, self.page))
        local games = {}
        for i = (self.page - 1) * PAGE + 1, math.min(#all, self.page * PAGE) do games[#games + 1] = all[i] end
        self.pages = pages

        local wide = self.analysis or self.loadTab                     -- 분석·불러오기 패널이 열리면 게임 칸이 빠짐
        self.cols = columns(self.v, wide)
        local function column(ci, items)
            local C = self.cols[ci]
            if C.w < 24 then return end
            local bot = (ci == 1 and pages > 1) and (bottom - 48) or bottom        -- 쪽 넘김 버튼 자리
            local visible = math.max(1, math.floor((bot - TOP) / C.rowH))
            local maxS = math.max(0, #items - visible)
            self.scroll[ci] = math.max(0, math.min(maxS, self.scroll[ci]))
            for i = self.scroll[ci] + 1, math.min(#items, self.scroll[ci] + visible) do
                local r = { col = ci, idx = i, item = items[i], x = C.x, y = TOP + (i - self.scroll[ci] - 1) * C.rowH,
                            w = C.w, h = C.rowH }       -- 틈 없이 붙여 호버가 끊기지 않게
                if ci <= 2 then r.del = { x = C.x + C.w - 28, y = r.y + 4, w = 24, h = C.rowH - 11 } end   -- 지우기 ×
                rows[#rows+1] = r
            end
        end
        -- 미리보기: 게임 줄에 호버하면 분기·턴 칸도 그 게임으로, 분기 줄에 호버하면 턴 칸도 그 분기로 (클릭하면 고름)
        local mx, my = self.mx or -1, self.my or -1
        local function hovered(ci)
            for _, r in ipairs(rows) do if r.col == ci and W.inRect(mx, my, r) then return r.item end end
        end
        column(1, games)
        local vg = hovered(1) or self.selGame
        self.viewGame = vg
        local saved2 = self.scroll[2]
        if vg ~= self.selGame then self.scroll[2] = 0 end
        column(2, vg and vg.branches or {})
        if vg ~= self.selGame then self.scroll[2] = saved2 end
        local vb = (vg ~= self.selGame) and (vg and vg.branches[1]) or (hovered(2) or self.selBranch)
        self.viewBranch = vb
        local saved3 = self.scroll[3]
        if vb ~= self.selBranch then self.scroll[3] = 0 end
        column(3, vb and vb.turns or {})
        if vb ~= self.selBranch then self.scroll[3] = saved3 end
        for _, r in ipairs(rows) do if r.col == 3 then r.branch = vb end end
        self.rows = rows

        local f = Fonts.get(2)
        btns[#btns+1] = { label = "뒤로", font = f, x = w - 20 - 120, y = 20, w = 120, h = 44,
            onClick = function() self.actions.back() end }
        -- 게임 칸 넣기/빼기: ◀ 로 한 단계 넣고(게임만 → 세 칸 → 숨김), ▶ 로 한 단계 뺌(숨김 → 세 칸 → 게임만)
        local tx = 20 + Fonts.get(3):getWidth("돌아보기") + 20
        -- (분석이 켜져 있으면 게임 칸을 꺼낼 때 분석이 꺼짐)
        btns[#btns+1] = { label = "◀", font = f, x = tx, y = 20, w = 44, h = 40, disabled = self.vt <= 0 and not (self.analysis or self.loadTab),
            onClick = function()
                if self.analysis or self.loadTab then self.analysis, self.loadTab = false, false; self.vt = 1; self.v = 1 else self.vt = math.max(0, self.vt - 1) end   -- 분석 중이면 어느 화살표든 게임 칸을 꺼냄
            end }
        btns[#btns+1] = { label = "▶", font = f, x = tx + 52, y = 20, w = 44, h = 40, disabled = self.vt >= 2 and not (self.analysis or self.loadTab),
            onClick = function()
                if self.analysis or self.loadTab then self.analysis, self.loadTab = false, false; self.vt = 1; self.v = 1 else self.vt = math.min(2, self.vt + 1) end
            end }
        if pages > 1 then
            local C1 = self.cols[1]
            if C1.w >= 120 then
                btns[#btns+1] = { label = "◀", font = f, x = C1.x, y = bottom - 42, w = 48, h = 40, disabled = self.page <= 1,
                    onClick = function() self.page = self.page - 1; self.scroll[1] = 0 end }
                btns[#btns+1] = { label = "▶", font = f, x = C1.x + C1.w - 48, y = bottom - 42, w = 48, h = 40, disabled = self.page >= pages,
                    onClick = function() self.page = self.page + 1; self.scroll[1] = 0 end }
                self.pageLabel = { x = C1.x + C1.w / 2, y = bottom - 32, text = self.page .. " / " .. pages .. " 쪽" }
            else self.pageLabel = nil end
        else self.pageLabel = nil end
        -- 움직임 토글 (뒤로 버튼 왼쪽): 턴을 넘길 때 말이 놓이고 원판이 도는 연출
        local on = Records.data.settings.motion ~= false
        local mlabel = "움직임 " .. (on and "[켜짐]" or "[꺼짐]")
        local mw = W.fitWidth(f, mlabel, 20)
        btns[#btns+1] = { label = mlabel, font = f, active = on, x = w - 20 - 120 - 10 - mw, y = 20, w = mw, h = 44,
            onClick = function() Records.data.settings.motion = not on; Records.save() end }
        -- 잔상 / 분석 토글 (움직임 왼쪽)
        local glabel = "잔상 " .. (self.ghost and "[켜짐]" or "[꺼짐]")
        local gw = W.fitWidth(f, glabel, 20)
        local gx = w - 20 - 120 - 10 - mw - 10 - gw
        btns[#btns+1] = { label = glabel, font = f, active = self.ghost, x = gx, y = 20, w = gw, h = 44,
            onClick = function() self.ghost = not self.ghost end }
        local alabel = "분석 " .. (self.analysis and "[켜짐]" or "[꺼짐]")
        local aw = W.fitWidth(f, alabel, 20)
        local newRule = self.selGame and (self.selGame.rule == "conv" or self.selGame.rule == "convlite" or self.selGame.rule == "warehouse")
        btns[#btns+1] = { label = alabel, font = f, active = self.analysis, x = gx - 10 - aw, y = 20, w = aw, h = 44,
            disabled = newRule and true or nil,                       -- 이식전·창고전 판은 아직 분석하지 않음 (전통 규칙 기준 분석기)
            onClick = function()
                self.analysis = not self.analysis
                if self.analysis then self.vt = 1; self.v = 1; self.loadTab = false end              -- 게임 칸(메뉴)은 닫힘
            end }
        local llabel = "불러오기"
        local lw = W.fitWidth(f, llabel, 20)
        btns[#btns+1] = { label = llabel, font = f, active = self.loadTab, x = gx - 10 - aw - 10 - lw, y = 20, w = lw, h = 44,
            onClick = function()
                self.loadTab = not self.loadTab
                if self.loadTab then self.vt = 1; self.v = 1; self.analysis = false; self.loadMsg = nil end
            end }
        -- 분석 패널의 클로버 (누르면 최선의 수 분기)
        -- (분석 패널 아래, 기보 왼쪽 상자 안)
        self.cloverK = math.max(3, math.min(5, math.floor(h / 230)))       -- 클로버 도트 배율 (창이 클수록 큼)
        self.cloverRect = self.analysis and { x = ANA_X + 18, y = h - 20 - 32 * self.cloverK, w = 32 * self.cloverK, h = 32 * self.cloverK } or nil     -- 상자 없이 풀밭에 서 있음 (말풍선은 그 위)

        -- 보드/기보 영역
        local x0 = wide and (ANA_X + ANA_W + 16) or 712      -- 분석 중에는 보드를 오른쪽으로
        local bw = w - x0 - 20
        self.L = nil
        local boardH = h - TOP - 230
        -- 이 화면은 보드가 들어갈 만큼 도트 배율을 따로 정함
        local B = Config.board
        local PXr = math.max(1, math.floor(math.min(bw / (B.discR * 4.3), boardH / (B.discR * 4.3))))
        Pixel.setScale(PXr, w, h)
        local function snap(v) return (math.floor(v / PXr) + 0.5) * PXr end
        self.L = { w = w, h = h, cx = snap(x0 + bw * 0.5), cy = snap(TOP + boardH * 0.5), R = B.discR * PXr }
        self.noteRect = { x = self.loadTab and x0 or 712, y = h - 220, w = w - (self.loadTab and x0 or 712) - 20, h = 200 }
        if self.loadTab then self:buildLoad(btns, w, h, f) end

        local shownTurn = self.hover or self.pinned
        local pad = W.panelInset(self.noteRect.w, self.noteRect.h)
        if self.live and self.play then                                  -- 직접 두는 보드: [턴 확정] [되돌리기]
            local bwid = math.floor((self.noteRect.w - pad * 2 - 12) / 2)
            local by = self.noteRect.y + self.noteRect.h - 44 - pad + 6
            local pl = self.play
            btns[#btns+1] = { label = "턴 확정", font = f, x = self.noteRect.x + pad, y = by, w = bwid, h = 44, green = true,
                disabled = not pl:canConfirm() and not (pl.pins[pl.currentPlayer].visible and pl.pins[pl.currentPlayer].mode == "placed"),
                onClick = function() self:livePlay("confirm") end }
            btns[#btns+1] = { label = "되돌리기", font = f, x = self.noteRect.x + pad + bwid + 12, y = by, w = bwid, h = 44,
                disabled = pl.pendingCell == nil and pl.previewSteps == 0,
                onClick = function() self:livePlay("reset") end }
        elseif self.pinned and self.selBranch and self.selBranch.turns[self.pinned] then
            btns[#btns+1] = { label = "여기서부터 이어하기", font = f, resume = true,
                x = self.noteRect.x + W.panelInset(self.noteRect.w, self.noteRect.h), y = self.noteRect.y + self.noteRect.h - 44 - W.panelInset(self.noteRect.w, self.noteRect.h) + 6,
                w = self.noteRect.w - 2 * W.panelInset(self.noteRect.w, self.noteRect.h), h = 44,
                bgColor = P.emerald, hoverColor = P.emeraldHover,
                onClick = function()
                    local k = self.pinned
                    self.actions.resume(self.selGame, self.selBranch, k)
                end }
        end
        self.buttons = btns
    end


    -- ------------------------------------------------------------------
    -- 불러오기 탭 / 분기 이름 바꾸기
    -- ------------------------------------------------------------------
    function self:toastSay(text) self.toast = { text = text, t = 0 } end

    function self:buildLoad(btns, w, h, f)
        local px, py, pw = ANA_X, TOP - 36, ANA_W
        local ph = h - 20 - py
        local pad = W.panelInset(pw, ph)
        self.loadPanel = { x = px, y = py, w = pw, h = ph, pad = pad }
        local bx, bw = px + pad, pw - 2 * pad
        local by = py + ph - pad - 44
        local top = py + pad + 56
        self.loadBoxR = { x = bx, y = top, w = bw, h = math.max(80, by - 12 - 44 - top) }
        self.loadMsgY = self.loadBoxR.y + self.loadBoxR.h + 8
        local gw = math.floor(bw * 0.62)
        btns[#btns+1] = { label = "불러오기", font = f, green = true, x = bx, y = by, w = gw, h = 44,
            disabled = not self.loadBox.text:find("%S"), onClick = function() self:doLoad() end }
        btns[#btns+1] = { label = "비우기", font = f, x = bx + gw + 8, y = by, w = bw - gw - 8, h = 44,
            disabled = self.loadBox.text == "", onClick = function() self.loadBox:setText(""); self.loadMsg = nil end }
    end

    function self:doLoad()
        local plan, err = Importer.parse(self.geo, self.loadBox.text)
        if not plan then self.loadMsg = { text = err, bad = true }; return end
        local rec, nb = Importer.commit(plan)
        local games = visibleGames()
        self.selGame, self.selBranch = rec, rec.branches[1]
        for i, g in ipairs(games) do if g == rec then self.page = math.ceil(i / PAGE) end end
        self.scroll = { math.max(0, #games - 8), 0, 0 }
        self.pinned, self.hover, self.ana = nil, nil, nil
        self.loadTab, self.loadMsg = false, nil
        self.loadBox:setText("")
        self:toastSay("기보를 불러왔어요! 게임 #" .. rec.id .. (nb > 0 and (" · 분기 " .. nb .. "개 함께") or ""))
    end

    function self:drawLoad(w, h, mx, my)
        local G = love.graphics
        local L = self.loadPanel
        if not L then return end
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        W.panel(L.x, L.y, L.w, L.h)
        local ix, iw = L.x + L.pad, L.w - L.pad * 2
        G.setColor(P.text); Fonts.print(f2, "기보 불러오기", ix, L.y + L.pad - 4)
        G.setColor(P.textMuted)
        Fonts.print(f1, "복사한 기보(F9/F10)를 붙여넣고 고칠 수도 있어요.", ix, L.y + L.pad + 28)
        local R = self.loadBoxR
        self.loadBox:draw(R.x, R.y, R.w, R.h, f1, true,
            "여기에 기보를 붙여넣으세요 (Ctrl+V)\n\np1 살구꽃 p2 클로버\n1.0a-3>2\n2.0b-2<1\n...")
        local m = self.loadMsg
        if m then
            if m.bad then G.setColor(1, 0.6, 0.55, 1) else G.setColor(0.7, 1, 0.75, 1) end
            for i, ln in ipairs(W.wrap(f1, m.text, iw)) do
                if i <= 2 then Fonts.print(f1, ln, ix, self.loadMsgY + (i - 1) * 22) end
            end
        else
            G.setColor(P.textMuted); Fonts.print(f1, "Ctrl+Enter 로도 불러와요", ix, self.loadMsgY)
        end
    end

    function self:beginRename(b)
        b = b or self.selBranch
        self.ctxMenu = nil
        if not b or not self.selGame then return end
        if b == self.selGame.branches[1] then self:toastSay("본선(분기 " .. b.id .. ")은 이름을 바꿀 수 없어요"); return end
        local tb = Textbox.new{ multiline = false, text = b.name or "", maxLen = 48 }
        tb.anchor = (tb.text ~= "") and 1 or nil
        self.rename = { branch = b, tb = tb, msg = nil }
    end

    function self:commitRename()
        local rn = self.rename
        if not rn then return end
        local name = rn.tb.text:match("^%s*(.-)%s*$")
        if name == "" then name = nil end
        if name then
            local ok, why = Notation.checkBranchName(name)
            if not ok then rn.msg = why; return end
            if name:match("^%d+$") then rn.msg = "숫자만으로는 지을 수 없어요 (분기 번호와 겹쳐요)."; return end
            for _, b2 in ipairs(self.selGame.branches) do
                if b2 ~= rn.branch and b2.name == name then rn.msg = "이미 다른 분기가 쓰는 이름이에요."; return end
            end
        end
        rn.branch.name = name
        Records.save()
        self.rename = nil
        self:toastSay(name and ("분기 이름을 '" .. name .. "'(으)로 바꿨어요") or "분기 이름을 기본으로 되돌렸어요")
    end

    local function renameLayout(self, w, h)
        local pw, ph = math.min(500, w - 40), 230
        local px, py = math.floor((w - pw) / 2), math.floor((h - ph) / 2)
        local pad = 28
        local f = Fonts.get(2)
        local bw = math.floor((pw - 2 * pad - 10) / 2)
        local by = py + ph - pad - 44 + 8
        return { x = px, y = py, w = pw, h = ph, pad = pad, tb = { x = px + pad, y = py + pad + 62, w = pw - 2 * pad, h = 40 },
                 btns = {
                    { label = "확인", font = f, green = true, x = px + pad, y = by, w = bw, h = 44, onClick = function() self:commitRename() end },
                    { label = "취소", font = f, x = px + pad + bw + 10, y = by, w = bw, h = 44, onClick = function() self.rename = nil end } } }
    end

    function self:drawRename(w, h, mx, my)
        local rn = self.rename
        if not rn then return end
        local G = love.graphics
        G.setColor(0, 0, 0, 0.55); G.rectangle("fill", 0, 0, w, h)
        local L = renameLayout(self, w, h)
        G.setColor(1, 1, 1, 1); W.panel(L.x, L.y, L.w, L.h)
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        G.setColor(P.text); Fonts.print(f2, "분기 " .. rn.branch.id .. " 이름 바꾸기", L.x + L.pad, L.y + L.pad - 4)
        G.setColor(P.textMuted); Fonts.print(f1, "비워 두면 기본 이름으로 돌아가요", L.x + L.pad, L.y + L.pad + 30)
        rn.tb:draw(L.tb.x, L.tb.y, L.tb.w, L.tb.h, f1, true)
        if rn.msg then G.setColor(1, 0.6, 0.55, 1); Fonts.print(f1, rn.msg, L.x + L.pad, L.tb.y + L.tb.h + 6) end
        for _, b in ipairs(L.btns) do W.drawButton(b, mx, my) end
    end

    -- 우클릭 메뉴 (게임 / 분기 / 턴 줄 위에서)
    local function namesOf(g)
        local a, b = Flowers.byId(g.flowers.red), Flowers.byId(g.flowers.blue)
        return a and a.name, b and b.name
    end

    function self:copyText(str, msg)
        require("src.clip").set(str)
        self:toastSay(msg)
    end

    function self:deleteItem(col, item)
        if col == 1 then
            Records.deleteGame(item)
            if self.selGame == item then self.selGame, self.selBranch = nil, nil end
        else
            local what = Records.deleteBranch(self.selGame, item)
            if what == "game" then self.selGame, self.selBranch = nil, nil
            elseif self.selBranch == item then self.selBranch = self.selGame.branches[1] end
        end
        self.pinned, self.hover, self.ana, self.delArm = nil, nil, nil, nil
        if not self.selGame then
            local list = visibleGames(); self.selGame = list[#list]
            self.selBranch = self.selGame and self.selGame.branches[1] or nil
        end
    end

    function self:askDelete(col, item, what)
        Choice.open{ title = "지울까요?", text = what .. " 지우면 되돌릴 수 없어요.",
            buttons = { { label = "지우기", onClick = function() self:deleteItem(col, item) end }, { label = "취소" } } }
    end

    local function ctxMenuFor(self, r, x, y)
        local g = self.selGame
        local items = {}
        local function add(label, fn) items[#items + 1] = { label = label, onClick = fn } end
        if r.col == 1 then
            local gm = r.item
            local na, nb = namesOf(gm)
            add("기보 복사 (분기 포함)", function() self:copyText(Notation.new(self.geo):formatTree(gm.branches, na, nb, false), "기보를 복사했어요!") end)
            add("게임 지우기", function() self:askDelete(1, gm, "게임 #" .. gm.id .. "을(를)") end)
        elseif r.col == 2 then
            local b = r.item
            local na, nb = namesOf(g)
            add("이름 바꾸기", function() self:beginRename(b) end)
            add("이 분기 기보 복사", function() self:copyText(Notation.new(self.geo):formatGame(b.turns, na, nb, false), "기보를 복사했어요!") end)
            if b ~= g.branches[1] then add("분기 지우기", function() self:askDelete(2, b, "분기 " .. b.id .. "을(를)") end) end
        else
            local b, k = r.branch or self.selBranch, r.idx
            local na, nb = namesOf(g)
            add("여기서부터 이어하기", function() self.actions.resume(g, b, k) end)
            add("이 턴까지 기보 복사", function() self:copyText(Notation.new(self.geo):formatGame(b.turns, na, nb, false, k), "턴 " .. k .. "까지 기보를 복사했어요!") end)
            add(self.pinned == k and "고정 풀기" or "이 턴 고정", function() self.pinned = (self.pinned == k) and nil or k end)
        end
        local W_, H_ = love.graphics.getDimensions()
        local bw, bh = 200, 38
        local mx0 = math.min(x, W_ - bw - 10)
        local my0 = math.min(y, H_ - #items * bh - 10)
        local btns = {}
        for i, it in ipairs(items) do
            btns[i] = { label = it.label, font = Fonts.get(1), x = mx0, y = my0 + (i - 1) * bh, w = bw, h = bh, onClick = it.onClick }
        end
        return { btns = btns }
    end

    -- 클로버의 최선 수 (한 수씩)
    --   클로버 분기의 마지막 턴을 보고 있으면: 그 분기에 다음 한 수를 더함
    --   아니면: 고정한 턴(없으면 가장 아쉬운 턴) 자리에 최선의 수 하나를 둔 새 분기를 만듦
    function self:bestLine()
        if self.job or not self.selBranch or #self.selBranch.turns == 0 then return end
        local b = self.selBranch
        local latest = #b.turns
        if b.best and (self.pinned or latest) == latest then
            if b.result or latest >= 50 then self.say = { text = "이 분기는 이미 끝났어요.", t = 0 }; return end
            self.jobFrom = latest + 1
            self.job = Ana.bestLine(self.geo, self.selGame, b, nil, true)
            self.say = { text = "턴 " .. self.jobFrom .. "의 수를 읽고 있어요…", t = 0 }
            return
        end
        local k = self.pinned
        if not k and self.ana and self.ana.done then
            local worst, wl = nil, -1
            for i, r in ipairs(self.ana.turns) do
                if not self.selBranch.turns[i].inherited and r.loss > wl then worst, wl = i, r.loss end
            end
            k = worst
        end
        k = k or 1
        self.jobFrom = k
        self.job = Ana.bestLine(self.geo, self.selGame, self.selBranch, k, false)
        self.say = { text = "턴 " .. k .. "의 수를 읽고 있어요…", t = 0 }
    end

    -- 직접 두는 보드 (클로버 분기의 최신 턴)
    function self:playLayout()
        local L = self.L
        return { w = L.w, h = L.h, cx = L.cx, cy = L.cy, R = L.R, PX = Pixel.PX }
    end
    function self:livePlay(what)
        local pl = self.play
        if not (self.live and pl) then return false end
        if what == "confirm" then
            local n = #self.selBranch.turns
            if not pl:confirmPin() then pl:confirmTurn() end
            if #self.selBranch.turns > n then self:syncLive() end
        elseif what == "reset" then pl:resetPreview() end
        return true
    end
    local function onBoard(self, x, y)
        local L = self.L
        return L and (x - L.cx) ^ 2 + (y - L.cy) ^ 2 <= (L.R * 2.6) ^ 2
    end
    function self:mousemoved(x, y)
        if self.live and self.play then self.play:moveBoard(x, y, self:playLayout()) end
    end
    function self:mousereleased(x, y, button)
        if button == 1 and self.live and self.play then
            local n = #self.selBranch.turns
            self.play:releaseBoard(self:playLayout())
            if #self.selBranch.turns > n then self:syncLive() end
        end
    end
    function self:syncLive()
        local turns = self.selBranch.turns
        self.pinned = #turns; self.hover = nil
        local V = self.renderer.view
        V.idx, V.turns, V.anim = #turns, turns, nil
    end

    function self:hitRow(x, y)
        for _, r in ipairs(self.rows) do if W.inRect(x, y, r) then return r end end
    end

    function self:mousepressed(x, y, button)
        if rawget(_G, "UI_HIDDEN") then return end
        if self.rename then                                       -- 이름 바꾸기 창이 떠 있으면 그 안에서만
            if button ~= 1 then return end
            local w, h = love.graphics.getDimensions()
            local L = renameLayout(self, w, h)
            for _, b in ipairs(L.btns) do if W.inRect(x, y, b) then b.onClick(); return end end
            self.rename.tb:mousepressed(x, y)
            return
        end
        if button == 2 then                                       -- 우클릭: 분기 줄이면 [이름 바꾸기] 메뉴
            local r = self:hitRow(x, y)
            if r then
                if r.col == 1 then self.selGame = r.item; self.selBranch = r.item.branches[1]; self.scroll[2] = 0; self.scroll[3] = 0; self.pinned = nil; self.hover = nil
                elseif r.col == 2 then self.selBranch = r.item; self.scroll[3] = 0; self.pinned = nil; self.hover = nil end
                self.ctxMenu = ctxMenuFor(self, r, x, y)
            else self.ctxMenu = nil end
            return
        end
        if button ~= 1 then return end
        if self.ctxMenu then
            local m = self.ctxMenu; self.ctxMenu = nil
            for _, b in ipairs(m.btns) do if W.inRect(x, y, b) then b.onClick(); return end end
        end
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if W.inRect(x, y, b) then b.onClick(); return end
        end
        if self.cloverRect and W.inRect(x, y, self.cloverRect) then self:bestLine(); return end
        if self.loadTab and self.loadBox:mousepressed(x, y) then return end
        local r = self:hitRow(x, y)
        if not r then
            if self.live and self.play and onBoard(self, x, y) then self.play:pressBoard(x, y, self:playLayout()) end
            return
        end
        -- 지우기: × 를 한 번 누르면 "지울까요?", 3초 안에 한 번 더 누르면 지움
        if r.del and W.inRect(x, y, r.del) then
            local a = self.delArm
            if a and a.item == r.item and love.timer.getTime() - a.t < 3 then
                self.delArm = nil
                if r.col == 1 then
                    Records.deleteGame(r.item)
                    if self.selGame == r.item then self.selGame, self.selBranch = nil, nil end
                else
                    local what = Records.deleteBranch(self.selGame, r.item)
                    if what == "game" then self.selGame, self.selBranch = nil, nil
                    elseif self.selBranch == r.item then self.selBranch = self.selGame.branches[1] end
                end
                self.pinned, self.hover, self.ana = nil, nil, nil
                if not self.selGame then
                    local list = visibleGames(); self.selGame = list[#list]
                    self.selBranch = self.selGame and self.selGame.branches[1] or nil
                end
            else
                self.delArm = { item = r.item, t = love.timer.getTime() }
            end
            return
        end
        if r.col == 1 then
            self.selGame = r.item; self.selBranch = r.item.branches[1]
            self.scroll[2] = 0; self.scroll[3] = 0; self.pinned = nil; self.hover = nil
        elseif r.col == 2 then
            self.selBranch = r.item; self.scroll[3] = 0; self.pinned = nil; self.hover = nil
        else
            self.pinned = (self.pinned == r.idx) and nil or r.idx
        end
    end

    function self:wheel(x, y, wy)
        if self.loadTab and self.loadBoxR and W.inRect(x, y, self.loadBoxR) then self.loadBox:wheel(wy); return end
        if self.live and self.play and onBoard(self, x, y) then self.play:stepRotation(wy > 0 and 1 or -1); return end
        for ci, C in ipairs(self.cols or columns(self.v, self.analysis or self.loadTab)) do
            if C.w >= 24 and x >= C.x and x <= C.x + C.w and y >= TOP then
                self.scroll[ci] = self.scroll[ci] - wy
                return
            end
        end
    end

    function self:pasteText(text)                    -- 웹: 브라우저 붙여넣기
        if self.rename then self.rename.tb:insert(text)
        elseif self.loadTab then self.loadBox:insert(text) end
    end

    function self:textinput(t)
        if self.rename then self.rename.tb:textinput(t)
        elseif self.loadTab then self.loadBox:textinput(t) end
    end

    function self:keypressed(key)
        if self.rename then
            if key == "escape" then self.rename = nil
            elseif key == "return" or key == "kpenter" then self:commitRename()
            else self.rename.tb:keypressed(key) end
            return
        end
        if self.ctxMenu and key == "escape" then self.ctxMenu = nil; return end
        if self.loadTab then
            if key == "escape" then self.loadTab = false
            elseif (key == "return" or key == "kpenter") and love.keyboard.isDown("lctrl", "rctrl") then self:doLoad()
            else self.loadBox:keypressed(key) end
            return
        end
        if key == "f2" then self:beginRename(); return end          -- 고른 분기 이름 바꾸기
        if key == "escape" then self.actions.back(); return end
        if self.live and self.play then
            if key == "space" or key == "return" then self:livePlay("confirm")
            elseif key == "r" then self:livePlay("reset") end
        end
    end

    -- 승률 막대: 두 색이 반씩 나눔, 양 끝에 꽃, 가운데 흰 점선, 양쪽 퍼센트
    local function winBar(x, y, w, win, pfl)
        local G = love.graphics
        local f1 = Fonts.get(1)
        local c1 = pfl and pfl.red and pfl.red.color or { 0.9, 0.4, 0.4 }
        local c2 = pfl and pfl.blue and pfl.blue.color or { 0.4, 0.6, 0.9 }
        local bx, bw, bh = x + 26, w - 52, 20
        local split = bx + math.floor(bw * win + 0.5)
        G.setColor(0.05, 0.03, 0.02, 0.9); G.rectangle("fill", bx - 2, y - 2, bw + 4, bh + 4, 4, 4)
        G.setColor(c1[1], c1[2], c1[3], 1); G.rectangle("fill", bx, y, split - bx, bh)
        G.setColor(c2[1], c2[2], c2[3], 1); G.rectangle("fill", split, y, bx + bw - split, bh)
        G.setColor(1, 1, 1, 0.9)
        for yy = y, y + bh - 1, 4 do G.rectangle("fill", bx + math.floor(bw / 2), yy, 2, 2) end      -- 가운데 흰 점선
        if pfl and pfl.red then Flowers.draw(pfl.red, "icon", x + 10, y + bh / 2, 1, 1) end
        if pfl and pfl.blue then Flowers.draw(pfl.blue, "icon", x + w - 10, y + bh / 2, 1, 1) end
        local p1 = math.floor(win * 100 + 0.5)
        Fonts.printOutlined(f1, p1 .. "%", bx + bw / 2 - 8, y + 4, "right", { 1, 1, 1, 1 }, { 0, 0, 0, 0.8 }, 1)
        Fonts.printOutlined(f1, (100 - p1) .. "%", bx + bw / 2 + 10, y + 4, "left", { 1, 1, 1, 1 }, { 0, 0, 0, 0.8 }, 1)
    end

    -- 평가 개수 한 줄 (!! n ★ n ...)
    local function tagRow(x, y, counts)
        local f1 = Fonts.get(1)
        for _, tg in ipairs(Ana.ORDER) do
            local c = counts[tg] or 0
            local T = Ana.TAGS[tg]
            love.graphics.setColor(T.col[1], T.col[2], T.col[3], c > 0 and 1 or 0.35)
            local txt = T.mark .. " " .. c
            Fonts.print(f1, txt, x, y)
            x = x + f1:getWidth(txt) + 12
        end
    end

    local function playerBlock(x, y, fl, title, counts)
        if fl then Flowers.draw(fl, "icon", x + 8, y + 9, 1, 1) end
        love.graphics.setColor(P.text)
        Fonts.print(Fonts.get(1), (fl and fl.name or "") .. "  " .. title, x + 22, y)
        tagRow(x, y + 20, counts)
        return y + 46
    end

    -- 분석 패널: 위에서부터 승률 막대 → 승률 그래프 → 이번 턴 → 지금까지(실시간) → 최종 분석(맨 아래)
    -- 클로버가 고른 턴을 풀이 (왜 블런더인지 / 왜 탁월한지). 글은 턴마다 한 번만 만들어 둠
    function self:coachSay(k)
        local res, br = self.ana, self.selBranch
        if not (self.analysis and res and br and k and k > 0 and br.turns[k] and k <= res.progress) then return nil end
        self.coachCache = self.coachCache or setmetatable({}, { __mode = "k" })
        local c = self.coachCache[br]
        if not c then c = {}; self.coachCache[br] = c end
        if c[k] == nil then
            local ok, txt = pcall(function()
                self.coach = self.coach or Coach.new(geo)
                local pos, mv = self.coach:posFromTurns(br.turns, k)
                local ex = self.coach:explain(pos, mv, br.turns[k].bloom ~= nil)
                local t = ex.name .. " " .. ex.mark .. "  " .. table.concat(ex.lines, " ", 1, math.min(#ex.lines, 3))
                return (t:gsub("%*", ""))
            end)
            c[k] = ok and txt or false
        end
        return c[k] or nil
    end

    function self:drawAnalysis(w, h, mx, my, pidx, pfl)
        local G = love.graphics
        local x, y0, pw = ANA_X, TOP - 36, ANA_W
        local ph = 2 * W.panelInset(pw, 400) + 342          -- 내용 높이에 맞춤 (최종 분석은 아래 정보 상자로 옮김)
        self.anaBottom = y0 + ph
        W.panel(x, y0, pw, ph)
        local pad = W.panelInset(pw, ph)
        local ix, iw = x + pad, pw - pad * 2
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        local res = self.ana
        local y = y0 + pad - 4
        G.setColor(P.text); Fonts.print(f2, "분석", ix, y)
        if self.selBranch then G.setColor(P.textMuted); Fonts.printAligned(f1, "분기 " .. self.selBranch.id, ix + iw, y + 8, "right") end
        y = y + 34
        if not res then G.setColor(P.textMuted); Fonts.print(f1, "분기를 골라 주세요", ix, y)
        else
            local n = res.total
            local k = math.min(pidx or n, res.progress)
            if not res.done then
                G.setColor(1, 0.95, 0.7, 1); Fonts.printAligned(f1, string.format("분석 중… %d / %d", res.progress, n), ix + iw, y - 22, "right")
            end
            -- 승률 막대 (보고 있는 턴 기준)
            local win = (k > 0 and res.turns[k]) and res.turns[k].win or 0.5
            winBar(ix, y, iw, win, pfl)
            y = y + 32
            -- 승률 그래프
            local gx, gy, gw, gh = ix, y, iw, 90
            G.setColor(0.08, 0.05, 0.03, 0.75); G.rectangle("fill", gx, gy, gw, gh, 4, 4)
            G.setColor(1, 1, 1, 0.25); G.line(gx, gy + gh / 2, gx + gw, gy + gh / 2)
            if n > 0 then
                local pts = { gx, gy + gh / 2 }
                for i = 1, res.progress do pts[#pts + 1] = gx + gw * i / n; pts[#pts + 1] = gy + gh * (1 - res.turns[i].win) end
                local c1 = pfl and pfl.red and pfl.red.color or { 1, 1, 1 }
                if #pts >= 4 then G.setColor(c1[1], c1[2], c1[3], 1); G.setLineWidth(2); G.line(pts); G.setLineWidth(1) end
                for i = 1, res.progress do
                    local r = res.turns[i]
                    if r.tag == "mistake" or r.tag == "blunder" or r.tag == "brilliant" then
                        local tg = Ana.TAGS[r.tag]
                        G.setColor(tg.col[1], tg.col[2], tg.col[3], 1)
                        G.circle("fill", gx + gw * i / n, gy + gh * (1 - r.win), 3.5, 10)
                    end
                end
                if k > 0 then G.setColor(1, 1, 1, 0.6); G.line(gx + gw * k / n, gy, gx + gw * k / n, gy + gh) end
            end
            G.setColor(P.textMuted); Fonts.print(f1, "PLAYER 1 승률", gx + 6, gy + 4)
            y = gy + gh + 14
            -- 이번 턴
            local r = (k > 0) and res.turns[k]
            if r then
                local T = Ana.TAGS[r.tag]
                G.setColor(T.col[1], T.col[2], T.col[3], 1)
                Fonts.print(f2, "턴 " .. k .. "  " .. T.mark .. " " .. T.name, ix, y)
                y = y + 28
                if r.best and r.tag ~= "best" and r.tag ~= "brilliant" then
                    local b = r.best
                    local txt = "최선: " .. (b.cell and ((b.broom and "빗자루 " or "") .. "칸 " .. b.cell) or "돌리기만")
                    if b.disc then txt = txt .. " · " .. self.geo.discs[b.disc].key .. " " .. (b.steps <= 3 and ("시계 " .. b.steps) or ("반시계 " .. (6 - b.steps))) .. "칸" end
                    G.setColor(P.textMuted)
                    for i, ln in ipairs(W.wrap(f1, txt, iw)) do Fonts.print(f1, ln, ix, y + (i - 1) * 18) end
                    y = y + 22
                end
            end
            y = y + 6
            -- 지금까지: 보고 있는 턴까지만 센 실시간 분석 (턴을 넘기면 좋은 수 하나가 느는 식)
            G.setColor(P.textMuted); Fonts.print(f1, "지금까지 (턴 " .. k .. ")", ix, y); y = y + 20
            local live = { red = {}, blue = {} }
            local turns = self.selBranch.turns
            for i = 1, k do
                local pl = turns[i] and turns[i].player
                if pl and res.turns[i] then live[pl][res.turns[i].tag] = (live[pl][res.turns[i].tag] or 0) + 1 end
            end
            for _, pl in ipairs({ "red", "blue" }) do y = playerBlock(ix, y, pfl and pfl[pl], "", live[pl]) end
        end
        -- 클로버: 상자 없이 풀밭에 서고, 말풍선은 분석 패널 아래에 넓게 (꼬리는 클로버 쪽)
        local cr = self.cloverRect
        local im = Assets.img("flowers/12_clover/clover.png")
        local hov = W.inRect(mx, my, cr)
        local ck = self.cloverK or 2
        local bob = (math.floor(love.timer.getTime() * 2.5) % 2 == 0) and 0 or ck
        if im then G.setColor(1, 1, 1, 1); G.draw(im, cr.x, cr.y - (hov and ck or 0) + bob, 0, ck, ck) end
        local say = self.say and self.say.text or self:coachSay(self.hover or self.pinned) or (hov and "눌러 보세요! 최선의 수를 분기로 만들어 드릴게요" or "가장 좋은 수가 궁금하면 저를 눌러 주세요")
        local PXt = math.max(2, Pixel.PX)
        local bx, bw = ANA_X, ANA_W
        local tailH = 5 * PXt
        local bBottom = math.min(cr.y - 6 - tailH, self.noteRect.y - 12 - tailH)      -- 정보 상자(오른쪽 아래)를 가리지 않게 그 위에서 끝남
        local bTop = self.anaBottom + 10
        local avail = bBottom - bTop
        local lf, lh = f2, 28
        local lines = W.wrap(lf, say, bw - 2 * 18)
        if #lines * lh + 36 > avail then lf, lh = f1, 20; lines = W.wrap(lf, say, bw - 2 * 18) end
        local maxL = math.max(1, math.floor((avail - 36) / lh))
        while #lines > maxL do lines[#lines] = nil end
        local sh = math.max(#lines * lh + 36, 72)
        local by = bBottom - sh
        W.panel(bx, by, bw, sh, "panel_paper")
        G.setColor(0.165, 0.094, 0.063, 1)
        for i, ln in ipairs(lines) do Fonts.print(lf, ln, bx + 18, by + 18 + (i - 1) * lh) end
        local ext = { [-3] = 1, [-2] = 2, [-1] = 3, [0] = 4, [1] = 3, [2] = 2, [3] = 1 }
        local xc = bx + 18 + math.floor((cr.x + cr.w / 2 - bx - 18) / PXt) * PXt
        local tby = by + sh
        G.setColor(0.165, 0.094, 0.063, 1)
        for j = -3, 3 do G.rectangle("fill", xc + j * PXt, tby - PXt, PXt, ext[j] * PXt + PXt) end
        G.setColor(0.953, 0.918, 0.824, 1)
        for j = -2, 2 do G.rectangle("fill", xc + j * PXt, tby - PXt, PXt, (ext[j] - 1) * PXt + PXt) end
    end

    -- 최종 분석 (게임 전체): 정보 상자 오른쪽에 두 사람을 나란히
    local function tagRowW(counts)
        local f1 = Fonts.get(1)
        local wsum = 0
        for _, tg in ipairs(Ana.ORDER) do wsum = wsum + f1:getWidth(Ana.TAGS[tg].mark .. " " .. (counts[tg] or 0)) + 12 end
        return wsum - 12
    end
    function self:drawFinal(nr, pad, pfl)
        local res = self.ana
        if not (res and pfl) then return end
        local f1 = Fonts.get(1)
        local bwid = math.max(tagRowW(res.counts.red), tagRowW(res.counts.blue)) + 8
        local right = nr.x + nr.w - pad
        local c2 = right - bwid
        local c1 = c2 - bwid - 28
        local y = nr.y + pad
        if c1 < nr.x + pad + 300 then c1 = nil end                       -- 자리가 모자라면 그리지 않음
        if not c1 then return end
        love.graphics.setColor(P.text)
        Fonts.print(f1, res.done and "최종 분석 (게임 전체)" or "최종 분석 (계산 중…)", c1, y)
        playerBlock(c1, y + 26, pfl.red, res.acc.red and ("정확도 " .. res.acc.red .. "%") or "", res.counts.red)
        playerBlock(c2, y + 26, pfl.blue, res.acc.blue and ("정확도 " .. res.acc.blue .. "%") or "", res.counts.blue)
    end

    function self:draw(w, h, mx, my)
        -- 게임 칸이 슥 들어오고 나가는 움직임
        local dt = (love.timer and love.timer.getDelta and love.timer.getDelta()) or 0
        if math.abs(self.vt - self.v) < 0.01 then self.v = self.vt
        else self.v = self.v + (self.vt - self.v) * (1 - math.exp(-dt * 14)) end
        self.mx, self.my = mx, my
        self:build(w, h)
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        -- 분석: 고른 분기가 바뀌면 다시 계산, 조금씩 진행
        if self.analysis and self.selBranch then
            if not self.ana or self.ana.branch ~= self.selBranch or self.ana.n ~= #self.selBranch.turns then
                self.ana = Ana.start(self.geo, self.selBranch)
                self.ana.branch, self.ana.n = self.selBranch, #self.selBranch.turns
            end
            Ana.step(self.ana, 0.008)
        end
        if self.job then
            local t0 = love.timer.getTime()
            while not self.job.done and love.timer.getTime() - t0 < 0.010 do
                local ok, err = coroutine.resume(self.job.co)
                if not ok then print("최선 수 오류: " .. tostring(err)); self.job.done = true end
            end
            if self.job.done then
                if self.job.branch then
                    self.selBranch = self.job.branch; self.pinned = #self.job.branch.turns; self.hover = nil
                    self.say = { text = self.job.branch.result and "이 수로 승부가 났어요!"
                        or "이렇게 두는 게 가장 좋아요! 저를 또 누르면 다음 수, 보드에 직접 둬도 돼요.", t = 0 }
                end
                self.job = nil
            end
        end
        if self.say then self.say.t = self.say.t + dt; if self.say.t > 6 and not self.job then self.say = nil end end

        -- 호버: 턴 줄 위면 그 턴, 턴 열 안의 틈이면 마지막 호버 유지, 열 밖이면 해제
        local hr = self:hitRow(mx, my)
        local C3 = self.cols[3]
        local inCol3 = C3.w >= 24 and mx >= C3.x and mx <= C3.x + C3.w and my >= TOP and my <= h - 20
        if hr and hr.col == 3 then self.hover = hr.idx
        elseif not inCol3 then self.hover = nil end

        -- 미리보기 대상: 게임 줄 위 = 그 게임(원본 분기)의 마지막 보드, 분기 줄 위 = 그 분기의 마지막 보드,
        --               턴 줄 위 = 그 턴, 아무것도 아니면 지금 고른 것
        local pg, pb, pidx = self.viewGame, self.viewBranch, (self.hover or self.pinned)
        if pb ~= self.selBranch then pidx = self.hover end           -- 다른 분기 미리보기: 호버한 턴(없으면 마지막)
        self.previewOther = (pb ~= self.selBranch)
        local pturns = pb and pb.turns or nil
        if pturns and not pidx and #pturns > 0 then pidx = #pturns end
        local pfl = pg and flowersOf(pg) or nil
        self.shown = pb and { game = pg, turns = pturns, idx = pidx } or nil      -- F9/F10 복사용: 지금 보이는 턴
        -- 클로버 분기의 가장 최신 턴 = 직접 둘 수 있는 보드 (게임처럼 놓고 돌리고 확정하면 그 분기에 이어짐)
        if pb then self.renderer:setView(#pturns > 0 and pturns or nil, pidx) end
        local live = pb and pb == self.selBranch and pb.best and not pb.result and #pturns < 50 and pidx == #pturns and not self.job
            and not self.renderer.view.anim
        if live then
            if not self.play or self.playKey ~= pb or self.playN ~= #pturns then
                self.play = Game.new(self.geo)
                self.play.onNotify = function(m) self.say = { text = m, t = 0 } end
                self.play:attachBranch(self.selGame, pb)
                self.play.timerId = nil; self.play:resetTimer()
                self.play.introT = 1
                self.playKey, self.playN = pb, #pturns
            end
            self.play:update(dt, mx, my, self:playLayout())
            if self.play.state == "gameover" then live = false end
        else
            self.play = nil
        end
        self.live = live

        -- 도트 배경 + 보드
        local A = Pixel.art(self.L)
        Pixel.begin()
        self.renderer:drawBackground(A)
        self.renderer.quality = "mid"      -- 돌아보기는 중퀄리티(약식): 결계가 바로 깨지고 바로 생김
        if live then
            local R = self.renderer
            R:drawBoardOnly(A)
            R:drawDiscIndicators(self.play, A)
            local lastT = pturns[#pturns]                       -- 잔상: 직전 턴(마지막 움직임)에 돌린 원판
            if self.ghost and lastT and lastT.discId and lastT.steps then
                R:drawGhostDisc(lastT.discId, lastT.steps, self.play.flowers[lastT.player], A)
            end
            R:drawGameBarriers(self.play, A)
            R:drawPieces(self.play, A)
            R:drawSelectionArrow(self.play, A)
            if self.ghost and lastT and lastT.discId and lastT.steps then       -- 직전 턴 잔상 화살표 (내 차례에도)
                R:drawRotateArrow(lastT.discId, lastT.steps * Geometry.STEP_ANGLE, self.play.flowers[lastT.player], A, nil, lastT.cell)
            end
            R:drawPins(self.play, A)
            R:drawHoverDash(self.play, A)
            R:drawBarrierShards(A)
            R:drawFx()
        elseif pb then
            self.renderer.ghost = self.ghost
            self.renderer:drawBoardOnly(A)
            self.renderer:drawView(pfl, A)
            self.renderer:drawBarrierShards(A)      -- 깨진 결계 파편
        end
        Pixel.finish()
        Pixel.update(w, h)
        if rawget(_G, "UI_HIDDEN") then return end          -- F1: 보드만 보이게

        love.graphics.setColor(0.93, 0.95, 1.0, 1)
        Fonts.print(Fonts.get(3), "돌아보기", 20, 20)
        love.graphics.setColor(P.textMuted)
        for ci, name in ipairs({ "게임", "분기", "턴" }) do
            if self.cols[ci].w >= 40 then Fonts.print(f1, name, self.cols[ci].x + 4, TOP - 20) end
        end

        local fl = pfl

        for _, r in ipairs(self.rows) do
            local selected = (r.col == 1 and r.item == self.selGame) or (r.col == 2 and r.item == self.selBranch)
                or (r.col == 3 and r.idx == self.pinned)
            local hov = hr == r
            love.graphics.setColor(selected and P.active or (hov and P.btnHover or P.btnBg))
            love.graphics.rectangle("fill", r.x, r.y, r.w, r.h - 3, 6, 6)
            love.graphics.setScissor(r.x, r.y, r.w, r.h)
            love.graphics.setColor(P.text)
            local C = self.cols[r.col]
            local big = C.large
            if r.col == 1 then
                local g = r.item
                local a, b = Flowers.byId(g.flowers.red), Flowers.byId(g.flowers.blue)
                local fa = big and f2 or f1
                local y1, y2 = r.y + (big and 10 or 6), r.y + (big and 40 or 22)
                Fonts.print(fa, string.format("#%d  %s", g.id, os.date("%m/%d %H:%M", g.created)), r.x + 10, y1)
                love.graphics.setColor(P.textMuted)
                Fonts.print(big and f2 or f1, a.name .. " vs " .. b.name .. " · 분기 " .. #g.branches, r.x + 10, y2)
                -- 오른쪽에 두 꽃 아이콘
                local is = big and 2 or 1
                local isz = 16 * is
                local cy = r.y + (r.h - 3) * 0.5
                Flowers.draw(a, "icon", r.x + r.w - 10 - isz * 1.5 - 4, cy, is, 1)
                Flowers.draw(b, "icon", r.x + r.w - 10 - isz * 0.5, cy, is, 1)
            elseif r.col == 2 then
                local b = r.item
                local ft = big and f2 or f1
                local ty = r.y + (big and 8 or 6)
                local title = (b.name and not b.best) and b.name or ("분기 " .. b.id)
                Fonts.print(ft, title, r.x + 10, ty)
                love.graphics.setColor(P.textMuted)                      -- 이 분기에서 진행한 턴 (1-14)
                Fonts.print(ft, ownRange(b), r.x + 10 + ft:getWidth(title) + 10, ty)
                local sub = b.parent and string.format("분기 %d 의 턴 %d 에서 갈라짐", b.parent.branch, b.parent.turn) or "처음부터"
                if b.name and not b.best then sub = "분기 " .. b.id .. " · " .. sub end
                if b.best then sub = (b.name or "클로버의 최선 수") .. " · 턴 " .. (b.parent and b.parent.turn + 1 or 1) .. "부터" end
                local res = b.result and (b.result.stalemate and " · 무승부" or (b.result.timeout and " · 시간승" or " · 승")) or ""
                local sy = r.y + (big and 38 or 22)
                Fonts.print(f1, sub .. res, r.x + 10, sy)
                if b.result and b.result.winner then      -- '승 꽃이름' 대신 이긴 꽃 아이콘
                    Flowers.draw(fl[b.result.winner], "icon", r.x + 10 + f1:getWidth(sub .. res) + 12, sy + f1:getHeight() * 0.5, 1, 1)
                end
            else
                local t = r.item
                local tf = fl[t.player]
                local cy = r.y + (r.h - 3) * 0.5
                love.graphics.setColor(1, 1, 1, 1)
                Flowers.draw(tf, "icon", r.x + (big and 24 or 14), cy, big and 2 or 1, 1)
                love.graphics.setColor(t.inherited and P.textMuted or P.text)
                local txt = "턴 " .. t.n .. "  " .. tf.name .. (t.bloom and " (꽃)" or "")
                if big then Fonts.print(f2, txt, r.x + 48, cy - 11) else Fonts.print(f1, txt, r.x + 28, r.y + r.h * 0.5 - 7) end
                local an = self.analysis and self.ana and self.ana.branch == r.branch and self.ana.turns[r.idx]
                if an then                                           -- 체스식 평가 기호
                    local tg = Ana.TAGS[an.tag]
                    love.graphics.setColor(tg.col[1], tg.col[2], tg.col[3], 1)
                    Fonts.printAligned(f1, tg.mark, r.x + r.w - 10, r.y + r.h * 0.5 - 7, "right")
                end
            end
            if r.del then                                            -- 지우기 × (한 번 더 누르면 지움)
                local armed = self.delArm and self.delArm.item == r.item and love.timer.getTime() - self.delArm.t < 3
                local hv = W.inRect(mx, my, r.del)
                if armed then
                    love.graphics.setColor(0.75, 0.18, 0.18, 1)
                    love.graphics.rectangle("fill", r.x + r.w - 92, r.y + 2, 90, r.h - 7, 4, 4)
                    love.graphics.setColor(1, 1, 1, 1)
                    Fonts.printCentered(f1, "지울까요?", r.x + r.w - 92, r.y + 2, 90, r.h - 7)
                elseif hv or hov then
                    love.graphics.setColor(hv and 0.95 or 0.65, hv and 0.45 or 0.6, hv and 0.45 or 0.65, 1)
                    Fonts.printCentered(f2, "×", r.del.x, r.del.y, r.del.w, r.del.h)
                end
            end
            love.graphics.setScissor()
        end
        if self.pageLabel then
            love.graphics.setColor(P.text)
            Fonts.printAligned(f1, self.pageLabel.text, self.pageLabel.x, self.pageLabel.y, "center")
        end

        -- 보드 스냅샷
        if pb then
            local t = pidx and pturns[pidx]

            local nr = self.noteRect
            W.panel(nr.x, nr.y, nr.w, nr.h)
            love.graphics.setColor(0, 0, 0, 0)
            love.graphics.rectangle("fill", nr.x, nr.y, nr.w, nr.h, 10, 10)
            love.graphics.setColor(P.panelBorder); love.graphics.setLineWidth(1.6)
            love.graphics.rectangle("line", nr.x, nr.y, nr.w, nr.h, 10, 10)
            local pad = W.panelInset(nr.w, nr.h)
            if self.live and self.play then
                local pl = self.play
                local fl0 = pfl[pl.currentPlayer]
                love.graphics.setColor(P.text)
                Fonts.print(f2, "턴 " .. pl.turnCount .. " · " .. fl0.name .. " 차례", nr.x + pad, nr.y + pad)
                love.graphics.setColor(P.textMuted)
                local ls = W.wrap(f1, "직접 두거나(칸 클릭 → 원판 돌리기 → 확정) 클로버를 눌러 다음 수를 받아 보세요.", nr.w - pad * 2)
                for i, ln in ipairs(ls) do Fonts.print(f1, ln, nr.x + pad, nr.y + pad + f2:getHeight() + 8 + (i - 1) * (f1:getHeight() + 4)) end
            elseif t then
                love.graphics.setColor(P.text)
                local lines = Records.describe(self.geo, pfl, t)
                local lf = (#lines * 30 + pad * 2 > nr.h - 54) and f1 or f2          -- 넘치면 글자를 줄임
                local lh = (lf == f1) and 20 or 30
                for i, line in ipairs(lines) do
                    Fonts.print(lf, line, nr.x + pad, nr.y + pad + (i - 1) * lh)
                end
            else
                love.graphics.setColor(P.textMuted)
                Fonts.print(f2, "기록이 없어요", nr.x + pad, nr.y + pad)
            end
            if self.analysis and not self.live then self:drawFinal(nr, pad, pfl) end
        else
            love.graphics.setColor(P.textMuted)
            Fonts.printAligned(f2, "아직 저장된 기록이 없어요", 712 + (w - 732) * 0.5, h * 0.4, "center")
        end

        if self.analysis then self:drawAnalysis(w, h, mx, my, pidx, pfl) end
        if self.loadTab then self:drawLoad(w, h, mx, my) end
        love.keyboard.setKeyRepeat(self.loadTab or self.rename ~= nil)     -- 글 입력 중에는 Backspace 등을 꾹 눌러 반복

        for _, b in ipairs(self.buttons) do
            if not (b.resume and self.previewOther) then W.drawButton(b, mx, my) end
        end
        if self.ctxMenu then for _, b in ipairs(self.ctxMenu.btns) do W.drawButton(b, mx, my) end end
        self:drawRename(w, h, mx, my)
        if self.toast then
            self.toast.t = self.toast.t + dt
            if self.toast.t > 3.5 then self.toast = nil
            else
                local G = love.graphics
                local tw = f2:getWidth(self.toast.text) + 40
                local tx, ty = math.floor((w - tw) / 2), h - 72
                G.setColor(0.05, 0.08, 0.06, 0.92); G.rectangle("fill", tx, ty, tw, 44, 8, 8)
                G.setColor(0.55, 0.85, 0.55, 1); G.rectangle("line", tx, ty, tw, 44, 8, 8)
                G.setColor(P.text); Fonts.print(f2, self.toast.text, tx + 20, ty + 8)
            end
        end
    end

    return self
end

return Review
