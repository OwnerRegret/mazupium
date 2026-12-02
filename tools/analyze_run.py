# 표본 수집(selfplay/run1) 분석: python3 tools/analyze_run.py selfplay/run1  → analysis.md 와 화면 출력
import json, sys, collections, statistics, os
src = sys.argv[1] if len(sys.argv) > 1 else 'selfplay/run1'
games = []
with open(os.path.join(src, 'games.jsonl'), encoding='utf-8') as f:
    for l in f: games.append(json.loads(l))
out = []
def P(s=''): out.append(s)
def pct(a, b): return f'{100*a/b:.1f}%' if b else '-'

P(f'# 표본 분석 ({src}, {len(games)}판)\n')

# 1) 조합별 결과 (a=선공 레벨, winner 1=선공 승, 2=후공 승, 없음=무)
P('## 1. 단계 조합별 결과 (선공 기준)')
P('| 선공 vs 후공 | 판 | 선공 승 | 후공 승 | 무승부 | 평균 턴 |'); P('|---|---|---|---|---|---|')
combo = collections.defaultdict(list)
for g in games: combo[(g['a'], g['b'])].append(g)
for k in sorted(combo, key=lambda k: -len(combo[k])):
    L = combo[k]; w1 = sum(1 for g in L if g.get('winner') == 1); w2 = sum(1 for g in L if g.get('winner') == 2)
    P(f'| {k[0]} vs {k[1]} | {len(L)} | {w1} | {w2} | {len(L)-w1-w2} | {statistics.mean(g["n"] for g in L):.1f} |')

# 2) 단계별 성적 (선후공 합산, 같은 단계끼리는 제외)
P('\n## 2. 단계별 승·무·패 (같은 단계끼리 제외)')
rec = collections.defaultdict(lambda: [0, 0, 0])
for g in games:
    if g['a'] == g['b']: continue
    for side, lv in ((1, g['a']), (2, g['b'])):
        w = g.get('winner')
        rec[lv][0 if w == side else (2 if w else 1)] += 1
P('| 단계 | 승 | 무 | 패 | 승률(무=0.5) |'); P('|---|---|---|---|---|')
for lv in ('novice', 'apprentice', 'decent', 'pro'):
    if lv in rec:
        w, d, l = rec[lv]; P(f'| {lv} | {w} | {d} | {l} | {(w+0.5*d)/(w+d+l):.2f} |')

# 3) 선공 이점 (같은 단계끼리 + 전체)
P('\n## 3. 선공/후공')
same = [g for g in games if g['a'] == g['b'] and g.get('winner')]
s1 = sum(1 for g in same if g['winner'] == 1)
P(f'- 같은 단계끼리 승부가 난 {len(same)}판 중 선공 승 {s1} ({pct(s1, len(same))})')
dec = [g for g in games if g.get('winner')]
s1 = sum(1 for g in dec if g['winner'] == 1)
P(f'- 전체 승부가 난 {len(dec)}판 중 선공 승 {s1} ({pct(s1, len(dec))})')

# 4) 끝나는 방식, 무승부율
P('\n## 4. 종료 방식')
end = collections.Counter(g['ending'] for g in games)
for k, v in end.most_common(): P(f'- {k}: {v} ({pct(v, len(games))})')
P('\n무승부(draw50) 비율, 단계 쌍별:')
for k in sorted(combo, key=lambda k: -len(combo[k])):
    L = combo[k]; d = sum(1 for g in L if g['ending'] == 'draw50')
    P(f'- {k[0]} vs {k[1]}: {pct(d, len(L))} ({d}/{len(L)})')

# 5) 성격별 성적 (balance 대비)
P('\n## 5. 성격별 성적 (같은 단계끼리 제외, 승률 무=0.5)')
sr = collections.defaultdict(lambda: [0, 0, 0])
for g in games:
    if g['a'] == g['b']: continue
    for side, lv, sty in ((1, g['a'], g.get('sa')), (2, g['b'], g.get('sb'))):
        if sty is None: continue
        w = g.get('winner'); sr[(lv, sty)][0 if w == side else (2 if w else 1)] += 1
