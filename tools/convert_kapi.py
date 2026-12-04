# -*- coding: utf-8 -*-
"""咔皮记账账单 -> 小星记账导入模板 CSV

小星模板结构：前 25 行是说明，第 26 行是表头，第 27 行起是数据。
列：类型,日期,大类,小类,金额,账户,账户2,报销,备注,图片,角色,标签,币种,商家
"""
import csv, io, sys
import openpyxl

SRC = sys.argv[1] if len(sys.argv) > 1 else 'tmp_tpl/kapi.xlsx'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'dist/咔皮账单_转_小星记账_v1.csv'

# 咔皮支出大类 -> 小星大类
EXPENSE_MAJOR = {
    '餐饮': '餐饮',
    '购物': '购物',
    '交通': '交通',
    '休闲娱乐': '娱乐',
    '住房': '居家',
    '医疗健康': '医疗',
    '学习办公': '教育',
    '其他支出': '其他支出',
    '资金往来': '人情',
    '保险理财': '投资',
}
# 个别行的语义跟大类不搭，单独改道（咔皮的保险理财里混着缴税）
MINOR_MAJOR = {
    ('保险理财', ''): ('其他支出', '其它'),   # 缴税那两笔挂在这个大类下又没小类
}
# 小类同义改写（只处理叫法不同的同义项，语义变了的不动）
MINOR_ALIAS = {
    '做饭食材': '买菜原料',
    '公共交通': '公交',
    '打车租车': '打车',
    '城际出行': '火车',
    '数码电器': '电子数码',
    '图书文具': '学杂教材',
    '个护服务': '美发美容',
    '物业水电': '水电燃气',
    '话费网费': '话费',
    '房租房贷': '住宿房租',
    '房租': '住宿房租',
    '看病买药': '医疗药品',
    '药品': '医疗药品',
    '门诊': '挂号门诊',
    '数字娱乐': '网游电玩',
    '人情往来': '礼金红包',
    '保险支出': '保险',
    '投资收入': '投资其它',
    # 收入侧
    '个体经营': '营业收入',
    '副业兼职': '兼职外快',
    '自由职业': '兼职外快',
    '退款返现': '退款返款',
    '他人还款': '转账',
}
# 收入侧：咔皮大类 -> 小星小类（小星收入只有一个「收入」大类）
INCOME_MAJOR = {
    '经营收入': '营业收入',
    '二手买卖': '营业收入',
    '职业收入': '工资薪水',
    '其他收入': '其它',
    '资金往来': None,   # 走小类
}
ACCOUNT_ALIAS = {
    '微信': '微信钱包',
    '支付宝余额': '支付宝',
    '余额宝': '支付宝',
}
NO_ACCOUNT = '无账户'


def money(v):
    s = f'{float(v):.2f}'.rstrip('0').rstrip('.')
    return s if s else '0'


def clean(v):
    if v is None:
        return ''
    return str(v).strip()


def main():
    wb = openpyxl.load_workbook(SRC, data_only=True)
    out = []
    skipped = {'余额调整': 0, '零金额': 0, '无日期': 0}

    ws = wb['收支账单']
    for r in ws.iter_rows(min_row=2, values_only=True):
        date, time, kind, amount, major, minor, tags, account, counted, budget, book, note, split = r
        kind = clean(kind)
        if kind not in ('支出', '收入'):
            continue
        try:
            amt = float(amount)
        except (TypeError, ValueError):
            skipped['无日期'] += 1
            continue
        if amt == 0:
            skipped['零金额'] += 1
            continue
        if not clean(date):
            skipped['无日期'] += 1
            continue

        acc = ACCOUNT_ALIAS.get(clean(account), clean(account)) or NO_ACCOUNT
        minor = clean(minor)
        major = clean(major)
        if kind == '支出':
            dest_major = EXPENSE_MAJOR.get(major, major)
            dest_minor = MINOR_ALIAS.get(minor, minor) if minor else (
                '其它' if dest_major == '其他支出' else dest_major + '其它'
            )
            if (major, minor) in MINOR_MAJOR:
                dest_major, dest_minor = MINOR_MAJOR[(major, minor)]
        else:
            dest_major = '收入'
            if minor:
                dest_minor = MINOR_ALIAS.get(minor, minor)
            else:
                dest_minor = INCOME_MAJOR.get(major) or '其它'

        n = clean(note)
        if clean(counted) == '否':
            n = (n + ' ' if n else '') + '（原账单不计入收支）'
        tag_list = [clean(tags)] if clean(tags) else []
        if clean(book) and clean(book) != '总账本':
            tag_list.append('账本' + clean(book))

        out.append([
            kind, f'{clean(date)} {clean(time)}'.strip(), dest_major, dest_minor,
            money(amt), acc, '', '', n, '', '', ' '.join(tag_list), '', ''
        ])

    # 内部转账：只留账户互转，余额调整是校准记录，跳过
    ws2 = wb['内部转账']
    for r in ws2.iter_rows(min_row=2, values_only=True):
        date, time, kind, amount, to_acc, from_acc, note = r[:7]
        kind = clean(kind)
        if kind != '账户互转':
            skipped['余额调整'] += 1
            continue
        try:
            amt = float(amount)
        except (TypeError, ValueError):
            continue
        if amt == 0 or not clean(from_acc) or not clean(to_acc):
            skipped['余额调整'] += 1
            continue
        A = ACCOUNT_ALIAS
        out.append([
            '转账', f'{clean(date)} {clean(time)}'.strip(), '', '账户互转',
            money(abs(amt)), A.get(clean(from_acc), clean(from_acc)),
            A.get(clean(to_acc), clean(to_acc)), '', clean(note), '', '', '', '', ''
        ])

    out.sort(key=lambda x: x[1])

    preamble = []
    with open('tmp_tpl/tpl.csv', 'rb') as f:
        raw = f.read().decode('gb18030')
    lines = raw.split('\r\n')
    preamble = lines[:26]  # 说明 + 表头

    buf = io.StringIO()
    for line in preamble:
        buf.write(line + '\r\n')
    w = csv.writer(buf, lineterminator='\r\n', quoting=csv.QUOTE_MINIMAL)
    for row in out:
        w.writerow(row)

    with open(OUT, 'w', encoding='utf-8-sig', newline='') as f:
        f.write(buf.getvalue())

    print('写出', OUT, len(out), '行')
    print('跳过', skipped)
    from collections import Counter
    print('类型', Counter(r[0] for r in out))
    print('大类', Counter((r[0], r[2]) for r in out).most_common())
    print('账户', Counter(r[5] for r in out).most_common())
    print('空小类', sum(1 for r in out if not r[3]))


if __name__ == '__main__':
    main()
