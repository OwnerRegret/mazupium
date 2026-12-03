-- src/rules.lua
-- 규칙 (꽃 선택 화면 오른쪽 위 [규칙]에서 고름, 기록 settings.rule 에 저장)
--   two       : 전통 — 내가 직전 턴에 돌린 원판 + 상대가 방금 돌린 원판은 이번 턴에 못 돌림.
--               판이 가득 차면(25턴 무렵) 50턴까지 원판 돌리기만, 50턴이 지나면 위더메이트(무승부)
--   conv      : 이식전 — 25턴부터 매 턴 서로 다른 원판 한 개 또는 두 개를 돌림(말은 더 못 놓음).
--               25턴에 선공은 먼저 자기 말 하나를 후공의 말로 바꿔야 함(의무). 돌린 원판은 모두 보호(다음 한 턴씩 못 돌림)
--   convlite  : 이식전 라이트 — 이식전과 같되, 두 개를 돌렸으면 두 번째로 돌린 원판만 보호
--   warehouse : 창고전 — 25턴에 창고가 열리고 도구(쇠스랑·호미·빗자루)와 기력이 생김.
--               기력은 내 턴마다 2턴에 한 번 +1(처음 25턴/26턴에 1), 최대 3. 도구는 한 턴에 여러 개 함께 쓸 수 있음
--               쇠스랑(기력 2): 이번 턴 모든 잠금 무시 / 호미(3): 서로 다른 원판 두 개 돌리기 / 빗자루(1): 놓을 빈칸이 없을 때 상대 말 하나를 쓸어 냄
--   (예전 빗자루전 "broom" 은 없어짐 — 옛 기록·설정은 전통으로 다룸)
local Records = require("src.records")

local Rules = {}
Rules.LIST = {
    { id = "two", name = "전통",
      desc = "내가 직전에 돌린 원판과 상대가 방금 돌린 원판은 이번 턴에 잠겨요. 판이 가득 차면 50턴까지 돌리기만 하고, 그때까지 꽃이 안 피면 모두 시들어 무승부(위더메이트)." },
    { id = "conv", name = "이식전",
      desc = "전통 규칙에, 판이 가득 찬 25턴부터 매 턴 서로 다른 원판을 한 개 또는 두 개 돌려요. 25턴에 선공은 먼저 자기 말 하나를 상대 말로 바꿔야 해요(의무). 돌린 원판은 모두 다음 한 턴씩 잠겨요." },
    { id = "convlite", name = "이식전 라이트",
      desc = "이식전과 같지만, 원판을 두 개 돌렸을 땐 두 번째로 돌린 원판만 잠겨요." },
    { id = "warehouse", name = "창고전",
      desc = "25턴에 창고가 열려요. 내 턴마다 2턴에 한 번 기력이 하나씩 차요(최대 3). 쇠스랑(2)은 모든 잠금 무시, 호미(3)는 서로 다른 원판 두 개 돌리기, 빗자루(1)는 놓을 빈칸이 없을 때 상대 말 하나 쓸어 내기예요. 한 턴에 함께 쓸 수 있어요." },
}
local KNOWN = {}
for _, r in ipairs(Rules.LIST) do KNOWN[r.id] = true end

-- 저장된/기록된 규칙 id 를 지금 있는 규칙으로 (없어진 빗자루전은 전통)
function Rules.norm(id) return KNOWN[id] and id or "two" end
function Rules.current() return Rules.norm(Records.data.settings.rule) end
function Rules.set(id) Records.data.settings.rule = Rules.norm(id); Records.save() end
function Rules.name(id)
    for _, r in ipairs(Rules.LIST) do if r.id == id then return r.name end end
    return "전통"
end

-- 25턴부터 규칙이 달라지는 판인가 (이식전·이식전 라이트·창고전)
function Rules.late(id) return id == "conv" or id == "convlite" or id == "warehouse" end

-- 창고전 수치 (시뮬레이터 tools/toolsim.lua 의 타입5)
Rules.WH = {
    START = 25,                                   -- 이 턴부터 창고가 열림 (기력 충전 시작)
    EVERY = 2,                                    -- 내 턴 2번에 한 번 +1
    CAP = 3,                                      -- 최대 기력
    COST = { fork = 2, hoe = 3, broom = 1 },
    ORDER = { "fork", "hoe", "broom" },
    NAME = { fork = "쇠스랑", hoe = "호미", broom = "빗자루" },
    DESC = {
        fork = "이번 턴 모든 잠금을 무시하고 원판을 돌려요.",
        hoe = "서로 다른 원판 두 개를 돌려요.",
        broom = "놓을 빈칸이 없을 때, 상대 말 하나를 쓸어 내요. 그 칸은 내 다음 턴에 나만 놓을 수 있어요.",
    },
}
return Rules
