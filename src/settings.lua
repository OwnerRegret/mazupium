-- src/settings.lua
-- ============================================================================
-- 설정 항목 (타이틀 [설정] 과 게임 중 메뉴 [설정] 이 같이 씀)
--   전체화면 · 화면 크기 · 화면비 자유 · 꽃 크기 · 말 무늬 · 움직임 · 세부 설정
--   값은 Records.data.settings (전체화면/화면/움직임) 와 config user.json (꽃 크기/말 무늬) 에 저장
-- ============================================================================

local Config  = require("src.config")
local Records = require("src.records")
local CIO     = require("src.configio")

local Settings = {}

Settings.RESOLUTIONS = { "auto", "1280x720", "1600x900", "1920x1080", "2560x1440" }
Settings.PIECE_STYLES = {
    { id = "plain", label = "기본" }, { id = "petal", label = "꽃잎결" },
    { id = "stone", label = "조약돌" }, { id = "seed", label = "씨앗결" },
}
-- bloom.mul 값과 맞으면 그 이름, 세부 설정으로 다른 값이 되면 "세부설정됨"
Settings.BLOOM_SIZES = { { label = "작게", mul = 0.4 }, { label = "보통", mul = 0.55 }, { label = "크게", mul = 0.7 } }

local function S() return Records.data.settings end

-- "auto" → 모니터의 85% 안에 들어가는 가장 큰 16:9 크기
function Settings.resolve()
    local r = S().resolution or "auto"
    if r ~= "auto" then
        local w, h = r:match("(%d+)x(%d+)")
        if w then return tonumber(w), tonumber(h) end
    end
    local dw, dh = 1920, 1080
    if love.window and love.window.getDesktopDimensions then
        local a, b = love.window.getDesktopDimensions()
        if type(a) == "number" and a > 0 then dw, dh = a, b end
    end
    local best = { 1280, 720 }
    for i = 2, #Settings.RESOLUTIONS do
        local w, h = Settings.RESOLUTIONS[i]:match("(%d+)x(%d+)")
        w, h = tonumber(w), tonumber(h)
        if w <= dw * 0.85 and h <= dh * 0.85 then best = { w, h } end
    end
    return best[1], best[2]
end

-- 창 크기/전체화면 적용
function Settings.apply()
    local s = S()
    if not love.window then return end
    if require("src.net").web then return end            -- 웹: 캔버스 크기는 브라우저 창이 정함 (tools/web/bridge.js → main.lua 의 resize)
    if s.fullscreen then
        pcall(love.window.setFullscreen, true, "desktop")
        return
    end
    pcall(love.window.setFullscreen, false)
    local w, h = Settings.resolve()
    local cw, ch = love.window.getMode()
    if cw ~= w or ch ~= h then
        Settings._lock = true
        pcall(love.window.updateMode, w, h, {})
        local dw, dh = love.window.getDesktopDimensions()
        if type(dw) == "number" then pcall(love.window.setPosition, math.floor((dw - w) / 2), math.floor((dh - h) / 2)) end
        Settings._lock = false
    end
end

-- 창 크기를 손으로 바꿨을 때: 화면비 자유가 꺼져 있으면 비율은 고정하고 전체 크기만 바뀌게 함
-- (더 많이 바뀐 쪽을 기준으로 다른 쪽을 맞춤)
local lastW, lastH
function Settings.resize(w, h)
    local s = S()
    local pw, ph = lastW or w, lastH or h
    lastW, lastH = w, h
    if require("src.net").web then return end
    if Settings._lock or s.fullscreen or s.freeAspect ~= false then return end
    local rw, rh = Settings.resolve()
    local nw, nh = w, h
    local dw, dh = math.abs(w - pw), math.abs(h - ph)
    if dw * rh >= dh * rw then nh = math.floor(w * rh / rw + 0.5) else nw = math.floor(h * rw / rh + 0.5) end
    if nw == w and nh == h then return end
    Settings._lock = true
    if love.window.isMaximized and love.window.isMaximized() and love.window.restore then pcall(love.window.restore) end
    pcall(love.window.updateMode, nw, nh, {})
    lastW, lastH = nw, nh
    Settings._lock = false
end

-- 화면 크기 목록 (삼각형을 누르면 펼쳐짐)
Settings.dropOpen = false
local RES_LABEL = { auto = "자동" }

