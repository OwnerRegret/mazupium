#!/usr/bin/env python3
# python3 tools/sac_report.py selfplay/sac_G  — 희생 빗자루 설정별 승률·평균 턴·빗자루 사용
import json, sys, collections
rows = collections.defaultdict(list)
for d in sys.argv[1:]:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line); rows[g['cfg']].append(g)
print(f"{'설정':<28}{'판':>5}{'선공%':>7}{'후공%':>7}{'무승부%':>8}{'평균턴':>7}{'결판턴':>7}{'빗자루/판':>9}{'첫사용':>7}{'마무리빗자루%':>12}{'끝말수':>7}")
for name in sorted(rows):
    g = rows[name]; n = len(g)
    w1 = sum(1 for x in g if x['winner'] == 1); w2 = sum(1 for x in g if x['winner'] == 2); dr = n - w1 - w2
    dec = [x['n'] for x in g if x['winner']]
    fb = [x['firstBroom'] for x in g if x['firstBroom']]
    wb = sum(x['winBroom'] for x in g if x['winner']) / max(1, len(dec))
    print(f"{name:<28}{n:>5}{100*w1/n:>6.0f}%{100*w2/n:>6.0f}%{100*dr/n:>7.0f}%{sum(x['n'] for x in g)/n:>7.1f}{(sum(dec)/len(dec) if dec else 0):>7.1f}"
          f"{sum(x['brooms'] for x in g)/n:>9.1f}{(sum(fb)/len(fb) if fb else 0):>7.1f}{100*wb:>11.0f}%{sum(x['left'] for x in g)/n:>7.1f}")
