#!/usr/bin/env python3
# 마주피움 표본 얻기 프로그램 — 점장님 컴퓨터에서 돌리는 용도 (AI 끼리 대국 → 국면·후보 수 표본 수집)
#
#   표본_돌리기.bat 을 더블클릭하거나:   python tools/sample_run.py --hours 2
#
#   - 화면 없이 src/ai.lua, src/coach.lua 만 lupa 로 돌립니다 (게임 실행 아님).
#   - 멈춰도 됩니다 (Ctrl+C 또는 창 닫기). 다시 실행하면 이어서 돌립니다 (같은 --out, 같은 --seed0).
#   - 결과: <out>/games.jsonl (한 판 한 줄), <out>/coverage.md (얼마나 모였는지 · 새 상황이 아직 나오는지)
#   - 시간이 되면 스스로 멈추고 coverage.md 를 씁니다. --hours 0 이면 Ctrl+C 로 멈출 때까지.
import argparse, collections, json, multiprocessing as mp, os, shutil, sys, time, unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import selfplay as S

RARE = {'GAVE_WIN', 'ROT_BAD', 'ROT_LOCKS_BUILD', 'HELPED_OPP', 'BROKE_OWN', 'DOUBLE_THREAT', 'NO_ROT',
        'DID_NOT_BLOCK', 'HAD_DEFENSE', 'PHASE_WITHER', 'WIN_NOW'}


