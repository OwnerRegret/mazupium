-- src/assets.lua
-- ============================================================================
-- 도트 에셋 로더.  모든 그림은 assets/ 폴더의 PNG (목록: assets/ASSETS.md)
--   Assets.img("board/grass_0.png")       → Image (없으면 nil)
--   Assets.data("board/grass_0.png")      → ImageData (픽셀 읽기용)
--   Assets.flower(flower, "bloom")        → assets/flowers/<flower.key>/bloom.png
-- 파일이 없으면 nil 을 돌려주고, 그리는 쪽은 그냥 건너뜁니다(게임은 계속 동작).
-- ============================================================================

local Assets = {}
local imgs, datas = {}, {}
local ROOT = "assets/"

local function exists(path)
    return love.filesystem.getInfo and love.filesystem.getInfo(path) ~= nil
end

function Assets.img(rel)
    local v = imgs[rel]
    if v ~= nil then return v or nil end
    local path = ROOT .. rel
    if exists(path) then
        local ok, im = pcall(love.graphics.newImage, path)
        if ok and im then
            im:setFilter("nearest", "nearest")
            imgs[rel] = im
            return im
        end
    end
    imgs[rel] = false
    return nil
end

function Assets.data(rel)
    local v = datas[rel]
    if v ~= nil then return v or nil end
    local path = ROOT .. rel
    if exists(path) then
        local ok, d = pcall(love.image.newImageData, path)
        if ok and d then datas[rel] = d; return d end
    end
    datas[rel] = false
    return nil
end

function Assets.flower(flower, name)
    if not flower or not flower.key then return nil end
    return Assets.img("flowers/" .. flower.key .. "/" .. name .. ".png")
end

-- 직접 고친 PNG 를 게임 실행 중 다시 읽기 (F5)
function Assets.reload()
    imgs, datas = {}, {}
end

-- 반복 타일 그리기용 Quad (이미지 wrap = repeat)
local quads = {}
function Assets.tiled(rel, w, h)
    local im = Assets.img(rel)
    if not im then return nil end
    im:setWrap("repeat", "repeat")
    local key = rel .. w .. "x" .. h
    local q = quads[key]
    if not q then
        q = love.graphics.newQuad(0, 0, w, h, im:getWidth(), im:getHeight())
        quads[key] = q
    end
    return im, q
end

return Assets
