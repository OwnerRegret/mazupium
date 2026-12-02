-- src/json.lua
-- 아주 작은 JSON 인코더/디코더 (config 저장용). 키는 정렬해서 보기 좋게 출력합니다.

local json = {}

local function isArray(t)
    if type(t) ~= "table" then return false end
    local n = #t
    if n == 0 then return next(t) == nil and false end
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then return false end
    end
    return true
end
json.isArray = isArray

local function esc(s)
    return s:gsub('[%c"\\]', function(c)
        local m = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
        return m[c] or string.format("\\u%04x", c:byte())
    end)
end

local function num(v)
    if v ~= v or v == math.huge or v == -math.huge then return "0" end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    local s = string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", "")
    return s
end

function json.encode(v, indent, cur)
    indent = indent or "  "; cur = cur or ""
    local t = type(v)
    if t == "nil" then return "null"
    elseif t == "boolean" then return tostring(v)
    elseif t == "number" then return num(v)
    elseif t == "string" then return '"' .. esc(v) .. '"'
    elseif t == "table" then
        local nxt = cur .. indent
        if isArray(v) then
            local simple = true
            for _, x in ipairs(v) do if type(x) == "table" then simple = false end end
            local parts = {}
            for _, x in ipairs(v) do parts[#parts + 1] = json.encode(x, indent, nxt) end
            if simple then return "[" .. table.concat(parts, ", ") .. "]" end
            return "[\n" .. nxt .. table.concat(parts, ",\n" .. nxt) .. "\n" .. cur .. "]"
        end
        local keys = {}
        for k, x in pairs(v) do
            if type(x) ~= "function" then keys[#keys + 1] = tostring(k) end
        end
        if #keys == 0 then return "{}" end
        table.sort(keys)
        local parts = {}
        for _, k in ipairs(keys) do
            parts[#parts + 1] = '"' .. esc(k) .. '": ' .. json.encode(v[k], indent, nxt)
        end
        return "{\n" .. nxt .. table.concat(parts, ",\n" .. nxt) .. "\n" .. cur .. "}"
    end
    return "null"
end

function json.decode(str)
    local pos = 1
    local function ws() pos = str:find("[^ \t\r\n]", pos) or (#str + 1) end
    local function err(m) error("JSON 오류 (" .. pos .. "번째 글자): " .. m, 0) end
    local value
    local function str_()
        pos = pos + 1
        local out = {}
        while true do
            local c = str:sub(pos, pos)
            if c == "" then err("문자열이 닫히지 않음") end
            if c == '"' then pos = pos + 1; break end
            if c == "\\" then
                local n = str:sub(pos + 1, pos + 1)
                local m = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
                if n == "u" then
                    local code = tonumber(str:sub(pos + 2, pos + 5), 16) or 63
                    if code < 128 then out[#out + 1] = string.char(code)
                    elseif code < 2048 then out[#out + 1] = string.char(192 + math.floor(code / 64), 128 + code % 64)
                    else out[#out + 1] = string.char(224 + math.floor(code / 4096), 128 + math.floor(code / 64) % 64, 128 + code % 64) end
                    pos = pos + 6
                else
                    out[#out + 1] = m[n] or n; pos = pos + 2
                end
            else
                out[#out + 1] = c; pos = pos + 1
            end
        end
        return table.concat(out)
    end
    function value()
        ws()
        local c = str:sub(pos, pos)
        if c == "{" then
            pos = pos + 1; local t = {}
            ws()
            if str:sub(pos, pos) == "}" then pos = pos + 1; return t end
            while true do
                ws(); if str:sub(pos, pos) ~= '"' then err("키가 필요함") end
                local k = str_(); ws()
                if str:sub(pos, pos) ~= ":" then err("':' 가 필요함") end
                pos = pos + 1
                t[k] = value(); ws()
                local d = str:sub(pos, pos); pos = pos + 1
                if d == "}" then return t end
                if d ~= "," then err("',' 또는 '}' 가 필요함") end
            end
        elseif c == "[" then
            pos = pos + 1; local t = {}
            ws()
            if str:sub(pos, pos) == "]" then pos = pos + 1; return t end
            while true do
                t[#t + 1] = value(); ws()
                local d = str:sub(pos, pos); pos = pos + 1
                if d == "]" then return t end
                if d ~= "," then err("',' 또는 ']' 가 필요함") end
            end
        elseif c == '"' then return str_()
        elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
        else
            local s, e = str:find("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
            if not s then err("알 수 없는 값") end
            pos = e + 1
            return tonumber(str:sub(s, e))
        end
    end
    local ok, res = pcall(value)
    if not ok then return nil, res end
    return res
end

return json
