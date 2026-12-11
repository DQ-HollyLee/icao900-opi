# -*- coding: utf-8 -*-
"""【已废弃】分级改写统一走 tools/audit_levels.py --write。

保留此文件仅作历史参考（1.1.2 当次的做法）。它有四个已确认的问题，不要再用它改 data.json：

  1) 读的是旧的 entries.json —— 解析器当时有「级别标注跨行漏抓」「级别标在英文行尾丢失」
     「中文段吞掉下一句的级别」三处缺陷；
  2) 多册同号时只「取最相似的一条」—— 而手册本身存在 12 处同册内、55 处跨册的标注不一致，
     没有仲裁规则时结果会取决于入参顺序；
  3) 区间一律取下限，但没有先做「区间并集」—— 同一句在两册标 4-4 / 3-4 时会漏掉 4；
  4) 推断通道会覆盖原值 —— 手册未收录的句子按编号邻近猜一个级别写回去，依据太弱。

现在的流程（见 PROJECT.md 第 11.1 节）：

    python tools/parse_cafuc900.py --pdf .cache/cafuc/1340.pdf .cache/cafuc/1341.pdf \
        .cache/cafuc/1342.pdf .cache/cafuc/1343.pdf .cache/cafuc/1344.pdf > .cache/cafuc/entries3.json
    python tools/verify_cafuc.py .cache/cafuc/entries3.json .cache/cafuc/1340.txt \
        .cache/cafuc/1341.txt .cache/cafuc/1342.txt .cache/cafuc/1343.txt .cache/cafuc/1344.txt
    python tools/audit_levels.py .cache/cafuc/entries3.json \
        --csv docs/level-check-1.1.2.csv --write
"""
import sys


def main(argv):
    print(__doc__)
    print('已废弃：请使用 tools/audit_levels.py（见上）。')
    return 0


if __name__ == '__main__':
    main(sys.argv)
