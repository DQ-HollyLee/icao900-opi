# -*- coding: utf-8 -*-
"""逐句核查：App 900 句 ↔ 中飞院《PEPEC 900 句（整理版）》官方定级。

对 App 每个句子输出：
  - 官方证据（哪一册、第几页、官方标注的级别、官方英文原文）
  - 依据规则推出的应有级别
  - 与当前 data.json 的 lv 是否一致

规则：
  1) 同编号 + 英文相似度 ≥ 0.95 的手册条目为证据；多条证据时取**区间并集**（min lo ~ max hi）
  2) 并集区间按下限归档：lo ≤ 3 → 3；lo = 4 → 4；lo ≥ 5 → 5（与旧版 to_app_level 一致）
  3) 手册无同编号时，先按全文最佳相似（≥0.80）借用该条级别（如 App#671 ↔ 手册#655）
  4) 仍无证据 → App 编号邻近加权推断（同一场景难度接近），标记 inferred

用法：
  python tools/audit_levels.py .cache/cafuc/entries3.json [--csv docs/level-check-1.1.2.csv]
"""
import collections
import csv
import difflib
import json
import re
import sys

DATA = 'app/assets/data.json'


def norm(s):
    s = s.lower()
    s = re.sub(r'[^a-z0-9]+', ' ', s)
    return ' '.join(s.split())


def to_app_level(lo, hi):
    if lo <= 3:
        return 3
    if lo >= 5:
        return 5
    return 4


def app_levels(lo, hi):
    """官方区间 → App 级别集合（保留区间，不再只取一个下限）。

    2 级并入 L3、6 级并入 L5（App 只有 3/4/5 三档），区间展开去重：
      2-3 → [3]   3-4 → [3,4]   4-5 → [4,5]   5-6 → [5]   3-5 → [3,4,5]
    """
    s = set()
    for v in range(lo, hi + 1):
        s.add(3 if v <= 3 else (5 if v >= 5 else 4))
    return sorted(s)


def build(entries_path, base_path=None):
    E = json.load(open(entries_path, encoding='utf-8'))['entries']
    D = json.load(open(base_path or DATA, encoding='utf-8'))['items']

    by_num = collections.defaultdict(list)
    for e in E:
        by_num[e['num']].append(e)
    all_norm = [(norm(e['en']), e) for e in E]

    rows = []
    for it in D:
        n = it['n']
        a = norm(it['en'])
        ev = []
        for e in by_num.get(n, []):
            r = difflib.SequenceMatcher(None, a, norm(e['en'])).ratio()
            if r >= 0.95:
                ev.append((e, r))
        kind = 'official'
        if ev:
            # 全是没标级别的
            if not any(e['lo'] for e, _ in ev):
                kind = 'unmarked'
                lvlo = lvhi = None
            else:
                lvlo = min(e['lo'] for e, _ in ev if e['lo'])
                lvhi = max(e['hi'] for e, _ in ev if e['hi'])
        else:
            # 全文最佳相似兜底
            best = None
            for ne, e in all_norm:
                if e['num'] == n:
                    continue
                r = difflib.SequenceMatcher(None, a, ne).ratio()
                if best is None or r > best[1]:
                    best = (e, r)
            if best and best[1] >= 0.80 and best[0]['lo']:
                kind = 'text'
                ev = [best]
                lvlo = best[0]['lo']
                lvhi = best[0]['hi']
            else:
                kind = 'inferred'
                lvlo = lvhi = None

        rows.append(dict(it=it, n=n, ev=ev, kind=kind, lvlo=lvlo, lvhi=lvhi))

    # 推断：App 编号邻近（只用已确定级别的句子）
    known = {}
    for r in rows:
        if r['lvlo'] is not None:
            known[r['n']] = to_app_level(r['lvlo'], r['lvhi'])
    for r in rows:
        if r['kind'] != 'inferred':
            continue
        votes = []
        for d in range(1, 60):
            for j in (r['n'] - d, r['n'] + d):
                if j in known:
                    votes.append((known[j], d))
            if len(votes) >= 6:
                break
        w = collections.Counter()
        for lv, d in votes:
            w[lv] += 1.0 / d
        r['guess'] = max(w.items(), key=lambda x: x[1])[0] if w else 4
        r['guess_votes'] = votes

    for r in rows:
        if r['kind'] in ('official', 'text'):
            r['want'] = to_app_level(r['lvlo'], r['lvhi'])
            r['lvs'] = app_levels(r['lvlo'], r['lvhi'])
        else:
            # unmarked / inferred：手册无级别或未收录，推断依据弱，**不动原值**
            r['want'] = r['it']['lv']
            r['lvs'] = [r['it']['lv']]

    return rows


