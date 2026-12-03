#!/usr/bin/env python3
# python3 tools/conv_report.py selfplay/conv1 — 25턴 변환 규칙: 선후공 승률·무승부·평균 턴
import json, sys, collections
rows = collections.defaultdict(list)
for d in sys.argv[1:]:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line); rows[g['cfg']].append(g)
print(f"{'설정':<26}{'판':>5}{'선공%':>7}{'후공%':>7}{'무승부%':>8}{'평균턴':>7}{'25턴전끝':>9}{'25턴끝':>7}{'선공2회전':>10}{'후공2회전':>10}")
for k in sorted(rows):
    g = rows[k]; n = len(g)
    w1 = sum(1 for x in g if x['winner'] == 1); w2 = sum(1 for x in g if x['winner'] == 2)
    e24 = sum(1 for x in g if x['winner'] and x['n'] < 25); e25 = sum(1 for x in g if x['winner'] and x['n'] == 25)
    d1 = sum(x['dbl1'] for x in g) / max(1, sum(x['dec1'] for x in g)); d2 = sum(x['dbl2'] for x in g) / max(1, sum(x['dec2'] for x in g))
    print(f"{k:<26}{n:>5}{100*w1/n:>6.0f}%{100*w2/n:>6.0f}%{100*(n-w1-w2)/n:>7.0f}%{sum(x['n'] for x in g)/n:>7.1f}{e24:>9}{e25:>7}{100*d1:>9.0f}%{100*d2:>9.0f}%")
