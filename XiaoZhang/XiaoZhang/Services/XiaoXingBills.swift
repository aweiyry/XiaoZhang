import Foundation

/// 小星记账导出的 .xls 长这样：6 个 sheet
/// （支出 / 收入 / 转账 / 借贷 / 应付款 / 应收款），
/// 每个 sheet 有自己一套列名，而且支出和收入的列序还不一样，
/// 所以这里不复用通用表头识别，直接按小星固定的列名取。
///
/// 它的分类体系跟小账不完全一样，有两处必须转：
/// 1. 「微信 / 支付宝」这种按渠道分的大类（商户消费、扫二维码付款…）；
/// 2. 收入的「大类」永远叫「收入」，真正的类别在「小类」里。
enum XiaoXingBills {

    static func looksLike(_ sheets: [SpreadsheetSheet]) -> Bool {
        for sheet in sheets {
            guard let index = headerIndex(in: sheet.rows) else { continue }
            let cells = sheet.rows[index].map(normalize)
            let markers = ["支出大类", "支出金额", "收入大类", "收入金额", "转账类别"]
            if cells.contains(where: { markers.contains($0) }) { return true }
        }
        return false
    }

    // MARK: 主流程

    static func digest(_ sheets: [SpreadsheetSheet], fileName: String) -> ImportDocument {
        var doc = ImportDocument()
        doc.fileName = fileName
        var books: [String: Int] = [:]

        for sheet in sheets {
            guard let index = headerIndex(in: sheet.rows) else {
                doc.sheets.append("\(sheet.name)（没找到表头）")
                continue
            }
            let header = sheet.rows[index].map(normalize)
            let body = sheet.rows.dropFirst(index + 1).filter { row in
                row.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            }

            // 待收待付不是真发生的流水，跳过
            if sheet.name.contains("应付") || sheet.name.contains("应收") {
                doc.sheets.append("\(sheet.name)（待收待付，不导入）")
                continue
            }

            var used = 0
            if sheet.name.contains("借贷") || header.contains("借贷日期") {
                for row in body {
                    guard let item = loan(row, header: header, doc: &doc) else { continue }
                    doc.bills.append(item)
                    countBook(row, header: header, into: &books)
                    used += 1
                }
            } else if sheet.name.contains("转账")
                        || (header.contains("转出账户") && header.contains("转入账户")) {
                for row in body {
                    guard let item = transfer(row, header: header, doc: &doc) else { continue }
                    doc.transfers.append(item)
                    countBook(row, header: header, into: &books)
                    used += 1
                }
            } else if sheet.name.contains("支出") || header.contains("支出金额") {
                for row in body {
                    guard let item = bill(row, header: header, kind: .expense, doc: &doc) else { continue }
                    doc.bills.append(item)
                    countBook(row, header: header, into: &books)
                    used += 1
                }
            } else if sheet.name.contains("收入") || header.contains("收入金额") {
                for row in body {
                    guard let item = bill(row, header: header, kind: .income, doc: &doc) else { continue }
                    doc.bills.append(item)
                    countBook(row, header: header, into: &books)
                    used += 1
                }
            } else {
                doc.sheets.append("\(sheet.name)（认不出是什么表）")
                continue
            }
            doc.sheets.append("\(sheet.name)（\(used) 行）")
        }

        doc.bills.sort { $0.date < $1.date }
        doc.transfers.sort { $0.date < $1.date }
        doc.bookNames = books.sorted { $0.value > $1.value }.map(\.key)
        if doc.bookNames.count <= 1 { doc.bookNames = [] }
        doc.mainBook = doc.bookNames.first ?? ""
        return doc
    }

    // MARK: 一张单据

