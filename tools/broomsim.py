#!/usr/bin/env python3
# 빗자루전 AI 대국 (화면 없이 lupa).  python3 tools/broomsim.py --games 1000 --a decent --b decent --rule broom --out selfplay/broom_dd
#   같은 (규칙, 시드) 는 건너뜀 → 이어 돌릴 수 있음.  출력: <out>/games.jsonl
import argparse, json, os, time, importlib, multiprocessing as mp
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))

def worker_init():
    global L, SP
    lupa = None
    for name in ('lupa.luajit21', 'lupa.luajit20'):
        try: lupa = importlib.import_module(name); break
        except Exception: pass
    if lupa is None: import lupa
    os.chdir(ROOT)
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute(r'''
unpack = unpack or table.unpack
package.path = "./?.lua;./tools/?.lua;" .. package.path
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
package.loaded["src.records"] = { data = { settings = {} }, save = function() end, branchFrom = function() return { turns = {} } end }
love = { timer = { getTime = function() return os.clock() end } }
SP = require("broomsim")
''')
    SP = L.eval('SP')

def run_one(spec):
    return json.loads(SP.playGame(L.table(**spec)))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--games', type=int, default=100)
    ap.add_argument('--a', default='decent'); ap.add_argument('--b', default='decent')
    ap.add_argument('--rule', default='broom')
    ap.add_argument('--procs', type=int, default=2)
    ap.add_argument('--seed0', type=int, default=1)
    ap.add_argument('--open', type=int, default=4, help='무작위 시작 수의 최대(2~이 값 사이 추첨)')
    ap.add_argument('--budget', type=float, default=0)
    ap.add_argument('--proBudget', type=float, default=0.1)
    ap.add_argument('--start', type=int, default=25); ap.add_argument('--every', type=int, default=5)
    ap.add_argument('--eps', type=float, default=0.0, help='한 수마다 무작위 실수를 둘 확률')
    ap.add_argument('--styles', action='store_true', help='판마다 성격을 무작위로')
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    out = os.path.join(ROOT, a.out); os.makedirs(out, exist_ok=True)
    gpath = os.path.join(out, 'games.jsonl'); done = set()
    if os.path.exists(gpath):
        for line in open(gpath, encoding='utf8'):
            try: done.add(json.loads(line)['seed'])
            except Exception: pass
    import random
    specs = []
    for i in range(a.games):
        seed = a.seed0 * 100000 + i
        if seed in done: continue
        rg = random.Random(seed)
        sp = dict(a=a.a, b=a.b, rule=a.rule, seed=seed, open=rg.randint(2, a.open), proBudget=a.proBudget, start=a.start, every=a.every, eps=a.eps)
        if a.styles:
            st = ['balance', 'attack', 'defense', 'cross', 'collect']
            sp['sa'] = rg.choice(st); sp['sb'] = rg.choice(st)
            if sp['sa'] == 'balance': del sp['sa']
            if sp['sb'] == 'balance': del sp['sb']
        specs.append(sp)
    print(f'할 일 {len(specs)}판', flush=True)
    t0 = time.time(); n = 0
    with mp.Pool(a.procs, initializer=worker_init) as pool, open(gpath, 'a', encoding='utf8') as f:
        for g in pool.imap_unordered(run_one, specs):
            f.write(json.dumps(g, ensure_ascii=False) + '\n'); f.flush(); n += 1
            if n % 20 == 0 or n == len(specs): print(f'{n}/{len(specs)} {time.time()-t0:.0f}초', flush=True)
            if a.budget and time.time() - t0 > a.budget: pool.terminate(); break

if __name__ == '__main__': main()
