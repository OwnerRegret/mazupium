# 심화 스테이지 퍼즐 고르기: selfplay/adv_*.jsonl -> src/lessons_adv_data.lua
import json, glob, random, collections
import os, sys, time
os.chdir(os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))
try:
    from lupa.luajit21 import LuaRuntime
except Exception:
    from lupa import LuaRuntime
LR = LuaRuntime(unpack_returned_tuples=True)
LR.execute(r'''
unpack = unpack or table.unpack
package.path="./?.lua;"..package.path
math.atan2 = math.atan2 or function(y,x) return math.atan(y,x) end
love={timer={getTime=function() return os.clock() end}}
Geometry=require("src.geometry"); AI=require("src.ai"); Coach=require("src.coach")
geo=Geometry.new(); coach=Coach.new(geo); I=AI._internal; ctx=coach.ctx; N=coach.N
function run(co) local ok,v; repeat ok,v=coroutine.resume(co); assert(ok,v) until coroutine.status(co)=="dead"; return v end
-- 게임 안 판정과 같은 기준: 종류별로 '통과하는 수' 목록
function goodMoves(board, kind)
  local pos = N:parseBoard(board)
  local p, q = pos.p, 3 - pos.p
  local out = {}
  for _, mv in ipairs(I.moves(ctx, pos.b, p, pos.mine, pos.theirs)) do
    local nb = I.apply(ctx, pos.b, mv, p)
    if I.full(ctx, nb, p) then
      if kind == 'win' or kind == 'exact' then out[#out+1] = N:format(mv) end
    elseif kind ~= 'win' then
      local lose = I.full(ctx, nb, q) or I.canWinNow(ctx, nb, q, pos.theirs, mv.disc)
      if not lose then
        if kind == 'threat' then
          if I.canWinNow(ctx, nb, p, mv.disc, nil) then out[#out+1] = N:format(mv) end
        elseif kind ~= 'exact' then
          local r = coach:rate(pos, mv)
          if r.tag ~= 'blunder' and r.tag ~= 'mistake' then out[#out+1] = N:format(mv) end
        end
      end
    end
  end
  return out
end
''')
GM = LR.eval('goodMoves')
rnd = random.Random(20260207)
R = collections.defaultdict(list)
seen = set()
for f in sorted(glob.glob('selfplay/adv_*.jsonl')):
    for l in open(f, encoding='utf-8'):
        try: r = json.loads(l)
        except Exception: continue
        k = (r['game'], r['turn'], r['cat'], r.get('sub'))
        if k in seen: continue
        seen.add(k); R[(r['cat'], r.get('sub') or '')].append(r)

