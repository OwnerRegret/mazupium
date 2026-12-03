-- src/warehouse_ui.lua
-- ============================================================================
-- 창고전 화면: 도구 세 개(쇠스랑·호미·빗자루), 왼쪽 아래 기력, 25턴에 창고 문이 열리는 연출, 오른쪽 위 [?] 설명 창.
--   그림: assets/warehouse/*.png (tools/gen_warehouse_art.py 가 만듦, manifest.json 참고)
--   * 도구·기력은 상대 턴에도 보임 (인공지능과 둘 땐 항상 내 쪽, 둘이서 둘 땐 지금 차례 쪽).
--     기력이 모자라 못 쓰는 도구는 어둡게. 도구를 누르면 그 도구가 쓰는 기력이 천천히 반짝임.
--   * 위치/크기는 build() 안의 layout() 에서 계산 (도트 배율 Pixel.PX 기준)
-- ============================================================================
local Config = require("src.config")
local Rules  = require("src.rules")
local Pixel  = require("src.pixel")
local Assets = require("src.assets")
local Fonts  = require("src.fonts")
local W      = require("src.widgets")

local WUI = {}
local WH = Rules.WH

local function img(n) return Assets.img("warehouse/" .. n) end
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function ease(t) return 1 - (1 - t) ^ 3 end
local function lerp(a, b, t) return a + (b - a) * t end

-- 이 화면을 보는 사람의 쪽: 인공지능과 둘 땐 내(빨강) 쪽, 둘이서 둘 땐 지금 차례 쪽
function WUI.viewer(game)
    if game.aiLevel and not game.online then return "red" end
    return game.currentPlayer
end

-- 문이 열리는 연출 시간표 (초)
local T_APPEAR, T_OPEN0, T_OPEN1, T_TOOL0, T_TOOLGAP, T_TOOLDUR, T_FADE0 = 0.35, 0.35, 1.6, 1.5, 0.25, 0.9, 2.6

function WUI.layout(game, w, h, L)
    local PX = Pixel.PX
    local portrait = h > w * 1.15
    local top = L.cy
    for _, d in pairs(game.geo.discs) do local _, dy = game.geo:toScreen(d.x, d.y, L); top = math.min(top, dy - L.R) end
    local M = Config.menu
    local lay = { portrait = portrait }
    -- 도구: 보드 위 (자리가 모자라면 왼쪽 세로 줄)
    local availH = top - (M.y + M.buttonSize + 40)
    local kt = math.min(PX, math.floor(availH / (32 + 8)))
    lay.tools = {}
    if kt >= 2 then
        lay.kt = kt
        local th = 32 * kt
        local cy = top - 6 * kt - th / 2
        local xs = { 0.175, 0.46, 0.765 }
        for i, name in ipairs(WH.ORDER) do
            lay.tools[name] = { cx = w * (portrait and xs[i] or (0.5 + (i - 2) * 0.14)), cy = cy }
        end
        if not portrait then
            local sp = math.min(L.R * 1.5, w * 0.12)
            for i, name in ipairs(WH.ORDER) do lay.tools[name].cx = L.cx + (i - 2) * sp end
        end
    else
        lay.kt = math.max(2, PX - 2)
        local th = 32 * lay.kt
        local gap = 12
        for i, name in ipairs(WH.ORDER) do
            lay.tools[name] = { cx = 16 + 12 * lay.kt, cy = 150 + th / 2 + (i - 1) * (th + gap) }
        end
    end
    -- 기력: 왼쪽 아래
    lay.ke = math.max(2, PX - 1)
    lay.ew, lay.eh = 16 * lay.ke, 22 * lay.ke
    lay.energyY = h - 14 - lay.eh / 2
    -- 문: 보드 가운데
    lay.kd = math.max(1, math.min(PX, math.floor(w * 0.72 / 64)))
    lay.door = { cx = L.cx, cy = L.cy }
    return lay
end

local function drawImg(im, cx, cy, k, alpha, tint)
    if not im then return end
    local g = love.graphics
    local c = tint or { 1, 1, 1 }
    g.setColor(c[1], c[2], c[3], alpha or 1)
    g.draw(im, math.floor(cx - im:getWidth() * k / 2), math.floor(cy - im:getHeight() * k / 2), 0, k, k)
end

-- ui.lua buildLayout 에서 부름: 버튼(도구, ?) 과 설명 창 가림막을 추가
function WUI.build(ui, game, w, h, L, btns)
    if not game:isWarehouse() or game.state == "select" then ui.wh = nil; return end
    local lay = WUI.layout(game, w, h, L)
    local M = Config.menu
    local st = { lay = lay }
    ui.wh = st
    local viewer = WUI.viewer(game)
    st.viewer = viewer
    local open = game:warehouseOpen()
    local busy = game:warehouseBusy()
    -- [?] : 햄버거 버튼 왼쪽
    btns[#btns + 1] = { id = "wh_help", menu = true, icon = "question", active = ui.whHelp,
        x = w - M.marginRight - M.buttonSize - 10 - M.buttonSize, y = M.y, w = M.buttonSize, h = M.buttonSize,
        onClick = function() ui.whHelp = not ui.whHelp end }
    if ui.whHelp then                                   -- 설명 창이 열려 있으면 어디를 눌러도 닫힘
        table.insert(btns, 1, { id = "wh_help_bg", custom = true, x = 0, y = 0, w = w, h = h, onClick = function() ui.whHelp = false end })
        return
    end
    if not open then return end
    local can = (viewer == game.currentPlayer) and not game.aiLock and not game.viewOwners and not busy
        and game.state ~= "gameover" and not game.free
    local kt = lay.kt
    for _, name in ipairs(WH.ORDER) do
        local pos = lay.tools[name]
        local bw, bh = 24 * kt + 8 * kt, 32 * kt + 4 * kt
        btns[#btns + 1] = { id = "wh_" .. name, custom = true, tool = name,
            x = pos.cx - bw / 2, y = pos.cy - bh / 2, w = bw, h = bh, disabled = not can,
            onClick = function() game:toggleTool(name) end }
    end
end

-- 기력: 꽃 이름처럼 두 줄. 지금 차례 쪽이 앞(크게, 아래), 상대 쪽이 뒤(작고 어둡게, 위). 턴이 바뀔 때마다 빙 돌며 자리를 바꿈
local function drawEnergyRow(st, game, p, phi, alpha)
    local lay = st.lay
    local N = Config.flowerName
    local ke, ew, eh = lay.ke, lay.ew, lay.eh
    local ratio = N.backScale / N.scale
    local gap = 6
    local yF = lay.energyY                                    -- 앞줄 중심
    local yB = yF - (eh * (1 + ratio) / 2 + gap)             -- 뒷줄 중심
    local cy = (yF + yB) / 2
    local x0 = 16
    local x = x0 + N.swing * lay.ke * 0.5 * math.sin(phi)
    local y = cy + (yF - cy) * math.cos(phi) - N.orbitH * lay.ke * 0.5 * math.sin(phi)
    local depth = (math.cos(phi) + 1) * 0.5
    local sc = ratio + (1 - ratio) * depth
    local dim = N.backDim + (1 - N.backDim) * depth
    local al = (N.backAlpha + (1 - N.backAlpha) * depth) * alpha
    local e = game.energy[p] or 0
    local isCur = (p == game.currentPlayer)
    local armed = game:toolsCost()
    local glowN = (isCur and st.viewer == game.currentPlayer) and math.max(armed, st.hoverCost or 0) or 0
    glowN = math.min(glowN, e)
    local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 2.2)       -- 천천히
    local full, empty, glow = img("energy_full.png"), img("energy_empty.png"), img("energy_glow.png")
    local tint = { dim, dim, dim }
    for i = 1, WH.CAP do
        local cx = x + sc * (ew / 2 + (i - 1) * (ew + 4 * ke))
        local filled = i <= e
        if filled and i > e - glowN then
            drawImg(glow, cx, y, ke * sc * 1.45, al * (0.35 + 0.65 * pulse))
        end
        drawImg(filled and full or empty, cx, y, ke * sc, al, tint)
    end
    -- 줄 끝에 이 줄의 꽃 (누구 기력인지)
    local fl = game.flowers[p]
    if fl then
        local fx = x + sc * (WH.CAP * (ew + 4 * ke) + 2 * ke)
        love.graphics.setColor(1, 1, 1, al)
        require("src.flowers").draw(fl, "icon", math.floor(fx + 6 * ke * sc), math.floor(y), math.max(1, math.floor(ke * sc * 0.6)), al)
    end
    return depth
end

local function drawEnergy(st, game, alpha)
    local front = game.currentPlayer
    local back = (front == "red") and "blue" or "red"
    local now = love.timer.getTime()
    if st.lastFront ~= nil and st.lastFront ~= front and game.state ~= "gameover" then st.orbitStart = now end
    st.lastFront = front
    local T = Config.flowerName.duration
    local u = st.orbitStart and math.min(1, (now - st.orbitStart) / T) or 1
    local e = u * u * (3 - 2 * u)
    local items
    if u < 1 then items = { { p = front, phi = math.pi + math.pi * e }, { p = back, phi = math.pi * e } }
    else items = { { p = front, phi = 0 }, { p = back, phi = math.pi } } end
    table.sort(items, function(a, b) return math.cos(a.phi) < math.cos(b.phi) end)          -- 뒤에 있는 줄부터
    for _, it in ipairs(items) do drawEnergyRow(st, game, it.p, it.phi, alpha) end
end

-- 도구 아이콘 + 비용 점
local function drawTool(st, game, name, cx, cy, k, alpha, hover, mx, my)
    local im = img("tool_" .. name .. ".png")
    local armed = game.tools[name]
    local viewer = st.viewer
    local dim = (WH.COST[name] + (armed and 0 or game:toolsCost()) > (game.energy[viewer] or 0))
    if viewer ~= game.currentPlayer then dim = WH.COST[name] > (game.energy[viewer] or 0) end
    local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 2.2)
    local lift = armed and (2 * k) or (hover and k or 0)
    if armed then drawImg(img("energy_glow.png"), cx, cy - lift, k * 1.9, alpha * (0.45 + 0.35 * pulse)) end
    drawImg(im, cx, cy - lift, k, alpha, dim and { 0.36, 0.36, 0.44 } or nil)
    local pip = img("cost_pip.png")
    local n = WH.COST[name]
    local pk = math.max(2, k - 2)
    local pw = (pip and pip:getWidth() or 7) * pk
    local x0 = cx - (n * (pw + pk)) / 2 + pw / 2
    for i = 1, n do
        drawImg(pip, x0 + (i - 1) * (pw + pk), cy + 16 * k + 7 * pk, pk, alpha, dim and { 0.45, 0.45, 0.5 } or nil)
    end
end

-- 창고 문이 열리고 도구가 나와 자리 잡는 연출
local function drawDoor(st, game, mx, my)
    local lay, a = st.lay, game.whAnim
    local t = a.t
    local g = love.graphics
    local dr = lay.door
    local frames = 6
    local fa = clamp(t / T_APPEAR, 0, 1)
    local fade = clamp((t - T_FADE0) / (Config.warehouse.openTime - T_FADE0), 0, 1)
    local alpha = ease(fa) * (1 - fade)
    local sc = lerp(0.6, 1, ease(fa)) * lerp(1, 0.85, fade)
    local k = lay.kd * sc
    local fi = clamp(math.floor((t - T_OPEN0) / (T_OPEN1 - T_OPEN0) * frames), 0, frames - 1)
    local shake = 0
    if t > T_OPEN0 and t < T_OPEN1 then shake = math.sin(t * 38) * (1 - (t - T_OPEN0) / (T_OPEN1 - T_OPEN0)) * 0.8 * lay.kd end     -- 끼이익
    drawImg(img("door_" .. fi .. ".png"), dr.cx + shake, dr.cy, k, alpha)
    -- 도구들이 안에서 나옴
    for i, name in ipairs(WH.ORDER) do
        local t0 = T_TOOL0 + (i - 1) * T_TOOLGAP
        if t >= t0 then
            local u = clamp((t - t0) / T_TOOLDUR, 0, 1)
            local e = ease(u)
            local pos = lay.tools[name]
            local x = lerp(dr.cx, pos.cx, e)
            local y = lerp(dr.cy + 12 * lay.kd, pos.cy, e) - math.sin(math.pi * u) * 70 * lay.kt
            local kk = lay.kt * (0.35 + 0.65 * e)
            drawImg(img("tool_" .. name .. ".png"), x, y, kk, 1)
        end
    end
end

local function drawHelp(st, game, w, h)
    local g = love.graphics
    g.setColor(0, 0, 0, 0.62); g.rectangle("fill", 0, 0, w, h)
    local f1, f2, f3 = Fonts.get(1), Fonts.get(2), Fonts.get(3)
    local PW = math.min(620, w - 40)
    local pad = 22
    local k = math.max(2, math.min(3, Pixel.PX - 3))
    local rows = {}
    local H = pad + f3:getHeight() + 14
    for _, name in ipairs(WH.ORDER) do
        local lines = W.wrap(f1, WH.DESC[name], PW - pad * 2 - 24 * k - 16)
        local rh = math.max(32 * k, f2:getHeight() + 6 + #lines * (f1:getHeight() + 4)) + 12
        rows[#rows + 1] = { name = name, lines = lines, h = rh }
        H = H + rh
    end
    local foot = W.wrap(f1, "창고는 25턴에 열려요. 기력은 내 턴 2번에 하나씩 차고(내 첫 턴에도 하나), 최대 " .. WH.CAP ..
        "개예요. 도구는 기력이 모자라지 않으면 한 턴에 함께 쓸 수 있어요. 도구를 누르면 쓰는 기력이 반짝여요.", PW - pad * 2)
    H = H + #foot * (f1:getHeight() + 4) + pad + 6
    local px, py = math.floor((w - PW) / 2), math.floor(math.max(60, (h - H) / 2))
    W.panel(px, py, PW, H)
    g.setColor(W.palette.text)
    Fonts.printAligned(f3, "창고 도구", px + PW / 2, py + pad, "center")
    local y = py + pad + f3:getHeight() + 14
    for _, r in ipairs(rows) do
        drawImg(img("tool_" .. r.name .. ".png"), px + pad + 12 * k, y + r.h / 2 - 4, k, 1)
        local tx = px + pad + 24 * k + 16
        g.setColor(W.palette.text)
        Fonts.print(f2, WH.NAME[r.name] .. "  (기력 " .. WH.COST[r.name] .. ")", tx, y + 2)
        g.setColor(W.palette.textMuted)
        for i, ln in ipairs(r.lines) do Fonts.print(f1, ln, tx, y + 2 + f2:getHeight() + 6 + (i - 1) * (f1:getHeight() + 4)) end
        y = y + r.h
    end
    g.setColor(W.palette.textMuted)
    for i, ln in ipairs(foot) do Fonts.print(f1, ln, px + pad, y + 6 + (i - 1) * (f1:getHeight() + 4)) end
end

-- ui.lua draw 에서 부름 (보드 그린 뒤, 버튼 그리기 전)
function WUI.draw(ui, game, w, h, mx, my)
    local st = ui.wh
    if not st or game.state == "select" then return end
    st.hoverCost = 0
    if game.whAnim then
        drawDoor(st, game, mx, my)
        local a = clamp((game.whAnim.t - T_FADE0) / 0.6, 0, 1)
        if a > 0 then drawEnergy(st, game, a) end
        return
    end
    if not game:warehouseOpen() then return end
    -- 보고 있는 도구에 마우스를 올리면 그 도구가 쓰는 기력을 미리 반짝여 보임
    for _, name in ipairs(WH.ORDER) do
        local pos = st.lay.tools[name]
        local kt = st.lay.kt
        local bw, bh = 24 * kt + 8 * kt, 32 * kt + 4 * kt
        if not game.tools[name] and mx and my and mx >= pos.cx - bw / 2 and mx <= pos.cx + bw / 2 and my >= pos.cy - bh / 2 and my <= pos.cy + bh / 2 then
            st.hoverCost = game:toolsCost() + WH.COST[name]
        end
    end
    local alpha = (game.state == "gameover") and 0.5 or 1
    drawEnergy(st, game, alpha)
    for _, name in ipairs(WH.ORDER) do
        local pos = st.lay.tools[name]
        local kt = st.lay.kt
        local bw, bh = 24 * kt + 8 * kt, 32 * kt + 4 * kt
        local hov = mx and my and mx >= pos.cx - bw / 2 and mx <= pos.cx + bw / 2 and my >= pos.cy - bh / 2 and my <= pos.cy + bh / 2
        drawTool(st, game, name, pos.cx, pos.cy, kt, alpha, hov, mx, my)
    end
end

-- 설명 창은 맨 위 레이어에서 따로 그림
function WUI.drawHelp(ui, game, w, h)
    if ui.wh and ui.whHelp then drawHelp(ui.wh, game, w, h) end
end

return WUI
