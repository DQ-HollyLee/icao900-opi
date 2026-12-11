# -*- coding: utf-8 -*-
"""用中飞院《PEPEC 900 句（整理版）》的官方定级，改写 data.json 里每句的 lv。

分级映射（handbook → app）
  lo == hi        → 该级
  lo-hi 区间      → 取 **下限**（"3-4 级"= 3 级考生也应能应付，放进 L3 组练习/考试）
  2 级            → 3（app 只有 L3/L4/L5 三档，2 级归入最基础的 L3）
  6 级            → 5
  4+ 级           → 4

没有官方级别的句子（手册这类整理版有少量漏标/未收录）：
  1) 手册里有这句、只是漏标级 → 用同一册内前后各若干条已标级句子的众数推断（near-in-volume）
  2) 手册里根本没有这句       → 用编号前后已确定级别的句子加权众数推断（near-by-number）
  两类都会写进 review CSV，便于人工复核。

用法：
  python tools/apply_cafuc_levels.py .cache/cafuc/entries.json [--write]
不加 --write 只打印统计，不改 data.json。
"""
import collections
import csv
import json
import os
import re
import sys

DATA = 'app/assets/data.json'
REVIEW = 'docs/level-review-1.1.2.csv'


def norm(s):
    s = s.lower()
    s = re.sub(r'[^a-z0-9]+', ' ', s)
    return ' '.join(s.split())


def to_app_level(lo, hi):
    """handbook 级别 -> app 的 3/4/5。区间取下限。"""
    v = lo
    if v <= 3:
        return 3
    if v >= 5:
        return 5
    return 4


def toks(s):
    s = s.lower()
    s = re.sub(r'[^a-z0-9]+', ' ', s)
    return frozenset(s.split())


def jaccard(a, b):
    return len(a & b) / max(1, len(a | b))


def similarity(a, b):
    # 简易相似度：token 级 Jaccard + 长度惩罚，够用且不依赖 difflib 的慢路径
    import difflib
    return difflib.SequenceMatcher(None, a, b).ratio()


def main(argv):
    entries_path = argv[1]
    write = '--write' in argv
    E = json.load(open(entries_path, encoding='utf-8'))['entries']
    data = json.load(open(DATA, encoding='utf-8'))
    items = data['items']

    by_num = collections.defaultdict(list)
    for e in E:
        by_num[e['num']].append(e)

    result = {}          # n -> (lv, src, detail)
    review = []          # 待人工复核

    # ---------- 1) 同编号 + 高相似度 ----------
    for it in items:
        n = it['n']
        cands = by_num.get(n, [])
        if not cands:
            continue
        k = norm(it['en'])
        best = max(cands, key=lambda e: similarity(k, norm(e['en'])))
        r = similarity(k, norm(best['en']))
        if r >= 0.95 and best['lo']:
            result[n] = (to_app_level(best['lo'], best['hi']), 'official',
                         'guide#%d %d-%d' % (best['num'], best['lo'], best['hi']))
        elif r >= 0.95:
            result[n] = (None, 'unmarked', 'guide#%d 无级别' % best['num'])

    # ---------- 2) 手册有句但漏标级：同册内相邻推断 ----------
    by_doc = collections.defaultdict(list)
    for e in E:
        by_doc[e['doc']].append(e)
    for doc in by_doc:
        by_doc[doc].sort(key=lambda e: e['num'])

    def near_in_volume(doc, num, k=5):
        lst = by_doc[doc]
        idx = next((i for i, e in enumerate(lst) if e['num'] == num), None)
        if idx is None:
            return None, []
        votes = []
        for d in range(1, 15):
            for j in (idx - d, idx + d):
                if 0 <= j < len(lst) and lst[j]['lo']:
                    votes.append((to_app_level(lst[j]['lo'], lst[j]['hi']), d))
                if len(votes) >= k:
                    break
            if len(votes) >= k:
                break
        if not votes:
            return None, []
        w = collections.defaultdict(float)
        for lv, d in votes:
            w[lv] += 1.0 / d
        lv = max(w.items(), key=lambda x: x[1])[0]
        return lv, [(v, d) for v, d in votes]

    for it in items:
        n = it['n']
        if n not in result or result[n][1] != 'unmarked':
            continue
        # 找到该条在册内的位置（按编号）
        guide_num = int(result[n][2].split('#')[1].split()[0])
        doc = next((e['doc'] for e in E if e['num'] == guide_num), None)
        lv, votes = near_in_volume(doc, guide_num) if doc else (None, [])
        if lv is None:
            lv = 4
        result[n] = (lv, 'near', '同册相邻推断 %s' % votes)
        review.append([n, it['en'], it['lv'], lv, 'near',
                       'guide#%d' % guide_num, '手册漏标级'])

    # ---------- 3) 手册完全没有：原文相似优先，否则编号邻近 ----------
    graded = [(toks(e['en']), e) for e in E if e['lo']]
    known = {n: v[0] for n, v in result.items() if v[0]}

    for it in items:
        n = it['n']
        if n in known:
            continue
        a = toks(it['en']); tw = collections.defaultdict(float); bestj = 0.0
        for bt, e in graded:
            j = jaccard(a, bt)
            if j >= 0.20:
                tw[to_app_level(e['lo'], e['hi'])] += j * j
                bestj = max(bestj, j)
        if tw and bestj >= 0.40:
            lv = max(tw.items(), key=lambda x: x[1])[0]
            result[n] = (lv, 'text', '原文最相近 %.2f' % bestj)
            review.append([n, it['en'], it['lv'], lv, 'text', '-', '手册未收录(按相近句)'])
            continue
        votes = []
        for d in range(1, 40):
            for j in (n - d, n + d):
                if j in known:
                    votes.append((known[j], d))
            if len(votes) >= 5:
                break
        if votes:
            w = collections.defaultdict(float)
            for lv2, d in votes:
                w[lv2] += 1.0 / d
            lv = max(w.items(), key=lambda x: x[1])[0]
        else:
            lv = 4
        result[n] = (lv, 'number', '编号邻近推断')
        review.append([n, it['en'], it['lv'], lv, 'number', '-', '手册未收录(按编号邻近)'])

    # ---------- 应用 ----------
    changed = 0
    for it in items:
        lv = result[it['n']][0]
        if it['lv'] != lv:
            changed += 1
        it['lv'] = lv

    dist = collections.Counter(it['lv'] for it in items)
    src = collections.Counter(result[it['n']][1] for it in items)
    print('官方定级 %d / 同册推断 %d / 编号推断 %d' %
          (src["official"], src["near"], src["number"] + src["text"]))
    print('新分布:', dict(sorted(dist.items())))
    print('改动句子:', changed)
    old = collections.Counter()
    for it in items:
        pass
    print('待复核 CSV:', REVIEW, len(review), '条')

    if write:
        os.makedirs('docs', exist_ok=True)
        with open(REVIEW, 'w', encoding='utf-8-sig', newline='') as f:
            w = csv.writer(f)
            w.writerow(['编号', '英文', '原级别', '新级别', '来源', '手册编号', '备注'])
            for row in sorted(review):
                w.writerow(row)
        json.dump(data, open(DATA, 'w', encoding='utf-8', newline='\n'),
                  ensure_ascii=False, separators=(',', ':'))
        print('已写入', DATA)


if __name__ == '__main__':
    main(sys.argv)