    private static func bill(
        _ row: [String],
        header: [String],
        kind: TxnKind,
        doc: inout ImportDocument
    ) -> ImportBillRow? {
        let prefix = kind == .expense ? "支出" : "收入"
        guard let dateIndex = pick(header, ["\(prefix)日期", "日期"]),
              let date = BillImporter.parseDate(cell(row, dateIndex), time: nil) else {
            doc.unreadableRows += 1
            return nil
        }
        guard let amountIndex = pick(header, ["\(prefix)金额", "金额"]),
              let raw = BillImporter.parseAmount(cell(row, amountIndex)), raw > 0 else {
            doc.unreadableRows += 1
            return nil
        }
        // 外币先不导，换算汇率这事不能瞎猜
        if let currencyIndex = pick(header, ["币种"]) {
            let currency = cell(row, currencyIndex)
            if !currency.isEmpty,
               !currency.contains("人民币"), !currency.contains("CNY"), !currency.contains("元") {
                doc.unreadableRows += 1
                return nil
            }
        }

        var amount = abs(raw)
        let sourceMajor = pick(header, ["\(prefix)大类", "大类", "一级分类"]).map { cell(row, $0) } ?? ""
        let sourceMinor = pick(header, ["\(prefix)小类", "小类", "二级分类"]).map { cell(row, $0) } ?? ""
        let accountName = pick(header, ["\(prefix)账户", "账户"]).map { cell(row, $0) } ?? ""

        // 退款：支出侧变成一条退款账单；收入侧直接从金额里扣掉
        var refund: ImportRefund?
        let refundAmount = pick(header, ["退款"]).flatMap { BillImporter.parseAmount(cell(row, $0)) } ?? 0
        if refundAmount > 0 {
            if kind == .expense {
                let accountText = pick(header, ["退款账户"]).map { cell(row, $0) } ?? ""
                let parsed = parseRefundAccount(accountText)
                refund = ImportRefund(
                    amount: min(refundAmount, amount),
                    accountName: parsed.name.isEmpty ? accountName : parsed.name,
                    date: parsed.date
                )
            } else {
                amount -= refundAmount
                if amount <= 0 {
                    // 整笔被退回去了，不留空记录
                    doc.unreadableRows += 1
                    return nil
                }
            }
        }

        var note = pick(header, ["备注"]).map { cell(row, $0) } ?? ""
        if kind == .income, refundAmount > 0 {
            let origin = String(format: "%.2f", abs(raw)).replacingOccurrences(of: ".00", with: "")
            let back = String(format: "%.2f", refundAmount).replacingOccurrences(of: ".00", with: "")
            let extra = "（原收入 \(origin)，退款 \(back)）"
            note = note.isEmpty ? extra : note + extra
        }

        let countedText = pick(header, ["收支统计设置", "计入收支"]).map { cell(row, $0) } ?? ""
        let counted = !countedText.contains("不计入")

        let tags = splitTags(pick(header, ["标签"]).map { cell(row, $0) } ?? "")
        let book = pick(header, ["账本"]).map { cell(row, $0) } ?? ""
        let route = mapRoute(kind: kind, major: sourceMajor, minor: sourceMinor)

        return ImportBillRow(
            date: date,
            amount: amount,
            kind: kind,
            major: route.major,
            minor: route.minor,
            accountName: accountName,
            note: BillImporter.trimNote(note),
            tagNames: tags,
            counted: counted,
            refund: refund,
            sourceMajor: sourceMajor,
            sourceMinor: sourceMinor,
            bookName: book
        )
    }

    private static func transfer(
        _ row: [String],
        header: [String],
        doc: inout ImportDocument
    ) -> ImportTransferRow? {
        guard let dateIndex = pick(header, ["转账日期", "日期"]),
              let date = BillImporter.parseDate(cell(row, dateIndex), time: nil),
              let amountIndex = pick(header, ["金额"]),
              let amount = BillImporter.parseAmount(cell(row, amountIndex)), amount > 0 else {
            doc.unreadableRows += 1
            return nil
        }
        let flow = pick(header, ["转账类别", "类型"]).map { cell(row, $0) } ?? "账户互转"
        return ImportTransferRow(
            date: date,
            amount: abs(amount),
            flow: flow.isEmpty ? "账户互转" : flow,
            from: pick(header, ["转出账户"]).map { cell(row, $0) } ?? "",
            to: pick(header, ["转入账户"]).map { cell(row, $0) } ?? "",
            note: BillImporter.trimNote(pick(header, ["备注"]).map { cell(row, $0) } ?? "")
        )
    }

