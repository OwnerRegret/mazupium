#!/usr/bin/env python3
# python3 tools/wh_report.py selfplay/wh_A [selfplay/wh_B ...]   — 설정별 승률·평균 턴·도구 사용량
import json, sys, collections, math
rows = collections.defaultdict(list)
for d in sys.argv[1:]:
    for line in open(d + '/games.jsonl', encoding='utf8'):
        g = json.loads(line); rows[g['cfg']].append(g)
print(f"{'설정':<26}{'판':>5}{'선공%':>7}{'후공%':>7}{'무승부%':>8}{'평균턴':>7}{'결판턴':>7}  도구/판(쇠 호 낫 빗 삽)   결승도구")
for name in sorted(rows):
    g = rows[name]; n = len(g)
    w1 = sum(1 for x in g if x['winner'] == 1); w2 = sum(1 for x in g if x['winner'] == 2); dr = n - w1 - w2
    dec = [x['n'] for x in g if x['winner']]
    u = {k: sum(x['uses'][k] for x in g) / n for k in ('fork', 'hoe', 'scythe', 'broom', 'shovel')}
    wt = collections.Counter(x.get('winTool') or '-' for x in g if x['winner'])
    tot = sum(wt.values()) or 1
    wts = ' '.join(f"{k}{round(100*v/tot)}" for k, v in wt.most_common(4))
    se = 100 * math.sqrt(max(w1 / n, 1e-9) * (1 - w1 / n) / n)
    print(f"{name:<26}{n:>5}{100*w1/n:>6.0f}%{100*w2/n:>6.0f}%{100*dr/n:>7.0f}%{sum(x['n'] for x in g)/n:>7.1f}{(sum(dec)/len(dec) if dec else 0):>7.1f}  "
          f"{u['fork']:.1f} {u['hoe']:.1f} {u['scythe']:.1f} {u['broom']:.1f} {u['shovel']:.1f}   {wts}")