def main(argv):
    base = argv[argv.index('--against') + 1] if '--against' in argv else None
    rows = build(argv[1], base)
    csv_path = None
    if '--csv' in argv:
        csv_path = argv[argv.index('--csv') + 1]

    stat = collections.Counter(r['kind'] for r in rows)
    ok = sum(1 for r in rows if r['kind'] in ('official', 'text') and r['it']['lv'] == r['want'])
    bad = [r for r in rows if r['kind'] in ('official', 'text') and r['it']['lv'] != r['want']]
    noev = [r for r in rows if r['kind'] in ('unmarked', 'inferred')]
    print('证据类型:', dict(stat))
    print('有官方依据且与 1.1.2 一致:', ok, ' 不一致:', len(bad))
    print('无官方依据(保留原值):', len(noev))
    print('1.1.2 分布:', dict(sorted(collections.Counter(r['it']['lv'] for r in rows).items())))
    print('应然分布:', dict(sorted(collections.Counter(r['want'] for r in rows).items())))
    print()
    print('=== 不一致清单 ===')
    for r in bad:
        it = r['it']
        docs = '/'.join('%s p%s %d-%d' % (e['doc'], e['page'], e['lo'], e['hi']) for e, _ in r['ev'])
        print('#%3d  %s→%s  [%s] %s | %s' % (it['n'], it['lv'], r['want'], r['kind'], docs, it['en'][:60]))

    if csv_path:
        with open(csv_path, 'w', encoding='utf-8-sig', newline='') as f:
            w = csv.writer(f)
            w.writerow(['App编号', 'App英文', '1.1.2级别', '应为级别', '判定', '依据',
                        '官方册/页/标注', '官方英文', '相似度', '推断倾向'])
            for r in sorted(rows, key=lambda x: x['it']['n']):
                it = r['it']
                evs = r['ev']
                src = '; '.join('%s p%s (%d-%d级)' % (e['doc'], e['page'], e['lo'], e['hi'])
                                if e['lo'] else '%s p%s (未标级)' % (e['doc'], e['page']) for e, _ in evs)
                guide = evs[0][0]['en'] if evs else ''
                sim = '%.3f' % max((s for _, s in evs), default=0)
                if r['kind'] == 'official':
                    verdict = '一致' if it['lv'] == r['want'] else '不一致'
                elif r['kind'] == 'text':
                    verdict = '一致(借用相近句)' if it['lv'] == r['want'] else '不一致(借用相近句)'
                elif r['kind'] == 'unmarked':
                    verdict = '手册有句未标级'
                else:
                    verdict = '手册未收录'
                w.writerow([it['n'], it['en'], it['lv'], r['want'], verdict, r['kind'], src, guide, sim,
                            r.get('guess', '')])
        print('\n已写出', csv_path)

    if '--write' in argv:
        n_changed = 0
        n_multi = 0
        for r in rows:
            if r['kind'] in ('official', 'text') and r['it']['lv'] != r['want']:
                r['it']['lv'] = r['want']
                n_changed += 1
            r['it']['lvs'] = r['lvs']
            if len(r['lvs']) > 1:
                n_multi += 1
        data = json.load(open(DATA, encoding='utf-8'))
        data['items'] = [r['it'] for r in rows]
        json.dump(data, open(DATA, 'w', encoding='utf-8', newline='\n'),
                  ensure_ascii=False, separators=(',', ':'))
        print('已写入 %s，改动 %d 句，多级标记 %d 句' % (DATA, n_changed, n_multi))


if __name__ == '__main__':
    main(sys.argv)