P('| 단계/성격 | 판 | 승 | 무 | 패 | 승률 |'); P('|---|---|---|---|---|---|')
for k in sorted(sr):
    w, d, l = sr[k]; n = w + d + l
    if n >= 20: P(f'| {k[0]}/{k[1]} | {n} | {w} | {d} | {l} | {(w+0.5*d)/n:.2f} |')

# 6) 수 평가 태그 분포 (단계별)
P('\n## 6. 단계별 수 평가 분포')
tags = ('brilliant', 'best', 'good', 'inacc', 'mistake', 'blunder')
cnt = collections.defaultdict(collections.Counter)
for g in games:
    for t in g['turns']:
        if 'tag' in t: cnt[t['lv']][t['tag']] += 1
P('| 단계 | 수 | ' + ' | '.join(tags) + ' |'); P('|---|---|' + '---|' * len(tags))
for lv in ('novice', 'apprentice', 'decent', 'pro'):
    n = sum(cnt[lv].values())
    if n: P(f'| {lv} | {n} | ' + ' | '.join(pct(cnt[lv][t], n) for t in tags) + ' |')

# 7) 코치 평가와 결과 일치: 태그별로 그 수를 둔 쪽이 이겼는지 (승부가 난 판만)
P('\n## 7. 수 평가 태그 → 그 수를 둔 쪽의 최종 결과 (승부 난 판만)')
res = collections.defaultdict(lambda: [0, 0])
for g in dec:
    for t in g['turns']:
        if 'tag' in t:
            res[t['tag']][0 if g['winner'] == t['p'] else 1] += 1
P('| 태그 | 수 | 둔 쪽이 이김 |'); P('|---|---|---|')
for t in tags:
    a, b = res[t]; P(f'| {t} | {a+b} | {pct(a, a+b)} |')

# 8) 손실(loss) 크기 vs 결과: 큰 손실 수 뒤에 지는 비율, 판 단계(by 에 PHASE_*)
P('\n## 8. 판 단계별 평가 분포')
ph = collections.defaultdict(collections.Counter)
for g in games:
    for t in g['turns']:
        if 'tag' in t:
            p = next((x for x in t['by'] if x.startswith('PHASE_')), '(중반: 단계 코드 없음)'); ph[p][t['tag']] += 1
P('| 단계 | 수 | ' + ' | '.join(tags) + ' |'); P('|---|---|' + '---|' * len(tags))
for p in sorted(ph):
    n = sum(ph[p].values()); P(f'| {p} | {n} | ' + ' | '.join(pct(ph[p][t], n) for t in tags) + ' |')

# 9) 깊은 분석: 둔 수 vs 최선 수를 끝까지 둔 결과 (1 이김 / 0 비김 / -1 짐)
P('\n## 9. 깊은 분석 (끝까지 둬 본 결과)')
de = []
for g in games:
    for t in g['turns']:
        d = t.get('deep')
        if d and d.get('playedEnd') is not None and d.get('bestEnd') is not None: de.append((t, d))
P(f'- 둘 다 끝까지 둔 국면 {len(de)}개')
mat = collections.Counter((d['playedEnd'], d['bestEnd']) for t, d in de)
P('| 둔 수 결과 \\ 최선 수 결과 | 이김 | 비김 | 짐 |'); P('|---|---|---|---|')
for pe, name in ((1, '이김'), (0, '비김'), (-1, '짐')):
    P(f'| {name} | ' + ' | '.join(str(mat[(pe, be)]) for be in (1, 0, -1)) + ' |')
worse = sum(v for (pe, be), v in mat.items() if be > pe); better = sum(v for (pe, be), v in mat.items() if be < pe)
P(f'- 최선 수가 둔 수보다 결과가 나은 경우 {worse} ({pct(worse, len(de))}), 둔 수가 더 나은 경우 {better} ({pct(better, len(de))}) → 평가값이 결과를 놓치는 비율')
byTag = collections.defaultdict(lambda: [0, 0, 0])
for t, d in de:
    if d['bestEnd'] > d['playedEnd']: byTag[t['tag']][0] += 1
    elif d['bestEnd'] < d['playedEnd']: byTag[t['tag']][1] += 1
    else: byTag[t['tag']][2] += 1
