-- src/pixel.lua
-- ============================================================================
-- 도트 렌더링 도우미
--  * 게임 화면을 (창 크기 / PX) 크기의 작은 캔버스에 도트 단위로 그린 뒤 PX 배 확대
--    → 모든 그림의 도트 크기가 일정 (회전하는 말도 도트로 깨져 보임)
--  * PX 는 창 크기와 Config.board.discR 로 자동 결정 (Config.pixel.scale 로 고정 가능)
--  * Pixel.nine : 9-slice (버튼/패널) 를 화면 좌표에 PX 배로 그림
-- ============================================================================

local Config = require("src.config")

local Pixel = { PX = 4, w = 300, h = 200 }
local canvas
local tileQuad

function Pixel.update(w, h)
    local s = Config.pixel.scale
    if s == "auto" or type(s) ~= "number" then
        local B = Config.board
        local playH = h - B.topMargin - B.bottomMargin
        s = math.floor(math.min(playH / (B.discR * B.radiusDivisor), w / (B.discR * (h > w * 1.15 and 4.9 or 6.2))))
    end
    Pixel.PX = math.max(Config.pixel.minScale or 1, s)
    Pixel.w = math.ceil(w / Pixel.PX)
    Pixel.h = math.ceil(h / Pixel.PX)
end

-- 한 화면 안에서만 배율을 강제로 정할 때 (돌아보기의 작은 보드 등). 다음 Pixel.update 때 원래대로
function Pixel.setScale(s, w, h)
    Pixel.PX = math.max(1, s)
    Pixel.w, Pixel.h = math.ceil(w / Pixel.PX), math.ceil(h / Pixel.PX)
end

-- 화단·타이틀 화면용 배율 (300x200 도트 기준)
function Pixel.uiScale(w, h)
    local s = Config.pixel.uiScale
    if s == "auto" or type(s) ~= "number" then
        if h > w * 1.15 then s = math.floor(math.min(w / 150, h / 280))      -- 세로 화면: 폭 150도트 기준
        else s = math.floor(math.min(w / 300, h / 200)) end
    end
    return math.max(1, s)
end

-- 화면 레이아웃(L: cx, cy, R 화면 px) → 도트 레이아웃
function Pixel.art(L)
    local P = Pixel.PX
    -- 중심을 도트 한가운데(+0.5)에 둬서 보드 이미지와 도트가 정확히 맞물리게
    return { cx = math.floor(L.cx / P) + 0.5, cy = math.floor(L.cy / P) + 0.5, R = L.R / P,
             w = Pixel.w, h = Pixel.h }
end

function Pixel.toArt(x, y) return x / Pixel.PX, y / Pixel.PX end

-- 이후 그리기는 도트 캔버스로
function Pixel.begin(r, g, b, a)
    if not canvas or canvas:getWidth() ~= Pixel.w or canvas:getHeight() ~= Pixel.h then
        canvas = love.graphics.newCanvas(Pixel.w, Pixel.h, { dpiscale = 1 })
        canvas:setFilter("nearest", "nearest")
    end
    love.graphics.push("all")
    love.graphics.setCanvas({ canvas, stencil = true })
    love.graphics.origin()
    love.graphics.clear(r or 0, g or 0, b or 0, a or 0)
    love.graphics.setLineStyle("rough")
    love.graphics.setLineWidth(1)
end

-- 캔버스를 화면에 PX 배로 출력
function Pixel.finish()
    love.graphics.setCanvas()
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(canvas, 0, 0, 0, Pixel.PX, Pixel.PX)
end

-- 이미지 타일 채우기 (도트 좌표)
-- 그림을 (x,y) 에서 w×h (그림 도트 단위) 칸에 반복해서 깖. ox,oy = 시작 오프셋, sc = 확대 배율.
-- 웹(WebGL1)은 가로세로가 2의 거듭제곱이 아닌 그림의 repeat 가 안 돼서(첫 타일만 나오고 가장자리가 늘어남)
-- setWrap 에 기대지 않고 타일을 하나씩 직접 그림.
function Pixel.tile(img, x, y, w, h, ox, oy, sc)
    if not img or w <= 0 or h <= 0 then return end
    sc = sc or 1
    local iw, ih = img:getWidth(), img:getHeight()
    ox, oy = (ox or 0) % iw, (oy or 0) % ih
    tileQuad = tileQuad or love.graphics.newQuad(0, 0, 1, 1, 1, 1)
    local G = love.graphics
    local ty = -oy
    while ty < h do
        local sy0, sy1 = math.max(ty, 0), math.min(ty + ih, h)
        local tx = -ox
        while tx < w do
            local sx0, sx1 = math.max(tx, 0), math.min(tx + iw, w)
            tileQuad:setViewport(sx0 - tx, sy0 - ty, sx1 - sx0, sy1 - sy0, iw, ih)
            G.draw(img, tileQuad, x + sx0 * sc, y + sy0 * sc, 0, sc, sc)
            tx = tx + iw
        end
        ty = ty + ih
    end
end

-- 9-slice: img 를 모서리 corner(도트) 기준으로 나눠 (x,y,w,h) 에 scale 배로 그림
local nineCache = setmetatable({}, { __mode = "k" })
function Pixel.nine(img, x, y, w, h, corner, scale)
    if not img then return end
    scale = scale or Pixel.PX
    local iw, ih = img:getWidth(), img:getHeight()
    local c = corner
    local q = nineCache[img]
    if not q then
        local mw, mh = iw - 2 * c, ih - 2 * c
        local function Q(qx, qy, qw, qh) return love.graphics.newQuad(qx, qy, qw, qh, iw, ih) end
        q = {
            Q(0, 0, c, c), Q(c, 0, mw, c), Q(iw - c, 0, c, c),
            Q(0, c, c, mh), Q(c, c, mw, mh), Q(iw - c, c, c, mh),
            Q(0, ih - c, c, c), Q(c, ih - c, mw, c), Q(iw - c, ih - c, c, c),
        }
        q.mw, q.mh = mw, mh
        nineCache[img] = q
    end
    local cs = c * scale
    -- 정수 좌표로 (도트 경계 흐림 방지)
    x, y, w, h = math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5)
    local midW, midH = math.max(0, w - 2 * cs), math.max(0, h - 2 * cs)
    local sx, sy = midW / q.mw, midH / q.mh
    local G = love.graphics
    G.draw(img, q[1], x, y, 0, scale, scale)
    G.draw(img, q[2], x + cs, y, 0, sx, scale)
    G.draw(img, q[3], x + w - cs, y, 0, scale, scale)
    G.draw(img, q[4], x, y + cs, 0, scale, sy)
    G.draw(img, q[5], x + cs, y + cs, 0, sx, sy)
    G.draw(img, q[6], x + w - cs, y + cs, 0, scale, sy)
    G.draw(img, q[7], x, y + h - cs, 0, scale, scale)
    G.draw(img, q[8], x + cs, y + h - cs, 0, sx, scale)
    G.draw(img, q[9], x + w - cs, y + h - cs, 0, scale, scale)
end

return Pixel
