# -*- coding: utf-8 -*-
"""解析中飞院外国语学院《PEPEC 900 句（整理版）》5 册 PDF，抽取每句的官方定级。

用法：
    python tools/parse_cafuc900.py .cache/cafuc/1340.txt ...
    python tools/parse_cafuc900.py --pdf .cache/cafuc/1340.pdf ...   # 直接读 PDF

输出 JSON：{"entries":[{"num":1,"en":"...","cn":"...","lo":2,"hi":2,"doc":"1340"}], ...}
规律：
  句子行   `12. English sentence.`        （编号 + 点 + 空格 + 英文开头）
  续行     英文跨行时下一行可能以数字开头（如 128.35.），不能当成新编号
  中文行   `中文译文。（3 级）` / `（3-4级）` / `（5-6 级）`
  干扰行   页眉「中国民航飞行人员英语等级考试 900 句（整理版）」、分部标题、目录行
"""
import json
import re
import sys

CJK = re.compile(r'[\u4e00-\u9fff]')
# 句子起始：编号 + 点 + 空白 + 英文/引号/括号开头（排除 128.35. 这种续行）
SENT = re.compile(r'^\s*(\d{1,3})\s*[.．]\s*(.+)$')
# 形如 `128.35.` 的续行（小数/频率）不能当成新句子
DECIMAL_ONLY = re.compile(r'^\s*\d{1,3}\s*[.．]\s*\d+\s*[.．]?\s*$')
# 级别：2级 / 3 级 / 3-4级 / 3 -4 级 / 4+级 / 5-6 级
LVL = re.compile(r'[（(]\s*([0-9])\s*(?:[-–—~]\s*([0-9])\s*)?\+?\s*级\s*[)）]')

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


def parse_text(txt, doc=''):
    lines = [l for l in txt.split('\n')]
    out = []
    i = 0
    while i < len(lines):
        m = SENT.match(lines[i])
        if m and (DECIMAL_ONLY.match(lines[i]) or not re.search(r'[A-Za-z]{3,}', m.group(2))):
            m = None
        if not m:
            i += 1
            continue
        num = int(m.group(1))
        if num < 1 or num > 900:
            i += 1
            continue
        en = [m.group(2).strip()]
        i += 1
        # 英文续行：到中文行为止；但遇到"明确的下一句"要断开
        while i < len(lines):
            ln = lines[i].strip()
            if is_noise(ln):
                i += 1
                continue
            if CJK.search(ln) or LVL.search(ln):
                break
            m2 = SENT.match(ln)
            if m2 and not DECIMAL_ONLY.match(ln) and re.search(r'[A-Za-z]{3,}', m2.group(2)):
                break
            en.append(ln)
            i += 1
        # 中文 + 级别（页眉可能夹在中间，先跳过噪声行）
        cn = []
        lo = hi = None
        while i < len(lines):
            ln = lines[i].strip()
            if is_noise(ln):
                i += 1
                continue
            if CJK.search(ln):
                cn.append(ln)
                lm = LVL.search(ln)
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
                        lo=lo, hi=hi, doc=doc))
    return out


def parse_pdf(path, doc=''):
    import pypdf
    r = pypdf.PdfReader(path)
    txt = '\n'.join((p.extract_text() or '') for p in r.pages)
    return parse_text(txt, doc or path)


def main(argv):
    entries = []
    if '--pdf' in argv:
        for p in argv[argv.index('--pdf') + 1:]:
            entries += parse_pdf(p)
    else:
        for p in argv[1:]:
            doc = re.sub(r'\D', '', p.rsplit('\\', 1)[-1].rsplit('/', 1)[-1])[:4]
            entries += parse_text(open(p, encoding='utf-8').read(), doc)
    json.dump({'entries': entries}, sys.stdout, ensure_ascii=False, indent=1)


if __name__ == '__main__':
    main(sys.argv)
