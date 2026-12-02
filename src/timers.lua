-- src/timers.lua
-- 턴 타이머 (꽃 선택 화면 오른쪽 위 [타이머]에서 고름, 기록 settings.timer 에 저장)
--   clock : 체스 시계 — 각자 정해진 시간. 내 차례에만 줄어들고, 다 쓰면 시간패
--   turn  : 턴 타이머 — 매 턴 같은 시간으로 새로 시작. [연장 10초]를 허용하면 시간이 다 됐을 때 그 턴에 10초를 더 받음
--   둘 다 시간을 다 쓰면 시간패 (승리 화면 위에 "<꽃> TIME OUT!")
local Records = require("src.records")

local Timers = {}
Timers.LIST = {
    { id = "off",     kind = nil,     sec = 0,   name = "없음" },
    { id = "clock3",  kind = "clock", sec = 180, name = "3분" },
    { id = "clock5",  kind = "clock", sec = 300, name = "5분" },
    { id = "clock10", kind = "clock", sec = 600, name = "10분" },
    { id = "turn15",  kind = "turn",  sec = 15,  name = "15초" },
    { id = "turn30",  kind = "turn",  sec = 30,  name = "30초" },
    { id = "turn60",  kind = "turn",  sec = 60,  name = "60초" },
}
Timers.KIND = {
    clock = { name = "체스 시계", desc = "각자 할당된 시간을 내 차례에만 써요. 다 쓰면 시간패." },
    turn  = { name = "턴 타이머", desc = "매 턴 같은 시간으로 새로 시작해요. 다 쓰면 시간패. 연장을 허용하면 시간이 다 됐을 때 그 턴에 10초를 더 받아요." },
}
Timers.EXTRA = 10
function Timers.extraOn() return Records.data.settings.timerExtra == true end
function Timers.setExtra(on) Records.data.settings.timerExtra = on and true or false; Records.save() end
function Timers.get(id)
    for _, t in ipairs(Timers.LIST) do if t.id == id then return t end end
    return Timers.LIST[1]
end
function Timers.current() return Timers.get(Records.data.settings.timer).id end
function Timers.set(id) Records.data.settings.timer = id; Records.save() end
function Timers.label(id)
    local t = Timers.get(id)
    if not t.kind then return "없음" end
    local s = Timers.KIND[t.kind].name .. " " .. t.name
    if t.kind == "turn" and Timers.extraOn() then s = s .. " +10" end
    return s
end
-- 메뉴 버튼에 쓰는 짧은 이름: "없음" / "5분" / "15초" / "15초+10"
function Timers.short(id)
    local t = Timers.get(id)
    if not t.kind then return "없음" end
    if t.kind == "turn" and Timers.extraOn() then return t.name .. "+10" end
    return t.name
end
function Timers.fmt(sec)
    sec = math.max(0, sec)
    if sec < 10 then return string.format("%.1f", sec) end
    local s = math.ceil(sec)
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end
return Timers
