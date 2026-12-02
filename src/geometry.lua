-- src/geometry.lua
-- ============================================================================
-- 생명의 꽃(Flower of Life) 문양 기하학 모델 — 마주피움 보드
-- ============================================================================
-- [회전 단위 정의]
-- * 보드에는 7개의 회전 가능한 원판 C0~C6 이 있다:
--     C0 = (0,0), C1~C6 = 중심에서 거리 R, 60° 간격
-- * 각 원판 내부에 60° 간격(거리 R/√3)으로 6개의 Cell이 배치된다 → 총 24개 Cell
-- * 한 번의 회전 = 선택한 원판을 60°(1칸) 단위로 스냅 회전
--   → 해당 원판 위의 모든 말이 함께 이동(상대 말 포함)
-- * 어떤 원판이든 자유롭게 선택해 회전할 수 있다(자신의 말이 없어도 됨)
-- ============================================================================

local Geometry = {}

local PI    = math.pi
local TWO_PI = 2 * PI
local SQRT3 = math.sqrt(3)
local INV_SQRT3 = 1 / SQRT3

Geometry.STEP_ANGLE  = PI / 3        -- 1칸 = 60°
Geometry.CELL_RADIUS = INV_SQRT3     -- 원 중심 → Cell 중심 거리 (R=1 기준)
Geometry.PIECE_SIDE  = 0.600         -- 말(Reuleaux 삼각형) 한 변 길이 (×R)

-- SVG의 30° 회전 적용 (SVG는 flat-top hexagonal, 게임 좌표는 pointy-top)
local function rot30(x, y)
    local c, s = SQRT3 * 0.5, 0.5
    return x * c - y * s, x * s + y * c
end

