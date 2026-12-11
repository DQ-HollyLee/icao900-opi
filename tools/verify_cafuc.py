# -*- coding: utf-8 -*-
"""独立交叉校验：不复用 parse_cafuc900 的解析逻辑，按「句子块」重扫原文，核对级别。

块的定义：一个 `编号.` 行开始，到下一个 `编号.` 行之前（含页眉等噪声）。
在块内用宽松正则找 `(N 级)` / `(N-M 级)`（允许跨行、全/半角括号），与 entries.json 比对。

用法：
    python tools/verify_cafuc.py .cache/cafuc/entries2.json .cache/cafuc/1340.txt ...
输出：不一致条目、无法定位级别的块、块数与条目数差异。
"""
import json
import re
import sys

CJK = re.compile(r'[\u4e00-\u9fff]')
NUM_LINE = re.compile(r'^\s*(\d{1,3})\s*[.．]\s*(.*)$')
DECIMAL_ONLY = re.compile(r'^\s*\d{1,3}\s*[.．]\s*\d+\s*[.．]?\s*$')
LVL_LOOSE = re.compile(r'[（(]\s*([0-9])\s*(?:[-–—~]\s*([0-9])\s*)?\+?\s*级\s*[)）]')
NOISE = (
    '中国民航飞行人员英语等级考试',
    'ICAO 英语考前强化培训教材系列',
)


def is_noise(s):
    s = s.strip()
    if not s:
        return True
    if any(k in s for k in NOISE):
        return True
    if re.match(r'^第[一二三四五六七八九十]+部分', s):
        return True
    if re.search(r'\.{4,}', s):
        return True
    return False


def blocks(lines):
    """切出 [(num, [lines...])]，按出现顺序（可能重号）。"""
    out = []
    cur = None
    for ln in lines:
        m = NUM_LINE.match(ln)
        ok = False
        if m and 1 <= int(m.group(1)) <= 900 and not DECIMAL_ONLY.match(ln):
            body = m.group(2)
            # 必须以英文开头的才算是新句子；「24.」这类是上一句的续行
            if re.search(r'[A-Za-z]{2,}', body):
                ok = True
        if ok:
            if cur:
                out.append(cur)
            cur = [int(m.group(1)), [ln]]
        elif cur is not None:
            cur[1].append(ln)
    if cur:
        out.append(cur)
    return out


def main(argv):
    entries = json.load(open(argv[1], encoding='utf-8'))['entries']
    by_doc = {}
    for e in entries:
        by_doc.setdefault(e['doc'], []).append(e)

    bad_lv = 0
    bad_en = 0
    no_lv = []
    for path in argv[2:]:
        doc = re.search(r'(\d{4})', path).group(1)
        lines = open(path, encoding='utf-8').read().split('\n')
        bs = blocks(lines)
        recs = by_doc.get(doc, [])
        print('%s: 块 %d / 条目 %d' % (doc, len(bs), len(recs)))
        # 按出现顺序对齐同号记录
        used = set()
        for bi, (num, body) in enumerate(bs):
            blob = '\n'.join(body)
            m = LVL_LOOSE.search(blob)
            lo = int(m.group(1)) if m else None
            hi = (int(m.group(2)) if (m and m.group(2)) else lo) if m else None
            # 找对应记录：同号且未使用
            cand = [i for i, e in enumerate(recs) if e['num'] == num and i not in used]
            if not cand:
                print('  [块无对应记录] %s #%d %s' % (doc, num, body[0].strip()[:70]))
                continue
            i = cand[0]
            used.add(i)
            e = recs[i]
            if (e['lo'], e['hi']) != (lo, hi):
                bad_lv += 1
                print('  [级别不一致] %s #%d 解析 %s-%s / 原文区块 %s-%s' %
                      (doc, num, e['lo'], e['hi'], lo, hi))
                print('     %s' % body[0].strip()[:80])
                for l in body[1:5]:
                    print('     %s' % l.strip()[:80])
            if lo is None:
                no_lv.append((doc, num, body[0].strip()[:80]))
        left = [e for i, e in enumerate(recs) if i not in used]
        for e in left:
            print('  [记录超出块数] %s #%d %s' % (doc, e['num'], e['en'][:60]))

    print()
    print('级别不一致:', bad_lv)
    print('原文区块内找不到级别的块:', len(no_lv))
    for d, n, s in no_lv[:80]:
        print('   %s #%d %s' % (d, n, s))


if __name__ == '__main__':
    main(sys.argv)
