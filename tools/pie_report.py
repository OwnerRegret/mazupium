#!/usr/bin/env python3
# python3 tools/pie_report.py selfplay/wh_P  — 파이 규칙: 자리(선공/후공 플레이어) 기준 승률
import json, sys, collections
rows = collections.defaultdict(list)
for d in sys.argv[1:]:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line); rows[g['cfg']].append(g)
print(f"{'설정':<26}{'판':>5}{'선공%':>7}{'후공%':>7}{'무승부%':>8}{'평균턴':>7}{'교환%':>7}")
for k in sorted(rows):
    g = rows[k]; n = len(g)
    w1 = sum(1 for x in g if x['seatWinner'] == 1); w2 = sum(1 for x in g if x['seatWinner'] == 2)
    print(f"{k:<26}{n:>5}{100*w1/n:>6.0f}%{100*w2/n:>6.0f}%{100*(n-w1-w2)/n:>7.0f}%{sum(x['n'] for x in g)/n:>7.1f}{100*sum(x['swapped'] for x in g)/n:>6.0f}%")
