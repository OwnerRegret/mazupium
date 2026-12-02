#!/usr/bin/env python3
# AI 자기대국 실행기 (화면 없이 lupa 로 ai/coach 만 사용).  계획: AI_자기대국_계획.md
#   python3 tools/selfplay.py --games 2 --levels novice,apprentice,decent,pro --procs 3 --out selfplay/pilot
#   --levels 의 모든 (선공, 후공) 조합을 --games 판씩. 같은 (조합, 시드) 는 건너뜀 → 중간에 멈춰도 이어서 돌릴 수 있음
#   출력: <out>/games.jsonl (한 판 한 줄), <out>/summary.md
import argparse, json, os, sys, time, itertools, collections, random, multiprocessing as mp

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))

def worker_init():
    global L, SP
    lupa = None
    for name in ('lupa.luajit21', 'lupa.luajit20'):        # 게임(LÖVE)과 같은 LuaJIT 가 있으면 그걸 씀 (더 빠르고 같은 동작)
        try:
            import importlib
            lupa = importlib.import_module(name); break
        except Exception:
            pass
    if lupa is None:
        import lupa
    os.chdir(ROOT)
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute(r'''
unpack = unpack or table.unpack
package.path = "./?.lua;./tools/?.lua;" .. package.path
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
package.loaded["src.records"] = { data = { settings = {} }, save = function() end, branchFrom = function() return { turns = {} } end }
love = { timer = { getTime = function() return os.clock() end } }
SP = require("selfplay")
''')
    SP = L.eval('SP')

# 단계·성격 추첨 (--mix). 균형·공격·수비를 많이, 회전은 적게(초보 위주), 따라쟁이는 제외
LEVEL_W = {'novice': 0.20, 'apprentice': 0.25, 'decent': 0.30, 'pro': 0.25}
STYLE_W = {
    'novice':     {'balance': .28, 'attack': .22, 'defense': .20, 'cross': .07, 'collect': .08, 'rot': .15},
    'apprentice': {'balance': .32, 'attack': .22, 'defense': .22, 'cross': .08, 'collect': .08, 'rot': .08},
    'decent':     {'balance': .36, 'attack': .22, 'defense': .22, 'cross': .08, 'collect': .08, 'rot': .04},
    'pro':        {'balance': .38, 'attack': .22, 'defense': .22, 'cross': .08, 'collect': .08, 'rot': .02},
}
def draw_style(rng, lv):
    w = STYLE_W[lv]
    return rng.choices(list(w), weights=list(w.values()))[0]

LOW_W = {'novice': 0.20, 'apprentice': 0.30, 'decent': 0.50}      # pro 가 없는 판의 단계 추첨

def mix_spec(i, seed0, pro_ratio=0.35, opts=None):
    """i 번째 판의 설정. (seed0, i) 로 항상 같은 결과 → 중간에 멈췄다 이어 돌릴 수 있음.
    pro 는 decent 와만 겨룸 (선후공은 무작위). 나머지는 novice/apprentice/decent 끼리."""
    rng = random.Random(seed0 * 1000003 + i)
    if rng.random() < pro_ratio:
        la, lb = ('pro', 'decent') if rng.random() < 0.5 else ('decent', 'pro')
    else:
        la = rng.choices(list(LOW_W), weights=list(LOW_W.values()))[0]
        lb = rng.choices(list(LOW_W), weights=list(LOW_W.values()))[0]
    sa = 'balance' if la == 'pro' else draw_style(rng, la)       # pro 는 끝까지 둬 보는 방식이라 성격이 안 먹음
    sb = 'balance' if lb == 'pro' else draw_style(rng, lb)
    sp = dict(a=la, b=lb, seed=seed0 * 100000 + i, pa=1, pb=1, open=rng.randint(2, 6))
    if sa != 'balance': sp['sa'] = sa
    if sb != 'balance': sp['sb'] = sb
    if opts: sp.update(opts)
    return sp

def mix_specs(n, seed0, pro_ratio=0.35, opts=None):
    return [mix_spec(i, seed0, pro_ratio, opts) for i in range(n)]

def run_one(spec):
    lua_spec = L.table(**spec)
    s = SP.playGame(lua_spec)
    return json.loads(s)

