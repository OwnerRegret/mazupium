#!/usr/bin/env python3
# python3 tools/tool_report.py selfplay/tool1 [--depth 2|3] — 창고전(도구 3개) 시험 결과표 + 통과 기준
import json, sys, collections
args = sys.argv[1:]
depth = None
if '--depth' in args:
    i = args.index('--depth'); depth = int(args[i + 1]); del args[i:i + 2]
rows = collections.defaultdict(list)
for d in args:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line)
        if depth and g['depth'] != depth: continue
        rows[g['cfg']].append(g)
print(f"{'타입':<8}{'판':>4}{'선공%':>6}{'후공%':>6}{'차이':>5}{'결판%':>6}{'평균턴':>7}{'25~27끝%':>9}{'쇠/판':>6}{'호/판':>6}{'빗/판':>6}  통과(차이≤10,결판70~90,25~27≤15,도구≥0.5)")
for k in sorted(rows):
    g = rows[k]; n = len(g)
    w1 = 100 * sum(1 for x in g if x['winner'] == 1) / n; w2 = 100 * sum(1 for x in g if x['winner'] == 2) / n
    dec = 100 - (100 - w1 - w2)
    early = 100 * sum(1 for x in g if x['winner'] and 25 <= x['n'] <= 27) / n
    u = {t: sum(x['uses'][t] for x in g) / n for t in ('fork', 'hoe', 'broom')}
    ok = [abs(w1 - w2) <= 10, 70 <= dec <= 90, early <= 15, min(u.values()) >= 0.5]
    print(f"{k:<8}{n:>4}{w1:>5.0f}%{w2:>5.0f}%{abs(w1-w2):>4.0f}p{dec:>5.0f}%{sum(x['n'] for x in g)/n:>7.1f}{early:>8.0f}%{u['fork']:>6.1f}{u['hoe']:>6.1f}{u['broom']:>6.1f}  {''.join('O' if v else 'x' for v in ok)} {sum(ok)}/4")
