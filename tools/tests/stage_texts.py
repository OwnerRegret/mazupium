from harness import run_lua
run_lua(r'''
local Lessons=require("src.lessons")
for i,Ls in ipairs(Lessons.list) do
  local B=Lessons.BOARDS[Ls.id]
  local owners={} for _,c in ipairs(B.red) do owners[c]=1 end for _,c in ipairs(B.blue) do owners[c]=2 end
  local b={} for c=1,24 do b[c]=owners[c] or 0 end
  local pos={b=b,p=1,mine=nil,theirs=nil,turn=2*#B.red+1}
  if B.lock then pos.mine=B.lock end
  print(i,Ls.id,N:formatSetup(pos))
end
''')
