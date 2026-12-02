#!/usr/bin/env python3
# 빗자루 지급 설정(시작 턴 × 주기) 비교 보고서.  python3 tools/broom_report.py selfplay/g05 [--md out.md] [--png out.png]
import json, os, sys, math, glob, argparse

def load(d):
    return [json.loads(l) for l in open(os.path.join(d, 'games.jsonl'), encoding='utf8')]

def wilson(k, n, z=1.96):
    if n == 0: return 0, 0
    p = k / n; den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den; h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return c - h, c + h

def stats(gs):
    n = len(gs)
    dec = [g for g in gs if g['winner']]
    w1 = sum(1 for g in gs if g['winner'] == 1); w2 = sum(1 for g in gs if g['winner'] == 2)
    draw = n - w1 - w2
    late = [g for g in dec if g['fullTurn'] and g['n'] >= g['fullTurn']]            # 판이 가득 찬 뒤에 갈린 판
    bw = [g for g in dec if any(g['n'] - u['t'] <= 4 for u in g['uses'])]            # 빗자루를 쓴 뒤 4턴 안에 갈린 판
    # 빗자루를 직전에 쓴 쪽이 이겼나
    bw_user = 0
    for g in bw:
        last_use = max((u for u in g['uses'] if g['n'] - u['t'] <= 4), key=lambda u: u['t'])
        if last_use['p'] == g['winner']: bw_user += 1
    bal = 1 - abs(w1 - w2) / (w1 + w2) if (w1 + w2) else 0
    thr = sum(g['threats'] for g in gs) / n
    # 판이 가득 찬 뒤 구간만 본 긴장 (가득 찬 판만)
    return dict(n=n, draw=draw / n, w1=w1 / n, w2=w2 / n, dec=len(dec) / n, bal=bal, avg_n=sum(g['n'] for g in gs) / n,
                late=len(late) / n, bw=len(bw) / n, bw_user=(bw_user / len(bw)) if bw else 0, thr=thr,
                uses=sum(len(g['uses']) for g in gs) / n, dec_ci=wilson(len(dec), n), reach50=draw / n,
                dec_late_share=(len(late) / len(dec)) if dec else 0)

def fun(s):
    # 재미 점수 = 승부가 난다(무승부 아님) × 선후공이 공평 × (빗자루가 승부에 관여: 빗자루 직후 결판 비율, 30% 에서 만점) 의 가중 평균
    invol = min(1.0, s['bw'] / 0.30) if s else 0
    drama = min(1.0, s['thr'] / 1.5)
    return s['dec'] * s['bal'] * (0.4 + 0.3 * invol + 0.3 * drama)

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('dir'); ap.add_argument('--md'); ap.add_argument('--png')
    a = ap.parse_args()
    rows = []
    ctrl = None
    for d in sorted(glob.glob(os.path.join(a.dir, '*'))):
        if not os.path.exists(os.path.join(d, 'games.jsonl')): continue
        gs = load(d)
        if not gs: continue
        name = os.path.basename(d)
        st = stats(gs)
        if name == 'control': ctrl = st; continue
        g0 = gs[0]
        rows.append((g0['start'], g0['every'], st))
    rows.sort(key=lambda r: (r[0], r[1]))
    L = []; P = L.append
    P('# 빗자루 지급 설정 비교\n')
    if ctrl:
        P(f"기준(빗자루 없음, 전통): {ctrl['n']}판 · 무승부 {ctrl['draw']*100:.1f}% · 선공승 {ctrl['w1']*100:.1f}% · 후공승 {ctrl['w2']*100:.1f}% · 평균 {ctrl['avg_n']:.1f}턴 · 긴장 {ctrl['thr']:.2f}\n")
    P('| 시작턴(선공) | 주기 | 판 | 무승부% | 결판% (95%구간) | 선공승% | 후공승% | 공평도 | 평균턴 | 가득찬 뒤 결판% | 빗자루 직후 결판% | 그 쓴 쪽이 이김% | 빗자루 사용/판 | 긴장/판 | 재미점수 |')
    P('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
    for S, E, s in rows:
        lo, hi = s['dec_ci']
        P(f"| {S} | {E} | {s['n']} | {s['draw']*100:.1f} | {s['dec']*100:.1f} ({lo*100:.0f}~{hi*100:.0f}) | {s['w1']*100:.1f} | {s['w2']*100:.1f} | {s['bal']:.2f} | {s['avg_n']:.1f} | {s['late']*100:.1f} | {s['bw']*100:.1f} | {s['bw_user']*100:.0f} | {s['uses']:.2f} | {s['thr']:.2f} | {fun(s):.3f} |")
    best = sorted(rows, key=lambda r: -fun(r[2]))[:5]
    P('\n## 재미 점수 상위\n')
    for S, E, s in best:
        P(f"- 시작 {S}턴 · {E}턴마다: 점수 {fun(s):.3f} (결판 {s['dec']*100:.0f}%, 공평도 {s['bal']:.2f}, 빗자루 직후 결판 {s['bw']*100:.0f}%)")
    txt = '\n'.join(L)
    print(txt)
    if a.md: open(a.md, 'w', encoding='utf8').write(txt + '\n')
    if a.png:
        import matplotlib; matplotlib.use('Agg')
        import matplotlib.pyplot as plt
        Ss = sorted({r[0] for r in rows}); Es = sorted({r[1] for r in rows})
        fig, ax = plt.subplots(1, 3, figsize=(15, 4.2))
        for k, (key, title) in enumerate((('dec', '결판 비율'), ('bw', '빗자루 직후 결판 비율'), ('fun', '재미 점수'))):
            M = [[None] * len(Es) for _ in Ss]
            for S, E, s in rows:
                M[Ss.index(S)][Es.index(E)] = fun(s) if key == 'fun' else s[key]
            im = ax[k].imshow([[x if x is not None else float('nan') for x in r] for r in M], cmap='YlGn', aspect='auto')
            ax[k].set_xticks(range(len(Es))); ax[k].set_xticklabels(Es); ax[k].set_yticks(range(len(Ss))); ax[k].set_yticklabels(Ss)
            ax[k].set_xlabel('every (turns)'); ax[k].set_ylabel('start (first player)'); ax[k].set_title(title)
            for i in range(len(Ss)):
                for j in range(len(Es)):
                    if M[i][j] is not None: ax[k].text(j, i, f'{M[i][j]:.2f}', ha='center', va='center', fontsize=8)
            fig.colorbar(im, ax=ax[k])
        plt.tight_layout(); plt.savefig(a.png, dpi=130)

if __name__ == '__main__': main()