-- 버튼 항목: { label, active, onClick }. onConfig = 세부 설정 열기
function Settings.items(onConfig)
    local s = S()
    local items = {}
    local function add(label, onClick, active) items[#items + 1] = { label = label, onClick = onClick, active = active } end
    local web = require("src.net").web
    if web then          -- 웹: 전체화면은 브라우저가 처리, 화면 크기/화면비 항목은 없음
        add("전체화면", function() require("src.net").cmd({ c = "fullscreen" }) end, false)
    else
    add("전체화면: " .. (s.fullscreen and "켜짐" or "꺼짐"), function()
        s.fullscreen = not s.fullscreen; Records.save(); Settings.apply()
    end, s.fullscreen)
    end
    local r = s.resolution or "auto"
    local ri = 1
    for i, v in ipairs(Settings.RESOLUTIONS) do if v == r then ri = i end end
    local rw, rh = Settings.resolve()
    if not web then
    add("화면: " .. (r == "auto" and ("자동 " .. rw .. "x" .. rh) or r), function() Settings.dropOpen = not Settings.dropOpen end)
    items[#items].triangle = true; items[#items].open = Settings.dropOpen; items[#items].isResolution = true
    add("화면비 자유: " .. (s.freeAspect ~= false and "켜짐" or "꺼짐"), function()
        s.freeAspect = (s.freeAspect == false); Records.save()
        if s.freeAspect == false then local w, h = love.graphics.getDimensions(); Settings.resize(w, h) end
    end, s.freeAspect ~= false)
    end
    local bi                         -- nil = 세부 설정으로 바꾼 값
    for i, v in ipairs(Settings.BLOOM_SIZES) do if math.abs(v.mul - (Config.bloom.mul or 0.55)) < 0.005 then bi = i end end
    add("꽃 크기: " .. (bi and Settings.BLOOM_SIZES[bi].label or "세부설정됨"), function()
        local nxt = bi and (bi % #Settings.BLOOM_SIZES + 1) or 2          -- 세부설정됨에서 누르면 '보통'으로
        Config.bloom.mul = Settings.BLOOM_SIZES[nxt].mul; CIO.saveUser()
    end)
    local pi = 1
    for i, v in ipairs(Settings.PIECE_STYLES) do if v.id == Config.piece.style then pi = i end end
    add("말 무늬: " .. Settings.PIECE_STYLES[pi].label, function()
        Config.piece.style = Settings.PIECE_STYLES[pi % #Settings.PIECE_STYLES + 1].id; CIO.saveUser()
    end)
    add("움직임: " .. (s.motion ~= false and "켜짐" or "꺼짐"), function()
        s.motion = (s.motion == false); Records.save()
    end, s.motion ~= false)
    add("세부 설정", onConfig)
    -- 화면 목록이 아닌 항목을 누르면 목록은 접힘
    for _, it in ipairs(items) do
        if not it.isResolution then
            local f = it.onClick
            it.onClick = function(...) Settings.dropOpen = false; return f(...) end
        end
    end
    return items
end

-- 두 줄(열)로 배치. 반환: 버튼들, 다음 y
function Settings.grid(items, cx, top, bw, bh, gap, single)
    local out = {}
    for i, it in ipairs(items) do
        local b = {}
        for k, v in pairs(it) do b[k] = v end
        if single then          -- 세로 화면: 한 줄로 쭉
            b.x = cx - bw / 2; b.y = top + (i - 1) * (bh + gap)
        else
            local col = (i - 1) % 2
            local row = math.floor((i - 1) / 2)
            b.x = cx + (col == 0 and (-bw - gap / 2) or (gap / 2)); b.y = top + row * (bh + gap)
        end
        b.w = bw; b.h = bh
        out[#out + 1] = b
    end
    return out, top + (single and #items or math.ceil(#items / 2)) * (bh + gap)
end

-- 펼친 화면 목록: 화면 버튼 바로 아래에 세로로. 호출한 쪽이 버튼 목록의 맨 끝에 붙임
function Settings.dropdown(anchor, font)
    if not Settings.dropOpen or not anchor then return {} end
    local out = {}
    local cur = S().resolution or "auto"
    local rw, rh = Settings.resolve()
    local h = math.floor(anchor.h * 0.85)
    for k, v in ipairs(Settings.RESOLUTIONS) do
        out[#out + 1] = {
            label = (v == "auto") and ("자동 (" .. rw .. "x" .. rh .. ")") or v, font = font,
            x = anchor.x, y = anchor.y + anchor.h + 4 + (k - 1) * (h + 2), w = anchor.w, h = h,
            active = (v == cur), menu = true,
            onClick = function() S().resolution = v; Records.save(); Settings.dropOpen = false; Settings.apply() end,
        }
    end
    return out
end

return Settings
