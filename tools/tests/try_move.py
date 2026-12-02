# 사용: python3 tools/tests/try_move.py "r:0d,...; b:...; lock:r5" "1c-0<2" ["1c-0<1" ...]
import sys
from harness import L
setup=sys.argv[1]; moves=sys.argv[2:]
L.globals().SETUP=setup
for i,m in enumerate(moves): L.execute('MOVES = MOVES or {}; MOVES[%d]=%r'%(i+1,m)) if False else None
L.execute('MOVES={}')
for i,m in enumerate(moves): L.execute('MOVES[%d]=[[%s]]'%(i+1,m))
L.execute(r'''
local pos,err=N:setup(SETUP) assert(pos,err)
local B=coach:best(pos)
print("최선:",N:format(B.mv),"점수",B.score)
for _,t in ipairs(MOVES) do
  local mv,e=N:parseMove(t) assert(mv,e)
  local ex=coach:explain(pos,mv,false)
  print("== "..t.."  →",ex.name,"손실",ex.rate.loss)
  for _,l in ipairs(ex.lines) do print("   "..l) end
  local q=coach:explain(pos,mv,false,{quiet=true})
  print("   [quiet]",table.concat(q.lines," / "))
end
''')
