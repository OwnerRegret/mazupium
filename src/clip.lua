-- src/clip.lua  클립보드: 웹에서는 브라우저 다리(Net)를 통해, 나머지는 LÖVE 기본 기능
local Net = require("src.net")
local Clip = {}
function Clip.get() if Net.web then return "" end return love.system.getClipboardText() or "" end
function Clip.set(text) if Net.web then Net.copy(text) else love.system.setClipboardText(text) end end
return Clip