class Stats:
    """games.jsonl 에서 모은 숫자들 (판을 하나 받을 때마다 갱신)"""
    def __init__(self):
        self.games = 0
        self.deep_pos = 0            # 깊게 분석한 국면 수
        self.cand = 0                # 후보 수 표본 수
        self.k = [collections.Counter(), collections.Counter(), collections.Counter()]   # k1,k2,k3 별 후보 수 표본 개수
        self.reasons = collections.Counter()
        self.pairs = collections.Counter()
        self.styles = collections.Counter()
        self.ends = collections.Counter()
        self.moves = 0
        self.tags = collections.Counter()
        self.sec = 0.0
        self.hist = []               # (판 수, k1 종류, k2 종류, k3 종류) — 새 상황이 더 나오는지 보는 곡선

    def add(self, g):
        self.games += 1
        self.pairs[f"{g['a']} vs {g['b']}"] += 1
        for sd in ('a', 'b'):
            self.styles[f"{g[sd]}/{g.get('s' + sd) or 'balance'}"] += 1
        self.ends[g['ending']] += 1
        self.sec += g.get('sec', 0)
        for t in g['turns']:
            if 'tag' in t:
                self.moves += 1; self.tags[t['tag']] += 1
            d = t.get('deep')
            if d:
                self.deep_pos += 1
                for c in d['cands']:
                    self.cand += 1
                    for i, k in enumerate(('k1', 'k2', 'k3')):
                        self.k[i][c[k]] += 1
                    for r in c['by']:
                        self.reasons[r] += 1
        if self.games % 10 == 0:
            self.hist.append((self.games, len(self.k[0]), len(self.k[1]), len(self.k[2])))

    def report(self, a, started):
        L = []; P = L.append
        P(f"# 표본 수집 현황 ({time.strftime('%Y-%m-%d %H:%M')})\n")
        P(f"- 판 수 {self.games}, 수 {self.moves}, 깊게 분석한 국면 {self.deep_pos}, 후보 수 표본 {self.cand}")
        P(f"- 이번 실행 {time.time() - started:.0f}초, 판 하나당 계산 {self.sec / max(1, self.games):.1f}초 (프로세스 시간 기준)")
        P(f"- 종료 방식: " + ', '.join(f"{k} {v}" for k, v in self.ends.most_common()))
        P("\n## 상황 키 (후보 수 표본 기준)\n")
        P("k1 = 평가 태그 + 판 단계 + 이유 코드 모음 / k2 = k1 + 위협·가장 모은 원판·수 종류 / k3 = k2 + 둘째 원판·겹침·잠금 상태\n")
        P("| 단계 | 서로 다른 키 | 1번만 나온 키 | 5번 이상 나온 키 |")
        P("|---|---|---|---|")
        for i, name in enumerate(('k1', 'k2', 'k3')):
            c = self.k[i]
            P(f"| {name} | {len(c)} | {sum(1 for v in c.values() if v == 1)} | {sum(1 for v in c.values() if v >= 5)} |")
        P("\n## 새 상황이 아직 나오는가 (10판마다)\n")
        P("| 판 | k1 종류 | k2 종류 | k3 종류 | 최근 구간에서 k2 새로 생긴 수 |")
        P("|---|---|---|---|---|")
        prev = 0
        h = self.hist
        for idx in range(0, len(h), max(1, len(h) // 12)):
            g, k1, k2, k3 = h[idx]
            P(f"| {g} | {k1} | {k2} | {k3} | {k2 - prev} |")
            prev = k2
        if h:
            g, k1, k2, k3 = h[-1]
            if prev != k2:
                P(f"| {g} | {k1} | {k2} | {k3} | {k2 - prev} |")
        P("\n## 이유 코드별 후보 수 표본 수 (드문 것은 ★)\n")
        P(', '.join(f"{'★' if k in RARE else ''}{k} {v}" for k, v in self.reasons.most_common()))
        thin = [k for k in sorted(RARE) if self.reasons[k] < 30]
        if thin:
            P(f"\n표본이 30개 미만인 드문 이유: {', '.join(thin)}")
        P("\n## 단계 조합 (판 수)\n")
        P(', '.join(f"{k} {v}" for k, v in sorted(self.pairs.items()) if v))
        P("\n## 단계/성격별 참가 횟수\n")
        P(', '.join(f"{k} {v}" for k, v in sorted(self.styles.items())))
        P(f"\n## 수 평가 분포 ({self.moves}수)\n")
        P(', '.join(f"{k} {v / max(1, self.moves) * 100:.1f}%" for k, v in self.tags.most_common()))
        return '\n'.join(L) + '\n'


_PROG = None      # 일꾼마다 지금 몇 턴인지 (공유 배열)
_SLOT = 0

def _worker_init(prog):
    global _PROG, _SLOT
    _PROG = prog
    ident = mp.current_process()._identity
    _SLOT = ((ident[0] - 1) if ident else 0) % len(prog)
    S.worker_init()
    def progress(turn, deep):
        _PROG[_SLOT] = int(turn) * 2 + (1 if deep else 0)
    S.L.globals().PROGRESS = progress

def _run(spec):
    try:
        return S.run_one(spec)
    finally:
        _PROG[_SLOT] = 0


def _fmt_t(sec):
    sec = max(0, int(sec))
    return f"{sec // 3600}:{sec % 3600 // 60:02d}:{sec % 60:02d}"


def _dw(s):
    """콘솔에서 차지하는 칸 수 (한글 같은 넓은 글자는 2칸)"""
    return sum(2 if unicodedata.east_asian_width(c) in 'WF' else 1 for c in s)


def _fit(s, w):
    while s and _dw(s) > w:
        s = s[:-1]
    return s + ' ' * (w - _dw(s))


def _line(width, started, limit, stats, inflight, prog, pending_stop):
    """한 줄 진행 막대: 시간 막대 · 완료 판 수 · 남은 시간 · 코어별 지금 턴 (* 는 깊은 분석 중).
    글자 폭을 칸 수로 재서 콘솔 너비보다 짧게 만든다 (넘치면 줄이 바뀌어 매번 새 줄로 찍힘)"""
    el = time.time() - started
    if limit:
        frac = min(1.0, el / limit)
        n = int(frac * 20)
        bar = '=' * n + ('>' if n < 20 else '') + '.' * max(0, 19 - n)
        head = f"[{bar}] {frac * 100:3.0f}% 남은 {_fmt_t(limit - el)}"
    else:
        head = f"경과 {_fmt_t(el)} (Ctrl+C 로 멈춤)"
    if pending_stop:
        head += ' 마무리 중'
    busy = sum(1 for v in prog if v)
    mid = f" | 완료 {stats.games}판 표본 {stats.cand}"
    core = f" | 대국 {busy}/{len(prog)}"
    workers = ' [' + ' '.join(f"{v // 2}{'*' if v % 2 else ''}" if v else '.' for v in prog) + ']'
    for cand in (head + mid + core + workers, head + mid + core, head + mid, head):
        if _dw(cand) <= width - 2:
            return _fit(cand, width - 2)
    return _fit(head, width - 2)


def main():
    ap = argparse.ArgumentParser(description='마주피움 표본 얻기')
    ap.add_argument('--hours', type=float, default=2.0, help='돌릴 시간(시간). 0 이면 Ctrl+C 까지')
    ap.add_argument('--procs', type=int, default=max(1, (os.cpu_count() or 2) - 1), help='동시에 돌릴 개수 (기본: 컴퓨터 코어 수 - 1)')
    ap.add_argument('--out', default='selfplay/run1')
    ap.add_argument('--seed0', type=int, default=1)
    ap.add_argument('--max-games', type=int, default=100000)
    ap.add_argument('--nsample', type=int, default=6, help='판마다 미리 뽑는 깊은 분석 국면 수 (드문 이유가 나오면 더 분석)')
    ap.add_argument('--cands', type=int, default=12, help='국면마다 후보 수 표본 수')
    ap.add_argument('--outcomes', type=int, default=2, help='둔 수·최선 수를 끝까지 둬 보는 횟수 (0 이면 안 함)')
    ap.add_argument('--pro', type=float, default=0.35, help='pro vs decent 판 비율')
    a = ap.parse_args()

    out = os.path.join(S.ROOT, a.out); os.makedirs(out, exist_ok=True)
    gpath = os.path.join(out, 'games.jsonl')
    cpath = os.path.join(out, 'coverage.md')
    opts = dict(nsample=a.nsample, cands=a.cands, outcomes=a.outcomes)
    stats, done = Stats(), set()
    if os.path.exists(gpath):
        for line in open(gpath, encoding='utf8'):
            try:
                g = json.loads(line)
            except Exception:
                continue
            done.add(S.key_of(g)); stats.add(g)
    print(f'이미 {stats.games}판 있음 → 이어서 돌립니다. 코어 {a.procs}개, '
          f'{"제한 없음(Ctrl+C 로 멈춤)" if a.hours == 0 else f"{a.hours}시간"}', flush=True)
    try:
        os.system('')                                   # 윈도 콘솔에서 \r 갱신이 깨지지 않게
    except Exception:
        pass
    started = time.time()
    limit = a.hours * 3600
    prog = mp.Array('i', a.procs, lock=False)
    pool = mp.Pool(a.procs, initializer=_worker_init, initargs=(prog,))
    nxt, pending, last_cov, last_msg = 0, [], 0.0, 0
    interrupted = False
    try:
        with open(gpath, 'a', encoding='utf8') as f:
            while True:
                stopping = (stats.games >= a.max_games) or (a.hours != 0 and time.time() - started >= limit)
                while not stopping and len(pending) < a.procs * 2:           # 항상 일꾼 수의 2배만큼 대기시킴
                    sp = S.mix_spec(nxt, a.seed0, a.pro, opts); nxt += 1
                    if S.key_of(sp) not in done:
                        pending.append(pool.apply_async(_run, (sp,)))
                for r in [r for r in pending if r.ready()]:
                    pending.remove(r)
                    g = r.get()
                    f.write(json.dumps(g, ensure_ascii=False) + '\n'); f.flush()
                    done.add(S.key_of(g)); stats.add(g)
                    if stats.games - last_msg >= 10:
                        last_msg = stats.games
                        width = shutil.get_terminal_size((110, 20)).columns
                        sys.stdout.write('\r' + ' ' * (width - 2) + '\r')
                        print(f'{stats.games}판 / 깊은 분석 {stats.deep_pos}국면 / 후보 표본 {stats.cand} / '
                              f'상황 키 k1 {len(stats.k[0])} k2 {len(stats.k[1])} k3 {len(stats.k[2])}', flush=True)
                if time.time() - last_cov > 60:
                    last_cov = time.time()
                    open(cpath, 'w', encoding='utf8').write(stats.report(a, started))
                width = shutil.get_terminal_size((110, 20)).columns
                sys.stdout.write('\r' + _line(width, started, limit, stats, len(pending), list(prog), stopping))
                sys.stdout.flush()
                if stopping and not pending:
                    break
                time.sleep(0.5)
    except KeyboardInterrupt:
        interrupted = True
        print('\n멈춥니다. (진행 중이던 판은 버려지고, 다시 실행하면 이어서 돌립니다)', flush=True)
        pool.terminate()
    if not interrupted:
        pool.close(); pool.join()
    open(cpath, 'w', encoding='utf8').write(stats.report(a, started))
    print(f'\n끝. {stats.games}판. 현황은 {os.path.join(a.out, "coverage.md")} 에 있습니다.', flush=True)


if __name__ == '__main__':
    mp.freeze_support()
    main()
