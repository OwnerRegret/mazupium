-- src/flowers.lua
-- ============================================================================
-- 꽃 종류 정의 — 플레이어 스킨 색상
-- LAYOUT: 꽃 색상/이름 수정 → 이 파일의 Flowers.list 테이블
--         key = assets/flowers/<key>/ 폴더 (bloom.png, grow_0~2.png, icon.png, petal_0~2.png)
-- ============================================================================

local Flowers = {}

-- hex → {r,g,b} (0~1)
local function hex(h)
    local r = tonumber(h:sub(2,3), 16) / 255
    local g = tonumber(h:sub(4,5), 16) / 255
    local b = tonumber(h:sub(6,7), 16) / 255
    return {r, g, b}
end

Flowers.list = {
    { id=1,  key="01_salgu", name="살구꽃", color=hex("#FFC49B") },
    { id=2,  key="02_gaenari", name="개나리", color=hex("#FFD400") },
    { id=3,  key="03_halmi", name="할미꽃", color=hex("#7A2848") },
    { id=4,  key="04_cheoljjuk", name="철쭉",   color=hex("#f14451") },
    { id=5,  key="05_neungso", name="능소화", color=hex("#FF6F20") },
    { id=6,  key="06_geumnang", name="금낭화", color=hex("#FF9AA2") },
    { id=7,  key="07_mulmang", name="물망초", color=hex("#4FC3F7") },
    { id=8,  key="08_dalgaebi", name="달개비", color=hex("#5f9df0") },
    { id=9,  key="09_yongdam", name="용담",   color=hex("#6f70e9") },
    { id=10, key="10_baekmok", name="백목련", color=hex("#F2EFE9"), border=true },
    { id=11, key="11_heukjang", name="흑장미", color=hex("#2B262D"), dark=true  },
    { id=12, key="12_clover", name="토끼풀", color=hex("#6CC24A") },
}

-- 꽃 색상 밝기 판단
function Flowers.isDark(flower)
    local c = flower.color
    return (c[1]*0.299 + c[2]*0.587 + c[3]*0.114) < 0.35
end

-- 테두리 색상 (보드 선과 구분)
function Flowers.borderColor(flower)
    if flower.border then   -- 백목련: 연한 배경과 겹치므로 진한 테두리
        return {0.55, 0.52, 0.48}
    elseif Flowers.isDark(flower) then
        local c = flower.color
        return {c[1]+0.35, c[2]+0.35, c[3]+0.35}
    else
        local c = flower.color
        return {c[1]*0.55, c[2]*0.55, c[3]*0.55}
    end
end

-- 하이라이트 색상 (외곽선 강조)
function Flowers.lightColor(flower)
    local c = flower.color
    return {
        math.min(1, c[1]+0.28),
        math.min(1, c[2]+0.28),
        math.min(1, c[3]+0.28),
    }
end

-- 꽃 이름/색을 id 로 찾기 (기록 불러오기용)
function Flowers.byId(id) return Flowers.list[id] end

-- 꽃잎 수 (아이콘 모양 구분용)
Flowers.petals = { [1]=5, [2]=4, [3]=6, [4]=5, [5]=5, [6]=4, [7]=5, [8]=3, [9]=5, [10]=6, [11]=8, [12]=4 }

-- 꽃 아이콘 (시작 화면/꽃 피우기 연출용). r = 꽃 전체 반지름
function Flowers.drawIconVector(flower, cx, cy, r, alpha)
    alpha = alpha or 1
    local n    = Flowers.petals[flower.id] or 5
    local pr   = r * 0.42
    local dist = r * 0.58
    local c    = flower.color
    local b    = Flowers.borderColor(flower)
    love.graphics.setLineWidth(math.max(1.5, r * 0.06))
    for i = 0, n - 1 do
        local a  = -math.pi / 2 + i * 2 * math.pi / n
        local px = cx + math.cos(a) * dist
        local py = cy + math.sin(a) * dist
        love.graphics.setColor(c[1], c[2], c[3], alpha)
        love.graphics.circle("fill", px, py, pr, 28)
        love.graphics.setColor(b[1], b[2], b[3], alpha)
        love.graphics.circle("line", px, py, pr, 28)
    end
    love.graphics.setColor(c[1], c[2], c[3], alpha)
    love.graphics.circle("fill", cx, cy, r * 0.40, 28)
    local dark = Flowers.isDark(flower)
    love.graphics.setColor(dark and 0.90 or 1.0, dark and 0.78 or 0.86, dark and 0.40 or 0.30, alpha)
    love.graphics.circle("fill", cx, cy, r * 0.20, 20)
    love.graphics.setColor(b[1], b[2], b[3], alpha)
    love.graphics.circle("line", cx, cy, r * 0.20, 20)
end

