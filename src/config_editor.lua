-- src/config_editor.lua
-- ============================================================================
-- [세부 설정] 화면 : config 값을 게임 안에서 직접 고치기
--   숫자: [-] [+] 클릭 (Shift = 10배), 값 위에서 마우스 휠, 값 칸을 클릭하면 직접 입력 (Enter 적용 / Esc 취소)
--   값 칸 오른쪽 클릭 = 그 항목만 기본값(default.json)으로
--   켜짐/꺼짐: 클릭,  선택지(말 무늬, "auto" 등): 클릭해서 순환,  색: R G B 각각
--   바꾸는 즉시 게임에 반영되고 저장 폴더 config/user.json 에 자동 저장
--   [불러오기] config 폴더 목록 / 클립보드 / 창에 .json 끌어다 놓기
--   [내보내기] 저장 폴더 config/export_날짜.json + 클립보드
--   [기본값으로] config/default.json 값으로
-- ============================================================================

local Config = require("src.config")
local CIO    = require("src.configio")
local Fonts  = require("src.fonts")
local W      = require("src.widgets")
local json   = require("src.json")
local utf8   = require("utf8")

local P = W.palette
local G = love.graphics

local SCHEMA = require("src.config_schema")
local OPTIONS = {
    ["piece.style"] = { "plain", "petal", "stone", "seed" },
    ["pixel.scale"] = { "auto", 1, 2, 3, 4, 5, 6, 7, 8 },
    ["pixel.uiScale"] = { "auto", 1, 2, 3, 4, 5, 6 },
    ["bloom.pixelMul"] = { "auto", 1, 2, 3, 4, 5 },
}
local FLOATY = { "time", "Time", "alpha", "Alpha", "mul", "Dim", "radius", "rise", "horizon", "snapR", "homeX",
    "shadow", "Scale", "lineY", "titleY", "buttonsY", "plantX", "red", "blue", "Divisor", "duration", "delay", "Speed" }

-- 기본값(default.json) 찾기: "garden.basketTilt" → 값
local function baseValue(path)
    local t = CIO.base
    for k in path:gmatch("[^%.]+") do
        if type(t) ~= "table" then return nil end
        t = t[k]
    end
    return t
end

local function stepFor(path, v)
    -- 기본값이 소수이면 지금 값이 정수가 되어도 소수 단위로 (0.5 → 1 이 된 뒤 1씩 움직이던 문제)
    local bv = baseValue(path)
    if type(bv) == "number" and type(v) == "number" and bv ~= math.floor(bv) and v == math.floor(v) then v = v + 0.5 end
    if path:find("Tilt$") then return 0.07 end          -- 기울기(라디안): 한 번에 약 4도 (꽃 기울기 그림이 4도 단위)
    for _, k in ipairs(FLOATY) do
        if path:find(k) and not path:find("Scale$") then
            if math.abs(v) < 0.3 then return 0.01 end
            return 0.05
        end
    end
    if path:find("Scale$") or path:find("scale$") then return 1 end
    if v ~= math.floor(v) then return (math.abs(v) < 1) and 0.01 or 0.1 end
    return 1
end

local function isColor(v)
    if not json.isArray(v) or (#v ~= 3 and #v ~= 4) then return false end
    for _, x in ipairs(v) do if type(x) ~= "number" or x < 0 or x > 1 then return false end end
    return true
end

local function fmt(v)
    if type(v) == "number" then
        if v == math.floor(v) then return tostring(v) end
        return (string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""))
    end
    return tostring(v)
end

