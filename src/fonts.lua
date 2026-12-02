-- src/fonts.lua
-- ============================================================================
-- Galmuri11 도트 폰트 로더 + 선명한 텍스트 출력 도우미
--  * Galmuri11은 12px 기준 폰트: 12 × 정수배 크기에서만 또렷함 → Fonts.get(배수)
--  * hinting "mono" + nearest 필터 + 좌표를 물리 픽셀에 맞춰 반올림 → 흐림 방지
--  * printCentered : 도트 폰트의 실제 글자 높이(11px) 기준으로 상자 정중앙에 배치
-- ============================================================================

local Config = require("src.config")

local Fonts = {}
local cache = {}

local GLYPH_CENTER_EM = 5.5 / 12   -- 베이스라인 위로 글자 시각 중심(em 비율)

local function dpi() return love.graphics.getDPIScale() end

function Fonts.get(mult)
    mult = mult or 1
    if cache[mult] then return cache[mult] end
    local size = math.max(1, math.floor(Config.font.base * mult / dpi() + 0.5))
    local ok, f = pcall(love.graphics.newFont, Config.font.path, size, "mono")
    if not ok or not f then f = love.graphics.newFont(size) end
    f:setFilter("nearest", "nearest")
    cache[mult] = f
    return f
end

-- 화면을 정수가 아닌 배율로 줄여 그릴 때(폰 가로 화면): 글자가 뭉개지지 않게 잠깐 부드러운 필터로
function Fonts.smooth(on)
    local m = on and "linear" or "nearest"
    for _, f in pairs(cache) do f:setFilter(m, m) end
end

-- 도트 캔버스 안에서 쓰는 폰트 (DPI 무관, 12 × mult 도트)
local artCache = {}
function Fonts.getArt(mult)
    mult = mult or 1
    if artCache[mult] then return artCache[mult] end
    local size = math.max(1, math.floor(Config.font.base * mult + 0.5))
    local ok, f = pcall(love.graphics.newFont, Config.font.path, size, "mono")
    if not ok or not f then f = love.graphics.newFont(size) end
    f:setFilter("nearest", "nearest")
    artCache[mult] = f
    return f
end

local function snap(v)
    local d = dpi()
    return math.floor(v * d + 0.5) / d
end

-- 좌상단 기준 출력
function Fonts.print(font, text, x, y)
    love.graphics.setFont(font)
    love.graphics.print(text, snap(x), snap(y))
end

-- 정렬 출력: align = "left" | "center" | "right" (x 기준, y는 글자 상자 위쪽)
function Fonts.printAligned(font, text, x, y, align)
    local tw = font:getWidth(text)
    if align == "right" then x = x - tw
    elseif align == "center" then x = x - tw * 0.5 end
    Fonts.print(font, text, x, y)
end

-- 사각형(x,y,w,h) 정중앙에 출력
function Fonts.printCentered(font, text, x, y, w, h)
    local asc = font:getAscent()
    local tw = font:getWidth(text)
    local px = x + (w - tw) * 0.5 + asc / 12 * 0.5
    local py = y + h * 0.5 - asc * (1 - GLYPH_CENTER_EM)
    Fonts.print(font, text, px, py)
end

-- 외곽선 글자 (큰 제목용). fill/outline = {r,g,b[,a]}
function Fonts.printOutlined(font, text, x, y, align, fill, outline, off)
    off = off or math.max(2, math.floor(font:getAscent() / 24 + 0.5))
    love.graphics.setColor(outline[1], outline[2], outline[3], outline[4] or 1)
    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                Fonts.printAligned(font, text, x + dx * off, y + dy * off, align)
            end
        end
    end
    love.graphics.setColor(fill[1], fill[2], fill[3], fill[4] or 1)
    Fonts.printAligned(font, text, x, y, align)
end

return Fonts
