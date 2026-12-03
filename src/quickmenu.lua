-- src/quickmenu.lua
-- ============================================================================
-- 꽃 선택 화면의 메뉴 (오른쪽 위 햄버거 버튼, 게임 화면 메뉴와 같은 모양)
--   설정(타이틀 [설정]과 같은 창) / 세부 설정 / 타이틀로 / 게임 종료
--   그 왼쪽 [규칙: ...] : 원판 잠금 규칙 목록 (src/rules.lua)
-- ============================================================================

local Config   = require("src.config")
local Fonts    = require("src.fonts")
local W        = require("src.widgets")
local Settings = require("src.settings")
local Rules    = require("src.rules")
local Timers   = require("src.timers")

local P = W.palette
local QM = {}

-- actions = { config = fn, title = fn }
function QM.new(actions)
    local self = { actions = actions, open = false, settingsOpen = false, buttons = {}, blockers = {} }

    function self:reset() self.open = false; self.settingsOpen = false; self.ruleOpen = false; self.timerOpen = false; Settings.dropOpen = false end
    function self:isBusy() return self.open or self.settingsOpen or self.ruleOpen or self.timerOpen end

    function self:build(w, h)
        local M = Config.menu
        local mf = Fonts.get(M.scale)
        local b, blk = {}, {}
        local hx = w - M.marginRight - M.buttonSize
        b[#b + 1] = { icon = "hamburger", active = self.open, x = hx, y = M.y, w = M.buttonSize, h = M.buttonSize,
                      onClick = function() self.open = not self.open; self.ruleOpen = false; self.timerOpen = false end }
        -- [규칙: 이름] [타이머: 이름] 버튼 (메뉴 왼쪽). 이름은 짧게 (가운데 안내 문구를 가리지 않게)
        local narrow = w < 520
        local rlabel = narrow and "규칙" or ("규칙: " .. Rules.name(Rules.current()))
        local rw = W.fitWidth(mf, rlabel, 16) + 24                     -- +24: 오른쪽 삼각형 자리
        local rx = hx - 10 - rw
        b[#b + 1] = { label = rlabel, font = mf, active = self.ruleOpen, triangle = true, open = self.ruleOpen,
                      x = rx, y = M.y, w = rw, h = M.buttonSize,
                      onClick = function() self.ruleOpen = not self.ruleOpen; self.open = false; self.timerOpen = false end }
        local tlabel = narrow and "타이머" or ("타이머: " .. Timers.short(Timers.current()))
        local tw = W.fitWidth(mf, tlabel, 16) + 24
        b[#b + 1] = { label = tlabel, font = mf, active = self.timerOpen, triangle = true, open = self.timerOpen,
                      x = rx - 10 - tw, y = M.y, w = tw, h = M.buttonSize,
                      onClick = function() self.timerOpen = not self.timerOpen; self.open = false; self.ruleOpen = false end }

        -- 펼침 패널 공통: 패널 안쪽 여백(W.panelInset) 안에서만 배치, 줄 높이는 글꼴 높이로 계산
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        local lh1, lh2 = f1:getHeight() + 4, f2:getHeight() + 4
        local PW = math.min(560, w - 40)
        local pad = W.panelInset(PW, PW)                               -- 실제 높이가 더 작아도 이 값이 더 크거나 같음 (안전)
        local px, py = w - M.marginRight - PW, M.y + M.buttonSize + 8
        local ix, iw = px + pad, PW - pad * 2
        self.texts = {}
        local function text(font, str, x, y, color) self.texts[#self.texts + 1] = { font = font, str = str, x = x, y = y, color = color } end
        local function para(str, y)                                    -- 설명 문단: 줄바꿈해서 그리고 다음 y 를 돌려줌
            for _, ln in ipairs(W.wrap(f1, str, iw)) do text(f1, ln, ix, y, "muted"); y = y + lh1 end
            return y
        end

        if self.ruleOpen then
            local y = py + pad
            for i, r in ipairs(Rules.LIST) do
                local id = r.id
                b[#b + 1] = { label = r.name, font = f2, active = (Rules.current() == id), x = ix, y = y, w = iw, h = 46,
                              onClick = function() Rules.set(id); self.ruleOpen = false end }
                y = para(r.desc, y + 46 + 8)
                if i < #Rules.LIST then y = y + 14 end
            end
            blk[#blk + 1] = { x = px, y = py, w = PW, h = y - py + pad, exact = true }
        end
        if self.timerOpen then
            local y = py + pad
            b[#b + 1] = { label = "없음", font = f2, active = (Timers.current() == "off"), x = ix, y = y, w = iw, h = 46,
                          onClick = function() Timers.set("off"); self.timerOpen = false end }
            y = y + 46 + 18
            for _, kind in ipairs({ "clock", "turn" }) do
                local K = Timers.KIND[kind]
                text(f2, K.name, ix, y, "text"); y = y + lh2
                y = para(K.desc, y) + 8
                local opts = {}
                for _, t in ipairs(Timers.LIST) do if t.kind == kind then opts[#opts + 1] = t end end
                local bw = math.floor((iw - (#opts - 1) * 8) / #opts)
                for i, t in ipairs(opts) do
                    local id = t.id
                    b[#b + 1] = { label = t.name, font = f2, active = (Timers.current() == id), x = ix + (i - 1) * (bw + 8), y = y, w = bw, h = 46,
                                  onClick = function() Timers.set(id); self.timerOpen = false end }
                end
                y = y + 46
                if kind == "turn" then
                    local on = Timers.extraOn()
                    y = y + 10
                    local lbl = on and "시간이 다 되면 10초 연장: 허용" or "시간이 다 되면 10초 연장: 안 함"
                    b[#b + 1] = { label = lbl, font = f1, active = on, x = ix, y = y, w = iw, h = 40,
                                  onClick = function() Timers.setExtra(not Timers.extraOn()) end }
                    y = y + 40
                    y = para(on and "매 턴 한 번, 시간이 다 되면 10초를 더 받아요." or "시간이 다 되면 바로 시간패예요.", y + 6)
                else
                    y = y + 18
                end
            end
            blk[#blk + 1] = { x = px, y = py, w = PW, h = y - py + pad, exact = true }
        end
        if self.open then
            local x, y = w - M.marginRight - M.width, M.y + M.buttonSize + 8
            local y0 = y
            local function close() self.open = false end
            for _, it in ipairs({
                { "설정", function() close(); self.settingsOpen = true end },
                { "세부 설정", function() close(); if self.actions.config then self.actions.config() end end },
                { "타이틀로", function() close(); if self.actions.title then self.actions.title() end end },
                { "게임 종료", function() require("src.net").quit() end },
            }) do
                b[#b + 1] = { label = it[1], font = mf, x = x, y = y, w = M.width, h = M.itemH, onClick = it[2] }
                y = y + M.itemH + M.itemGap
            end
            blk[#blk + 1] = { x = x - 4, y = y0 - 4, w = M.width + 8, h = y - y0 + 2 }
        end
        if self.settingsOpen then
            local items = Settings.items(function()
                self.settingsOpen = false; if self.actions.config then self.actions.config() end
            end)
            local port = h > w * 1.15
            local top = port and h * 0.2 or (h * 0.5 - 150)
            local bw = math.min(320, w - 48)
            local bs, ny = Settings.grid(items, w * 0.5, top, bw, 50, 12, port)
            local anchor
            for _, bb in ipairs(bs) do
                bb.font = Fonts.get(2); b[#b + 1] = bb
                if bb.isResolution then anchor = bb end
            end
            b[#b + 1] = { label = "닫기", font = Fonts.get(2), x = w * 0.5 - 110, y = ny + 8, w = 220, h = 50,
                          onClick = function() Settings.dropOpen = false; self.settingsOpen = false end }
            for _, d in ipairs(Settings.dropdown(anchor, Fonts.get(2))) do b[#b + 1] = d end
            local pw = port and (bw + 40) or 680
            blk[#blk + 1] = { x = w * 0.5 - pw / 2, y = top - 70, w = pw, h = ny + 70 - top + 70, settings = true, titleY = top - 56 }
        end
        self.buttons, self.blockers = b, blk
    end

    function self:draw(w, h, mx, my)
        self:build(w, h)
        for _, r in ipairs(self.blockers) do
            if r.exact then W.panel(r.x, r.y, r.w, r.h) else W.panel(r.x - 6, r.y - 6, r.w + 12, r.h + 12) end
            if r.settings then
                love.graphics.setColor(P.text)
                Fonts.printAligned(Fonts.get(3), "설정", w * 0.5, r.titleY, "center")
            end
        end
        for _, b in ipairs(self.buttons) do W.drawButton(b, mx, my) end
        if self.ruleOpen or self.timerOpen then
            for _, t in ipairs(self.texts or {}) do
                love.graphics.setColor(t.color == "muted" and P.textMuted or P.text)
                Fonts.print(t.font, t.str, t.x, t.y)
            end
        end
    end

    -- 처리했으면 true (아래 화면으로 클릭이 넘어가지 않게)
    function self:mousepressed(x, y, button)
        if button ~= 1 then return self:isBusy() end
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if not b.disabled and W.inRect(x, y, b) then b.onClick(); return true end
        end
        for _, r in ipairs(self.blockers) do if W.inRect(x, y, r) then return true end end
        if self:isBusy() then self:reset(); return true end      -- 바깥을 누르면 닫힘
        return false
    end

    function self:keypressed(key)
        if key == "escape" and self:isBusy() then self:reset(); return true end
        return false
    end

    return self
end

return QM
