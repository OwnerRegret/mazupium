-- conf.lua
-- LÖVE (Love2D 11.x) 설정 — 마주피움 (Mazupium)

function love.conf(t)
    t.identity = "mazupium"     -- 저장 폴더 이름 (exe: %APPDATA%\mazupium, love.exe 로 실행: %APPDATA%\LOVE\mazupium)
    t.version = "11.4"
    t.window.title = "마주피움 (Mazupium)"
    t.window.width = 1280
    t.window.height = 720
    t.window.minwidth = 960
    t.window.minheight = 540     -- 크기는 설정의 [화면] (기본 자동)
    t.window.resizable = true
    t.window.msaa = 4
    t.window.vsync = 1
    t.window.highdpi = true

    -- Unused modules disabled for fast startup
    t.modules.audio = false
    t.modules.joystick = false
    t.modules.physics = false
    t.modules.sound = false
    t.modules.touch = false
    t.modules.video = false
end