-- 섹션 안 항목을 한 줄씩 펼치기
local function flatten(tbl, prefix, out, base)
    local keys = {}
    for k, v in pairs(tbl) do if type(v) ~= "function" then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
        local v = tbl[k]
        local path = prefix .. "." .. k
        if type(v) == "table" and not json.isArray(v) then
            flatten(v, path, out, base)
        else
            out[#out + 1] = { path = path, tbl = tbl, key = k }
        end
    end
    return out
end

local function new(actions)
    local self = { actions = actions, section = 1, scroll = 0, buttons = {}, wheel = {}, importOpen = false, entries = {}, maxScroll = 0 }

    local function changed()
        CIO.saveUser()
        if CIO.onChange then CIO.onChange() end
    end

    function self:open() self.dragWin = nil; self.importOpen = false; self.scroll = 0; self.edit = nil; CIO.message = nil end

    -- 직접 입력: self.edit = { r = 줄, j = 배열 칸(없으면 nil), buf = 글자, kind = "number"|"string" }
    function self:beginEdit(r, j)
        self:commitEdit()
        local v = r.tbl[r.key]
        if j then v = v[j] end
        self.edit = { r = r, path = r.path, j = j, buf = fmt(v), kind = type(v) == "number" and "number" or "string", fresh = true }
        if love.keyboard and love.keyboard.setTextInput then love.keyboard.setTextInput(true) end
    end
    function self:commitEdit()
        local e = self.edit
        if not e then return end
        self.edit = nil
        local val = e.buf
        if e.kind == "number" then
            val = tonumber(e.buf)
            if not val then CIO.message = "숫자가 아니라서 적용하지 않았어요: " .. e.buf; return end
            if e.j and isColor(e.r.tbl[e.r.key]) then val = math.max(0, math.min(1, val)) end
        end
        local tbl, key = e.r.tbl, e.r.key
        if self.locate then local t2, k2 = self.locate(e.path); if t2 then tbl, key = t2, k2 end end
        if e.j then tbl[key][e.j] = val else tbl[key] = val end
        changed()
    end
    function self:textinput(t)
        local e = self.edit
        if not e then return end
        if e.fresh then e.buf = ""; e.fresh = false end      -- 처음 입력하면 원래 값을 지우고 새로
        if e.kind == "number" and not t:match("^[%d%.%-eE+]+$") then return end
        e.buf = e.buf .. t
    end

    local function add(b) self.buttons[#self.buttons + 1] = b; return b end

    -- 경로 → (값이 든 표, 키)
    local function locate(path)
        local t, last = Config, nil
        local parts = {}
        for k in path:gmatch("[^%.]+") do parts[#parts + 1] = k end
        for i = 1, #parts - 1 do
            t = t[parts[i]]
            if type(t) ~= "table" then return nil end
        end
        last = parts[#parts]
        if t[last] == nil then return nil end
        return t, last
    end

    self.locate = locate
    -- 탭 목록: 스키마 + 스키마에 없는 항목은 [기타]
    local tabs
    local function getTabs()
        if tabs then return tabs end
        tabs = {}
        local known = {}
        for _, tab in ipairs(SCHEMA) do
            tabs[#tabs + 1] = tab
            for _, g in ipairs(tab.groups) do for _, it in ipairs(g.items) do known[it[1]] = true end end
        end
        local etc = {}
        local keys = {}
        for k, v in pairs(Config) do if type(v) == "table" then keys[#keys + 1] = k end end
        table.sort(keys)
        for _, k in ipairs(keys) do
            for _, r in ipairs(flatten(Config[k], k, {})) do
                if not known[r.path] then etc[#etc + 1] = { r.path, r.path, "(설명이 아직 없는 항목)" } end
            end
        end
        if #etc > 0 then tabs[#tabs + 1] = { name = "기타", groups = { { name = "기타", items = etc } } } end
        return tabs
    end
    self.descOpen, self.closed = {}, nil

    function self:build(w, h)
        self.buttons, self.wheel = {}, {}
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        local T = getTabs()
        if not self.closed then
            self.closed = {}
            for ti, tab in ipairs(T) do for gi, g in ipairs(tab.groups) do if g.closed then self.closed[ti .. ":" .. gi] = true end end end
        end
        self.section = math.max(1, math.min(#T, self.section))
        add({ label = "X", font = f2, x = w - 52, y = 10, w = 40, h = 36, onClick = function() self.actions.back() end })
        -- 탭 목록
        local sy = 80
        local secH = math.max(30, math.min(42, math.floor((h - 170) / #T)))
        for i, tab in ipairs(T) do
            add({ label = tab.name, font = f1, x = 16, y = sy + (i - 1) * secH, w = 170, h = secH - 4, active = (i == self.section),
                onClick = function() self:commitEdit(); self.section = i; self.scroll = 0 end })
        end
        -- 줄 목록 (묶음 머리 / 항목 / 설명)
        local tab = T[self.section]
        local entries = {}
        local single = (#tab.groups == 1)
        local descW
        local x0, y0 = 196, 80
        local listW = w - x0 - 20
        for gi, g in ipairs(tab.groups) do
            local gkey = self.section .. ":" .. gi
            if not single then entries[#entries + 1] = { kind = "group", key = gkey, name = g.name, n = #g.items, h = 38 } end
            if single or not self.closed[gkey] then
                for _, it in ipairs(g.items) do
                    local tbl, key = locate(it[1])
                    if tbl then
                        local r = { kind = "item", path = it[1], name = it[2], desc = it[3], tbl = tbl, key = key, h = 46, indent = single and 0 or 18 }
                        entries[#entries + 1] = r
                        if self.descOpen[it[1]] then
                            local lines = W.wrap(f1, it[3] or "", listW - 60)
                            table.insert(lines, it[1])                    -- 마지막 줄: 경로 (json 키)
                            entries[#entries + 1] = { kind = "desc", lines = lines, h = 14 + #lines * 22, indent = r.indent }
                        end
                    end
                end
            end
        end
        self.entries = entries
        local listH = h - 170 - y0
        -- 스크롤 끝: 마지막 줄까지 보이는 가장 아래 위치
        local maxScroll, acc = #entries, 0
        for i = #entries, 1, -1 do
            acc = acc + entries[i].h
            if acc > listH then break end
            maxScroll = i - 1
        end
        self.scroll = math.max(0, math.min(maxScroll, self.scroll))
        self.maxScroll = maxScroll
        self.listRect = { x = x0, y = y0, w = listW, h = listH }
        self.visibleRows = {}
        local y = y0
        for i = self.scroll + 1, #entries do
            local r = entries[i]
            if y + r.h > y0 + listH + 1 then break end
            r.y = y
            r.rect = { x = x0, y = y, w = listW, h = r.h }
            self.visibleRows[#self.visibleRows + 1] = r
            y = y + r.h
            if r.kind == "item" then
                local v = r.tbl[r.key]
                local cx = w - 20 - 12
                local opts = OPTIONS[r.path]
                local ctlL = cx
                if opts then
                    ctlL = cx - 180
                    add({ label = fmt(v), font = f1, x = cx - 180, y = r.y + 7, w = 180, h = 32, onClick = function()
                        local idx = 1
                        for j, o in ipairs(opts) do if o == v then idx = j end end
                        r.tbl[r.key] = opts[idx % #opts + 1]; changed()
                    end })
                elseif type(v) == "string" then
                    r.strRect = { x = cx - 220, y = r.y + 7, w = 220, h = 32 }
                    r.editRects = { { rect = r.strRect } }
                    ctlL = cx - 220
                elseif type(v) == "boolean" then
                    ctlL = cx - 140
                    add({ label = v and "켜짐" or "꺼짐", font = f1, x = cx - 140, y = r.y + 7, w = 140, h = 32, active = v,
                        onClick = function() r.tbl[r.key] = not r.tbl[r.key]; changed() end })
                elseif type(v) == "number" then
                    local function adj(dir, mult)
                        local cur = r.tbl[r.key]
                        local nv = cur + dir * stepFor(r.path, cur) * (mult or 1)
                        r.tbl[r.key] = math.floor(nv * 1000 + 0.5) / 1000
                        changed()
                    end
                    add({ label = "+", font = f2, x = cx - 36, y = r.y + 7, w = 36, h = 32, onClick = function(sh) adj(1, sh and 10) end })
                    add({ label = "-", font = f2, x = cx - 36 - 120 - 36, y = r.y + 7, w = 36, h = 32, onClick = function(sh) adj(-1, sh and 10) end })
                    r.valueRect = { x = cx - 36 - 120, y = r.y + 7, w = 120, h = 32 }
                    r.editRects = { { rect = r.valueRect } }
                    self.wheel[#self.wheel + 1] = { rect = { x = cx - 192, y = r.y, w = 192, h = r.h }, fn = adj }
                    ctlL = cx - 192
                elseif json.isArray(v) and type(v[1]) == "number" then
                    local n = #v
                    local cw = 112
                    for j = n, 1, -1 do
                        local bx = cx - (n - j + 1) * cw + 4
                        local function adj(dir, mult)
                            local cur = r.tbl[r.key][j]
                            local st = isColor(v) and 0.02 or stepFor(r.path, cur)
                            local nv = cur + dir * st * (mult or 1)
                            if isColor(v) then nv = math.max(0, math.min(1, nv)) end
                            r.tbl[r.key][j] = math.floor(nv * 1000 + 0.5) / 1000
                            changed()
                        end
                        add({ label = "-", font = f1, x = bx, y = r.y + 7, w = 26, h = 32, onClick = function(sh) adj(-1, sh and 10) end })
                        add({ label = "+", font = f1, x = bx + cw - 30, y = r.y + 7, w = 26, h = 32, onClick = function(sh) adj(1, sh and 10) end })
                        self.wheel[#self.wheel + 1] = { rect = { x = bx, y = r.y, w = cw - 4, h = r.h }, fn = adj }
                    end
                    r.arrayX = cx - n * cw
                    r.editRects = {}
                    for j = 1, n do r.editRects[j] = { j = j, rect = { x = r.arrayX + (j - 1) * cw + 4 + 26, y = r.y + 7, w = cw - 60, h = 32 } } end
                    ctlL = r.arrayX - (isColor(v) and 44 or 0)
                end
                r.labelRect = { x = x0, y = r.y, w = ctlL - x0 - 8, h = r.h }       -- 이름 쪽: 클릭하면 설명 펼침/접음
            end
        end
        -- 아래 버튼
        local by = h - 60
        local labels = {
            { "불러오기", function() self.importOpen = not self.importOpen end },
            { "내보내기", function() CIO.export() end },
            { "저장 폴더 열기", function() CIO.openFolder() end },
            { "기본값으로", function() CIO.reset() end },
            { "닫기", function() self.actions.back() end },
        }
        local x = 20
        for _, l in ipairs(labels) do
            local bw = W.fitWidth(f1, l[1], 22)
            add({ label = l[1], font = f1, x = x, y = by, w = bw, h = 44, onClick = l[2], green = (l[1] == "닫기") })
            x = x + bw + 10
        end
        -- 불러오기 창
        if self.importOpen then
            local files = CIO.list()
            local pw, ph = 460, math.min(h - 200, 120 + (#files + 1) * 40)
            local px, py = (w - pw) / 2, (h - ph) / 2
            self.importRect = { x = px, y = py, w = pw, h = ph }
            local yy = py + 56
            for _, f in ipairs(files) do
                if yy + 36 > py + ph - 50 then break end
                add({ label = f, font = f1, x = px + 20, y = yy, w = pw - 40, h = 34, onClick = function()
                    CIO.importFile(f); self.importOpen = false end })
                yy = yy + 40
            end
            add({ label = "클립보드에서 불러오기", font = f1, x = px + 20, y = py + ph - 46, w = (pw - 50) / 2, h = 34,
                onClick = function() CIO.importClipboard(); self.importOpen = false end })
            add({ label = "닫기", font = f1, x = px + pw / 2 + 5, y = py + ph - 46, w = (pw - 50) / 2, h = 34,
                onClick = function() self.importOpen = false end })
        else
            self.importRect = nil
        end
    end

    -- 게임 위에 따로 뜨는 창: 제목줄을 끌어 옮길 수 있고, 뒤 화면이 비쳐 보임
    local PANEL_W = 860
    local TITLE_H = 56
    local function geom(sw, sh)
        local WW, WH = math.min(sw - 40, PANEL_W), sh - 60
        local win = self.win or {}
        if not win.x then win.x, win.y = sw - WW - 24, 30 end
        win.x = math.max(-WW + 80, math.min(sw - 80, win.x))      -- 화면 밖으로 다 나가지 않게
        win.y = math.max(0, math.min(sh - TITLE_H, win.y))
        self.win = win
        return win.x, win.y, WW, WH
    end

    function self:draw(sw, sh, smx, smy)
        local ox, oy, w, h = geom(sw, sh)
        local mx, my = smx - ox, smy - oy
        G.push(); G.translate(ox, oy)
        -- 그림자 + 창 + 제목줄
        G.setColor(0, 0, 0, 0.35); G.rectangle("fill", 6, 8, w, h, 10, 10)
        G.setColor(0.07, 0.09, 0.12, 0.94); G.rectangle("fill", 0, 0, w, h, 10, 10)
        G.setColor(0.17, 0.21, 0.29, 1); G.rectangle("fill", 0, 0, w, TITLE_H, 10, 10); G.rectangle("fill", 0, TITLE_H - 10, w, 10)
        G.setColor(0.29, 0.34, 0.43, 1); G.setLineWidth(2); G.rectangle("line", 1, 1, w - 2, h - 2, 10, 10)
        self:build(w, h)
        self.geomNow = { x = ox, y = oy, w = w, h = h }
        local f1, f2 = Fonts.get(1), Fonts.get(2)
        G.setColor(P.text)
        Fonts.print(Fonts.get(3), "세부 설정", 20, 20)
        G.setColor(P.textMuted)
        Fonts.print(f1, "이름 클릭 = 설명 · 값 칸 클릭 = 직접 입력 · 오른쪽 클릭 = 기본값 · Shift 10배 · F2", 190, 34)
        W.panel(self.listRect.x - 8, self.listRect.y - 8, self.listRect.w + 16, self.listRect.h + 16)
        local overList = not self.importRect and W.inRect(mx, my, self.listRect)
        local e = self.edit
        local function valueBox(rect, text, editing)
            G.setColor(0.10, 0.06, 0.04, 0.85); G.rectangle("fill", rect.x, rect.y, rect.w, rect.h, 4, 4)
            if editing then
                G.setColor(1, 0.85, 0.35, 1); G.setLineWidth(2); G.rectangle("line", rect.x, rect.y, rect.w, rect.h, 4, 4)
                text = text .. ((math.floor(love.timer.getTime() * 2) % 2 == 0) and "|" or " ")
            end
            G.setColor(P.text); Fonts.printCentered(f1, text, rect.x, rect.y, rect.w, rect.h)
        end
        local fh = f1:getHeight()
        for _, r in ipairs(self.visibleRows) do
            local rc = r.rect
            if r.kind == "group" then
                G.setColor(0, 0, 0, 0.22); G.rectangle("fill", rc.x + 6, rc.y + 3, rc.w - 12, rc.h - 6, 4, 4)
                if overList and W.inRect(mx, my, rc) then G.setColor(1, 1, 1, 0.08); G.rectangle("fill", rc.x + 6, rc.y + 3, rc.w - 12, rc.h - 6, 4, 4) end
                local closed = self.closed[r.key]
                G.setColor(1, 0.86, 0.45, 1)
                Fonts.print(f1, (closed and "+ " or "- ") .. r.name .. "  (" .. r.n .. ")", rc.x + 16, rc.y + (rc.h - fh) / 2)
            elseif r.kind == "item" then
                local v = r.tbl[r.key]
                if overList and W.inRect(mx, my, rc) then G.setColor(1, 1, 1, 0.07); G.rectangle("fill", rc.x + 4, rc.y + 1, rc.w - 8, rc.h - 2, 4, 4) end
                if self.descOpen[r.path] then G.setColor(1, 1, 1, 0.05); G.rectangle("fill", rc.x + 4, rc.y + 1, rc.w - 8, rc.h - 2, 4, 4) end
                G.setColor(P.text)
                local lx = rc.x + 18 + r.indent
                Fonts.print(f1, r.name, lx, rc.y + (rc.h - fh) / 2)
                if r.path:find("Tilt$") and type(v) == "number" then          -- 라디안 값 옆에 도 단위로 보여 줌
                    G.setColor(P.textMuted)
                    Fonts.print(f1, string.format("(약 %d°)", math.floor(math.deg(v) + 0.5)), lx + 10 + f1:getWidth(r.name), rc.y + (rc.h - fh) / 2)
                end
                if r.valueRect then
                    local ed = e and e.path == r.path and not e.j
                    valueBox(r.valueRect, ed and e.buf or fmt(v), ed)
                elseif r.arrayX and json.isArray(v) then
                    if isColor(v) then
                        G.setColor(v[1], v[2], v[3], 1)
                        G.rectangle("fill", r.arrayX - 40, rc.y + 11, 30, 24)
                        G.setColor(1, 1, 1, 0.6); G.rectangle("line", r.arrayX - 40, rc.y + 11, 30, 24)
                    end
                    for j = 1, #v do
                        local ed = e and e.path == r.path and e.j == j
                        valueBox(r.editRects[j].rect, ed and e.buf or fmt(v[j]), ed)
                    end
                elseif r.strRect then
                    local ed = e and e.path == r.path
                    valueBox(r.strRect, ed and e.buf or v, ed)
                end
            elseif r.kind == "desc" then
                G.setColor(0, 0, 0, 0.30); G.rectangle("fill", rc.x + 14 + r.indent, rc.y, rc.w - 28 - r.indent, rc.h - 6, 4, 4)
                for i, ln in ipairs(r.lines) do
                    if i == #r.lines then G.setColor(0.55, 0.58, 0.62, 1) else G.setColor(0.72, 0.74, 0.78, 1) end   -- 설명은 항목보다 어둡게, 경로는 더 어둡게
                    Fonts.print(f1, ln, rc.x + 30 + r.indent, rc.y + 6 + (i - 1) * 22)
                end
            end
        end
        if self.maxScroll > 0 then
            G.setColor(P.textMuted)
            Fonts.printAligned(f1, string.format("휠로 스크롤 (%d / %d)", math.min(#self.entries, self.scroll + #self.visibleRows), #self.entries),
                w - 30, self.listRect.y + self.listRect.h + 12, "right")
        end
        if CIO.message then
            G.setColor(1, 0.95, 0.7, 1)
            Fonts.print(f1, CIO.message, 20, h - 92)
        end
        if self.importRect then
            local r = self.importRect
            G.setColor(0, 0, 0, 0.5); G.rectangle("fill", 0, 0, w, h)
            W.panel(r.x, r.y, r.w, r.h)
            G.setColor(P.text); Fonts.print(f2, "불러올 config 선택", r.x + 20, r.y + 16)
        end
        for _, b in ipairs(self.buttons) do
            local inImport = self.importRect and W.inRect(b.x + 1, b.y + 1, self.importRect)
            if not self.importRect or inImport then W.drawButton(b, mx, my) end
        end
        G.pop()
    end

    function self:mousepressed(x, y, button)
        local gx, gy = geom(G.getWidth(), G.getHeight())
        local sx, sy = x, y
        x, y = x - gx, y - gy
        if button == 2 then                     -- 오른쪽 클릭: 그 항목만 기본값으로
            for _, r in ipairs(self.visibleRows or {}) do
                for _, er in ipairs(r.editRects or {}) do
                    if W.inRect(x, y, er.rect) then
                        local bv = baseValue(r.path)
                        if er.j and type(bv) == "table" then bv = bv[er.j] end
                        if bv ~= nil then
                            self.edit = nil
                            if er.j then r.tbl[r.key][er.j] = bv else r.tbl[r.key] = (type(bv) == "table") and json.decode(json.encode(bv)) or bv end
                            CIO.message = r.path .. " 기본값 " .. fmt(bv) .. " 으로 되돌림"
                            changed()
                        end
                        return
                    end
                end
            end
            return
        end
        if button ~= 1 then return end
        local shift = love.keyboard and love.keyboard.isDown and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift"))
        if not self.importRect then
            for _, r in ipairs(self.visibleRows or {}) do
                for _, er in ipairs(r.editRects or {}) do
                    if W.inRect(x, y, er.rect) then self:beginEdit(r, er.j); return end
                end
            end
        end
        self:commitEdit()
        for i = #self.buttons, 1, -1 do
            local b = self.buttons[i]
            if W.inRect(x, y, b) then
                if self.importRect and not W.inRect(b.x + 1, b.y + 1, self.importRect) then return end
                b.onClick(shift); return
            end
        end
        if not self.importRect then
            for _, r in ipairs(self.visibleRows or {}) do
                if r.kind == "group" and W.inRect(x, y, r.rect) then self.closed[r.key] = not self.closed[r.key]; return end
                if r.kind == "item" and r.labelRect and W.inRect(x, y, r.labelRect) then
                    self.descOpen[r.path] = not self.descOpen[r.path] or nil; return
                end
            end
        end
        if y >= 0 and y <= TITLE_H and x >= 0 and x <= (self.geomNow and self.geomNow.w or PANEL_W) then   -- 제목줄 잡고 끌기
            self.dragWin = { dx = sx - gx, dy = sy - gy }
        end
    end

    function self:mousemoved(x, y)
        if self.dragWin and self.win then
            self.win.x, self.win.y = x - self.dragWin.dx, y - self.dragWin.dy
        end
    end

    function self:mousereleased() self.dragWin = nil end

    function self:wheelmoved(mx, my, wy)
        local gx, gy = geom(G.getWidth(), G.getHeight())
        mx, my = mx - gx, my - gy
        if self.importRect then return end
        for _, wv in ipairs(self.wheel) do
            if W.inRect(mx, my, wv.rect) then wv.fn(wy > 0 and 1 or -1); return end
        end
        self.scroll = self.scroll - wy
    end

    function self:keypressed(key)
        local e = self.edit
        if e then
            if key == "return" or key == "kpenter" or key == "tab" then self:commitEdit()
            elseif key == "escape" then self.edit = nil
            elseif key == "backspace" then
                e.fresh = false
                local off = utf8.offset(e.buf, -1)
                if off then e.buf = e.buf:sub(1, off - 1) end
            end
            return
        end
        if key == "escape" then
            if self.importOpen then self.importOpen = false else self.actions.back() end
        end
    end

    return self
end

return { new = new }