def key_of(spec):
    return f"{spec['a']}.{spec.get('sa','')}:{spec.get('pa',0)}>{spec['b']}.{spec.get('sb','')}:{spec.get('pb',0)}#{spec['seed']}"

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--games', type=int, default=2, help='조합마다 판 수')
    ap.add_argument('--levels', default='novice,apprentice,decent,pro')
    ap.add_argument('--procs', type=int, default=3)
    ap.add_argument('--seed0', type=int, default=1)
    ap.add_argument('--out', default='selfplay/pilot')
    ap.add_argument('--budget', type=float, default=0, help='총 실행 시간 제한(초, 0=무제한)')
    ap.add_argument('--no-analyze', action='store_true')
    ap.add_argument('--mix', type=int, default=0, help='N 이면 단계·성격을 가중 추첨해 N판 (조합 방식 대신). 같은 --seed0 면 앞 N판이 항상 같아 이어 돌리기 가능')
    a = ap.parse_args()
    out = os.path.join(ROOT, a.out); os.makedirs(out, exist_ok=True)
    gpath = os.path.join(out, 'games.jsonl')
    done = set()
    if os.path.exists(gpath):
        for line in open(gpath, encoding='utf8'):
            try:
                g = json.loads(line); done.add(key_of(g))
            except Exception: pass
    levels = a.levels.split(',')
    specs = []
    if a.mix:
        for sp in mix_specs(a.mix, a.seed0):
            if a.no_analyze: sp['analyze'] = False
            if key_of(sp) not in done: specs.append(sp)
    else:
      for la, lb in itertools.product(levels, levels):
        for k in range(a.games):
            sp = dict(a=la, b=lb, seed=a.seed0 + k * 1000 + levels.index(la) * 37 + levels.index(lb) * 11, pa=1, pb=1)
            if a.no_analyze: sp['analyze'] = False
            if key_of(sp) not in done: specs.append(sp)
    print(f'할 일 {len(specs)}판 (이미 {len(done)}판 있음)', flush=True)
    t0 = time.time(); n = 0
    with mp.Pool(a.procs, initializer=worker_init) as pool, open(gpath, 'a', encoding='utf8') as f:
        for g in pool.imap_unordered(run_one, specs):
            f.write(json.dumps(g, ensure_ascii=False) + '\n'); f.flush(); n += 1
            if n % 5 == 0 or n == len(specs):
                print(f'{n}/{len(specs)} 판, {time.time()-t0:.0f}초', flush=True)
            if a.budget and time.time() - t0 > a.budget:
                print('시간 제한에 도달해 멈춥니다 (남은 판은 다음 실행에서 이어짐)', flush=True)
                pool.terminate(); break
    summarize(out)

