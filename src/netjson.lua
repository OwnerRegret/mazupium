-- src/json.lua  작은 JSON 읽기/쓰기 (온라인 통신용). 배열은 1..n 연속 숫자 키 표, 빈 표는 배열 [] 로 씀
local J = {}

local esc = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t', ['\b'] = '\\b', ['\f'] = '\\f' }
local function quote(s)
    return '"' .. s:gsub('[%c"\\]', function(c) return esc[c] or string.format("\\u%04x", c:byte()) end) .. '"'
end

local function isArray(t)
    local n = 0
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
        n = math.max(n, k)
    end
    for i = 1, n do if t[i] == nil then return false end end
    return true, n
end

local function enc(v, out)
    local ty = type(v)
    if ty == "nil" then out[#out + 1] = "null"
    elseif ty == "boolean" then out[#out + 1] = v and "true" or "false"
    elseif ty == "number" then
        if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "0"
        elseif v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = string.format("%d", v)
        else out[#out + 1] = string.format("%.14g", v) end
    elseif ty == "string" then out[#out + 1] = quote(v)
    elseif ty == "table" then
        local arr, n = isArray(v)
        if arr then
            out[#out + 1] = "["
            for i = 1, n do if i > 1 then out[#out + 1] = "," end; enc(v[i], out) end
            out[#out + 1] = "]"
        else
            out[#out + 1] = "{"
            local first = true
            local keys = {}
            for k in pairs(v) do keys[#keys + 1] = tostring(k) end
            table.sort(keys)
            for _, k in ipairs(keys) do
                local val = v[k]
                if val == nil then val = v[tonumber(k)] end
                if val ~= nil then
                    if not first then out[#out + 1] = "," end
                    first = false
                    out[#out + 1] = quote(k); out[#out + 1] = ":"; enc(val, out)
                end
            end
            out[#out + 1] = "}"
        end
    else out[#out + 1] = "null" end
end

function J.encode(v) local out = {}; enc(v, out); return table.concat(out) end

local function utf8char(cp)
    if cp < 0x80 then return string.char(cp)
    elseif cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
    elseif cp < 0x10000 then return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
    else return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64) end
end

-- 읽기: 성공하면 값, 실패하면 nil, 오류글
function J.decode(s)
    local i = 1
    local function ws() i = s:find("[^ \t\r\n]", i) or #s + 1 end
    local val
    local function err(m) error(m .. " (" .. i .. ")", 0) end
    local function str()
        i = i + 1
        local buf = {}
        while true do
            local c = s:sub(i, i)
            if c == "" then err("문자열이 닫히지 않았어요") end
            if c == '"' then i = i + 1; return table.concat(buf) end
            if c == "\\" then
                local n = s:sub(i + 1, i + 1)
                if n == "u" then
                    local cp = tonumber(s:sub(i + 2, i + 5), 16) or err("\\u 오류")
                    i = i + 6
                    if cp >= 0xD800 and cp < 0xDC00 and s:sub(i, i + 1) == "\\u" then
                        local lo = tonumber(s:sub(i + 2, i + 5), 16)
                        if lo and lo >= 0xDC00 and lo < 0xE000 then cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00); i = i + 6 end
                    end
                    buf[#buf + 1] = utf8char(cp)
                else
                    local m = ({ n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ["/"] = "/", ["\\"] = "\\", ['"'] = '"' })[n]
                    if not m then err("알 수 없는 이스케이프") end
                    buf[#buf + 1] = m; i = i + 2
                end
            else
                local j = s:find('["\\]', i) or #s + 1
                buf[#buf + 1] = s:sub(i, j - 1); i = j
            end
        end
    end
    function val()
        ws()
        local c = s:sub(i, i)
        if c == "{" then
            i = i + 1; local t = {}
            ws(); if s:sub(i, i) == "}" then i = i + 1; return t end
            while true do
                ws(); if s:sub(i, i) ~= '"' then err("키가 필요해요") end
                local k = str(); ws()
                if s:sub(i, i) ~= ":" then err(": 가 필요해요") end
                i = i + 1; t[k] = val(); ws()
                local d = s:sub(i, i); i = i + 1
                if d == "}" then return t elseif d ~= "," then err(", 또는 } 가 필요해요") end
            end
        elseif c == "[" then
            i = i + 1; local t = {}
            ws(); if s:sub(i, i) == "]" then i = i + 1; return t end
            while true do
                t[#t + 1] = val(); ws()
                local d = s:sub(i, i); i = i + 1
                if d == "]" then return t elseif d ~= "," then err(", 또는 ] 가 필요해요") end
            end
        elseif c == '"' then return str()
        elseif s:sub(i, i + 3) == "true" then i = i + 4; return true
        elseif s:sub(i, i + 4) == "false" then i = i + 5; return false
        elseif s:sub(i, i + 3) == "null" then i = i + 4; return nil
        else
            local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
            if not num or num == "" then err("읽을 수 없는 글자") end
            i = i + #num; return tonumber(num)
        end
    end
    local ok, v = pcall(val)
    if not ok then return nil, v end
    return v
end

return J
