from harness import L
L.execute(r'''
local Lessons=require("src.lessons")
local bad,n=0,0
for _,Ls in ipairs(Lessons.list) do
  local B=Lessons.BOARDS[Ls.id]
  local b={} for c=1,24 do b[c]=0 end
  for _,c in ipairs(B.red) do b[c]=1 end for _,c in ipairs(B.blue) do b[c]=2 end
  for _,mv in ipairs(I.moves(ctx,b,1,nil,nil)) do
    local t=N:format(mv); local m2=N:parseMove(t); n=n+1
    -- 같은 칸·같은 원판·같은 회전인지 (회전 없는 수는 disc 없음)
    if not m2 or m2.cell~=mv.cell or m2.disc~=mv.disc or (m2.steps or 0)~=(mv.steps or 0) then bad=bad+1 if bad<4 then print("불일치",t) end end
  end
  local pos={b=b,p=1,turn=13,mine=(B.lock and B.lock) or nil}
  local s=N:formatBoard(pos); local p2,w=N:parseBoard(s)
  for c=1,24 do if p2.b[c]~=b[c] then bad=bad+1 print("판 왕복 불일치",Ls.id,c) break end end
  if #w>0 then print("경고",Ls.id,w[1]) end
  if p2.mine~=pos.mine then print("결계 불일치",Ls.id) bad=bad+1 end
end
print("수",n,"불일치",bad)
local s=N:formatSetup(N:setup("r:0d,1d; b:3a; lock:r3,b5")) print(s)
''')
