-- src/choicebox.lua
-- 화면 가운데에 겹쳐 뜨는 선택 창 (제목 + 설명 + 세로 버튼들). 떠 있는 동안 뒤 화면 입력은 막힘.
--   Choice.open{ title = "...", text = "...", buttons = { { label = "...", green = true, onClick = fn }, ... } }
--   Esc = 마지막 버튼(취소 자리), Enter = 첫 버튼. 버튼을 누르면 창이 닫히고 onClick 이 불림.
local Fonts = require("src.fonts")
local W     = require("src.widgets")
local P     = W.palette

local Choice = { active = nil }

function Choice.open(spec) Choice.active = spec end
function Choice.close() Choice.active = nil end
function Choice.isOpen() return Choice.active ~= nil end

local function layout(w, h)
    local a = Choice.active
    local f1 = Fonts.get(1)
    local pw = math.min(560, w - 40)
    local pad = 30
    local lines = W.wrap(f1, a.text or "", pw - 2 * pad)
    local titleH = 40
    local ph = pad + titleH + #lines * 24 + 16 + #a.buttons * 54 + pad - 10
    local px, py = math.floor((w - pw) / 2), math.floor((h - ph) / 2)
    local btns, by = {}, py + pad + titleH + #lines * 24 + 16
    for i, b in ipairs(a.buttons) do
        btns[i] = { label = b.label, font = Fonts.get(2), green = b.green, menu = true,
                    x = px + pad, y = by + (i - 1) * 54, w = pw - 2 * pad, h = 44, src = b }
    end
    return { x = px, y = py, w = pw, h = ph, pad = pad, lines = lines, btns = btns, f1 = f1 }
end

function Choice.draw(w, h, mx, my)
    if not Choice.active then return end
    local G = love.graphics
    G.setColor(0, 0, 0, 0.55); G.rectangle("fill", 0, 0, w, h)
    local L = layout(w, h)
    G.setColor(1, 1, 1, 1)
    W.panel(L.x, L.y, L.w, L.h)
    G.setColor(P.text)
    Fonts.print(Fonts.get(2), Choice.active.title or "", L.x + L.pad, L.y + L.pad - 4)
    G.setColor(P.textMuted)
    for i, ln in ipairs(L.lines) do Fonts.print(L.f1, ln, L.x + L.pad, L.y + L.pad + 40 + (i - 1) * 24) end
    for _, b in ipairs(L.btns) do W.drawButton(b, mx, my) end
end

-- 클릭: 창이 떠 있으면 true (뒤 화면으로 안 넘어감)
function Choice.mousepressed(x, y, button)
    if not Choice.active then return false end
    if button ~= 1 then return true end
    local w, h = love.graphics.getDimensions()
    for _, b in ipairs(layout(w, h).btns) do
        if W.inRect(x, y, b) then
            local cb = b.src.onClick
            Choice.close()
            if cb then cb() end
            return true
        end
    end
    return true
end

function Choice.keypressed(key)
    if not Choice.active then return false end
    local bs = Choice.active.buttons
    local pick
    if key == "escape" then pick = bs[#bs] elseif key == "return" or key == "kpenter" then pick = bs[1] end
    if pick then
        Choice.close()
        if pick.onClick then pick.onClick() end
    end
    return true
end

return Choice