    /// 借贷：借入记收入、借出记支出，两边都有对应的分类
    private static func loan(
        _ row: [String],
        header: [String],
        doc: inout ImportDocument
    ) -> ImportBillRow? {
        guard let dateIndex = pick(header, ["借贷日期", "日期"]),
              let date = BillImporter.parseDate(cell(row, dateIndex), time: nil),
              let amountIndex = pick(header, ["金额"]),
              let amount = BillImporter.parseAmount(cell(row, amountIndex)), amount > 0 else {
            doc.unreadableRows += 1
            return nil
        }
        let type = pick(header, ["借贷类别", "类型"]).map { cell(row, $0) } ?? ""
        let isIncome = type.contains("入")
        let kind: TxnKind = isIncome ? .income : .expense
        let party = pick(header, ["借贷对象"]).map { cell(row, $0) } ?? ""
        let note = BillImporter.trimNote(
            [party, pick(header, ["备注"]).map { cell(row, $0) } ?? ""]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        )
        let route = isIncome ? (major: "其他", minor: "借入") : (major: "资金往来", minor: "借出")
        return ImportBillRow(
            date: date,
            amount: abs(amount),
            kind: kind,
            major: route.major,
            minor: route.minor,
            accountName: pick(header, ["账户"]).map { cell(row, $0) } ?? "",
            note: note,
            tagNames: splitTags(pick(header, ["标签"]).map { cell(row, $0) } ?? ""),
            counted: true,
            refund: nil,
            sourceMajor: "借贷",
            sourceMinor: type,
            bookName: pick(header, ["账本"]).map { cell(row, $0) } ?? ""
        )
    }

    // MARK: 退款账户

