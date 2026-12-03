-- main.lua
-- ============================================================================
-- 마주피움 (Mazupium) — LÖVE (Love2D 11.x) 2인용 추상 보드게임
--   scene: title(타이틀/설정) / tutorial(진짜 보드로 해 보는 튜토리얼) → play(화단 → 본 게임) / review(돌아보기)
-- ============================================================================

local Config   = require("src.config")
local Records  = require("src.records")
local Geometry = require("src.geometry")
local Game     = require("src.game")
local Renderer = require("src.renderer")
local UI       = require("src.ui")
local Garden   = require("src.garden")
local Intro    = require("src.intro")
local Choice   = require("src.choicebox")
local Importer = require("src.importer")
local Title    = require("src.title")
local Review   = require("src.review")
local Tutorial = require("src.tutorial")
local Lessons = require("src.lessons")
local CoachUI = require("src.coach_ui")
local QuickMenu = require("src.quickmenu")
local AIPlayer  = require("src.aiplayer")
local AI        = require("src.ai")
local Flowers   = require("src.flowers")
local Rules     = require("src.rules")
local Timers    = require("src.timers")
local Net       = require("src.net")
local Online    = require("src.online")
local Pixel    = require("src.pixel")
local Assets   = require("src.assets")
local CIO      = require("src.configio")
local ConfigEditor = require("src.config_editor")

local geo, game, renderer, ui, garden, title, review, editor, tutorial, lesson, qmenu, aiplayer, intro
local lessonN = 1
local coachui, online
local editorReturn = "title"
local scene = "title"
local reviewReturn = "title"

local function computeLayout(g)
    g = g or game
    local w, h = love.graphics.getDimensions()
    Pixel.update(w, h)
    local P = Pixel.PX
    local B = Config.board
    local playH = math.max(240, h - B.topMargin - B.bottomMargin)
    local R = B.discR * P
    local slide = g and g:getVictorySlide() or 0     -- 승리 후 보드를 왼쪽으로 이동
    local leftCx = (w - require("src.victory").panelW(w) - 24) * 0.5
    local cx = w * 0.5 + (leftCx - w * 0.5) * slide
    local portrait = h > w * 1.15
    if portrait then cx = w * 0.5 end            -- 세로 화면: 승리하면 보드는 위로, 멘트는 아래로
    -- 중심을 도트 한가운데에 맞춤 (도트 그림과 마우스 판정이 정확히 일치)
    local function snap(v) return (math.floor(v / P) + 0.5) * P end
    local intro = g and g:getIntroOffset() or 0      -- 시작할 때 보드가 아래에서 올라옴
    local cy = B.topMargin + playH * 0.5 + intro * h
    if portrait then cy = cy + (h * 0.27 - cy) * slide end
    if portrait and g and (g.coachLift or 0) > 0 then cy = cy + (h * 0.36 - cy) * g.coachLift end
    return { w = w, h = h, cx = snap(cx), cy = snap(cy), R = R, PX = P }
end

