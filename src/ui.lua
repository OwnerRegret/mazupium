-- src/ui.lua
-- ============================================================================
-- 인게임 UI: 보드 오른쪽 [턴 확정] / 오른쪽 위 햄버거 메뉴 / 되짚기(턴 리스트·기보·분기) / 승리 배너
-- 위치·크기 수정 → src/config.lua 의 Config.confirmBtn, Config.menu
-- ============================================================================

local Config  = require("src.config")
local Fonts   = require("src.fonts")
local Flowers = require("src.flowers")
local Records = require("src.records")
local Settings = require("src.settings")
local W       = require("src.widgets")

local P = W.palette

local UI = {}

local Victory = require("src.victory")
local WUI = require("src.warehouse_ui")
local Pixel   = require("src.pixel")

-- actions = { review = fn, title = fn }
function UI.new(geo, actions)
    local self = {
        geo = geo, actions = actions or {},
        buttons = {}, rows = {}, rects = {},
        menuOpen = false, replayOn = false,
        pinnedTurn = nil, hoverTurn = nil,
        scroll = 0, lastTurnCount = 0, lastHover = nil,
    }

    function self:reset()
        self.menuOpen = false; self.replayOn = false; self.settingsOpen = false; self.whHelp = false
        self.pinnedTurn = nil; self.hoverTurn = nil
        self.scroll = 0; self.lastTurnCount = 0; self.lastHover = nil
    end

    -- 자유 보드 켜기/끄기 (F3, 메뉴)
    function self:toggleReplay() self.replayOn = not self.replayOn; self.pinnedTurn = nil end      -- F4
    function self:toggleFree(game)
        if game.free then game:freeStop(); return end
        if not game:canFree() then game:notify("지금은 자유 보드를 켤 수 없어요"); return end
        self.pinnedTurn = nil
        game:freeStart()
        game:notify("자유 보드: 클릭 = 말 놓기/부수기, 우클릭 드래그 = 원판 돌리기, 휠클릭 = 차례, 원판 중앙 = 결계, Ctrl+Z/Y/V, F3 = 끝")
    end

    local function shownTurn(self) return self.hoverTurn or self.pinnedTurn end

    function self:buildLayout(game, w, h, mx, my)
        local btns, rects, rows = {}, {}, {}
        local M = Config.menu
        local mf = Fonts.get(M.scale)

        -- 햄버거 버튼
        local hx = w - M.marginRight - M.buttonSize
        btns[#btns+1] = { id = "menu", menu = true, icon = "hamburger", active = self.menuOpen,
            x = hx, y = M.y, w = M.buttonSize, h = M.buttonSize,
            onClick = function() self.menuOpen = not self.menuOpen end }

        if game.free then                                  -- ↻ : 꽃 이름 구역 위, 오른쪽 정렬. 차례만 바꿈
            local n = Config.flowerNameText(w, h, require("src.pixel").PX)
            local top = n.bottom - Fonts.getArt(n.scale):getHeight() - n.backGap - Fonts.getArt(n.backScale):getHeight() + n.backDrop
            btns[#btns+1] = { id = "swap", label = "↻", font = mf, x = w - 18 - 48, y = math.max(70, top - 12 - 44), w = 48, h = 44,
                              onClick = function() game:freeSwitchPlayer() end }
        end

        local menuX = w - M.marginRight - M.width
        local menuY = M.y + M.buttonSize + 8
        local listTop = menuY

        if self.menuOpen then
            local function close() self.menuOpen = false end
            local on = game.online
            local items = {
                { id = "restart", label = "다시하기", hidden = on ~= nil,
                  onClick = function() close(); self.pinnedTurn = nil; game:restart(); self:reset() end },
                { id = "garden", label = on and "화원으로" or "꽃 다시 고르기",
                  onClick = function()
                      close(); self.pinnedTurn = nil
                      if self.actions.toGarden then self.actions.toGarden() else game:backToGarden() end
                      self:reset()
                  end },
                { id = "replay", label = "되짚기 F4 " .. (self.replayOn and "[켜짐]" or "[꺼짐]"),
                  active = self.replayOn,
                  onClick = function() self.replayOn = not self.replayOn; self.pinnedTurn = nil end },
                { id = "free", label = "자유 보드 F3", active = game.free ~= nil, hidden = on ~= nil,
                  onClick = function() close(); self:toggleFree(game) end },
                { id = "settings", label = "설정", active = self.settingsOpen,
                  onClick = function() close(); self.settingsOpen = true end },
                { id = "review", label = "돌아보기",
                  onClick = function() close(); if self.actions.review then self.actions.review() end end },
                { id = "title", label = on and "화원으로 나가기" or "타이틀로", hidden = on ~= nil,
                  onClick = function() close(); if self.actions.title then self.actions.title() end end },
                { id = "quit", label = "게임 종료", onClick = function() love.event.quit() end },
            }
            local y = menuY
            for _, it in ipairs(items) do
                if not it.hidden then
                    it.font = mf; it.x = menuX; it.y = y; it.w = M.width; it.h = M.itemH; it.menu = true
                    btns[#btns+1] = it
                    y = y + M.itemH + M.itemGap
                end
            end
            rects[#rects+1] = { x = menuX - 4, y = menuY - 4, w = M.width + 8, h = y - menuY + 2 }
            listTop = y + 6
        end

        -- 설정 창 (타이틀 [설정] 과 같은 항목). 화면 가운데에 겹쳐 뜸
        if self.settingsOpen then
            local items = Settings.items(function()
                self.settingsOpen = false; if self.actions.config then self.actions.config() end
            end)
            local port = h > w * 1.15              -- 세로 화면: 한 줄로 쭉, 폭도 화면 안에
            local top = port and h * 0.2 or (h * 0.5 - 150)
            local sbw = math.min(320, w - 48)
            local bs, ny = Settings.grid(items, w * 0.5, top, sbw, 50, 12, port)
            local anchor
            for _, b in ipairs(bs) do
                b.font = Fonts.get(2); b.menu = true; btns[#btns + 1] = b
                if b.isResolution then anchor = b end
            end
            btns[#btns + 1] = { id = "s_close", label = "닫기", font = Fonts.get(2), menu = true,
                x = w * 0.5 - 110, y = ny + 8, w = 220, h = 50,
                onClick = function() Settings.dropOpen = false; self.settingsOpen = false end }
            for _, d in ipairs(Settings.dropdown(anchor, Fonts.get(2))) do btns[#btns + 1] = d end
            -- 창 밖 클릭도 막음 (보드에 말이 놓이지 않게)
            local spw = port and (sbw + 40) or 680
            rects[#rects + 1] = { x = w * 0.5 - spw / 2, y = top - 70, w = spw, h = ny + 70 - top + 70 }
            self.settingsTitleY = top - 56
        end

        -- 되짚기 턴 리스트
        local turns = game:getTurns()
        local shown = nil
        if self.replayOn then
            -- 오른쪽 아래 꽃 이름(차례 표시)을 가리지 않는 데까지만
            local listBottom = h - 10
            local n = Config.flowerNameText(Pixel.w, Pixel.h, Pixel.PX)
            local namesTop = (n.bottom - Fonts.getArt(n.scale):getHeight() - n.backGap
                - Fonts.getArt(n.backScale):getHeight() + n.backDrop) * Pixel.PX
            listBottom = math.min(listBottom, namesTop - 12)
            -- 오른쪽 위 빨간 X: 되짚기 끄기 (햄버거 아래)
            btns[#btns+1] = { id = "replay_x", menu = true, icon = "closeX", x = hx, y = listTop, w = M.buttonSize, h = M.buttonSize,
                onClick = function() self.replayOn = false; self.pinnedTurn = nil end }
            listTop = listTop + M.buttonSize + 8
            -- 턴 막대는 0.75배
            local rowH = math.floor(M.rowH * 0.75 + 0.5)
            local listW = math.floor(M.width * 0.75 + 0.5)
            local listX = menuX + M.width - listW
            self.listX = listX
            local visible = math.max(1, math.floor((listBottom - listTop) / rowH))
            local maxScroll = math.max(0, #turns - visible)
            if #turns ~= self.lastTurnCount then self.scroll = maxScroll; self.lastTurnCount = #turns end
            self.scroll = math.max(0, math.min(maxScroll, self.scroll))
            self.listRect = { x = listX, y = listTop, w = listW, h = visible * rowH }
            rects[#rects+1] = self.listRect
            for i = self.scroll + 1, math.min(#turns, self.scroll + visible) do
                rows[#rows+1] = { turn = i, x = listX, y = listTop + (i - self.scroll - 1) * rowH,
                                  w = listW, h = rowH }     -- 줄 사이 틈 없이 붙여 호버가 끊기지 않게
            end
            -- 호버: 줄 위면 그 턴, 리스트 안의 빈 곳이면 마지막 호버 유지, 리스트 밖이면 해제
            local hit = nil
            for _, r in ipairs(rows) do
                if W.inRect(mx, my, r) then hit = r.turn end
            end
            if hit then
                self.hoverTurn = hit; self.lastHover = hit
            elseif W.inRect(mx, my, self.listRect) and self.lastHover and self.lastHover <= #turns then
                self.hoverTurn = self.lastHover
            else
                self.hoverTurn = nil; self.lastHover = nil
            end
            if self.pinnedTurn and self.pinnedTurn > #turns then self.pinnedTurn = nil end
            shown = shownTurn(self)
        else
            self.hoverTurn = nil; self.lastHover = nil; self.listRect = nil
            self.pinnedTurn = nil
        end

        -- 기보 말풍선 + "여기서부터"
        self.tip = nil
        if shown and turns[shown] then
            local rowY = listTop
            for _, r in ipairs(rows) do if r.turn == shown then rowY = r.y end end
            local lines = Records.describe(self.geo, game.flowers, turns[shown])
            local lineH, pad = 22, 26          -- pad: 금테 안쪽에서 글자 시작
            local tw = M.tipWidth
            local th = #lines * lineH + pad * 2
            local pinned = (self.pinnedTurn == shown)
            if pinned then th = th + 52 end
            local tx = (self.listX or menuX) - 10 - tw
            local ty = math.min(rowY, h - 10 - th)
            self.tip = { x = tx, y = ty, w = tw, h = th, lines = lines, lineH = lineH, pad = pad }
            rects[#rects+1] = self.tip
            if pinned then
                local f = Fonts.get(2)
                local label = "여기서부터"
                btns[#btns+1] = { id = "branch", menu = true, label = label, font = f,
                    x = tx + pad, y = ty + th - 46, w = tw - pad * 2, h = 38,
                    bgColor = P.emerald, hoverColor = P.emeraldHover,
                    onClick = function()
                        local k = self.pinnedTurn
                        local src = game.rec.branch
                        self.pinnedTurn = nil
                        game:resumeFrom(game.rec.game, src, math.max(0, k - 1))     -- 턴 k 의 수는 없애고 턴 k 부터 다시
                        self.lastTurnCount = -1
                    end }
            end
        end
        local vs = shown or game.coachHoverTurn          -- 클로버 대화 기록에 마우스를 올리면 그때의 판을 보여 줌
        local vt = turns
        if game.coachView then vt, vs = game.coachView.turns, game.coachView.idx end      -- [너라면?] 클로버가 둔 수를 보여 주는 중
        game.viewOwners = (vs and vt[vs]) and vt[vs].owners or nil
        game.viewTurns  = game.viewOwners and vt or nil
        game.viewIdx    = game.viewOwners and vs or nil

        -- 보드 오른쪽 [턴 확정] (크게) + 그 아래 [되돌리기]
        local isOver = (game.state == "gameover")
        self.confirmBtn = nil
        if not isOver and self.layout and not game.viewOwners then      -- 되짚기로 과거를 보는 동안은 확정·되돌리기 숨김
            local CB, L = Config.confirmBtn, self.layout
            local bx = math.min(w - 20 - CB.w, math.floor(L.cx + CB.x * L.R))
            local by = math.floor(L.cy - CB.h / 2)
            if h > w * 1.15 then       -- 세로 화면: 보드 아래 가운데
                bx = math.floor(w / 2 - CB.w / 2); by = math.floor(L.cy + L.R * 1.9 + 16)
            end
            local canConfirm = game:canConfirm() and not game.viewOwners and not game.aiLock
            local cb = { id = "confirm", label = "턴 확정", font = Fonts.get(CB.scale), x = bx, y = by, w = CB.w, h = CB.h,
                disabled = not canConfirm, green = canConfirm, onClick = function() game:confirmTurn() end }
            btns[#btns+1] = cb; self.confirmBtn = cb
            btns[#btns+1] = { id = "reset", label = "되돌리기", font = Fonts.get(2),
                x = bx + (CB.w - CB.resetW) / 2, y = by + CB.h + CB.gap, w = CB.resetW, h = CB.resetH,
                disabled = game.aiLock or (game.pendingCell == nil and game.previewSteps == 0 and not game.firstRot and not game.convCell),
                onClick = function() game:resetPreview() end }
        end

        -- 판이 가득 찬 뒤 안내 (확정 버튼 아래): 남은 턴, 이식전·창고전 규칙
        self.fullHint = nil
        if not isOver and self.confirmBtn and game:isFull() then
            local id = game:ruleId()
            local lines = { "판이 가득 찼어요 · 원판만 돌려요", string.format("턴 %d / 50 — 50턴이 지나면 시들어 무승부", game.turnCount) }
            if id == "conv" or id == "convlite" then
                lines[1] = "판이 가득 찼어요 · 원판을 한 개 또는 두 개 돌려요 (서로 다른 원판)"
                if game:convNeeded() then lines[#lines + 1] = "25턴 의무: 먼저 내 말 하나를 상대 말로 바꿔요" end
            elseif id == "warehouse" and game:warehouseOpen() then
                lines[1] = "판이 가득 찼어요 · 원판만 돌려요 (도구를 쓰면 달라져요)"
            end
            local cb = self.confirmBtn
            self.fullHint = { lines = lines, x = cb.x + cb.w / 2, y = cb.y + cb.h + Config.confirmBtn.gap * 2 + Config.confirmBtn.resetH + 10 }
        end
        -- 창고전: 도구·기력·[?]
        self.wh = nil
        if self.layout and not game.viewOwners then WUI.build(self, game, w, h, self.layout, btns) end
        -- 위더메이트(무승부) / 시간패: 가운데 멘트 + [돌아보기] [새 화원 가꾸기]
        self.stale = nil
        if game.stalemate and game.bloomT > 1.2 then
            local f = Fonts.get(2)
            local cy = math.floor(h * 0.5)
            self.stale = { y = cy - 70 }
            local bw1, bw2 = W.fitWidth(f, "돌아보기", 18), W.fitWidth(f, "새 화원 가꾸기", 26)
            local x0 = math.floor(w / 2 - (bw1 + 16 + bw2) / 2)
            btns[#btns+1] = { id = "s_review", label = "돌아보기", font = f, x = x0, y = cy + 10, w = bw1, h = 50,
                onClick = function() if self.actions.review then self.actions.review(game.rec) end end }
            btns[#btns+1] = { id = "s_garden", label = "새 화원 가꾸기", font = f, x = x0 + bw1 + 16, y = cy + 10, w = bw2, h = 50, green = true,
                onClick = function()
                    if self.actions.toGarden then self.actions.toGarden() else game:backToGarden() end
                    self:reset()
                end }
        end

        -- 승리: 화면 위 멘트 + [돌아보기] [새 화원 가꾸기]
        self.victory = nil
        local slide = game:getVictorySlide()
        if isOver and slide > 0 then
            local Lv = Victory.layout(game, w, h, Pixel.PX)
            self.victory = Lv
            if Lv and slide >= 0.9 then
                local f = Fonts.get(2)
                local rv = Lv.review
                btns[#btns+1] = { id = "v_review", label = "돌아보기", font = f, x = rv.x, y = rv.y, w = rv.w, h = rv.h,
                    onClick = function() if self.actions.review then self.actions.review(game.rec) end end }
                local gd = Lv.garden
                btns[#btns+1] = { id = "v_garden", label = "새 화원 가꾸기", font = f, x = gd.x, y = gd.y, w = gd.w, h = gd.h,
                    green = true, onClick = function()
                        if self.actions.toGarden then self.actions.toGarden() else game:backToGarden() end
                        self:reset()
                    end }
            end
        end

        -- 메뉴 버튼은 항상 맨 위 (그리는 순서 = 클릭 우선순위)
        local normal, menu = {}, {}
        for _, b in ipairs(btns) do
            if b.menu then menu[#menu + 1] = b else normal[#normal + 1] = b end
        end
        self.menuFrom = #normal + 1          -- (normal 에 menu 를 붙이기 전에 계산)
        btns = normal
        for _, b in ipairs(menu) do btns[#btns + 1] = b end

        self.buttons, self.rows, self.rects = btns, rows, rects
    end

    function self:handleMousePressed(x, y, button)
        if button ~= 1 then return false end
        for i = #self.buttons, 1, -1 do
            local btn = self.buttons[i]
            if not btn.disabled and W.inRect(x, y, btn) then btn.onClick(); return true end
        end
        for _, r in ipairs(self.rows) do
            if W.inRect(x, y, r) then
                self.pinnedTurn = (self.pinnedTurn == r.turn) and nil or r.turn
                return true
            end
        end
        for _, r in ipairs(self.rects) do
            if W.inRect(x, y, r) then return true end
        end
        return false
    end

    -- 되짚기 리스트 위에서 휠 → 스크롤. 처리했으면 true
    function self:handleWheel(mx, my, wy)
        if self.listRect and W.inRect(mx, my, self.listRect) then
            self.scroll = self.scroll - wy
            return true
        end
        return false
    end

    function self:draw(game, w, h, mx, my)
        -- 게임이 끝나는 순간 되짚기는 자동으로 끔
        if game.state == "gameover" and self._lastState ~= "gameover" then
            self.replayOn = false; self.pinnedTurn = nil; self.hoverTurn = nil
        end
        self._lastState = game.state
        self:buildLayout(game, w, h, mx, my)
        -- 상태 문구 (인공지능 생각 중, 지난 턴 보는 중): 확정 버튼 위. (안내 알림은 아래에서 커서 위에)
        local cb = self.confirmBtn
        local note = (game.noticeT > 0 and game.notice) or (game.viewOwners and "지난 턴을 보는 중이라 보드가 잠겨 있어요") or nil
        local timerH = (cb and (game.clock or game.turnLeft)) and (game.clock and 64 or 40) or 0
        if cb and note then
            local f = Fonts.get(2)
            Fonts.printOutlined(f, note, math.min(w - 12 - f:getWidth(note) / 2, cb.x + cb.w / 2), cb.y - 40 - timerH, "center",
                { 1, 1, 1, math.min(1, (game.noticeT > 0 and game.noticeT or 1) * 2) }, { 0.06, 0.1, 0.08, 1 }, 2)
        end
        -- 턴 타이머: 확정 버튼 바로 위
        if cb and (game.clock or game.turnLeft) and game.state ~= "gameover" then
            local Timers = require("src.timers")
            local f = Fonts.get(2)
            local cx = cb.x + cb.w / 2
            if game.clock then
                for i, p in ipairs({ "red", "blue" }) do
                    local fl = game.flowers[p]
                    local cur = (p == game.currentPlayer)
                    local left = game.clock[p]
                    local warn = cur and left < 10 and (math.floor(left * 4) % 2 == 0)
                    local a = cur and 1 or 0.5
                    local col = warn and { 1, 0.35, 0.3, a } or { fl.color[1], fl.color[2], fl.color[3], a }
                    local bc = Flowers.borderColor(fl)
                    Fonts.printOutlined(f, fl.name .. "  " .. Timers.fmt(left), cx, cb.y - 70 + (i - 1) * 30, "center",
                        col, { bc[1], bc[2], bc[3], a }, 2)
                end
            else
                local left = game.turnLeft
                local warn = left < 5
                local s = Timers.fmt(left)
                Fonts.printOutlined(f, (game.turnExtra and "연장 " or "남은 시간 ") .. s, cx, cb.y - 40, "center",
                    warn and { 1, 0.35, 0.3, 1 } or { 1, 1, 1, 1 }, { 0.06, 0.1, 0.08, 1 }, 2)
            end
        end

        -- 승리 멘트 (꽃 이름과 TURN 은 렌더러가 날려 보냄)
        local Lv = self.victory
        if Lv then
            local a = math.max(0, math.min(1, (game:getVictorySlide() - 0.55) / 0.35))
            local s = Lv.sentence
            Fonts.printOutlined(s.font, s.text, s.x, s.y, "left", { 1, 1, 1, a }, { 0.10, 0.17, 0.30, a }, 3)
            if game.timeoutLoser then                                   -- 시간패: 승리 멘트 위에 "<진 꽃> TIME OUT!"
                local lf = game.flowers[game.timeoutLoser]
                local f = Fonts.get(4)
                local bc = Flowers.borderColor(lf)
                local cx = (Lv.name.x + s.x + s.font:getWidth(s.text)) / 2
                Fonts.printOutlined(f, lf.name .. " TIME OUT!", math.floor(cx), math.floor(Lv.name.y - f:getHeight() - 18), "center",
                    { lf.color[1], lf.color[2], lf.color[3], a }, { bc[1], bc[2], bc[3], a }, 3)
            end
        end
        if self.fullHint then
            local f = Fonts.get(1)
            for i, ln in ipairs(self.fullHint.lines) do
                Fonts.printOutlined(f, ln, self.fullHint.x, self.fullHint.y + (i - 1) * 20, "center", { 1, 1, 1, 1 }, { 0.06, 0.1, 0.08, 1 }, 2)
            end
        end
        if self.stale then
            local a = math.min(1, (game.bloomT - 1.2) * 2)
            Fonts.printOutlined(Fonts.get(4), "위더메이트", w / 2, self.stale.y - 40, "center", { 0.93, 0.86, 0.70, a }, { 0.24, 0.17, 0.10, a }, 3)
            Fonts.printOutlined(Fonts.get(2), "50턴이 지나도록 꽃이 피지 않아 모두 시들었어요 — 무승부", w / 2, self.stale.y + 22, "center", { 1, 0.95, 0.8, a }, { 0.10, 0.17, 0.30, a }, 2)
        end
        -- 메뉴 아래 레이어 버튼 (하단 조작, 승리 버튼)
        for i = 1, (self.menuFrom or 1) - 1 do W.drawButton(self.buttons[i], mx, my) end
        WUI.draw(self, game, w, h, mx, my)
        WUI.drawHelp(self, game, w, h)

        -- ===== 여기부터 메뉴 레이어 (항상 맨 위) =====
        if self.settingsOpen then                  -- 설정 창: 게임과 분리 (반투명 검정) + 게임 정지됨!
            love.graphics.setColor(0, 0, 0, 0.6)
            love.graphics.rectangle("fill", 0, 0, w, h)
            if self.settingsTitleY then
                local f = Fonts.get(4)
                Fonts.printOutlined(f, "게임 정지됨!", w * 0.5, self.settingsTitleY - 70 - f:getHeight(), "center",
                    { 1, 0.92, 0.55, 1 }, { 0.10, 0.08, 0.04, 1 }, 3)
            end
        end
        -- 메뉴 패널 배경
        for _, r in ipairs(self.rects) do
            if r ~= self.tip and not r.noBg then
                W.panel(r.x - 6, r.y - 6, r.w + 12, r.h + 12)
            end
        end

        if self.settingsOpen and self.settingsTitleY then
            love.graphics.setColor(P.text)
            Fonts.printAligned(Fonts.get(3), "설정", w * 0.5, self.settingsTitleY, "center")
        end

        -- 턴 리스트
        if self.listRect then
            local turns = game:getTurns()
            local f = Fonts.get(1)
            if #turns == 0 then
                love.graphics.setColor(P.textMuted)
                Fonts.printCentered(Fonts.get(1), "아직 기록된 턴이 없어요", self.listRect.x, self.listRect.y, self.listRect.w, 40)
            end
            for _, r in ipairs(self.rows) do
                local t = turns[r.turn]
                local isPin = (self.pinnedTurn == r.turn)
                local isHov = (self.hoverTurn == r.turn)
                love.graphics.setColor(isPin and P.active or (isHov and P.btnHover or P.btnBg))
                love.graphics.rectangle("fill", r.x, r.y, r.w, r.h - 2, 6, 6)
                if isPin then
                    love.graphics.setColor(1, 1, 1, 0.8); love.graphics.setLineWidth(2)
                    love.graphics.rectangle("line", r.x, r.y, r.w, r.h - 2, 6, 6)
                end
                local fl = game.flowers[t.player]
                Flowers.draw(fl, "icon", r.x + 14, r.y + (r.h - 2) * 0.5, 1, 1)
                love.graphics.setColor(t.inherited and P.textMuted or P.text)
                Fonts.printAligned(f, "턴 " .. t.n .. (t.bloom and " ★" or ""), r.x + 28, r.y + r.h * 0.5 - f:getAscent() * 0.5417, "left")
            end
        end

        -- 기보 말풍선
        if self.tip then
            local t = self.tip
            W.panel(t.x, t.y, t.w, t.h)
            love.graphics.setColor(P.text)
            local f1 = Fonts.get(1)
            for i, line in ipairs(t.lines) do
                Fonts.print(f1, line, t.x + t.pad, t.y + t.pad + (i - 1) * t.lineH + 4)
            end
        end

        for i = (self.menuFrom or 1), #self.buttons do W.drawButton(self.buttons[i], mx, my) end

        -- 안내 알림: 커서 위, 큰 흰 글씨 (튜토리얼과 같음). 뿅 튀어 오르고, 잠깐 머문 뒤 떠오르며 사라짐
        do
            local LIFE = 1.5
            local f3 = Fonts.get(3)
            for _, tt in ipairs(game.toasts or {}) do
                local u = tt.t
                local rise
                if u < 0.12 then rise = -12 * (u / 0.12)
                elseif u < 0.3 then rise = -12 - 4 * ((u - 0.12) / 0.18)
                else rise = -16 - ((u - 0.3) / (LIFE - 0.3)) ^ 1.5 * 46 end
                local a = (u < 0.7) and 1 or math.max(0, 1 - (u - 0.7) / (LIFE - 0.7))
                local pop = (u < 0.12) and (0.5 + 0.5 * u / 0.12) or 1
                local tw = f3:getWidth(tt.text)
                local x = math.max(tw / 2 + 12, math.min(w - tw / 2 - 12, tt.x))
                local y = math.max(8, tt.y - 54 + rise)
                Fonts.printOutlined(f3, tt.text, math.floor(x), math.floor(y), "center",
                    { 1, 1, 1, a * pop }, { 0.08, 0.12, 0.10, a * pop }, 2)
            end
        end

        -- 클로버 깜짝 등장 (일곱 얼굴 피에로가 얼굴을 바꿀 때): 왼쪽 아래에서 폴짝 → 한마디 → 슥 사라짐
        local cm = game.cameo
        if cm then
            local G = love.graphics
            local im = require("src.assets").img("flowers/12_clover/clover.png")
            local k = math.max(2, Pixel.PX - 1)
            local sh = 32 * k
            local t = cm.t
            local off
            if t < 0.35 then                                   -- 튀어나옴 (살짝 넘쳤다가)
                local u = t / 0.35
                local c1, c3 = 1.70158, 2.70158
                off = 1 - (1 + c3 * (u - 1) ^ 3 + c1 * (u - 1) ^ 2)
            elseif t < 2.8 then off = 0
            else off = math.min(1, (t - 2.8) / 0.35) ^ 2 end  -- 슥 내려가며 사라짐
            local x, y = 18, h - 12 - sh + off * (sh + 30)
            local hop = (t > 0.35 and t < 0.6) and math.floor(math.sin((t - 0.35) / 0.25 * math.pi) * 3 * k) or 0
            if im then G.setColor(1, 1, 1, 1); G.draw(im, x, y - hop, 0, k, k) end
            if t > 0.25 and t < 2.9 then
                local f = Fonts.get(2)
                local bw = math.min(w * 0.5, f:getWidth(cm.text) + 40)
                local lines = W.wrap(f, cm.text, bw - 40)
                local bh = #lines * 30 + 24
                local bx, by = x + sh + 10, y + sh * 0.35 - bh / 2
                W.panel(bx, by, bw, bh, "panel_paper")
                G.setColor(0.165, 0.094, 0.063, 1)
                for i, ln in ipairs(lines) do Fonts.print(f, ln, bx + 20, by + 12 + (i - 1) * 30) end
            end
        end
    end

    return self
end

return UI
