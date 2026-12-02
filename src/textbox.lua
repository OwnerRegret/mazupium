-- src/textbox.lua
-- 여러 줄 / 한 줄 글 입력 칸. 커서·선택·붙여넣기·클릭으로 커서 옮기기·스크롤. (한글 등 UTF-8 은 글자 단위로 움직임)
--   local tb = Textbox.new{ multiline = true, text = "" }
--   tb:textinput(t)            -- love.textinput
--   tb:keypressed(key)         -- love.keypressed (Ctrl+V/C/X/A, 화살표, Home/End, Backspace/Delete, Enter)
--   tb:draw(x, y, w, h, font, focused)   /  tb:mousepressed(x, y)  /  tb:wheel(wy)
-- 위치(cur)는 글자 앞의 바이트 번호 (1 .. #text + 1)
local Textbox = {}
Textbox.__index = Textbox

local function charStart(s, i)            -- i 가 글자 한가운데면 그 글자 시작으로
    while i > 1 and s:byte(i) and s:byte(i) >= 0x80 and s:byte(i) < 0xC0 do i = i - 1 end
    return i
end
local function prevPos(s, i)
    if i <= 1 then return 1 end
    return charStart(s, i - 1)
end
local function nextPos(s, i)
    if i > #s then return #s + 1 end
    local b = s:byte(i)
    local n = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1
    return math.min(#s + 1, i + n)
end

function Textbox.new(opt)
    opt = opt or {}
    local self = setmetatable({ multiline = opt.multiline and true or false, text = "", cur = 1, anchor = nil,
        scrollY = 0, maxLen = opt.maxLen or 20000, _ck = nil }, Textbox)
    self:setText(opt.text or "")
    return self
end

function Textbox:setText(s)
    s = (s or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    if not self.multiline then s = s:gsub("\n", " ") end
    self.text = s:sub(1, self.maxLen)
    self.cur, self.anchor, self.scrollY = #self.text + 1, nil, 0
    self._ck = nil
end

function Textbox:selection()
    if self.anchor and self.anchor ~= self.cur then
        return math.min(self.anchor, self.cur), math.max(self.anchor, self.cur)
    end
end

function Textbox:selectedText()
    local a, b = self:selection()
    return a and self.text:sub(a, b - 1) or ""
end

function Textbox:deleteSelection()
    local a, b = self:selection()
    if not a then self.anchor = nil; return false end
    self.text = self.text:sub(1, a - 1) .. self.text:sub(b)
    self.cur, self.anchor = a, nil
    return true
end

function Textbox:insert(str)
    str = (str or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    if not self.multiline then str = str:gsub("\n", " ") end
    self:deleteSelection()
    if #self.text + #str > self.maxLen then return end
    self.text = self.text:sub(1, self.cur - 1) .. str .. self.text:sub(self.cur)
    self.cur = self.cur + #str
end

function Textbox:textinput(t)
    if t == "" or t:byte(1) < 32 then return end
    self:insert(t)
end

-- ---------------------------------------------------------------- 배치 (글자 단위로 줄 바꿈)
function Textbox:layout(font, w)
    local ck = self.text .. "\0" .. w .. "\0" .. tostring(font)
    if self._ck == ck then return self._lines end
    local s, lines = self.text, {}
    local i, n = 1, #s
    local line = { s = 1 }
    local cw = 0
    while i <= n do
        local c = s:sub(i, i)
        if c == "\n" then
            line.e = i; line.nl = true; lines[#lines + 1] = line
            line = { s = i + 1 }; cw = 0; i = i + 1
        else
            local j = nextPos(s, i)
            local wch = font:getWidth(s:sub(i, j - 1))
            if cw + wch > w and i > line.s then
                line.e = i; lines[#lines + 1] = line
                line = { s = i }; cw = 0
            end
            cw = cw + wch
            i = j
        end
    end
    line.e = n + 1; lines[#lines + 1] = line
    self._ck, self._lines = ck, lines
    return lines
end

local function lineOf(lines, cur)
    for i = 1, #lines do
        local nx = lines[i + 1]
        if cur >= lines[i].s and (not nx or cur < nx.s) then return i end
    end
    return #lines
end

local function posAtX(self, font, L, x)       -- 줄 L 안에서 가로 x 에 가장 가까운 위치
    local s, i, acc = self.text, L.s, 0
    while i < L.e do
        local j = nextPos(s, i)
        local cw = font:getWidth(s:sub(i, j - 1))
        if x < acc + cw / 2 then return i end
        acc = acc + cw; i = j
    end
    return L.e
end

-- ---------------------------------------------------------------- 키
function Textbox:move(newCur, shift)
    if shift then self.anchor = self.anchor or self.cur
    else self.anchor = nil end
    self.cur = math.max(1, math.min(#self.text + 1, newCur))
    self.blink = 0
end

-- 반환: 처리했으면 true (Enter/Esc 는 한 줄 입력에서 밖으로 넘김)
function Textbox:keypressed(key)
    local kb = love.keyboard
    local ctrl = kb.isDown("lctrl", "rctrl", "lgui", "rgui")
    local shift = kb.isDown("lshift", "rshift")
    if ctrl then
        if key == "v" then
            if require("src.net").web then return true end            -- 웹: 붙여넣기는 브라우저 paste 소식(Net.onPaste)으로 들어옴
            local t = require("src.clip").get() or ""
            self:insert(t)
            return true
        elseif key == "c" then
            local t = self:selectedText()
            if t ~= "" then require("src.clip").set(t) end
            return true
        elseif key == "x" then
            local t = self:selectedText()
            if t ~= "" then require("src.clip").set(t); self:deleteSelection() end
            return true
        elseif key == "a" then
            self.anchor, self.cur = 1, #self.text + 1
            return true
        end
    end
    if key == "backspace" then
        if not self:deleteSelection() and self.cur > 1 then
            local p = prevPos(self.text, self.cur)
            self.text = self.text:sub(1, p - 1) .. self.text:sub(self.cur)
            self.cur = p
        end
        return true
    elseif key == "delete" then
        if not self:deleteSelection() and self.cur <= #self.text then
            local q = nextPos(self.text, self.cur)
            self.text = self.text:sub(1, self.cur - 1) .. self.text:sub(q)
        end
        return true
    elseif key == "left" then
        local a = self:selection()
        if a and not shift then self:move(a, false) else self:move(prevPos(self.text, self.cur), shift) end
        return true
    elseif key == "right" then
        local _, b = self:selection()
        if b and not shift then self:move(b, false) else self:move(nextPos(self.text, self.cur), shift) end
        return true
    elseif key == "home" or key == "end" then
        local font, w = self._font, self._w
        if font then
            local lines = self:layout(font, w)
            local L = lines[lineOf(lines, self.cur)]
            self:move(key == "home" and L.s or L.e, shift)
        else self:move(key == "home" and 1 or #self.text + 1, shift) end
        return true
    elseif (key == "up" or key == "down") and self.multiline and self._font then
        local font = self._font
        local lines = self:layout(font, self._w)
        local li = lineOf(lines, self.cur)
        local L = lines[li]
        local x = font:getWidth(self.text:sub(L.s, self.cur - 1))
        local to = li + (key == "up" and -1 or 1)
        if to < 1 then self:move(1, shift)
        elseif to > #lines then self:move(#self.text + 1, shift)
        else self:move(posAtX(self, font, lines[to], x), shift) end
        return true
    elseif (key == "return" or key == "kpenter") and self.multiline then
        self:insert("\n")
        return true
    end
    return false
end

-- ---------------------------------------------------------------- 마우스
function Textbox:mousepressed(x, y)
    local r = self.rect
    if not (r and self._font and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h) then return false end
    local font = self._font
    local lines = self:layout(font, self._w)
    local lh = font:getHeight() + 4
    local li = math.max(1, math.min(#lines, math.floor((y - r.y - self._pad + self.scrollY) / lh) + 1))
    self:move(posAtX(self, font, lines[li], x - r.x - self._pad), love.keyboard.isDown("lshift", "rshift"))
    return true
end

function Textbox:wheel(wy)
    self.scrollY = math.max(0, self.scrollY - wy * 40)
end

-- ---------------------------------------------------------------- 그리기
function Textbox:draw(x, y, w, h, font, focused, hint)
    local G = love.graphics
    local pad = 8
    self.rect = { x = x, y = y, w = w, h = h }
    self._font, self._pad, self._w = font, pad, w - pad * 2
    local lines = self:layout(font, self._w)
    local lh = font:getHeight() + 4
    local total = #lines * lh
    local viewH = h - pad * 2
    -- 커서가 보이게 스크롤
    local ci = lineOf(lines, self.cur)
    if (ci - 1) * lh < self.scrollY then self.scrollY = (ci - 1) * lh end
    if ci * lh > self.scrollY + viewH then self.scrollY = ci * lh - viewH end
    self.scrollY = math.max(0, math.min(math.max(0, total - viewH), self.scrollY))

    G.setColor(0.07, 0.05, 0.04, 0.92); G.rectangle("fill", x, y, w, h, 6, 6)
    G.setColor(focused and 0.55 or 0.35, focused and 0.85 or 0.5, focused and 0.55 or 0.4, 1)
    G.setLineWidth(2); G.rectangle("line", x, y, w, h, 6, 6); G.setLineWidth(1)

    local sx, sy, sw, sh = G.getScissor()
    G.setScissor(x + 2, y + 2, w - 4, h - 4)
    local a, b = self:selection()
    local ty0 = y + pad - self.scrollY
    if self.text == "" and hint then
        G.setColor(1, 1, 1, 0.35); require("src.fonts").print(font, hint, x + pad, y + pad + 2)
    end
    for i, L in ipairs(lines) do
        local ly = ty0 + (i - 1) * lh
        if ly + lh >= y and ly <= y + h then
            if a and b and b > L.s and a < L.e + (L.nl and 1 or 0) then
                local sa, sb = math.max(a, L.s), math.min(b, L.e)
                local x1 = x + pad + font:getWidth(self.text:sub(L.s, sa - 1))
                local x2 = x + pad + font:getWidth(self.text:sub(L.s, sb - 1)) + ((L.nl and b > L.e) and 6 or 0)
                G.setColor(0.35, 0.55, 0.95, 0.55); G.rectangle("fill", x1, ly, math.max(3, x2 - x1), lh)
            end
            G.setColor(0.95, 0.95, 0.98, 1)
            require("src.fonts").print(font, self.text:sub(L.s, L.e - 1), x + pad, ly + 2)
        end
    end
    if focused then
        local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
        if math.floor(t * 2) % 2 == 0 then
            local L = lines[ci]
            local cx = x + pad + font:getWidth(self.text:sub(L.s, self.cur - 1))
            G.setColor(1, 1, 1, 1); G.rectangle("fill", cx, ty0 + (ci - 1) * lh + 1, 2, lh - 2)
        end
    end
    G.setScissor(sx, sy, sw, sh)
end

return Textbox