def pick(pool, k, flt=lambda r: True, key=lambda r: 0, used=None):
    """다양하게: 판마다 하나, 같은 (잠긴 원판 쌍, 말 수 구간) 은 피함. 어려운 순(key 작을수록 쉬움)으로 정렬해 돌려줌."""
    pool = [r for r in pool if flt(r)]
    rnd.shuffle(pool)
    out, games, combos = [], set(), collections.Counter()
    for _ in range(k):
        best, bs = None, None
        for r in pool:
            if r['game'] in games or r['board'] in used: continue
            c = (r.get('mine'), r.get('theirs'), r.get('pieces', 0) // 5, r.get('sub'))
            s = combos[c] * 10 + rnd.random()
            if bs is None or s < bs: best, bs = r, s
        if not best: break
        out.append(best); games.add(best['game']); used.add(best['board'])
        combos[(best.get('mine'), best.get('theirs'), best.get('pieces', 0) // 5, best.get('sub'))] += 1
    out.sort(key=key)
    return out

used = set()
S = []
def verified(rows, kind, k, maxn, key):
    """후보를 넉넉히 받아 게임 판정 기준으로 통과하는 수를 다시 세고, 정답이 maxn 개 이하인 것만 k 개 남김"""
    out = []
    t0 = time.time()
    for r in rows:
        if len(out) >= k: break
        kk = kind
        if kind == 'mixfull': kk = 'win' if r['cat'] == 'win1' else 'block'
        good = list(r['sol']) if kind == 'exact' else list(GM(r['board'], kk).values())
        if not good or len(good) > maxn: continue
        r = dict(r); r['sol'] = good[:8]; r['n'] = len(good); r['vkind'] = kk
        out.append(r)
    print('  verified', kind, len(out), '/', len(rows), '%.0fs' % (time.time() - t0), file=sys.stderr)
    out.sort(key=key)
    return out

def stage(id, name, desc, kind, rows, tag=None):
    S.append((id, name, desc, kind, rows))

nw = lambda r: r.get('nWins', 0) == 0
stage('a_finish', '실전 마무리', '실제 대국에서 나온 판.\n이길 수 있는 단 한 수를 찾아요.', 'win',
      verified(pick(R[('win1', 'place')], 5, lambda r: r['n'] <= 4, lambda r: r['pieces'], used), 'win', 2, 4, lambda r: r['pieces']) +
      verified(pick(R[('win1', 'rot')], 6, lambda r: r['n'] <= 2, lambda r: r['pieces'], used), 'win', 3, 2, lambda r: r['pieces']))
stage('a_place', '놓아서 막기', '말을 어디에 놓아야\n상대의 승리를 막을까요?', 'block',
      verified(pick(R[('block', 'place')], 40, lambda r: nw(r) and r['n'] <= 80, lambda r: 0, used), 'block', 6, 6, lambda r: -r['n']))
stage('a_rot', '돌려서 막기', '놓는 것만으론 못 막는 판.\n원판 돌리기가 답이에요.', 'block',
      verified(pick(R[('block', 'rot')], 40, lambda r: nw(r) and r['n'] <= 40, lambda r: 0, used), 'block', 6, 6, lambda r: -r['n']))
stage('a_full', '가득 찬 판', '빈 칸이 없는 마지막 싸움.\n돌려서 이기고, 돌려서 막아요.', 'mixfull',
      verified(pick(R[('win1', 'fullrot')], 6, lambda r: True, lambda r: r['n'], used), 'win', 2, 8, lambda r: r['n']) +
      verified(pick(R[('block', 'fullrot')], 30, lambda r: nw(r) and r['n'] <= 10, lambda r: 0, used), 'block', 4, 6, lambda r: -r['n']))
stage('a_lock', '잠금이 좁히는 길', '돌릴 수 없는 원판 때문에\n쓸 수 있는 수가 줄어든 판이에요.', 'lockblock',
      verified(pick(R[('lockblock', 'mine')], 40, lambda r: nw(r) and r['n'] <= 8, lambda r: 0, used), 'block', 6, 5, lambda r: -r['n']))
stage('a_threat', '위협 만들기', '막기만 하면 끌려가요.\n안전하게 두면서 승리를 노려요.', 'threat',
      verified(pick(R[('threat', '')], 30, lambda r: nw(r) and r['n'] <= 3 and r['pieces'] >= 12, lambda r: 0, used), 'threat', 6, 4, lambda r: r['pieces']))
stage('a_trap', '함정을 피해요', '좋아 보이는 수가\n사실은 지는 수인 판이에요.', 'trap',
      verified(pick(R[('trap', '')], 47, lambda r: nw(r) and r['n'] <= 300, lambda r: 0, used), 'block', 6, 120, lambda r: -r['n']))
stage('a_fork', '양수겸장 실전', '두 곳을 동시에 노려\n상대가 막을 수 없게 해요.', 'exact',
      verified(pick(R[('fork', '')] + R[('fork', 'fullrot')], 6, lambda r: True, lambda r: r['pieces'], used), 'exact', 6, 3, lambda r: r['pieces']))
stage('a_deep', '숨은 한 수', '둘 다 비슷해 보이지만\n한 수만 이기는 판이에요.', 'exact',
      pick(R[('deep', '')], 6, lambda r: True, lambda r: r['turn'], used))

def q(s): return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'
out = ['-- src/lessons_adv_data.lua (tools/adv_select.py 가 만듦. 직접 고치지 마세요)',
       '-- 심화 배우기 스테이지: 자기대국 기록(selfplay/run1)에서 뽑은 실제 국면. board = 보드 표기법, sol = 정답 예시', 'return {']
for id, name, desc, kind, rows in S:
    out.append('  { id = %s, name = %s, desc = %s, kind = %s, puzzles = {' % (q(id), q(name), q(desc), q(kind)))
    for r in rows:
        sub = r.get('sub') or ''
        k2 = kind
        if kind == 'mixfull': k2 = 'win' if r['cat'] == 'win1' else 'block'
        if kind in ('trap', 'lockblock'): k2 = kind
        sol = ', '.join(q(s) for s in r['sol'][:8])
        out.append('    { kind = %s, sub = %s, n = %d, board = %s, sol = { %s }%s },' % (
            q(k2), q(sub), r['n'], q(r['board']), sol, (', bad = ' + q(r['bad'])) if r.get('bad') else ''))
    out.append('  } },')
out.append('}')
open('src/lessons_adv_data.lua', 'w', encoding='utf-8').write('\n'.join(out) + '\n')
for id, name, desc, kind, rows in S: print(id, name, len(rows))
