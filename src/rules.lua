-- src/rules.lua
-- 규칙 (꽃 선택 화면 오른쪽 위 [규칙]에서 고름, 기록 settings.rule 에 저장)
--   two   : 전통 — 내가 직전 턴에 돌린 원판 + 상대가 방금 돌린 원판은 이번 턴에 못 돌림.
--           판이 가득 차면(25턴 무렵) 50턴까지 원판 돌리기만, 50턴이 지나면 위더메이트(무승부)
--   broom : 빗자루전 — 전통 + 판이 가득 찬 뒤 5턴마다 빗자루(각자 1개까지, 선공 25턴·후공 26턴부터).
--           빗자루로 상대 말 하나를 치우고 그 자리에 내 말을 올릴 수 있음
local Records = require("src.records")

local Rules = {}
Rules.LIST = {
    { id = "two", name = "전통",
      desc = "내가 직전에 돌린 원판과 상대가 방금 돌린 원판은 이번 턴에 잠겨요. 판이 가득 차면 50턴까지 돌리기만 하고, 그때까지 꽃이 안 피면 모두 시들어 무승부(위더메이트)." },
    { id = "broom", name = "빗자루전",
      desc = "전통 규칙에 더해, 판이 가득 찬 뒤 5턴마다 빗자루를 받아요(한 개까지). 빗자루로 상대 말 하나를 쓸어 낼 수 있어요. 쓸어 낸 칸은 내 다음 턴에 나만 놓을 수 있어요." },
}
function Rules.current() return (Records.data.settings.rule == "broom") and "broom" or "two" end
function Rules.set(id) Records.data.settings.rule = id; Records.save() end
function Rules.name(id)
    for _, r in ipairs(Rules.LIST) do if r.id == id then return r.name end end
    return "전통"
end
return Rules