-- ============================================================================
-- 37개 원 정의 (SVG 기준, R=1 정규화)
-- tier0: 1개(중심), tier1: 6개, tier2: 12개, tier3: 18개
-- 렌더러에서 board clip + 전체 원호 그리기에 사용
-- ============================================================================
local function buildAllCircles()
    local raw = {
        -- tier0
        {0, 0},
        -- tier1
        {1,0},{0.5,SQRT3*0.5},{-0.5,SQRT3*0.5},{-1,0},{-0.5,-SQRT3*0.5},{0.5,-SQRT3*0.5},
        -- tier2
        {2,0},{1.5,SQRT3*0.5},{1,SQRT3},{0,SQRT3},{-1,SQRT3},{-1.5,SQRT3*0.5},
        {-2,0},{-1.5,-SQRT3*0.5},{-1,-SQRT3},{0,-SQRT3},{1,-SQRT3},{1.5,-SQRT3*0.5},
        -- tier3
        {3,0},{2.5,SQRT3*0.5},{2,SQRT3},{1.5,1.5*SQRT3},{0.5,1.5*SQRT3},{-0.5,1.5*SQRT3},
        {-1.5,1.5*SQRT3},{-2,SQRT3},{-2.5,SQRT3*0.5},{-3,0},{-2.5,-SQRT3*0.5},{-2,-SQRT3},
        {-1.5,-1.5*SQRT3},{-0.5,-1.5*SQRT3},{0.5,-1.5*SQRT3},{1.5,-1.5*SQRT3},{2,-SQRT3},{2.5,-SQRT3*0.5},
    }
    local out = {}
    for _, p in ipairs(raw) do
        local x, y = rot30(p[1], p[2])
        out[#out+1] = { x=x, y=y }
    end
    return out
end

-- ============================================================================
-- 7개 회전 원판 정의 (allCircles[1..7])
-- ============================================================================
local DISC_DEFS = {
    { id=1, key="C0", name="중심 원" },
    { id=2, key="C1", name="우하 원" },
    { id=3, key="C2", name="하단 원" },
    { id=4, key="C3", name="좌하 원" },
    { id=5, key="C4", name="좌상 원" },
    { id=6, key="C5", name="상단 원" },
    { id=7, key="C6", name="우상 원" },
}

-- ============================================================================
-- Cell (칸) 정의: 각 Cell의 중심 좌표 + 소속 disc ID 목록 + Reuleaux 방향각
-- ============================================================================
local function buildCellsAndDiscs(allCircles)
    -- disc 테이블 구성
    local discs = {}
    for _, def in ipairs(DISC_DEFS) do
        local c = allCircles[def.id]
        discs[def.id] = {
            id = def.id, key = def.key, name = def.name,
            x = c.x, y = c.y, r = 1.0,
            slots = {},
        }
    end

    -- Cell 중심 수집 (7개 disc × 6슬롯, 중복 제거)
    local cells = {}
    local function findOrCreate(cx, cy)
        for _, cell in ipairs(cells) do
            if (cell.x-cx)^2 + (cell.y-cy)^2 < 1e-6 then return cell end
        end
        local cell = { id=#cells+1, x=cx, y=cy, discIds={} }
        cells[#cells+1] = cell
        return cell
    end

    for _, disc in ipairs(discs) do
        for s = 0, 5 do
            local a = s * PI / 3
            local cx = disc.x + math.cos(a) * INV_SQRT3
            local cy = disc.y + math.sin(a) * INV_SQRT3
            local cell = findOrCreate(cx, cy)
            disc.slots[s+1] = cell.id
            -- disc 중복 없이 추가
            local found = false
            for _, did in ipairs(cell.discIds) do
                if did == disc.id then found=true; break end
            end
            if not found then cell.discIds[#cell.discIds+1] = disc.id end
        end
    end

    -- 각 Cell의 Reuleaux 삼각형 방향각(cuspAngle) 계산
    -- Cell을 "포함하지 않는" 가장 가까운 tier1 disc 방향의 반대 = 첨각(cusp) 방향
    -- 구현: Cell 중심에서 distance ≈ 1/√3 * √3 = 1 인 disc 중 Cell을 포함하지 않는 것
    -- → 더 단순한 방법: Cell 중심에서 가장 가까운 disc 중심이 cusp 방향의 반대
    --   (Reuleaux 삼각형에서 한 꼭짓점이 "가장 가까운 disc 외부"를 향함)
    -- 실제로는: 3개의 소속 disc 중심 방향이 세 꼭짓점 방향이고,
    --           세 호의 중심(반대편 꼭짓점)이 Reuleaux의 각 호 중심이다.
    -- cuspAngle = 첫 번째 소속 disc 방향 (첫 꼭짓점)
    for _, cell in ipairs(cells) do
        local d0 = discs[cell.discIds[1]]
        cell.cuspAngle = math.atan2(d0.y - cell.y, d0.x - cell.x)
        cell.numDiscs  = #cell.discIds
    end

    return discs, cells
end

-- ============================================================================
-- Reuleaux 삼각형 폴리곤 생성
-- cx, cy   : 중심 (화면 픽셀 좌표)
-- angle    : 첫 번째 꼭짓점 방향 (cuspAngle + 현재 회전각)
-- side     : 한 변의 길이 = R * Geometry.PIECE_SIDE (0.700)
-- segments : 한 호당 샘플 수
-- ============================================================================
function Geometry.buildReuleaux(cx, cy, angle, side, segments)
    segments = segments or 20
    local rVert = side / SQRT3   -- 중심 → 꼭짓점 거리
    -- 세 꼭짓점
    local v = {}
    for i = 0, 2 do
        local a = angle + i * (2*PI/3)
        v[i+1] = { x = cx + math.cos(a)*rVert, y = cy + math.sin(a)*rVert }
    end
    -- 각 변: 반대편 꼭짓점을 호 중심으로 하는 볼록 원호(반지름=side)
    local pts = {}
    for i = 1, 3 do
        local p1   = v[i]
        local p2   = v[(i%3)+1]
        local opp  = v[((i+1)%3)+1]
        local a1 = math.atan2(p1.y - opp.y, p1.x - opp.x)
        local a2 = math.atan2(p2.y - opp.y, p2.x - opp.x)
        local da = a2 - a1
        if da >  PI then da = da - TWO_PI end
        if da < -PI then da = da + TWO_PI end
        for k = 0, segments-1 do
            local a = a1 + da * (k / (segments-1))
            pts[#pts+1] = opp.x + math.cos(a)*side
            pts[#pts+1] = opp.y + math.sin(a)*side
        end
    end
    return pts
end

-- ============================================================================
-- 외곽 경계 폴리곤 (SVG의 hexagonal scallop outline, 6변 × 1개 볼록 호)
-- SVG path: M 150,-86.6 A 100,100 → 반지름 1, 중심 (√3, 0) rotated...
-- 실제로는 tier1 disc의 6개 외곽 호를 이어 붙임
-- ============================================================================
local function buildBoundaryPolygon(allCircles)
    -- 보드 외곽은 tier1(allCircles[2..7])의 각 disc의 외부 호 60° 씩
    -- 각 disc i 의 외곽 호: i번 disc 중심에서 중심 C0 반대 방향 ±30° 범위 (60°) 의 단위원 호
    local pts = {}
    local segs = 32
    for k = 1, 6 do
        local disc = allCircles[k+1]  -- tier1: index 2..7
        local baseAngle = math.atan2(disc.y, disc.x)  -- C0 → disc 방향
        local a1 = baseAngle - PI/6
        local a2 = baseAngle + PI/6
        -- 반시계로 추가 (화면 y-down이므로 반시계가 오른쪽/볼록)
        -- 단 boundary는 외곽 호이므로 disc 중심에서 외부(C0 반대 방향)로 반지름 1
        for s = 0, segs do
            local t = s / segs
            local a = a1 + (a2-a1)*t
            pts[#pts+1] = disc.x + math.cos(a)
            pts[#pts+1] = disc.y + math.sin(a)
        end
    end
    return pts
end

-- ============================================================================
-- 외곽 경계 판정: 정규화 좌표 (bx, by) 가 보드 경계 내부인지
-- 7개 disc 중 하나 이상에 속하면 내부
-- ============================================================================
local function inBoard(bx, by, discs)
    for _, disc in ipairs(discs) do
        local dx, dy = bx - disc.x, by - disc.y
        if dx*dx + dy*dy <= 1.0 + 1e-4 then return true end
    end
    return false
end

-- ============================================================================
-- 공개 생성자
-- ============================================================================
function Geometry.new()
    local allCircles = buildAllCircles()
    local discs, cells = buildCellsAndDiscs(allCircles)

    -- 시작 위치: 수평축(y≈0) 위에서 가장 외곽 좌/우 Cell
    local redStartId, blueStartId
    local bestL, bestR = 999, -999
    for _, cell in ipairs(cells) do
        if math.abs(cell.y) < 1e-3 then
            if cell.x < bestL then bestL = cell.x; redStartId  = cell.id end
            if cell.x > bestR then bestR = cell.x; blueStartId = cell.id end
        end
    end

    local self = {
        discs       = discs,
        cells       = cells,
        allCircles  = allCircles,
        redStartId  = redStartId,
        blueStartId = blueStartId,
        boundaryPts = buildBoundaryPolygon(allCircles),
    }

    -- 화면 좌표 변환
    function self:toScreen(nx, ny, L)
        return L.cx + nx * L.R, L.cy + ny * L.R
    end
    function self:toBoard(sx, sy, L)
        return (sx - L.cx) / L.R, (sy - L.cy) / L.R
    end

    -- disc 회전: cellId が discId に属するなら deltaSteps 分回転した先の cellId を返す
    function self:rotateCell(discId, cellId, deltaSteps)
        local disc = self.discs[discId]
        if not disc then return cellId end
        for si = 1, 6 do
            if disc.slots[si] == cellId then
                local ni = ((si-1 + deltaSteps) % 6) + 1
                return disc.slots[ni]
            end
        end
        return cellId
    end

    function self:getSlotInDisc(discId, cellId)
        local disc = self.discs[discId]
        if not disc then return nil end
        for si = 1, 6 do
            if disc.slots[si] == cellId then return si end
        end
        return nil
    end

    -- 마우스로 disc 선택: 7개 중 가장 가까운 disc (보드 내부 클릭 필요)
    function self:pickDisc(sx, sy, L)
        local bx, by = self:toBoard(sx, sy, L)
        -- 먼저 보드 내부인지 확인
        if not inBoard(bx, by, self.discs) then return nil end
        local bestId, bestDist = nil, 999
        for _, disc in ipairs(self.discs) do
            local dx, dy = bx - disc.x, by - disc.y
            local dist = math.sqrt(dx*dx + dy*dy)
            if dist <= 1.0 + 0.08 and dist < bestDist then
                bestDist = dist; bestId = disc.id
            end
        end
        return bestId
    end

    -- 마우스로 Cell 선택: 말 모양 안쪽 가장 가까운 Cell
    function self:pickCell(sx, sy, L)
        local bx, by = self:toBoard(sx, sy, L)
        local maxD = Geometry.PIECE_SIDE * 0.45
        local bestId, bestD2 = nil, maxD * maxD
        for _, cell in ipairs(self.cells) do
            local d2 = (bx - cell.x)^2 + (by - cell.y)^2
            if d2 <= bestD2 then bestD2 = d2; bestId = cell.id end
        end
        return bestId
    end

    -- 회전 중인 말의 실시간 화면 위치+각도
    function self:getPieceTransform(cellId, activeDiscId, angleRad, L)
        local cell = self.cells[cellId]
        if activeDiscId then
            local disc = self.discs[activeDiscId]
            if self:getSlotInDisc(activeDiscId, cellId) then
                local dx, dy = cell.x - disc.x, cell.y - disc.y
                local c, s = math.cos(angleRad), math.sin(angleRad)
                local rx = disc.x + dx*c - dy*s
                local ry = disc.y + dx*s + dy*c
                local sx, sy = self:toScreen(rx, ry, L)
                return sx, sy, cell.cuspAngle + angleRad, true
            end
        end
        local sx, sy = self:toScreen(cell.x, cell.y, L)
        return sx, sy, cell.cuspAngle, false
    end

    return self
end

return Geometry