def summarize(out):
    games = [json.loads(l) for l in open(os.path.join(out, 'games.jsonl'), encoding='utf8')]
    L = []
    P = L.append
    P(f'# 자기대국 요약 ({len(games)}판)\n')
    # 조합별
    P('## 조합별 결과 (선공 레벨 vs 후공 레벨)\n')
    P('| 선공 | 후공 | 판 | 선공승 | 후공승 | 무 | 평균 턴 | 판당 초 |')
    P('|---|---|---|---|---|---|---|---|')
    pair = collections.defaultdict(list)
    for g in games: pair[(g['a'], g['b'])].append(g)
    for (x, y), gs in sorted(pair.items()):
        w1 = sum(1 for g in gs if g['winner'] == 1); w2 = sum(1 for g in gs if g['winner'] == 2); d = len(gs) - w1 - w2
        P(f"| {x} | {y} | {len(gs)} | {w1} | {w2} | {d} | {sum(g['n'] for g in gs)/len(gs):.1f} | {sum(g['sec'] for g in gs)/len(gs):.1f} |")
    # 레벨별 점수
    P('\n## 레벨별 승점 (이김 1, 무 0.5)\n')
    sc = collections.defaultdict(lambda: [0.0, 0])
    for g in games:
        for side, lv in ((1, g['a']), (2, g['b'])):
            sc[lv][1] += 1
            sc[lv][0] += 1 if g['winner'] == side else (0.5 if g['winner'] == 0 else 0)
    for lv, (s, n) in sorted(sc.items(), key=lambda kv: -kv[1][0] / kv[1][1]):
        P(f'- {lv}: {s/n*100:.0f}% ({n}판 중)')
    # 선공 이점
    fw = sum(1 for g in games if g['winner'] == 1); sw = sum(1 for g in games if g['winner'] == 2)
    P(f'\n선공 승 {fw}, 후공 승 {sw}, 무승부 {len(games)-fw-sw}')
    ends = collections.Counter(g['ending'] for g in games)
    P('종료 방식: ' + ', '.join(f'{k} {v}' for k, v in ends.items()))
    # 수 기록 (분석한 판만)
    moves = [(g, t) for g in games for t in g['turns'] if 'tag' in t]
    if not moves:
        open(os.path.join(out, 'summary.md'), 'w', encoding='utf8').write('\n'.join(L)); return
    P(f'\n## 수 평가 분포 ({len(moves)}수)\n')
    tags = ['brilliant', 'best', 'good', 'inacc', 'mistake', 'blunder']
    byLv = collections.defaultdict(collections.Counter)
    for g, t in moves: byLv[t['lv']][t['tag']] += 1
    P('| 레벨 | 수 | ' + ' | '.join(tags) + ' | 최선과 같은 수 |')
    P('|---|---|' + '---|' * (len(tags) + 1))
    same = collections.defaultdict(list)
    for g, t in moves: same[t['lv']].append(t['same'])
    for lv, c in byLv.items():
        n = sum(c.values())
        P(f'| {lv} | {n} | ' + ' | '.join(f'{c[t]/n*100:.0f}%' for t in tags) + f' | {sum(same[lv])/len(same[lv])*100:.0f}% |')
    # 성격별
    P('\n## 성격별 수 평가 (단계 무관)\n')
    byS = collections.defaultdict(collections.Counter); sameS = collections.defaultdict(list)
    for g, t in moves:
        k = t.get('sty') or 'balance'
        byS[k][t['tag']] += 1; sameS[k].append(t['same'])
    P('| 성격 | 수 | ' + ' | '.join(tags) + ' | 최선과 같은 수 |')
    P('|---|---|' + '---|' * (len(tags) + 1))
    for k, c in sorted(byS.items(), key=lambda kv: -sum(kv[1].values())):
        n = sum(c.values())
        P(f'| {k} | {n} | ' + ' | '.join(f'{c[t]/n*100:.0f}%' for t in tags) + f' | {sum(sameS[k])/len(sameS[k])*100:.0f}% |')
    # 서명 / 반복
    sig = collections.defaultdict(list)
    keys = collections.Counter()
    for g, t in moves:
        win = g['winner']
        me = t['p']
        res = 'W' if win == me else ('L' if win and win != me else 'D')
        sig[t.get('k2') or t.get('sig')].append((res, t['tag'], t.get('best'), t['mv']))
        keys[t['key']] += 1
    P(f'\n## 국면 반복과 서명\n')
    P(f'- 서로 다른 정확한 국면: {len(keys)} / {len(moves)}수 (반복 비율 {(1-len(keys)/len(moves))*100:.1f}%)')
    P(f'- 서로 다른 상황 키(2단계): {len(sig)} / {len(moves)}수')
    big = [(s, v) for s, v in sig.items() if len(v) >= 5]
    cov = sum(len(v) for s, v in big)
    P(f'- 5번 이상 나온 서명 {len(big)}개가 전체 수의 {cov/len(moves)*100:.1f}% 를 차지')
    if big:
        cons = sum(max(collections.Counter(r for r, *_ in v).values()) for s, v in big) / cov
        P(f'- 그 서명들 안에서 결과(내 입장 승/패/무)가 가장 흔한 쪽으로 일치하는 비율: {cons*100:.0f}%')
    # 이유 코드
    rc = collections.Counter(c for g, t in moves for c in t.get('by', []))
    P('\n## 이유 항목(facts) 등장 횟수\n')
    P(', '.join(f'{k} {v}' for k, v in rc.most_common()))
    P(f'\n- 평균 한 수 계산 시간: {sum(t["tm"] for g,t in moves)/len(moves)*1000:.0f}ms')
    open(os.path.join(out, 'summary.md'), 'w', encoding='utf8').write('\n'.join(L) + '\n')
    print('\n'.join(L))

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == 'summarize':
        summarize(os.path.join(ROOT, sys.argv[2]))
    else:
        main()
