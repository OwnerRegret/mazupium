-- src/scene.lua
-- 배경 장면 (도트): 하늘 → 큰 뭉게구름 → 먼 숲 → 들판 → 앞쪽 꽃밭 → 떠다니는 꽃가루
-- 그림: assets/scene/*.png,  설정: Config.scene (horizon = 지평선 높이 비율)

local Config = require("src.config")
local Assets = require("src.assets")
local Pixel  = require("src.pixel")

local Scene = {}
local G = love.graphics

function Scene.draw(aw, ah, t)
    local C = Config.scene
    local portrait = ah > aw * 1.15               -- 세로 화면: 하늘을 위로 줄이고 들판을 길게
    local hz = math.floor(ah * (portrait and 0.30 or C.horizon))
    G.setColor(1, 1, 1, 1)
    local sky = Assets.img("scene/sky.png")
    if sky then
        local sw, sy = sky:getWidth(), (hz + 4) / sky:getHeight()
        for sx = 0, aw - 1, sw do G.draw(sky, sx, 0, 0, 1, sy) end      -- 옆으로 직접 이어 붙임 (웹 호환)
    else
        G.clear(0.35, 0.52, 0.88, 1)
    end
    local sp = C.cloudSpeed
    local big = Assets.img("scene/cloud_big.png")
    if big then G.draw(big, math.floor((aw * 0.60 + t * sp) % (aw + big:getWidth()) - big:getWidth()), math.max(0, hz - big:getHeight() + 6)) end
    for k = 0, (portrait and 4 or 1) do
        local c = Assets.img("scene/cloud_" .. (k % 2) .. ".png")
        if c then
            local x = (aw * (0.08 + k * 0.38) + t * sp * (1.6 + k * 0.5)) % (aw + c:getWidth() + 10) - c:getWidth()
            local fy = portrait and (0.10 + (k * 0.19) % 0.62) or (0.18 + k * 0.22)
            G.draw(c, math.floor(x), math.floor(hz * fy))
        end
    end
    local meadow = Assets.img("scene/meadow.png")
    if meadow then Pixel.tile(meadow, 0, hz, aw, ah - hz) end
    local trees = Assets.img("scene/treeline.png")
    if trees then Pixel.tile(trees, 0, hz - trees:getHeight() + 2, aw, trees:getHeight(), math.floor(t * 0.5) % trees:getWidth(), 0) end
    local fr = (math.floor(t * 1.2) % 2 == 0) and "a" or "b"
    local fb = Assets.img("scene/flowerbed_" .. fr .. ".png")
    if fb then Pixel.tile(fb, 0, ah - fb:getHeight(), aw, fb:getHeight()) end
    local pol = Assets.img("scene/pollen.png")
    if pol then
        for i = 1, C.pollen do
            local ph = i * 2.39
            local x = (i * 47 + t * (3 + i % 4) + math.sin(t * 0.7 + ph) * 8) % (aw + 6) - 3
            local y = (i * 29 + math.sin(t * 0.5 + ph) * 10 - t * (1 + i % 3)) % (ah + 6) - 3
            G.setColor(1, 1, 1, 0.5 + 0.5 * math.sin(t * 2 + ph))
            G.draw(pol, math.floor(x), math.floor(y))
        end
    end
    G.setColor(1, 1, 1, 1)
end

-- 화면 전체에 비스듬한 빛줄기 (더하기). Config.board.lightBeam / lightAlpha / lightCount
-- 빛줄기: 예전 board/light.png 의 도트 결을 그대로 쓰되
--   * 그림을 한 줄(1도트)씩 사선을 따라 이어 붙여 끊김 없는 긴 빛줄기로 만들고
--   * 위에서 서서히 나타나 가운데가 가장 밝고 아래로 서서히 사라지게 (밝기는 6단계로 끊어서 도트 느낌 유지)
--   * 세 줄기의 위치·길이·굵기를 다르게, 천천히 흔들림
function Scene.light(aw, ah, t)
    if not Config.board.lightBeam then return end
    local lt = Assets.img("board/light.png")
    if not lt then return end
    local n = math.max(1, Config.board.lightCount or 3)
    local lw, lh = lt:getWidth(), lt:getHeight()
    local SLOPE, X0 = 0.42, 50          -- light.png 안에서 빛줄기 중심: x = X0 - SLOPE * 줄
    local R0, R1 = 8, 88                -- 쓸 줄 범위 (위아래 끝은 잘린 부분이라 뺌)
    Scene._lq = Scene._lq or G.newQuad(0, 0, lw, 1, lw, lh)
    local q = Scene._lq
    local function smooth(x) x = math.max(0, math.min(1, x)); return x * x * (3 - 2 * x) end
    G.setBlendMode("add")
    for k = 0, n - 1 do
        local ph = k * 2.3
        local len = math.floor(ah * (0.72 + 0.14 * ((k * 2) % 3)))
        local topx = math.floor(aw * (k + 0.62) / n + ((k % 2 == 0) and 6 or -4) + math.sin(t * 0.25 + ph) * 2 + 0.5)
        local pulse = 0.80 + 0.20 * math.sin(t * 0.5 + ph)
        local thick = (k % 3 == 1) and 2 or 1           -- 굵은 줄기는 4도트 옆에 한 번 더
        for y = 0, len do
            local s = y / len
            local env = smooth(s / 0.28) * (1 - smooth((s - 0.42) / 0.58))
            env = math.floor(env * 6 + 0.5) / 6
            if env > 0 then
                local r = R0 + ((y + k * 17) % (R1 - R0))
                q:setViewport(0, r, lw, 1)
                local x = math.floor(topx - SLOPE * y - (X0 - SLOPE * r) + 0.5)
                G.setColor(1, 1, 1, Config.board.lightAlpha * env * pulse)
                G.draw(lt, q, x, y - 2)
                if thick == 2 then G.draw(lt, q, x + 4, y - 2) end
            end
        end
    end
    G.setBlendMode("alpha")
    G.setColor(1, 1, 1, 1)
end


return Scene
