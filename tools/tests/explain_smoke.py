import time
from harness import L
L.execute(r'''
for _,m in ipairs{"src.lessons","src.coach_text","src.coach_ui","src.tutorial"} do
  local ok,e=pcall(require,m) print(m,ok,ok and "" or e)
end
local Lessons=require("src.lessons")
local n,err=0,0
for i,Ls in ipairs(Lessons.list) do
  local B=Lessons.BOARDS[Ls.id]
  local o={} for _,c in ipairs(B.red) do o[c]=1 end for _,c in ipairs(B.blue) do o[c]=2 end
  local b={} for c=1,24 do b[c]=o[c] or 0 end
  local pos={b=b,p=1,mine=nil,theirs=nil,turn=13,owners=o}
  local ms=I.moves(ctx,b,1,nil,nil)
  local t0=os.clock()
  for k=1,#ms,math.max(1,#ms//4) do
    local ok,e=pcall(function() coach:explain(pos,ms[k],false) end)
    n=n+1; if not ok then err=err+1; print("ERR",Ls.id,e) end
  end
  print(Ls.id,"ok",#ms,string.format("%.1fs",os.clock()-t0))
end
print("explain calls",n,"errors",err)
''')