    /// 「网商银行储蓄卡:199.08(2025-10-05 11:57:02);」→ 账户名 + 时间
    private static func parseRefundAccount(_ raw: String) -> (name: String, date: Date?) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return ("", nil) }

        var name = ""
        if let colon = text.firstIndex(of: ":") ?? text.firstIndex(of: "：") {
            name = String(text[text.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
        }

        var date: Date?
        if let open = text.firstIndex(of: "(") ?? text.firstIndex(of: "（"),
           let close = text[open...].firstIndex(of: ")") ?? text[open...].firstIndex(of: "）") {
            let inner = String(text[text.index(after: open)..<close])
            date = BillImporter.parseDate(inner, time: nil)
        }
        return (name, date)
    }

    // MARK: 表头与取值

    private static func headerIndex(in rows: [[String]]) -> Int? {
        for (index, row) in rows.prefix(6).enumerated() {
            let cells = row.map(normalize)
            if cells.contains(where: {
                $0.hasSuffix("日期") || $0 == "账本" || $0 == "支出大类" || $0 == "收入大类"
            }) {
                return index
            }
        }
        return nil
    }

    private static func pick(_ header: [String], _ names: [String]) -> Int? {
        for name in names {
            if let index = header.firstIndex(of: normalize(name)) { return index }
        }
        return nil
    }

    private static func cell(_ row: [String], _ index: Int) -> String {
        guard index >= 0, index < row.count else { return "" }
        return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{3000}", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitTags(_ raw: String) -> [String] {
        raw.split(whereSeparator: { ",，、;/；".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func countBook(
        _ row: [String],
        header: [String],
        into books: inout [String: Int]
    ) {
        guard let index = pick(header, ["账本"]) else { return }
        let name = cell(row, index)
        guard !name.isEmpty else { return }
        books[name, default: 0] += 1
    }

    // MARK: 分类映射

    /// 源「大类/小类」→ 小账的「一级/二级」
    private static func mapRoute(kind: TxnKind, major: String, minor: String) -> (major: String, minor: String) {
        let key = "\(kind.rawValue)|\(major)/\(minor)"
        if let target = routes[key] {
            let pieces = target.split(separator: "/", maxSplits: 1).map(String.init)
            if pieces.count >= 2 { return (pieces[0], pieces[1]) }
            if pieces.count == 1 { return (pieces[0], minor) }
        }
        let fallback = kind == .income ? incomeMajor : expenseMajor
        return (fallback[major] ?? (kind == .income ? "其他" : major), minor)
    }

    private static let expenseMajor: [String: String] = [
        "餐饮": "餐饮", "交通": "交通", "购物": "购物", "娱乐": "娱乐",
        "居家": "居家", "医疗": "医疗", "教育": "教育", "投资": "投资",
        "人情": "人情", "生意": "生意", "旅行": "旅行", "数码": "数码",
        "宠物": "宠物", "运动": "运动", "通讯": "通讯",
        // 渠道大类在小账里没有对应，归到其它支出
        "微信": "其它支出", "支付宝": "其它支出",
        "其它支出": "其它支出", "其他": "其它支出", "其它": "其它支出"
    ]

    private static let incomeMajor: [String: String] = [
        "收入": "其他", "其他": "其他", "其它": "其他"
    ]

    /// 键：kind|源一级/源二级；值：目标一级/目标二级
    private static let routes: [String: String] = [
        // ——— 支出：餐饮 ———
        "expense|餐饮/吃饭": "餐饮/餐饮其它",

        // ——— 支出：交通 ———
        "expense|交通/保养维修": "交通/保养维修",

        // ——— 支出：购物 ———
        "expense|购物/家居百货": "购物/家居百货",
        "expense|购物/工具": "购物/购物其它",
        "expense|购物/报刊书籍": "购物/书籍",
        "expense|购物/文具玩具": "购物/购物其它",
        "expense|购物/服饰鞋包": "服饰/衣服",
        "expense|购物/烟酒": "餐饮/酒水",
        "expense|购物/生活用品": "购物/日用",
        "expense|购物/电器": "购物/电子数码",
        "expense|购物/电子数码": "购物/电子数码",
        "expense|购物/虚拟充值": "购物/购物其它",
        "expense|购物/软件会员": "数码/软件",
        "expense|购物/购物其它": "购物/购物其它",

        // ——— 支出：娱乐 ———
        "expense|娱乐/娱乐其它": "娱乐/娱乐其它",
        "expense|娱乐/影视会员": "娱乐/娱乐其它",
        "expense|娱乐/旅游度假": "休闲娱乐/旅游",
        "expense|娱乐/洗浴足浴": "娱乐/娱乐其它",
        "expense|娱乐/网游电玩": "娱乐/游戏",
        "expense|娱乐/麻将棋牌": "娱乐/娱乐其它",

        // ——— 支出：居家 ———
        "expense|居家/住宿房租": "住房/房租",
        "expense|居家/家政服务": "居家/居家其它",
        "expense|居家/快递邮政": "居家/居家其它",
        "expense|居家/手续费": "居家/居家其它",
        "expense|居家/水电燃气": "居家/水电燃气",
        "expense|居家/漏记款": "居家/居家其它",
        "expense|居家/美发美容": "购物/美妆",
        "expense|居家/话费": "通讯/话费网费",

        // ——— 支出：医疗 ———
        "expense|医疗/医疗药品": "医疗/看病买药",
        "expense|医疗/挂号门诊": "医疗/看病买药",

        // ——— 支出：人情 ———
        "expense|人情/孝敬": "人情/送礼",
        "expense|人情/物品": "人情/送礼",
        "expense|人情/礼金红包": "人情/红包",
        "expense|人情/给予": "人情/红包",
        "expense|人情/请客": "人情/请客",
        "expense|人情/人情其它": "人情/人情其它",

        // ——— 支出：教育 / 投资 / 生意 ———
        "expense|教育/学杂教材": "教育/教育其它",
        "expense|教育/学费": "教育/学费",
        "expense|教育/教育其它": "教育/教育其它",
        "expense|投资/保险": "投资/投资其它",
        "expense|投资/投资其它": "投资/投资其它",
        "expense|生意/人工支出": "生意/生意其它",
        "expense|生意/进货采购": "生意/进货",

        // ——— 支出：旅行 ———
        "expense|旅行/交通出行": "旅行/旅行其它",
        "expense|旅行/吃喝": "旅行/旅行其它",
        "expense|旅行/娱乐项目": "旅行/旅行其它",
        "expense|旅行/旅游购物": "旅行/旅行其它",
        "expense|旅行/药品": "旅行/旅行其它",
        "expense|旅行/旅行其它": "旅行/旅行其它",
        "expense|旅行/酒店住宿": "旅行/酒店",

        // ——— 支出：微信（渠道大类，二级全是渠道动作）———
        "expense|微信/商户消费": "其它支出/杂项",
        "expense|微信/扫二维码付款": "其它支出/杂项",
        "expense|微信/转账": "资金往来/借出",

        // ——— 支出：支付宝（二级是支付宝自己的商户分类，正好能还原）———
        "expense|支付宝/餐饮美食": "餐饮/餐饮其它",
        "expense|支付宝/交通出行": "交通/交通其它",
        "expense|支付宝/日用百货": "购物/日用",
        "expense|支付宝/服饰装扮": "服饰/衣服",
        "expense|支付宝/医疗健康": "医疗/看病买药",
        "expense|支付宝/文化休闲": "娱乐/娱乐其它",
        "expense|支付宝/酒店旅游": "旅行/酒店",
        "expense|支付宝/生活服务": "居家/居家其它",
        "expense|支付宝/美容美发": "购物/美妆",
        "expense|支付宝/商业服务": "其它支出/杂项",
        "expense|支付宝/教育培训": "教育/教育其它",
        "expense|支付宝/数码电器": "购物/电子数码",
        "expense|支付宝/充值缴费": "通讯/话费网费",
        "expense|支付宝/公共服务": "其它支出/杂项",
        "expense|支付宝/信用借还": "资金往来/借出",
        "expense|支付宝/转账红包": "人情/红包",
        "expense|支付宝/其它": "其它支出/杂项",

        // ——— 收入：小星的大类统一叫「收入」，类别全在二级 ———
        "income|收入/营业收入": "生意/营业收入",
        "income|收入/投资理财": "理财/利息",
        "income|收入/工资薪水": "工资/月薪",
        "income|收入/奖金": "奖金/项目奖金",
        "income|收入/兼职外快": "兼职/外快",
        "income|收入/微信红包": "红包/收红包",
        "income|收入/红包": "红包/收红包",
        "income|收入/转账红包": "红包/收红包",
        "income|收入/退款返款": "退款/退货退款",
        "income|收入/报销款": "报销/费用报销",
        "income|收入/福利补贴": "福利/补贴",
        "income|收入/生活费": "生活费/家里给的",
        "income|收入/二维码收款": "生意/营业收入",
        "income|收入/股票": "理财/基金",
        "income|收入/保险": "其他/其他收入",
        "income|收入/应收款": "其他/借入",
        "income|收入/收入": "其他/其他收入",
        "income|收入/其它": "其他/其他收入",
        "income|收入/漏记款": "其他/其他收入",
        "income|收入/转账": "其他/其他收入",
        "income|收入/交通出行": "其他/其他收入",
        "income|收入/日用百货": "其他/其他收入"
    ]
}
