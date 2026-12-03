-- src/victory.lua
-- 승리 화면 배치 (화면 px). 렌더러(이름·TURN 이 날아오는 목표)와 UI(멘트·버튼)가 같이 씀
--   "<꽃>이 먼저 피었습니다."
--   "TURN n  [돌아보기]"
--   "[새 화원 가꾸기]"
-- 위치 설정: Config.victory

local Config = require("src.config")
local Fonts  = require("src.fonts")
local W      = require("src.widgets")

local V = {}

-- 받침 있으면 "이", 없으면 "가"
function V.josa(name)
    local last = name:match("[\224-\239][\128-\191][\128-\191]$")
    if not last then return "이" end
    local b1, b2, b3 = last:byte(1, 3)
    local code = (b1 % 16) * 4096 + (b2 % 64) * 64 + (b3 % 64)
    if code < 0xAC00 or code > 0xD7A3 then return "이" end
    return ((code - 0xAC00) % 28 ~= 0) and "이" or "가"
end

-- 오른쪽 멘트 영역 폭 (작은 창에서는 줄어듦)
function V.panelW(w) return math.min(Config.victory.panelW, w * 0.47) end

function V.layout(game, w, h, PX)
    local C = Config.victory
    local flower = game.flowers[game.winner]
    if not flower then return nil end
    local port = h > w * 1.15
    local cx = port and (w / 2) or (w - 24 - V.panelW(w) / 2)
    local nf = Fonts.getArt(1)
    local nameW, nameH = nf:getWidth(flower.name) * PX, nf:getHeight() * PX
    local sent = V.josa(flower.name) .. " 먼저 피었습니다."
    local sc = C.sentenceScale
    local sf = Fonts.get(sc)
    while sc > 1 and nameW + sf:getWidth(sent) > w - 24 do sc = sc - 1; sf = Fonts.get(sc) end     -- 좁은 화면: 한 줄에 들어가게
    local sentW = sf:getWidth(sent)
    local x1 = math.floor(cx - (nameW + sentW) / 2)
    local y1 = math.floor(h * (port and 0.60 or C.lineY))
    local turnText = "TURN " .. game.turnCount
    local tW = nf:getWidth(turnText) * PX
    local bf = Fonts.get(2)
    local rbW = W.fitWidth(bf, "돌아보기", 18)
    local y2 = y1 + nameH + C.lineGap
    local x2 = math.floor(cx - (tW + 20 + rbW) / 2)
    local y3 = y2 + nameH + C.lineGap
    local gbW = W.fitWidth(bf, "새 화원 가꾸기", 26)
    return {
        name = { x = x1, y = y1, h = nameH },
        sentence = { text = sent, x = x1 + nameW + PX, y = y1 + nameH - sf:getHeight() - PX, font = sf },
        turn = { x = x2, y = y2, text = turnText },
        review = { x = x2 + tW + 20, y = y2 + (nameH - 48) / 2, w = rbW, h = 48 },
        garden = { x = math.floor(cx - gbW / 2), y = y3, w = gbW, h = 52 },
    }
end

return V
