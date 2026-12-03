-- src/widgets.lua
-- 공용 버튼 그리기 / 충돌 판정 (ui.lua, title.lua, review.lua 에서 같이 씀)

local Fonts = require("src.fonts")

local W = {}

W.palette = {
    panelBg      = { 0.095, 0.110, 0.145, 0.96 },
    panelBorder  = { 0.220, 0.255, 0.330, 1.0 },
    btnBg        = { 0.150, 0.175, 0.230, 1.0 },
    btnHover     = { 0.215, 0.250, 0.325, 1.0 },
    btnDisabled  = { 0.105, 0.120, 0.155, 0.55 },
    btnBorder    = { 0.290, 0.335, 0.425, 1.0 },
    text         = { 0.945, 0.955, 0.980, 1.0 },
    textMuted    = { 0.650, 0.695, 0.785, 1.0 },
    emerald      = { 0.100, 0.720, 0.450, 1.0 },
    emeraldHover = { 0.140, 0.820, 0.520, 1.0 },
    active       = { 0.220, 0.450, 0.850, 1.0 },
}
local P = W.palette

function W.inRect(px, py, r)
    return px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h
end

-- 글자 줄바꿈 (한글은 글자 단위로도 끊음)
function W.wrap(font, text, maxW)
    local lines, cur = {}, ""
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local try = cur .. ch
        if cur ~= "" and font:getWidth(try) > maxW then
            local sp = cur:match("^(.*) [^ ]*$")                 -- 가능하면 띄어쓰기에서 끊음
            if sp and #sp > #cur * 0.5 then lines[#lines + 1] = sp; cur = cur:sub(#sp + 2) .. ch
            else lines[#lines + 1] = cur; cur = ch end
        else cur = try end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    return lines
end

function W.fitWidth(font, label, padX) return font:getWidth(label) + math.max(padX, 26) * 2 end   -- 글자 양옆 여유를 넉넉히

-- 도트 9-slice 버튼/패널 (assets/ui/*.png). 없으면 예전 사각형으로 그림
local function nineOr(name, corner, x, y, w, h, fallbackBg, fallbackBorder, forceSc)
    local Assets = require("src.assets")
    local Pixel = require("src.pixel")
    local img = Assets.img("ui/" .. name .. ".png")
    if img then
        love.graphics.setColor(1, 1, 1, 1)
        -- 가운데: 나뭇결 타일 (ui/<이름>_fill.png). 테두리 그림의 가운데는 투명
        -- 테두리 도트 배율: 상자가 작으면 줄임 (버튼 높이 44 → 3배, 32 → 2배). 테두리가 글자를 누르지 않게
        local sc = forceSc or math.max(1, math.min(Pixel.PX, math.floor(math.min(w, h) / (corner >= 6 and 30 or 15))))
        local inset = (corner >= 6 and 3 or 2) * sc
        local iw, ih = math.ceil((w - inset * 2) / sc), math.ceil((h - inset * 2) / sc)
        if iw > 0 and ih > 0 then
            local fim = Assets.img("ui/" .. name .. "_fill.png")
            if fim then Pixel.tile(fim, math.floor(x + inset), math.floor(y + inset), iw, ih, 0, 0, sc) end
        end
        Pixel.nine(img, x, y, w, h, corner, sc)
        return true
    end
    love.graphics.setColor(fallbackBg)
    love.graphics.rectangle("fill", x, y, w, h, 8, 8)
    if fallbackBorder then
        love.graphics.setColor(fallbackBorder); love.graphics.setLineWidth(1.4)
        love.graphics.rectangle("line", x, y, w, h, 8, 8)
    end
    return false
end

-- 패널 (메뉴, 말풍선, 하단 바, 승리 패널). kind = "panel" | "panel_paper"
-- 패널 테두리(금테) 안쪽 여백 (화면 px): 글자를 이만큼 안쪽에서 시작해야 테두리에 안 겹침
function W.panelInset(w, h, kind)
    if kind == "panel_paper" then return 14 end
    local Pixel = require("src.pixel")
    local sc = math.max(1, math.min(Pixel.PX, math.floor(math.min(w, h) / 30)))
    return 4 * sc + 10
end

-- sc: 테두리 도트 배율을 고정 (말풍선처럼 작은 상자가 찌그러지지 않게)
function W.panel(x, y, w, h, kind, sc)
    nineOr(kind or "panel", 6, x, y, w, h, P.panelBg, P.panelBorder, sc)
end

-- btn = { x,y,w,h,label,font,disabled,active,bgColor,hoverColor,icon,green }
function W.drawButton(btn, mx, my)
    if btn.custom then return end       -- 따로 그리는 버튼 (창고전 도구 등: 누르는 자리만 만들어 두고 그림은 그쪽에서)
    local hover = (not btn.disabled) and W.inRect(mx, my, btn)
    local down = hover and love.mouse and love.mouse.isDown and love.mouse.isDown(1)
    local name
    if btn.disabled then name = "button_disabled"
    elseif btn.active then name = "button_active"
    elseif btn.bgColor == P.emerald or btn.green then name = hover and "button_green_hover" or "button_green"
    elseif down then name = "button_down"
    elseif hover then name = "button_hover"
    else name = "button" end
    local bg = btn.disabled and P.btnDisabled or (btn.active and P.active)
        or (hover and (btn.hoverColor or P.btnHover) or (btn.bgColor or P.btnBg))
    nineOr(name, 4, btn.x, btn.y, btn.w, btn.h, bg, P.btnBorder)

    local Pixel = require("src.pixel")
    local push = (down and name == "button_down") and Pixel.PX or 0
    love.graphics.setColor(btn.disabled and { 0.50, 0.54, 0.62, 0.65 } or P.text)
    if btn.icon == "closeX" then          -- 빨간 X (되짚기 끄기)
        local cx, cy, r = btn.x + btn.w * 0.5, btn.y + btn.h * 0.5 + push, math.floor(math.min(btn.w, btn.h) * 0.22)
        love.graphics.setLineWidth(4); love.graphics.setColor(0.86, 0.22, 0.20, btn.disabled and 0.5 or 1)
        love.graphics.line(cx - r, cy - r, cx + r, cy + r); love.graphics.line(cx - r, cy + r, cx + r, cy - r)
        love.graphics.setLineWidth(1)
        return
    end
    if btn.icon == "chat" then            -- 말풍선 모양 (대화 기록)
        local cx, cy = btn.x + btn.w * 0.5, btn.y + btn.h * 0.5 - 2 + push
        local bw, bh = math.floor(btn.w * 0.30), math.floor(btn.h * 0.20)
        love.graphics.setLineWidth(3)
        love.graphics.rectangle("line", math.floor(cx - bw), math.floor(cy - bh), bw * 2, bh * 2, 4, 4)
        love.graphics.polygon("fill", cx - bw * 0.5, cy + bh, cx - bw * 0.1, cy + bh, cx - bw * 0.5, cy + bh + 5)
        for i = -1, 1 do love.graphics.circle("fill", cx + i * 5, cy, 1.5) end
        love.graphics.setLineWidth(1)
        return
    end
    if btn.icon == "hamburger" or btn.icon == "question" then
        local Assets = require("src.assets")
        local im = Assets.img(btn.icon == "question" and "warehouse/question.png" or "ui/hamburger.png")
        if im then
            local sc = math.max(1, math.floor(math.min(btn.w, btn.h) * 0.55 / im:getWidth()))
            love.graphics.draw(im, math.floor(btn.x + (btn.w - im:getWidth() * sc) / 2),
                math.floor(btn.y + (btn.h - im:getHeight() * sc) / 2) + push, 0, sc, sc)
            return
        end
        local bw, bh, gap = 22, 3, 7
        local x0 = btn.x + (btn.w - bw) * 0.5
        local y0 = btn.y + btn.h * 0.5 - bh * 1.5 - gap
        for i = 0, 2 do
            love.graphics.rectangle("fill", math.floor(x0), math.floor(y0 + i * (bh + gap)), bw, bh)
        end
    else
        Fonts.printCentered(btn.font, btn.label, btn.x, btn.y + push, btn.w, btn.h)
        if btn.triangle then           -- 오른쪽 삼각형 (누르면 목록). 열려 있으면 위쪽을 가리킴
            local cx, cy = btn.x + btn.w - 24, btn.y + btn.h * 0.5 + push
            local s = 6
            if btn.open then love.graphics.polygon("fill", cx - s, cy + s * 0.5, cx + s, cy + s * 0.5, cx, cy - s * 0.6)
            else love.graphics.polygon("fill", cx - s, cy - s * 0.5, cx + s, cy - s * 0.5, cx, cy + s * 0.6) end
        end
    end
end

return W
