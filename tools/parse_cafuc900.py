# -*- coding: utf-8 -*-
"""解析中飞院外国语学院《PEPEC 900 句（整理版）》5 册 PDF，抽取每句的官方定级 + 所在页码。

用法：
    python tools/parse_cafuc900.py --pdf .cache/cafuc/1340.pdf ...   # 直接读 PDF（带页码）
    python tools/parse_cafuc900.py .cache/cafuc/1340.txt ...         # 读已抽取文本（无页码）

输出 JSON：{"entries":[{"num":1,"en":"...","cn":"...","lo":2,"hi":2,"doc":"1340","page":3}]}

原文规律：
  句子行   `12. English sentence.`        （编号 + 点 + 空格 + 英文开头）
  续行     英文跨行时下一行可能只有「24.」这种编号尾巴，不能当成新编号
  级别     中文末尾 `（3 级）` / `（2-3级）` / `（5-6 级）` / `（4+级）`，
           也可能标在英文行尾，或被排版拆到两行（「（4」+「级）」）
  干扰行   页眉「中国民航飞行人员英语等级考试 900 句（整理版）」、分部标题、目录行
"""
import json
import re
import sys

CJK = re.compile(r'[\u4e00-\u9fff]')
# 句子起始：编号 + 点 + 空白 + 正文（排除 128.35. 这种续行）
SENT = re.compile(r'^\s*(\d{1,3})\s*[.．]\s*(.+)$')
# 形如 `128.35.` 的续行（小数/频率）不能当成新句子
DECIMAL_ONLY = re.compile(r'^\s*\d{1,3}\s*[.．]\s*\d+\s*[.．]?\s*$')
# 级别：2级 / 3 级 / 3-4级 / 3 -4 级 / 4+级 / 5-6 级
LVL = re.compile(r'[（(]\s*([0-9])\s*(?:[-–—~]\s*([0-9])\s*)?\+?\s*级\s*[)）]')
ENOUGH_EN = re.compile(r'[A-Za-z]{3,}')

NOISE = [
    re.compile(r'中国民航飞行人员英语等级考试'),
    re.compile(r'ICAO\s*英语考前强化培训教材系列'),
    re.compile(r'^第[一二三四五六七八九十]+部分'),
    re.compile(r'\.{4,}'),          # 目录里的引导点
    re.compile(r'^\d{1,3}$'),       # 单独一行的页码
]


def is_noise(line):
    s = line.strip()
    if not s:
        return True
    return any(p.search(s) for p in NOISE)


def _is_sentence_start(s):
    m = SENT.match(s)
    if not m:
        return None
    if DECIMAL_ONLY.match(s) or not ENOUGH_EN.search(m.group(2)):
        return None
    n = int(m.group(1))
    if n < 1 or n > 900:
        return None
    return m


def parse_items(items, doc=''):
    """items: [(text, page)]，按原文顺序。"""
    texts = [t for t, _ in items]
    pages = [p for _, p in items]
    out = []
    i = 0
    n = len(texts)
    while i < n:
        m = _is_sentence_start(texts[i])
        if not m:
            i += 1
            continue
        start = i
        num = int(m.group(1))
        en = [m.group(2).strip()]
        i += 1
        # 英文续行：到中文行为止；遇到下一句起始行要断开
        while i < n:
            ln = texts[i].strip()
            if is_noise(ln):
                i += 1
                continue
            if CJK.search(ln):
                break
            if _is_sentence_start(ln):
                break
            if LVL.search(ln):
                # 级别标在英文续行里（如「… Runway 24. （3-4级）」）：收进来再提取
                en.append(ln)
                i += 1
                break
            en.append(ln)
            i += 1
        # 中文译文（可能多行）+ 级别（可能跨行断开、也可能根本未标）
        cn = []
        lo = hi = None
        lm0 = LVL.search(' '.join(en))       # 英文行内可能直接带级别
        if lm0:
            lo = int(lm0.group(1))
            hi = int(lm0.group(2)) if lm0.group(2) else lo
        while i < n:
            ln = texts[i].strip()
            if is_noise(ln):
                i += 1
                continue
            if CJK.search(ln):
                if _is_sentence_start(ln):
                    break                    # 下一句（英文行里带了「级」字，含中文）
                cn.append(ln)
                lm = LVL.search(' '.join(cn))
                if lm:
                    lo = int(lm.group(1))
                    hi = int(lm.group(2)) if lm.group(2) else lo
                    i += 1
                    break
                i += 1
                continue
            break
        en_text = LVL.sub(' ', ' '.join(en))
        en_text = re.sub(r'\s+', ' ', en_text).strip()
        out.append(dict(num=num, en=en_text, cn=' '.join(cn),
                        lo=lo, hi=hi, doc=doc, page=pages[start]))
    return out


def parse_text(txt, doc=''):
    return parse_items([(l, None) for l in txt.split('\n')], doc)


def parse_pdf(path, doc=''):
    import pypdf
    r = pypdf.PdfReader(path)
    items = []
    for pno, p in enumerate(r.pages, 1):
        for l in (p.extract_text() or '').split('\n'):
            items.append((l, pno))
    return parse_items(items, doc or path)


def main(argv):
    entries = []
    if '--pdf' in argv:
        for p in argv[argv.index('--pdf') + 1:]:
            doc = re.search(r'(\d{4})', p).group(1)
            entries += parse_pdf(p, doc)
    else:
        for p in argv[1:]:
            doc = re.search(r'(\d{4})', p.split('\\')[-1].split('/')[-1]).group(1)
            entries += parse_text(open(p, encoding='utf-8').read(), doc)
    json.dump({'entries': entries}, sys.stdout, ensure_ascii=False, indent=1)


if __name__ == '__main__':
    main(sys.argv)
