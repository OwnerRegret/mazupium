# 심화 스테이지 후보 찾기: python3 tools/adv_mine.py selfplay/run1 --from 0 --to 200 --per 10 --out selfplay/adv_cands.jsonl
import sys, os, json, random, argparse, time
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
os.chdir(ROOT)
try:
    from lupa.luajit21 import LuaRuntime
except Exception:
    from lupa import LuaRuntime
ap = argparse.ArgumentParser()
ap.add_argument('src'); ap.add_argument('--from', dest='a', type=int, default=0); ap.add_argument('--to', dest='b', type=int, default=10**9)
ap.add_argument('--per', type=int, default=10); ap.add_argument('--out', default='selfplay/adv_cands.jsonl'); ap.add_argument('--fork', type=int, default=1)
ap.add_argument('--budget', type=float, default=150); ap.add_argument('--only', default=None, help='채굴할 판 번호 목록(json 배열) 파일')
a = ap.parse_args()
L = LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
unpack = unpack or table.unpack
package.path="./?.lua;"..package.path
math.atan2 = math.atan2 or function(y,x) return math.atan(y,x) end
love={timer={getTime=function() return os.clock() end}}
Geometry=require("src.geometry"); AI=require("src.ai"); Coach=require("src.coach")
geo=Geometry.new(); coach=Coach.new(geo); I=AI._internal; ctx=coach.ctx; N=coach.N
''')
mine = L.eval('loadfile("tools/adv_mine.lua")')(L.eval('I'), L.eval('N'), L.eval('ctx'))
games = [json.loads(l) for l in open(os.path.join(a.src, 'games.jsonl'), encoding='utf-8')]
done = set()
if os.path.exists(a.out):
    for l in open(a.out, encoding='utf-8'):
        try: done.add(json.loads(l)['game'])
        except Exception: pass
t0 = time.time(); nG = nC = 0
fmtb = L.eval('function(pos, p) return N:formatBoard({ b = pos.b, p = p, mine = pos.mine, theirs = pos.theirs }) end')
def tolua(lst): return L.table_from(lst)
with open(a.out, 'a', encoding='utf-8') as out:
    order = json.load(open(a.only)) if a.only else list(range(a.a, min(a.b, len(games))))
    for gi in order:
        if gi in done: continue
        if time.time() - t0 > a.budget: break
        g = games[gi]
        mvs = [t['mv'] for t in g['turns']]; ps = [t['p'] for t in g['turns']]
        poss = mine.replay(tolua(mvs), tolua(ps))
        n = len(mvs)
        rnd = random.Random(g['seed'])
        idx = [t for t in range(5, n + 1) if poss[t]]
        rnd.shuffle(idx)
        for t in idx[:a.per]:
            pos = poss[t]
            r = mine.classify(pos, bool(a.fork))
            for c in r.cats.values():
                rec = {'game': gi, 'turn': t, 'cat': c.cat, 'sub': c.sub, 'p': pos.p, 'board': fmtb(pos, pos.p),
                       'mine': pos.mine, 'theirs': pos.theirs, 'sol': list(c.sol.values()) if c.sol else [],
                       'n': c.n, 'total': r.total, 'nWins': r.nWins, 'nSafe': r.nSafe, 'pieces': r.pieces, 'full': bool(r.full)}
                if c.bad: rec['bad'] = c.bad
                if c.freed: rec['freed'] = c.freed
                out.write(json.dumps(rec, ensure_ascii=False) + '\n'); nC += 1
        # 깊은 분석에서 '숨은 최선 수' (둔 수는 비김, 최선은 이김)
        for t in range(1, n + 1):
            d = g['turns'][t - 1].get('deep')
            if d and d.get('bestEnd') == 1 and d.get('playedEnd') == 0 and poss[t] and d.get('bestMv'):
                pos = poss[t]
                rec = {'game': gi, 'turn': t, 'cat': 'deep', 'sub': '', 'p': pos.p, 'board': fmtb(pos, pos.p), 'mine': pos.mine,
                       'theirs': pos.theirs, 'sol': [d['bestMv']], 'bestPv': d.get('bestPv'), 'played': g['turns'][t - 1]['mv'], 'n': 1}
                out.write(json.dumps(rec, ensure_ascii=False) + '\n'); nC += 1
        nG += 1
print(f'games {nG} cands {nC} time {time.time()-t0:.0f}s next {gi+1}')
