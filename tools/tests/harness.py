# lupa 시험 공통 머리 (LÖVE 없이 순수 Lua 모듈을 시험). 사용: from harness import L, run_lua
import lupa, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
os.chdir(ROOT)
L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
unpack = unpack or table.unpack
package.path="./?.lua;"..package.path
math.atan2 = math.atan2 or function(y,x) return math.atan(y,x) end   -- LuaJIT 에는 atan2 가 있음
package.loaded["src.records"]={data={settings={}},save=function() end,branchFrom=function() return {turns={}} end}
love={timer={getTime=function() return os.clock() end}}
Geometry=require("src.geometry"); AI=require("src.ai"); Coach=require("src.coach"); Notation=require("src.notation")
geo=Geometry.new(); I=AI._internal; coach=Coach.new(geo); ctx=coach.ctx; N=coach.N
function run(co) local ok,v; repeat ok,v=coroutine.resume(co); assert(ok,v) until coroutine.status(co)=="dead"; return v end
''')
def run_lua(code): L.execute(code)