P('\n태그별: 최선이 더 나음 / 둔 수가 더 나음 / 같음')
for tg in tags:
    if tg in byTag:
        a, b, c = byTag[tg]; P(f'- {tg}: {a} / {b} / {c}  (최선이 더 나은 비율 {pct(a, a+b+c)})')

# 10) 평가값(as, 둔 수 평가값) 과 최종 결과: 값 구간별 승률
P('\n## 10. 둔 수 평가값(as) 구간 → 그 쪽의 승률 (승부 난 판만, 무승부 제외)')
bins = [(-1e9, -20), (-20, -5), (-5, 0), (0, 5), (5, 15), (15, 40), (40, 1e9)]
bw = collections.defaultdict(lambda: [0, 0])
for g in dec:
    for t in g['turns']:
        if 'as' in t:
            for i, (lo, hi) in enumerate(bins):
                if lo <= t['as'] < hi: bw[i][0 if g['winner'] == t['p'] else 1] += 1
P('| 구간 | 수 | 이긴 쪽 비율 |'); P('|---|---|---|')
for i, (lo, hi) in enumerate(bins):
    a, b = bw[i]
    if a + b: P(f'| {lo:g} ~ {hi:g} | {a+b} | {pct(a, a+b)} |')

# 11) 꽃이 핀 판의 끝난 턴
P('\n## 11. 꽃이 핀 판의 길이')
bl = [g['n'] for g in games if g['ending'] == 'bloom']
if bl: P(f'- {len(bl)}판, 평균 {statistics.mean(bl):.1f}턴, 중앙값 {statistics.median(bl)}, 최단 {min(bl)}, 최장 {max(bl)}')
P('- 끝난 턴 분포(10턴 단위): ' + ', '.join(f'{lo}-{lo+9}: {sum(1 for x in bl if lo<=x<lo+10)}' for lo in range(0, 60, 10)))

# 12) 이유 코드별: 블런더/실수에 많이 붙는 이유, 탁월에 많이 붙는 이유 (전체 대비 비율의 배수)
P('\n## 12. 이유 코드와 태그 (그 코드가 붙은 수 중 해당 태그 비율 / 전체 평균)')
tot = collections.Counter(); per = collections.defaultdict(collections.Counter); allTag = collections.Counter()
for g in games:
    for t in g['turns']:
        if 'tag' in t:
            allTag[t['tag']] += 1
            for c in set(t['by']): per[c][t['tag']] += 1; tot[c] += 1
N = sum(allTag.values())
for tg in ('blunder', 'mistake', 'brilliant'):
    base = allTag[tg] / N
    rows = [(per[c][tg] / tot[c] / base, c, tot[c], per[c][tg]) for c in tot if tot[c] >= 200]
    rows.sort(reverse=True)
    P(f'\n{tg} (전체 {pct(allTag[tg], N)}): ' + ', '.join(f'{c} {r:.1f}배({n}수 중 {k})' for r, c, n, k in rows[:6]))

# 13) 손실(loss) 크기: 태그별 평균·최대, 블런더의 손실 분포
P('\n## 13. 손실 크기')
for tg in tags:
    L = [t['loss'] for g in games for t in g['turns'] if t.get('tag') == tg]
    if L: P(f'- {tg}: 평균 {statistics.mean(L):.1f}, 중앙값 {statistics.median(L):.1f}, 최대 {max(L):.1f} ({len(L)}수)')

# 14) 계산 시간 (무작위 첫 수 제외한 AI 한 수당, 초)
P('\n## 14. AI 한 수당 계산 시간(초, 무작위 첫 수 제외)')
for lv in ('novice', 'apprentice', 'decent', 'pro'):
    tm = [t['tm'] for g in games for t in g['turns'] if t['lv'] == lv and 'tm' in t and not t.get('rnd')]
    if tm: P(f'- {lv}: 평균 {statistics.mean(tm):.3f}, 최대 {max(tm):.2f} (표본 {len(tm)})')

s = '\n'.join(out)
open(os.path.join(src, 'analysis.md'), 'w', encoding='utf-8').write(s)
print(s)