-- 도트 꽃 그림을 (cx, cy) 중심에 정수 배율 scale 로 그림. name = "bloom" | "grow_0" | "icon" ...
function Flowers.draw(flower, name, cx, cy, scale, alpha, rot)
    local Assets = require("src.assets")
    local im = Assets.flower(flower, name or "bloom")
    scale = scale or 1
    if not im then
        Flowers.drawIconVector(flower, cx, cy, 16 * scale, alpha)
        return
    end
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(im, math.floor(cx + 0.5), math.floor(cy + 0.5), rot or 0, scale, scale,
        im:getWidth() / 2, im:getHeight() / 2)
end

-- small.png 의 가장 바깥 테두리 색 (가장자리 도트 중 가장 많은 색). 움직이는 꽃 밑에 깔아 테두리를 만듦
local edgeCache = {}
function Flowers.edgeColor(flower)
    local c = edgeCache[flower.key]
    if c then return c end
    c = Flowers.borderColor(flower)
    local Assets = require("src.assets")
    local d = Assets.data("flowers/" .. flower.key .. "/small.png")
    if d then
        local w, h = d:getDimensions()
        local cnt, best, bn = {}, nil, 0
        local function a(x, y) return (x < 0 or y < 0 or x >= w or y >= h) and 0 or select(4, d:getPixel(x, y)) end
        for y = 0, h - 1 do
            for x = 0, w - 1 do
                local r, g, b, al = d:getPixel(x, y)
                if al > 0.5 and (a(x + 1, y) < 0.5 or a(x - 1, y) < 0.5 or a(x, y + 1) < 0.5 or a(x, y - 1) < 0.5) then
                    local k = r .. "," .. g .. "," .. b
                    local e = cnt[k] or { n = 0, c = { r, g, b } }
                    e.n = e.n + 1; cnt[k] = e
                    if e.n > bn then best, bn = e.c, e.n end
                end
            end
        end
        if best then c = best end
    end
    edgeCache[flower.key] = c
    return c
end

-- 예전 코드 호환: 반지름 r(화면 px) 크기로 그림
function Flowers.drawIcon(flower, cx, cy, r, alpha)
    local s = math.max(1, math.floor(r * 2 / 32 + 0.5))
    Flowers.draw(flower, "bloom", cx, cy, s, alpha)
end


-- ============================================================================
-- 움직이는 꽃 프레임 (꽃 선택 화면)
--   도트 그림을 매 프레임 계산으로 회전하면 프레임마다 다른 도트가 찍혀 지글거림 → 기운 모양을 '미리 한 번' 만들어 두고
--   프레임으로 갈아 끼움. (RotSprite 방식: Scale2x 두 번으로 4배 → 회전 → 4x4 칸마다 가장 많은 색으로 되돌림)
--   * 각도는 4도 단위로만 (5~7장), 같은 각도면 항상 똑같은 도트
--   * 회전 후 가장 바깥 한 겹은 원래 꽃의 테두리 색으로 다시 칠해, 속 색이 밖에 닿지 않게 함
--   * mode = "hover" : 바깥에 흰 테두리 한 겹을 그림에 포함 (따로 덧그리지 않음)
-- ============================================================================
local FRAME_W, ANGLE_STEP = 38, 4
local upCache, frameCache = {}, {}

local function code(r, g, b) return math.floor(r * 255 + 0.5) * 65536 + math.floor(g * 255 + 0.5) * 256 + math.floor(b * 255 + 0.5) + 1 end
local function decode(c) c = c - 1; return math.floor(c / 65536) / 255, math.floor(c / 256) % 256 / 255, c % 256 / 255 end

local function scale2x(p, w, h)
    local o = {}
    for y = 0, h * 2 - 1 do o[y] = {} end
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local P = p[y][x]
            local A = (y > 0) and p[y - 1][x] or 0
            local D = (y < h - 1) and p[y + 1][x] or 0
            local C = (x > 0) and p[y][x - 1] or 0
            local B = (x < w - 1) and p[y][x + 1] or 0
            local e0, e1, e2, e3 = P, P, P, P
            if C == A and C ~= D and A ~= B then e0 = A end
            if A == B and A ~= C and B ~= D then e1 = B end
            if D == C and D ~= B and C ~= A then e2 = C end
            if B == D and B ~= A and D ~= C then e3 = D end
            o[y * 2][x * 2], o[y * 2][x * 2 + 1], o[y * 2 + 1][x * 2], o[y * 2 + 1][x * 2 + 1] = e0, e1, e2, e3
        end
    end
    return o, w * 2, h * 2
end

local function upscaled(flower)
    local u = upCache[flower.key]
    if u then return u end
    local Assets = require("src.assets")
    local d = Assets.data("flowers/" .. flower.key .. "/small.png")
    if not d then upCache[flower.key] = false; return false end
    local w, h = d:getDimensions()
    local p = {}
    for y = 0, h - 1 do
        p[y] = {}
        for x = 0, w - 1 do
            local r, g, b, a = d:getPixel(x, y)
            p[y][x] = (a > 0.5) and code(r, g, b) or 0
        end
    end
    local p2, w2, h2 = scale2x(p, w, h)
    local p4, w4, h4 = scale2x(p2, w2, h2)
    u = { p = p4, w = w4, h = h4, ow = w, oh = h }
    upCache[flower.key] = u
    return u