-- 꽃 선택 창으로: 직전 판의 꽃이 이미 꽂혀 있게
-- 대전 방식: level = nil 이면 1:1 대결, 아니면 인공지능(PLAYER 2) 레벨
local function setOpponent(level)
    if online then online:detach() end
    game.aiLevel = level
    game.aiPersona = (level == "artist") and love.math.random(1, #AI.ARTISTS) or nil     -- 아티스트: 고르는 순간 인격이 정해짐
    garden.p2Label = level and AI.name(level, game.aiPersona) or nil
    garden.p2Desc = game.aiPersona and AI.ARTISTS[game.aiPersona].style or nil   -- 아티스트: 이름 위 클로버를 누르면 인격 설명
    garden.p2DescOpen = false
    if aiplayer then aiplayer:reset() end
end

local function toGarden()
    if game.flowers.red and game.flowers.blue then
        garden.assigned.red, garden.assigned.blue = game.flowers.red, game.flowers.blue
    end
    game:backToGarden()
    if ui then ui:reset() end
end

-- 타이틀로 돌아가기: 숲 문이 닫히는 연출(열기의 역순)이 끝나면 타이틀
local function closeToTitle()
    if title:isOpening() then return end
    if qmenu then qmenu:reset() end
    title:beginClosing(function() scene = "title"; title:reset(); game.coachMode, game.sandbox, game.pinFlip = false, false, false end)
end

local function startGame()
    if garden:canStart() then
        garden.leave, garden.petals, garden.gone = nil, {}, nil
        garden:resetPull()
        -- 물뿌리개(랜덤)를 담은 쪽은 여기서 꽃을 정함 (서로 다른 꽃)
        local pick = { red = garden.assigned.red, blue = garden.assigned.blue }
        for _, p in ipairs({ "red", "blue" }) do
            if pick[p].random then
                local other = pick[p == "red" and "blue" or "red"]
                local pool = {}
                for _, f in ipairs(Flowers.list) do if f ~= other then pool[#pool + 1] = f end end
                pick[p] = pool[love.math.random(1, #pool)]
            end
        end
        game.rule = Rules.current()        -- 꽃 선택 화면 [규칙]에서 고른 원판 잠금 규칙
        game.timerId = Timers.current()    -- [타이머]: 없음 / 체스 시계 / 턴 타이머
        game.timerExtra = Timers.extraOn() -- 턴 타이머 연장 10초 허용
        -- 선공: 1:1 대결은 PLAYER 1, 인공지능 대전은 바구니 오른쪽 버튼으로 고름 (PLAYER 1 / 상대 / 랜덤)
        local o = game.aiLevel and garden.order or "p1"
        if o == "random" then o = (love.math.random() < 0.5) and "p1" or "p2" end
        game.firstPlayer = (o == "p2") and "blue" or "red"
        game:startPlay(pick.red, pick.blue)
        ui:reset()
    end
end

local function openReview(from, rec)
    reviewReturn = from
    review:open(rec)
    scene = "review"
end

local function openEditor(from)
    editorReturn = from
    editor:open()
    scene = "config"
end

-- 예전 이름(flower_of_life_turn_puzzle) 저장 폴더의 기록·설정을 새 저장 폴더(mazupium)로 한 번 옮겨 옴 (원본은 그대로 둠)
local OLD_SAVE = "flower_of_life_turn_puzzle"
local function migrateOldSave()
    local fs = love.filesystem
    if fs.getInfo("records.lua") or fs.getInfo("config/user.json") then return end    -- 이미 새 폴더에 저장한 적 있음
    local app = fs.getAppdataDirectory and fs.getAppdataDirectory()
    if not app then return end
    for _, base in ipairs({ app .. "/LOVE/" .. OLD_SAVE, app .. "/" .. OLD_SAVE }) do
        local copied = false
        for _, rel in ipairs({ "records.lua", "config/user.json", "config/user_old_backup.json" }) do
            local f = io.open(base .. "/" .. rel, "rb")
            if f then
                local data = f:read("*a"); f:close()
                if rel:find("/") then fs.createDirectory("config") end
                fs.write(rel, data)
                copied = true
            end
        end
        if copied then return end
    end
end

local function tryImport(text)               -- 기보 글이면 바로 돌아보기로 (메인 메뉴 붙여넣기)
    local plan = text and Importer.parse(geo, text)
    if not plan then return false end
    local rec = Importer.commit(plan)
    openReview("title", { game = rec, branch = rec.branches[1] })
    review:toastSay("클립보드의 기보를 불러왔어요!")
    title:beginOpening()
    return true
end

function love.load()
    pcall(migrateOldSave)
    love.graphics.setDefaultFilter("nearest", "nearest")
    love.graphics.setBackgroundColor(0.043, 0.071, 0.059, 1.0)
    CIO.init()          -- config/default.json → 저장 폴더 config/user.json
    Pixel.update(love.graphics.getDimensions())
    Records.load()
    geo      = Geometry.new()
    game     = Game.new(geo)
    renderer = Renderer.new(geo)
    garden   = Garden.new()
    ui = UI.new(geo, {
        toGarden = function() if game.online then online:fromGame() else toGarden() end end,
        review = function(rec) openReview("play", rec) end,
        title  = function() if game.online then online:fromGame() else closeToTitle() end end,
        config = function() openEditor("play") end,
    })
    title = Title.new({
        start  = function(level) setOpponent(level); toGarden(); scene = "play"; title:beginOpening() end,   -- 숲이 갈라지며 꽃 선택 화면으로
        review = function()
            if require("src.net").touch then title:notify("돌아보기는 PC에서만 지원해요") else openReview("title") end     -- 터치 기기(폰·태블릿)는 미지원
        end,
        online = function() if online:open() then scene = "online" end end,
        config = function() openEditor("title") end,
        tutorial = function() intro:open(); scene = "intro" end,
        learnStage = function(i) lessonN = i; lesson:open(); scene = "lesson" end,
        learnNotation = function() lessonN = "notation"; lesson:open(); scene = "lesson" end,
        learnAdv = function(id) lessonN = "adv:" .. id; lesson:open(); scene = "lesson" end,
        coachGame = function(level)      -- 클로버의 가르침: 꽃 고르기 없이 클로버와 한 판 (기록 안 남김)
            local fl = Flowers.list
            local clover
            for _, f in ipairs(fl) do if f.key == "12_clover" then clover = f end end
            clover = clover or fl[#fl]
            local mine = game.flowers.red
            if not mine or mine == clover then mine = fl[1] end
            setOpponent(level or "apprentice")
            game.sandbox, game.coachMode, game.pinFlip = true, true, true
            game.rule, game.timerId, game.timerExtra, game.firstPlayer = "two", nil, nil, "red"
            game:startPlay(mine, clover)
            ui:reset(); coachui:start()
            scene = "play"; title:beginOpening()
        end,
    })
    editor = ConfigEditor.new({ back = function() scene = editorReturn end })
    qmenu = QuickMenu.new({ config = function() openEditor("play") end, title = function() closeToTitle() end })
    intro = Intro.new(geo, {
        exit   = function() closeToTitle() end,
        finish = function(red) tutorial.chosenRed = red; tutorial:open(); scene = "tutorial" end,     -- 바구니를 당겨 시작 → 보드 튜토리얼
    })
    tutorial = Tutorial.new(geo, {
        layout = computeLayout,
        exit   = function() closeToTitle() end,
        start  = function() scene = "title"; title:reset(); title.mode = "start" end,      -- 게임 시작하기 → 메인 메뉴의 게임 선택 화면
    })
    local function toStageList() scene = "title"; title:reset(); title.mode = "stages" end
    local function toLearn() scene = "title"; title:reset(); title.mode = "learn" end
    local function toAdvList() scene = "title"; title:reset(); title.mode = "advstages" end
    lesson = Tutorial.new(geo, {
        freeAllowed = true,                  -- 스테이지: 수를 둔 뒤 [다시하기] 탭이 뜰 때 자유 보드(F3) 가능
        layout = computeLayout,
        exit   = function()
            if type(lessonN) == "string" and lessonN:match("^adv:") then toAdvList()
            elseif type(lessonN) == "string" then toLearn() else toStageList() end
        end,
        start  = toStageList,
    }, Lessons.opts({
        current   = function() return lessonN end,
        solved    = function(id) Lessons.markDone(Records, id) end,
        nextStage = function(i) lessonN = i; lesson:open() end,
        toList    = toStageList,
        toLearn   = toLearn,
        toAdv     = toAdvList,
        nextAdv   = function(id) lessonN = "adv:" .. id; lesson:open() end,
    }))
    CIO.onChange = function() renderer.board = nil; renderer._sprKey = nil; tutorial.renderer.board = nil; tutorial.renderer._sprKey = nil; lesson.renderer.board = nil; lesson.renderer._sprKey = nil end
    review = Review.new(geo, renderer, {
        back   = function() scene = reviewReturn end,
        resume = function(gameRec, branchRec, k)
            setOpponent(gameRec.ai)            -- 인공지능과 둔 기록이면 이어서도 같은 상대 (인격은 game:resumeFrom 이 기록에서)
            game:resumeFrom(gameRec, branchRec, math.max(0, k - 1))      -- '턴 n 여기서부터' = 턴 n 에 둔 수를 없애고 그 턴을 다시 시작
            ui:reset()
            scene = "play"
        end,
    })
    aiplayer = AIPlayer.new(game, geo)
    Net.init()
    online = Online.new({ geo = geo, game = game, aiplayer = aiplayer, actions = {
        back = function() scene = "title"; title:reset() end,
        play = function() ui:reset(); scene = "play" end,
        lobby = function() scene = "online" end,
        toOnline = function() scene = "online" end,
        disconnected = function() game.aiLock = true; scene = "online" end,
    } })
    Net.on("resize", function(m)                  -- 웹: 브라우저 창에 맞춰 캔버스 크기를 바꿈
        local w, h = math.floor(tonumber(m.w) or 0), math.floor(tonumber(m.h) or 0)
        if w < 320 or h < 240 then return end
        local cw, ch = love.graphics.getDimensions()
        if cw ~= w or ch ~= h then pcall(love.window.updateMode, w, h, {}) end
        Net.cmd({ c = "refit" })
    end)
    Net.onPaste = function(text)
        if scene == "review" then review:pasteText(text)
        elseif scene == "title" and title.mode == "main" then tryImport(text) end
    end
    coachui = CoachUI.new(game, geo, { layout = computeLayout })
    Title.applySettings()
    -- 디버그/테스트용 접근점
    FOL_DEBUG = { game = game, garden = garden, ui = ui, renderer = renderer, title = title, review = review,
                  scene = function() return scene end }
end

function love.update(dt)
    CIO.watch(dt)
    Net.update()
    if online then online:update(dt) end
    if scene ~= "review" then love.keyboard.setKeyRepeat(false) end      -- 글 입력(돌아보기 불러오기·이름 바꾸기) 때만 키 반복
    -- 세부 설정 창은 게임 위에 겹쳐 뜸: 뒤의 화면도 계속 움직여서 바뀐 값이 바로 보임
    local sc, mx, my = scene, love.mouse.getPosition()
    if scene == "config" then sc = editorReturn; mx, my = -9999, -9999 end
    if sc == "online" then return end
    if sc == "title" then title:update(dt); return end
    if title:isOpening() then title:update(dt) end
    if sc == "review" then renderer:update(dt); return end
    if sc == "intro" then intro:update(dt, mx, my); return end
    if sc == "tutorial" then tutorial:update(dt, mx, my); return end
    if sc == "lesson" then lesson:update(dt, mx, my); return end
    if game.state == "select" then
        if garden:update(dt) then          -- 바구니가 내려가는 연출이 끝나면 보드가 올라오며 시작
            renderer.time = garden.time     -- 배경 구름/꽃가루가 이어지게
            startGame()
        end
        return
    end
    -- 설정 창(Esc)이 열려 있으면 게임 정지: 시간·인공지능·연출 모두 멈춤. 세부 설정(F2)은 타이머만 멈춤
    game.paused = (scene == "config") or (game.free ~= nil)         -- 자유 보드 동안은 타이머도 멈춤
    if ui.settingsOpen and game.state ~= "gameover" then return end
    local layout = computeLayout()
    renderer:update(dt)
    game:update(dt, mx, my, layout)
    aiplayer:update(dt)                  -- 인공지능 차례면 생각하고 둠 (game.aiLock 동안 사람 입력은 막힘)
    if game.coachMode then coachui:update(dt) end
end

function love.draw()
    local mx, my = love.mouse.getPosition()
    local w, h = love.graphics.getDimensions()
    Pixel.update(w, h)
    local sc, ex, ey = scene, mx, my
    if scene == "config" then sc = editorReturn; ex, ey = -9999, -9999 end      -- 뒤 화면은 호버 없이
    local zoomed = title:isOpening() and sc ~= "title"
    if zoomed then                     -- 문 연출 중: 뒤 화면이 살짝 확대됐다가 제자리로
        local z = title:underZoom()
        love.graphics.push(); love.graphics.translate(w / 2, h / 2); love.graphics.scale(z, z); love.graphics.translate(-w / 2, -h / 2)
    end
    if title:isOpening() then ex, ey = -9999, -9999 end
    if sc == "title" then title:draw(w, h, ex, ey)
    elseif sc == "online" then online:draw(w, h, ex, ey)
    elseif sc == "review" then review:draw(w, h, ex, ey)
    elseif sc == "intro" then intro:draw(w, h, ex, ey)
    elseif sc == "tutorial" then tutorial:draw(w, h, ex, ey)
    elseif sc == "lesson" then lesson:draw(w, h, ex, ey)
    elseif game.state == "select" then
        garden:draw(w, h, ex, ey)
        qmenu:draw(w, h, ex, ey)
    else
        local layout = computeLayout()
        renderer:draw(game, layout)
        ui.layout = layout          -- 보드 오른쪽 [턴 확정] 버튼 위치용
        if not UI_HIDDEN then
            ui:draw(game, layout.w, layout.h, ex, ey)
            if game.coachMode then coachui:draw(w, h, ex, ey) end
            if game.online then online:drawOverlay(w, h, layout, ex, ey) end
        end
    end
    if zoomed then love.graphics.pop() end
    if title:isOpening() and sc ~= "title" then title:drawOpening(w, h) end   -- 꽃 선택/게임 화면 위로 숲 문이 열리고 닫힘
    if scene == "config" then editor:draw(w, h, mx, my) end
    Choice.draw(w, h, mx, my)           -- 선택 창(F10 분기 저장 등)은 맨 위
end

function love.mousepressed(x, y, button)
    if title:isOpening() then return end
    if Choice.mousepressed(x, y, button) then return end
    if scene == "config" then editor:mousepressed(x, y, button); return end
    if scene == "title" then title:mousepressed(x, y, button); return end
    if scene == "online" then online:mousepressed(x, y, button); return end
    if scene == "review" then review:mousepressed(x, y, button); return end
    if scene == "intro" then intro:mousepressed(x, y, button); return end
    if scene == "tutorial" then tutorial:mousepressed(x, y, button); return end
    if scene == "lesson" then lesson:mousepressed(x, y, button); return end
    if game.state == "select" then
        local w, h = love.graphics.getDimensions()
        if qmenu:mousepressed(x, y, button) then return end
        garden:mousepressed(x, y, button, w, h)
        return
    end
    if game.coachMode and coachui:mousepressed(x, y, button) then return end
    if game.online and not ui.settingsOpen then
        local w, h = love.graphics.getDimensions()
        if online:overlayMouse(x, y, button, computeLayout(), w, h) then return end
    end
    if ui:handleMousePressed(x, y, button) then return end
    if game.free then game:freeClick(x, y, computeLayout(), button); return end      -- 자유 보드
    if game.aiLock then return end
    if button == 2 then                    -- 우클릭: 되돌리기 (이번 턴에 놓은 말·돌린 원판 취소)
        if not game.viewOwners and game.state ~= "gameover" then game:resetPreview() end
        return
    end
    if button == 1 then game:pressBoard(x, y, computeLayout()) end
end

function love.mousemoved(x, y)
    if Choice.isOpen() then return end
    if scene == "config" then editor:mousemoved(x, y); return end
    if scene == "intro" then intro:mousemoved(x, y); return end
    if scene == "tutorial" then tutorial:mousemoved(x, y); return end
    if scene == "lesson" then lesson:mousemoved(x, y); return end
    if scene == "review" then review:mousemoved(x, y); return end
    if scene ~= "play" then return end
    if game.state == "select" then garden:mousemoved(x, y); return end
    if game.aiLock then return end
    game:moveBoard(x, y, computeLayout())
end

function love.mousereleased(x, y, button)
    if Choice.isOpen() then return end
    if scene == "config" then editor:mousereleased(); return end
    if scene == "intro" then intro:mousereleased(x, y, button); return end
    if scene == "tutorial" then tutorial:mousereleased(x, y, button); return end
    if scene == "lesson" then lesson:mousereleased(x, y, button); return end
    if scene == "review" then review:mousereleased(x, y, button); return end
    if scene == "play" and game.free then                  -- 자유 보드: 우클릭을 떼면 원판 돌리기 확정
        if button == 2 then game:freeRotateEnd() end
        return
    end
    if button ~= 1 or scene ~= "play" then return end
    if game.state == "select" then
        local w, h = love.graphics.getDimensions()
        garden:mousereleased(x, y, button, w, h)
        return
    end
    if game.aiLock then return end
    game:releaseBoard(computeLayout())
end

function love.wheelmoved(wx, wy)
    local mx, my = love.mouse.getPosition()
    if scene == "config" then editor:wheelmoved(mx, my, wy); return end
    if scene == "online" then online:wheel(mx, my, wy); return end
    if scene == "review" then review:wheel(mx, my, wy); return end
    if scene == "tutorial" then tutorial:wheel(wy); return end
    if scene == "lesson" then lesson:wheel(wy); return end
    if scene ~= "play" or game.state == "select" or game.state == "gameover" then return end
    if game.coachMode and coachui:wheel(mx, my, wy) then return end
    if ui:handleWheel(mx, my, wy) then return end
    if game.viewOwners or not game:introDone() or game.aiLock then return end
    if wy > 0 then game:stepRotation(1)
    elseif wy < 0 then game:stepRotation(-1) end
end

function love.keypressed(key)
    if Net.typing() then return end              -- 화면 안 입력칸에 글을 쓰는 중이면 게임 키는 무시
    if title:isOpening() then return end
    if Choice.keypressed(key) then return end
    if key == "f2" then           -- 어디서든 세부 설정 창을 겹쳐 열고 닫기 (뒤 화면에 바로 반영)
        if scene == "config" then scene = editorReturn
        elseif scene == "title" or scene == "play" then openEditor(scene)
        elseif scene == "review" then review:keypressed("f2") end       -- 돌아보기: 고른 분기 이름 바꾸기
        return
    end
    if key == "v" and scene == "title" and title.mode == "main" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
        -- 메인 메뉴 Ctrl+V: 붙여넣은 글이 기보 형식이면 바로 불러와서 돌아보기로 (문 열리는 연출)
        if not Net.web then tryImport(require("src.clip").get()) end        -- 웹은 브라우저 paste 소식(Net.onPaste)으로
        return
    end
    if key == "f1" then           -- 보드(와 클로버)만 남기고 UI 가리기/보이기 (스크린샷용)
        UI_HIDDEN = not UI_HIDDEN
        return
    end
    if key == "f9" or key == "f10" then   -- F9: 보드 표기법 복사 / F10: 보드 표기법 + 기보 표기법 복사 (돌아보기에서는 보고 있는 턴까지)
        local C = require("src.coach").new(geo)
        local Flowers = require("src.flowers")
        local g = (scene == "lesson" and lesson.game) or (scene == "tutorial" and tutorial.game) or game
        local pos, turns, nameA, nameB, k
        if scene == "review" and review.shown and review.shown.turns then
            local sh = review.shown
            turns, k = sh.turns, sh.idx or #sh.turns
            pos = C:posAfter(turns, k)
            local f1, f2 = Flowers.byId(sh.game.flowers.red), Flowers.byId(sh.game.flowers.blue)
            nameA, nameB = f1 and f1.name, f2 and f2.name
        else
            turns = g:getTurns(); k = #turns
            pos = C:posFromGame(g)
            if g.viewIdx and g.viewTurns and g.viewTurns[g.viewIdx] and g.viewTurns[g.viewIdx].owners then
                pos.b = C:toBoard(g.viewTurns[g.viewIdx].owners)          -- 실패한 국면 등, 화면에 겹쳐 보이는 판
            end
            nameA = g.flowers and g.flowers.red and g.flowers.red.name
            nameB = g.flowers and g.flowers.blue and g.flowers.blue.name
        end
        local boardStr = C.N:formatBoard(pos, nameA, nameB)
        local function copyOut(str, msg)
            require("src.clip").set(str)
            print(str)
            local who = (scene == "lesson" and lesson) or (scene == "tutorial" and tutorial) or nil
            if who and who.addToast then who:addToast(msg)
            elseif scene == "review" then review.say = { text = msg, t = 0 }
            elseif g.notify then g:notify(msg) end
        end
        if key ~= "f10" or k <= 0 then copyOut(boardStr, "보드 표기법을 복사했어요!"); return end
        local lineStr = boardStr .. "\n" .. C.N:formatGame(turns, nameA, nameB, false, k)
        -- 분기가 있는 판이면 어떻게 저장할지 물음 (분기 표기법: 00 md/계획/분기_표기법_계획.md)
        local bl
        if scene == "review" and review.shown and review.shown.game then bl = review.shown.game.branches
        elseif g.rec and g.rec.game then bl = g.rec.game.branches end
        if bl and #bl > 1 then
            Choice.open{
                title = "분기가 있는 판이에요",
                text = "분기 " .. (#bl - 1) .. "개가 함께 있어요. 어떻게 복사할까요?",
                buttons = {
                    { label = "분기까지 함께 복사", green = true, onClick = function()
                        copyOut(boardStr .. "\n" .. C.N:formatTree(bl, nameA, nameB, false), "분기까지 보드·기보 표기법을 복사했어요!")
                    end },
                    { label = "지금 보는 줄만 이어서 복사", onClick = function() copyOut(lineStr, "보드·기보 표기법을 복사했어요!") end },
                    { label = "취소" },
                } }
            return
        end
        copyOut(lineStr, "보드·기보 표기법을 복사했어요!")
        return
    end
    if key == "f3" then           -- 자유 보드: 진행 중인 모든 판 (튜토리얼은 불가, 스테이지는 [다시하기] 탭이 뜰 때만)
        if scene == "lesson" then lesson:toggleFree()
        elseif scene == "tutorial" then tutorial:toggleFree()
        elseif scene == "play" then ui:toggleFree(game) end
        return
    end
    if key == "f4" then           -- 되짚기 켜고 끄기 (진행 중인 판)
        if scene == "play" then ui:toggleReplay() end
        return
    end
    if key == "f5" then           -- assets/ 의 PNG 를 고친 뒤 F5 로 다시 읽기
        Assets.reload(); renderer.board = nil; tutorial.renderer.board = nil; lesson.renderer.board = nil
        return
    end
    if scene == "config" then editor:keypressed(key); return end
    if scene == "title" then title:keypressed(key); return end
    if scene == "online" then online:keypressed(key); return end
    if scene == "review" then review:keypressed(key); return end
    if scene == "intro" then intro:keypressed(key); return end
    if scene == "tutorial" then tutorial:keypressed(key); return end
    if scene == "lesson" then lesson:keypressed(key); return end
    if ui.settingsOpen then
        if key == "escape" then
            if require("src.settings").dropOpen then require("src.settings").dropOpen = false else ui.settingsOpen = false end
        end
        return
    end

    if game.free and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then          -- 자유 보드: Ctrl+Z / Ctrl+Y / Ctrl+V
        if key == "z" then game:freeUndo(); return end
        if key == "y" then game:freeRedo(); return end
        if key == "v" then
            local ok, pos = pcall(function() return require("src.coach").new(geo).N:parseBoard(require("src.clip").get() or "") end)
            if ok and pos then game:freeLoad(pos); game:notify("붙여넣었어요") else game:notify("보드 표기법을 읽지 못했어요") end
            return
        end
    end
    if game.state == "select" then
        if qmenu:isBusy() and key ~= "escape" then return end
        if key == "return" or key == "space" then garden:keyStart()
        elseif key == "escape" then if not qmenu:keypressed(key) then closeToTitle() end end
        return
    end

    if game.state == "gameover" then
        local done = game:getVictorySlide() >= 1 or (game.stalemate and game.bloomT > 1.2)
        if done and (key == "space" or key == "return" or key == "r") then toGarden() end
        return
    end

    if key == "escape" then                 -- Esc: 설정 창 (게임 정지)
        ui.menuOpen = false; ui.settingsOpen = true
        return
    end
    if game.viewOwners or not game:introDone() or game.aiLock then return end

    if key == "return" then
        if not game:confirmPin() then game:confirmTurn() end
    elseif key == "r" then
        game:resetPreview()
    elseif key == "space" then
        game:confirmTurn()
    end
end

-- .json 파일을 창에 끌어다 놓으면 config 로 불러오기
-- 창 크기를 바꿀 때: 화면비 자유가 꺼져 있으면 비율을 맞춤 (src/settings.lua)
function love.resize(w, h)
    require("src.settings").resize(w, h)
end

-- 세부 설정 값 칸에 직접 입력
function love.textinput(t)
    if scene == "config" then editor:textinput(t)
    elseif scene == "review" then review:textinput(t) end
end

function love.filedropped(file)
    local name = file:getFilename() or ""
    if name:lower():match("%.json$") then
        CIO.importDropped(file)
        if scene ~= "config" then openEditor(scene == "review" and "title" or scene) end
    end
end
