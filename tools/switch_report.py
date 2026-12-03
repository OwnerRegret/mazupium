#!/usr/bin/env python3
# python3 tools/switch_report.py selfplay/sw1 — 스위치전: 선후공 승률·무승부·결판 턴 분포
import json, sys, collections
rows = collections.defaultdict(list)
for d in sys.argv[1:]:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line); rows[g['cfg']].append(g)
print(f"{'설정':<26}{'판':>5}{'선공%':>7}{'후공%':>7}{'무승부%':>8}{'평균턴':>7}{'결판평균':>8}{'24턴전끝':>9}{'선물승':>7}")
for k in sorted(rows):
    g = rows[k]; n = len(g)
    w1 = sum(1 for x in g if x['winner'] == 1); w2 = sum(1 for x in g if x['winner'] == 2)
    dec = [x['n'] for x in g if x['winner']]
    e24 = sum(1 for x in g if x['winner'] and x['n'] < 24)
    gift = sum(1 for x in g if x['ending'] == 'gift')
    print(f"{k:<26}{n:>5}{100*w1/n:>6.0f}%{100*w2/n:>6.0f}%{100*(n-w1-w2)/n:>7.0f}%{sum(x['n'] for x in g)/n:>7.1f}{(sum(dec)/len(dec) if dec else 0):>8.1f}{e24:>9}{gift:>7}")