end

local function buildFrame(flower, bucket, mode)
    local u = upscaled(flower)
    if not u then return nil end
    local ang = math.rad(bucket * ANGLE_STEP)
    local ca, sa = math.cos(ang), math.sin(ang)
    local W = FRAME_W
    local N = W * 4
    local cx, cy = N / 2, N / 2
    local scx, scy = u.w / 2, u.h / 2
    -- 4배 격자에서 역회전으로 가져오기
    local big = {}
    for y = 0, N - 1 do
        local row = {}
        for x = 0, N - 1 do
            local dx, dy = x + 0.5 - cx, y + 0.5 - cy
            local sx = math.floor(dx * ca + dy * sa + scx)
            local sy = math.floor(-dx * sa + dy * ca + scy)
            row[x] = (sx >= 0 and sy >= 0 and sx < u.w and sy < u.h) and u.p[sy][sx] or 0
        end
        big[y] = row
    end
    -- 4x4 → 1칸: 투명이 절반 넘으면 투명, 아니면 가장 많은 색
    local px = {}
    for y = 0, W - 1 do
        px[y] = {}
        for x = 0, W - 1 do
            local cnt, tr, best, bn = {}, 0, 0, 0
            for j = 0, 3 do
                for i = 0, 3 do
                    local c = big[y * 4 + j][x * 4 + i]
                    if c == 0 then tr = tr + 1 else
                        local n = (cnt[c] or 0) + 1; cnt[c] = n
                        if n > bn then best, bn = c, n end
                    end
                end
            end
            px[y][x] = (tr > 8) and 0 or best
        end
    end
    local function at(x, y) return (x >= 0 and y >= 0 and x < W and y < W) and px[y][x] or 0 end
    -- 가장 바깥 한 겹 = 원래 꽃의 테두리 색
    local ec = Flowers.edgeColor(flower)
    local ecode = code(ec[1], ec[2], ec[3])
    local edge = {}
    for y = 0, W - 1 do
        for x = 0, W - 1 do
            if px[y][x] ~= 0 and (at(x + 1, y) == 0 or at(x - 1, y) == 0 or at(x, y + 1) == 0 or at(x, y - 1) == 0) then
                edge[#edge + 1] = { x, y }
            end
        end
    end
    for _, e in ipairs(edge) do px[e[2]][e[1]] = ecode end
    -- 호버: 바깥에 흰 테두리 한 겹
    if mode == "hover" then
        local ring = {}
        for y = 0, W - 1 do
            for x = 0, W - 1 do
                if px[y][x] == 0 and (at(x + 1, y) ~= 0 or at(x - 1, y) ~= 0 or at(x, y + 1) ~= 0 or at(x, y - 1) ~= 0) then
                    ring[#ring + 1] = { x, y }
                end
            end
        end
        local white = code(1, 1, 1)
        for _, e in ipairs(ring) do px[e[2]][e[1]] = white end
    end
    local id = love.image.newImageData(W, W)
    for y = 0, W - 1 do
        for x = 0, W - 1 do
            local c = px[y][x]
            if c ~= 0 then local r, g, b = decode(c); id:setPixel(x, y, r, g, b, 1) else id:setPixel(x, y, 0, 0, 0, 0) end
        end
    end
    local im = love.graphics.newImage(id)
    im:setFilter("nearest", "nearest")
    return im
end

-- angleDeg 는 4도 단위로 맞춰짐. 같은 (꽃, 각도, 모드)는 한 번만 만들고 계속 재사용
function Flowers.frame(flower, angleDeg, mode)
    local bucket = math.floor(angleDeg / ANGLE_STEP + 0.5)
    local k = flower.key .. ":" .. bucket .. ":" .. (mode or "")
    local im = frameCache[k]
    if im == nil then
        im = buildFrame(flower, bucket, mode) or false
        frameCache[k] = im
    end
    return im or nil, bucket * ANGLE_STEP
end

-- (cx, cy) = 꽃 중심(도트). 정수로 맞춰 그림
function Flowers.drawFrame(flower, angleDeg, cx, cy, mode, alpha)
    local im = Flowers.frame(flower, angleDeg, mode)
    if not im then Flowers.draw(flower, "small", cx, cy, 1, alpha); return end
    love.graphics.setColor(1, 1, 1, alpha or 1)
    love.graphics.draw(im, math.floor(cx + 0.5), math.floor(cy + 0.5), 0, 1, 1, im:getWidth() / 2, im:getHeight() / 2)
end

function Flowers.prewarm(angles)
    for _, f in ipairs(Flowers.list) do
        for _, a in ipairs(angles) do Flowers.frame(f, a); Flowers.frame(f, a, "hover") end
    end
end

return Flowers
