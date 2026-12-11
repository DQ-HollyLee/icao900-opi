# -*- coding: utf-8 -*-
"""生成逐句核查报告（HTML），数据来自 audit_levels.build()。

用法：
  python tools/make_level_report.py .cache/cafuc/entries3.json docs/level-check-1.1.2.html
"""
import collections
import html
import json
import re
import sys

sys.path.insert(0, 'tools')
from audit_levels import build  # noqa: E402

KIND_CN = {
    'official': '官方同号',
    'text': '借用相近句',
    'unmarked': '手册有句未标级',
    'inferred': '手册未收录',
}


def ev_text(evs):
    out = []
    for e, r in evs:
        lv = ('%d-%d 级' % (e['lo'], e['hi'])) if e['lo'] else '未标级'
        out.append('%s · p%s · %s' % (e['doc'], e['page'], lv))
    return ' / '.join(out)


def main(argv):
    base = argv[argv.index('--against') + 1] if '--against' in argv else None
    rows = build(argv[1], base)
    out_path = argv[2]

    bad = [r for r in rows if r['kind'] in ('official', 'text') and r['it']['lv'] != r['want']]
    noev = [r for r in rows if r['kind'] in ('unmarked', 'inferred')]
    ok = len(rows) - len(bad) - len(noev)
    dist = collections.Counter(r['it']['lv'] for r in rows)
    bad_set = {r['it']['n'] for r in bad}
    noev_set = {r['it']['n'] for r in noev}

    body = []
    for r in sorted(rows, key=lambda x: x['it']['n']):
        it = r['it']
        n = it['n']
        cls = 'bad' if n in bad_set else ('noev' if n in noev_set else '')
        verdict = '不一致' if n in bad_set else ('无依据' if n in noev_set else '一致')
        evs = r['ev']
        guide = html.escape(evs[0][0]['en']) if evs else ''
        sim = max((s for _, s in evs), default=0)
        # 官方原文与 App 英文实质不同时（忽略标点/空格），折行显示，便于肉眼核对措辞
        alt = ''
        if guide:
            a_txt = re.sub(r'[^a-z0-9]+', ' ', it['en'].lower()).strip()
            g_txt = re.sub(r'[^a-z0-9]+', ' ', evs[0][0]['en'].lower()).strip()
            if a_txt != g_txt:
                alt = '<div class="g">↳ ' + guide + '</div>'
        body.append(
            '<tr class="%s" data-n="%d" data-lv="%d" data-v="%s">'
            '<td class="n">%d</td>'
            '<td class="en">%s%s</td>'
            '<td class="lv">L%d</td>'
            '<td class="lv">%s</td>'
            '<td class="ev">%s</td>'
            '<td class="v %s">%s</td>'
            '<td class="gd">%s</td>'
            '</tr>' % (
                cls, n, it['lv'], verdict, n,
                html.escape(it['en']), alt,
                it['lv'],
                r['want'] if r['kind'] in ('official', 'text') else '—',
                html.escape(ev_text(evs)) + ((' <span class="sm">%.2f</span>' % sim) if sim else ''),
                'ok' if n not in bad_set and n not in noev_set else ('ng' if n in bad_set else 'na'),
                verdict,
                guide,
            ))

    html_doc = """<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>900 句分级核查 · 1.1.2</title>
<style>
:root{--bg:#f6f7f9;--card:#fff;--ink:#14181f;--dim:#616b7a;--line:#e3e6ec;
--ok:#0a7f4f;--ng:#c02b3a;--na:#9a6b00;--hl:#fff4f4;--hl2:#fffbeb}
@media(prefers-color-scheme:dark){:root{--bg:#0d1015;--card:#141920;--ink:#e8ecf2;
--dim:#98a2b3;--line:#232a35;--ok:#4ade80;--ng:#ff7a8a;--na:#fbbf24;--hl:#2a1519;--hl2:#2a2412}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);
font:14px/1.5 -apple-system,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif}
.wrap{max-width:1180px;margin:0 auto;padding:28px 20px 80px}
h1{font-size:20px;margin:0 0 4px}
.sub{color:var(--dim);font-size:13px;margin-bottom:18px}
.cards{display:grid;grid-template-columns:repeat(5,1fr);gap:10px;margin-bottom:18px}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:12px 14px}
.card b{display:block;font-size:22px;font-variant-numeric:tabular-nums}
.card span{color:var(--dim);font-size:12px}
.bar{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:12px}
button{border:1px solid var(--line);background:var(--card);color:var(--ink);
padding:6px 12px;border-radius:999px;cursor:pointer;font-size:13px}
button.on{background:var(--ink);color:var(--bg);border-color:var(--ink)}
input[type=search]{flex:1;min-width:200px;padding:7px 12px;border-radius:8px;
border:1px solid var(--line);background:var(--card);color:var(--ink);font-size:13px}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);
border-radius:10px;overflow:hidden;font-size:13px;table-layout:fixed}
th{text-align:left;padding:9px 10px;border-bottom:1px solid var(--line);color:var(--dim);
font-weight:600;font-size:12px;position:sticky;top:0;background:var(--card)}
td{padding:8px 10px;border-bottom:1px solid var(--line);vertical-align:top;overflow-wrap:anywhere}
tr:last-child td{border-bottom:0}
th:nth-child(1),td.n{width:46px}
th:nth-child(2),td.en{width:auto}
th:nth-child(3),td.lv{width:52px;font-variant-numeric:tabular-nums}
th:nth-child(4){width:52px;font-variant-numeric:tabular-nums}
th:nth-child(5),td.ev{width:26%;color:var(--dim);font-size:12px}
th:nth-child(6),td.v{width:62px;font-weight:600}
td.en{font-size:13px}
td.v.ok{color:var(--ok)}td.v.ng{color:var(--ng)}td.v.na{color:var(--na)}
td.gd{display:none}
.g{color:var(--dim);font-size:12px;margin-top:2px}
.sm{color:var(--na)}
tr.bad{background:var(--hl)}tr.noev{background:var(--hl2)}
.hide{display:none}
.note{color:var(--dim);font-size:12px;line-height:1.7;margin-top:18px}
code{background:var(--bg);padding:1px 5px;border-radius:4px}
</style></head><body><div class="wrap">
<h1>900 句分级核查 · App 1.1.2 ↔ 中飞院《PEPEC 900 句（整理版）》</h1>
<div class="sub">官方 5 册 PDF 逐页抽取 · 相似度对齐 · 每条可回溯到「册号 + 页码」</div>
<div class="cards">
  <div class="card"><b>__TOTAL__</b><span>App 总句数</span></div>
  <div class="card"><b style="color:var(--ok)">__OK__</b><span>与官方一致</span></div>
  <div class="card"><b style="color:var(--ng)">__BAD__</b><span>与官方不一致</span></div>
  <div class="card"><b style="color:var(--na)">__NOEV__</b><span>官方无依据</span></div>
  <div class="card"><b>__D3__ / __D4__ / __D5__</b><span>L3 / L4 / L5 分布</span></div>
</div>
<div class="bar">
  <button class="on" data-f="all">全部</button>
  <button data-f="bad">仅不一致 (__BAD__)</button>
  <button data-f="noev">仅无依据 (__NOEV__)</button>
  <button data-f="keep">仅一致 (__OK__)</button>
  <input type="search" placeholder="输入英文单词或编号筛选…">
</div>
<table><thead><tr><th>编号</th><th>App 英文</th><th>1.1.2</th><th>应为</th>
<th>官方证据（册 · 页 · 标注）</th><th>判定</th><th style="display:none">官方原文</th></tr></thead>
<tbody>__BODY__</tbody></table>
<div class="note">
判定口径：同一编号 + 英文相似度 ≥ 0.95 视为同一句；官方标注为区间时（如 <code>3-4 级</code>）
按<strong>最低适用级别</strong>归档（2 级 → L3，4+ 级 → L4，6 级 → L5）。
一条句子在 5 册里重复出现且标注不一致时，取所有标注的<strong>区间并集</strong>再按下限归档 —— 这本书
本身存在 12 处同册内、55 处跨册的标注分歧，原始标注已逐条列在「官方证据」列。
「页码」指 PDF 阅读器里的页序（含封面与目录），可直接跳页复核。
标为「无依据」的 __NOEV__ 句里，47 句是整理版未收录，4 句是收进去了但没标级别；这些级别没有官方出处，
保留 1.1.2 原值仅作占位。
</div>
<script>
var btns=document.querySelectorAll('.bar button'),rows=[].slice.call(document.querySelectorAll('tbody tr')),
q=document.querySelector('input[type=search]'),f='all';
var m=/[?&]f=([a-z]+)/.exec(location.search);if(m)f=m[1];
function apply(){
  var s=q.value.trim().toLowerCase();
  rows.forEach(function(tr){
    var v=tr.dataset.v,ok=(f==='all')||(f==='bad'&&v==='不一致')||(f==='noev'&&v==='无依据')||(f==='keep'&&v==='一致');
    if(ok&&s) ok=tr.textContent.toLowerCase().indexOf(s)>=0;
    tr.classList.toggle('hide',!ok);
  });
}
btns.forEach(function(b){b.onclick=function(){
  btns.forEach(function(x){x.classList.remove('on')});b.classList.add('on');f=b.dataset.f;apply();}});
if(f!=='all'){btns.forEach(function(x){x.classList.toggle('on',x.dataset.f===f)});}
q.oninput=apply;apply();
</script></div></body></html>"""

    html_doc = (html_doc
                .replace('__TOTAL__', str(len(rows)))
                .replace('__OK__', str(ok))
                .replace('__BAD__', str(len(bad)))
                .replace('__NOEV__', str(len(noev)))
                .replace('__D3__', str(dist.get(3, 0)))
                .replace('__D4__', str(dist.get(4, 0)))
                .replace('__D5__', str(dist.get(5, 0)))
                .replace('__BODY__', '\n'.join(body)))
    open(out_path, 'w', encoding='utf-8', newline='\n').write(html_doc)
    print('已写出', out_path, len(rows), '行')


if __name__ == '__main__':
    main(sys.argv)
