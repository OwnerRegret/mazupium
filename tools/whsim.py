#!/usr/bin/env python3
# 창고 개방 규칙 시뮬레이션 (화면 없이 lupa).
#   python3 tools/whsim.py --config tools/wh_configs.json --games 100 --out selfplay/wh1
#   config 파일: { "이름": { 규칙 매개변수... }, ... }  (tools/whsim.lua 의 spec)
import argparse, json, os, time, importlib, multiprocessing as mp, random
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))

MODULE = 'whsim'

def worker_init(module='whsim'):
    global L, SP
    lupa = None
    for name in ('lupa.luajit21', 'lupa.luajit20'):
        try: lupa = importlib.import_module(name); break
        except Exception: pass
    if lupa is None: import lupa
    os.chdir(ROOT)
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute('MODULE = "%s"' % module)
    L.execute(r'''
unpack = unpack or table.unpack
package.path = "./?.lua;./tools/?.lua;" .. package.path
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
package.loaded["src.records"] = { data = { settings = {} }, save = function() end, branchFrom = function() return { turns = {} } end }
love = { timer = { getTime = function() return os.clock() end } }
SP = require(MODULE)
''')
    SP = L.eval('SP')

def run_one(spec):
    g = json.loads(SP.playJson(json.dumps(spec)))
    g['cfg'] = spec['tag']
    return g

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--config', required=True)
    ap.add_argument('--games', type=int, default=100)
    ap.add_argument('--procs', type=int, default=2)
    ap.add_argument('--seed0', type=int, default=1)
    ap.add_argument('--a', default='decent'); ap.add_argument('--b', default='decent')
    ap.add_argument('--open', type=int, default=4)
    ap.add_argument('--out', required=True)
    ap.add_argument('--module', default='whsim')
    a = ap.parse_args()
    cfgs = json.load(open(a.config, encoding='utf8'))
    out = os.path.join(ROOT, a.out); os.makedirs(out, exist_ok=True)
    gpath = os.path.join(out, 'games.jsonl'); done = set()
    if os.path.exists(gpath):
        for line in open(gpath, encoding='utf8'):
            try:
                g = json.loads(line); done.add((g['cfg'], g['seed']))
            except Exception: pass
    specs = []
    for i in range(a.games):
        seed = a.seed0 * 100000 + i
        rg = random.Random(seed)
        op = rg.randint(2, a.open)
        for name, c in cfgs.items():
            if (name, seed) in done: continue
            sp = dict(c); sp.update(a=a.a, b=a.b, seed=seed, open=op, tag=name)
            specs.append(sp)
    random.Random(1).shuffle(specs)
    print(f'할 일 {len(specs)}판', flush=True)
    t0 = time.time(); n = 0
    with mp.Pool(a.procs, initializer=worker_init, initargs=(a.module,)) as pool, open(gpath, 'a', encoding='utf8') as f:
        for g in pool.imap_unordered(run_one, specs, chunksize=2):
            f.write(json.dumps(g, ensure_ascii=False) + '\n'); f.flush(); n += 1
            if n % 20 == 0 or n == len(specs): print(f'{n}/{len(specs)} {time.time()-t0:.0f}초', flush=True)

if __name__ == '__main__': main()
