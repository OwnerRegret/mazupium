#!/usr/bin/env python3
# 인공지능끼리 시합: python tools/match.py --a pro --b decent --games 20 [--b-persona 7] [--procs 3] [--elf-budget 2.2]
#   선후공을 반씩 나눠 두고, 첫 2~6수는 무작위. 결과: A 입장 이김/비김/짐
import argparse, json, os, sys, time, random, multiprocessing as mp
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import selfplay as S

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--a', required=True); ap.add_argument('--b', required=True)
    ap.add_argument('--a-persona', type=int, default=1); ap.add_argument('--b-persona', type=int, default=1)
    ap.add_argument('--games', type=int, default=20)
    ap.add_argument('--procs', type=int, default=3)
    ap.add_argument('--seed0', type=int, default=500)
    ap.add_argument('--elf-budget', type=float, default=2.2)
    ap.add_argument('--pro-budget', type=float, default=0.3)
    ap.add_argument('--out', default='')
    a = ap.parse_args()
    specs = []
    for i in range(a.games):
        rng = random.Random(a.seed0 + i)
        first_a = (i % 2 == 0)
        sp = dict(seed=a.seed0 * 100 + i, open=rng.randint(2, 6), analyze=False, elfBudget=a.elf_budget, proBudget=a.pro_budget)
        if first_a: sp.update(a=a.a, b=a.b, pa=a.a_persona, pb=a.b_persona)
        else:       sp.update(a=a.b, b=a.a, pa=a.b_persona, pb=a.a_persona)
        sp['A_first'] = 1 if first_a else 0
        specs.append(sp)
    t0 = time.time(); w = d = l = 0; turns = []; recs = []
    with mp.Pool(a.procs, initializer=S.worker_init) as pool:
        for sp, g in zip(specs, pool.imap(S.run_one, [{k: v for k, v in sp.items() if k != 'A_first'} for sp in specs])):
            me = 1 if sp['A_first'] else 2
            r = 'D' if g['winner'] == 0 else ('W' if g['winner'] == me else 'L')
            w += r == 'W'; d += r == 'D'; l += r == 'L'; turns.append(g['n'])
            recs.append(dict(A_first=sp['A_first'], res=r, n=g['n'], ending=g['ending'], sec=g['sec']))
    n = a.games
    print(f"{a.a}{'/'+str(a.a_persona) if a.a=='artist' else ''} vs {a.b}{'/'+str(a.b_persona) if a.b=='artist' else ''}: "
          f"{a.a} 이김 {w}, 비김 {d}, 짐 {l}  (승점 {(w+0.5*d)/n*100:.0f}%, 평균 {sum(turns)/n:.0f}턴, {time.time()-t0:.0f}초)")
    if a.out:
        os.makedirs(os.path.join(S.ROOT, os.path.dirname(a.out)), exist_ok=True)
        json.dump(recs, open(os.path.join(S.ROOT, a.out), 'w'), ensure_ascii=False)

if __name__ == '__main__':
    mp.freeze_support(); main()
