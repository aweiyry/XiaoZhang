import Foundation
import SwiftData

// MARK: - 解析出来的单据

/// 源行里自带的退款（小星记账的「支出」表有退款金额和退款账户）
struct ImportRefund {
    var amount: Double
    var accountName: String
    var date: Date?
}

struct ImportBillRow: Identifiable {
    let id = UUID()
    var date: Date
    var amount: Double
    var kind: TxnKind
    /// 一级分类（小星那类渠道大类在这一步就已经换成小账的名字了）
    var major: String
    /// 源文件里的二级分类（可能为空）
    var minor: String
    var accountName: String
    var note: String
    var tagNames: [String]
    var counted: Bool
    /// 有退款就在落库时顺手补一条退款账单，净额才对得上
    var refund: ImportRefund? = nil
    /// 原始的一级/二级名字，只在界面上做对照展示
    var sourceMajor: String = ""
    var sourceMinor: String = ""
    /// 源文件里的账本名（小星支持多账本）
    var bookName: String = ""

    var key: String { "\(kind.rawValue)|\(major)" }
}

struct ImportTransferRow: Identifiable {
    let id = UUID()
    var date: Date
    var amount: Double
    /// 账户互转 / 余额调整
    var flow: String
    var from: String
    var to: String
    var note: String
}

struct ImportDocument {
    var fileName: String = ""
    var bills: [ImportBillRow] = []
    var transfers: [ImportTransferRow] = []
    var headers: [String] = []
    var sheets: [String] = []
    var unreadableRows: Int = 0
    /// 模板里自带的示例行（备注含「示例数据」），不导入
    var exampleRows: Int = 0
    /// 源文件里出现过的账本名（小星支持多账本，小账只有一个，非主账本会记成标签）
    var bookNames: [String] = []
    /// 记录最多的那个账本，其余账本会在导入时记成标签
    var mainBook: String = ""

    var notCountedCount: Int { bills.filter { !$0.counted }.count }
    var balanceAdjustCount: Int { transfers.filter { $0.flow.contains("余额") }.count }
    var refundCount: Int { bills.filter { $0.refund != nil }.count }

    var refundTotal: Double {
        bills.compactMap(\.refund).reduce(0) { $0 + $1.amount }
    }

    /// 有退款的支出笔数（这些行的实际净支出小于账面金额）
    var partialRefundCount: Int {
        bills.filter { row in
            guard let refund = row.refund else { return false }
            return refund.amount > 0 && refund.amount < row.amount
        }.count
    }

    var dateRange: (start: Date, end: Date)? {
        let all = bills.map(\.date) + transfers.map(\.date)
        guard let start = all.min(), let end = all.max() else { return nil }
        return (start, end)
    }

    /// 账户名 → 出现次数（含转账的转出/转入），空的用占位名
    var accountUsage: [(name: String, count: Int)] {
        var counter: [String: Int] = [:]
        for row in bills {
            counter[BillImporter.displayAccount(row.accountName), default: 0] += 1
            // 退款落到哪个账户也算用到了
            if let refund = row.refund, !refund.accountName.isEmpty {
                counter[BillImporter.displayAccount(refund.accountName), default: 0] += 1
            }
        }
        for row in transfers {
            if !row.from.isEmpty { counter[row.from, default: 0] += 1 }
            if !row.to.isEmpty { counter[row.to, default: 0] += 1 }
        }
        return counter.map { (name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
    }

    /// 一级分类 → 条数（收入/支出分开算）；sources 是源文件里的原名叫法
    var categoryUsage: [(kind: TxnKind, name: String, count: Int, sources: [String])] {
        var counter: [String: (kind: TxnKind, name: String, count: Int, sources: [String])] = [:]
        for row in bills {
            let name = row.major.trimmingCharacters(in: .whitespaces)
            let key = row.kind.rawValue + "|" + name
            var item = counter[key] ?? (row.kind, name, 0, [])
            item.2 += 1
            let source = row.sourceMajor.trimmingCharacters(in: .whitespaces)
            if !source.isEmpty, source != name, !item.3.contains(source) {
                item.3.append(source)
            }
            counter[key] = item
        }
        return counter.values
            .map { (kind: $0.0, name: $0.1, count: $0.2, sources: $0.3.sorted()) }
            .sorted {
                $0.kind.rawValue == $1.kind.rawValue
                    ? $0.count > $1.count
                    : $0.kind.rawValue < $1.kind.rawValue
            }
    }

    /// 账户合计（导入后用来自检）
    var totals: (expense: Double, income: Double) {
        var expense = 0.0
        var income = 0.0
        for row in bills where row.counted {
            if row.kind == .expense { expense += row.amount } else { income += row.amount }
        }
        return (expense, income)
    }
}

// MARK: - 表头识别与行解析

/// 把表格里的行读成单据。表头按名字认，不按列序，这样台皮记账、小账自己导出的
/// CSV、以及大部分记账 App 的导出都能吃进来。
enum BillImporter {

    static let emptyAccountName = "未指定账户"

    static func displayAccount(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? emptyAccountName : trimmed
    }

    // MARK: 表头别名

    private static let dateKeys = ["日期", "交易日期", "记账日期", "账单日期", "date"]
    private static let timeKeys = ["时间", "交易时间", "time"]
    private static let kindKeys = ["类型", "收支", "收支类型", "交易类型", "type"]
    private static let amountKeys = ["金额", "交易金额", "发生金额", "amount", "money"]
    private static let majorKeys = ["大类", "一级分类", "主分类", "大分类", "分类", "类别", "category"]
    private static let minorKeys = ["小类", "二级分类", "子分类", "小分类", "subcategory"]
    private static let tagKeys = ["标签", "tag", "tags"]
    private static let accountKeys = ["账户", "账户名", "所属账户", "支付账户", "account"]
    private static let fromKeys = ["转出账户", "付款账户", "from"]
    private static let toKeys = ["账户2", "转入账户", "目标账户", "收款账户", "to"]
    private static let noteKeys = ["备注", "说明", "描述", "remark", "note", "memo"]
    private static let countedKeys = ["计入收支", "计入统计", "统计收支"]
    private static let reimburseKeys = ["报销"]
    private static let currencyKeys = ["币种", "货币"]
    private static let merchantKeys = ["商家", "商户", "merchant"]

    static func parse(url: URL) throws -> ImportDocument {
        let sheets = try SpreadsheetReader.read(url: url)
        return digest(sheets: sheets, fileName: url.lastPathComponent)
    }

    static func parse(data: Data, fileName: String) throws -> ImportDocument {
        let sheets = try SpreadsheetReader.read(data: data, fileName: fileName)
        return digest(sheets: sheets, fileName: fileName)
    }

    // MARK: 主流程

    private static func digest(sheets: [SpreadsheetSheet], fileName: String) -> ImportDocument {
        // 小星记账的 6 表结构太特别（支出/收入列序不同、渠道大类、多账本），单独走一条路
        if XiaoXingBills.looksLike(sheets) {
            return XiaoXingBills.digest(sheets, fileName: fileName)
        }

        var doc = ImportDocument()
        doc.fileName = fileName

        for sheet in sheets {
            guard let headerIndex = headerRow(in: sheet.rows) else {
                doc.sheets.append("\(sheet.name)（没找到表头）")
                continue
            }
            let header = sheet.rows[headerIndex].map { normalize($0) }
            let columns = columns(in: header)

            // 小星记账的导入模板：一张表混着支出/收入/转账/借贷，靠「类型」列分派
            if isTemplateSheet(header) {
                let used = templateRows(
                    sheet.rows.dropFirst(headerIndex + 1),
                    columns: columns,
                    into: &doc
                )
                if doc.headers.isEmpty { doc.headers = sheet.rows[headerIndex] }
                doc.sheets.append("\(sheet.name)（\(used) 行）")
                continue
            }

            let body = sheet.rows.dropFirst(headerIndex + 1)
            // 有「类型」列就逐行判断——小账自己导出的 CSV 里，支出/收入/转账混在同一张表，
            // 只要表头带了「目标账户」列，老逻辑会把整张表当成转账表，普通收支全被跳过。
            // 没有类型列的旧格式（转出账户 + 转入账户两列）才按整张表当转账表。
            let hasKindColumn = columns.kind != nil
            let sheetIsTransfer = columns.from != nil || columns.to != nil
                || header.contains(where: { $0.contains("转出") || $0.contains("转入") })

            if doc.headers.isEmpty { doc.headers = sheet.rows[headerIndex] }
            var used = 0

            for row in body {
                if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
                let isTransferRow = hasKindColumn
                    ? rowLooksLikeTransfer(row, columns: columns)
                    : sheetIsTransfer
                if isTransferRow {
                    guard let item = transfer(from: row, columns: columns) else {
                        doc.unreadableRows += 1
                        continue
                    }
                    doc.transfers.append(item)
                } else {
                    guard let item = bill(from: row, columns: columns) else {
                        doc.unreadableRows += 1
                        continue
                    }
                    doc.bills.append(item)
                }
                used += 1
            }
            doc.sheets.append("\(sheet.name)（\(used) 行）")
        }

        doc.bills.sort { $0.date < $1.date }
        doc.transfers.sort { $0.date < $1.date }
        return doc
    }

    private static func headerRow(in rows: [[String]]) -> Int? {
        // 小星模板前面有 25 行说明，表头在第 26 行，所以要多扫几行；
        // 说明行是一整段长文字，用「单元格都很短」把它挡掉
        for (index, row) in rows.prefix(60).enumerated() {
            let cells = row.map { normalize($0) }
            let filled = cells.filter { !$0.isEmpty }
            guard !filled.isEmpty, filled.allSatisfy({ $0.count <= 12 }) else { continue }

            let keys = dateKeys + timeKeys + kindKeys + amountKeys + majorKeys + noteKeys
            let hits = filled.filter { cell in keys.contains(where: { $0 == cell || cell.contains($0) }) }
            let hasAmount = filled.contains { cell in amountKeys.contains { cell.contains($0) } }
            if hits.count >= 2 && hasAmount { return index }
        }
        return nil
    }

    private struct Columns {
        var date: Int?
        var time: Int?
        var kind: Int?
        var amount: Int?
        var major: Int?
        var minor: Int?
        var tags: Int?
        var account: Int?
        var from: Int?
        var to: Int?
        var note: Int?
        var counted: Int?
        var reimburse: Int?
        var currency: Int?
        var merchant: Int?
    }

    private static func columns(in header: [String]) -> Columns {
        var result = Columns()
        for (index, cell) in header.enumerated() {
            guard !cell.isEmpty else { continue }
            func hit(_ keys: [String]) -> Bool { keys.contains { $0 == cell } }
            if result.from == nil, hit(fromKeys) { result.from = index; continue }
            if result.to == nil, hit(toKeys) { result.to = index; continue }
            if result.minor == nil, hit(minorKeys) { result.minor = index; continue }
            if result.major == nil, hit(majorKeys) { result.major = index; continue }
            if result.counted == nil, hit(countedKeys) { result.counted = index; continue }
            if result.reimburse == nil, hit(reimburseKeys) { result.reimburse = index; continue }
            if result.currency == nil, hit(currencyKeys) { result.currency = index; continue }
            if result.merchant == nil, hit(merchantKeys) { result.merchant = index; continue }
            if result.amount == nil, hit(amountKeys) { result.amount = index; continue }
            if result.date == nil, hit(dateKeys) { result.date = index; continue }
            if result.time == nil, hit(timeKeys) { result.time = index; continue }
            if result.kind == nil, hit(kindKeys) { result.kind = index; continue }
            if result.tags == nil, hit(tagKeys) { result.tags = index; continue }
            if result.note == nil, hit(noteKeys) { result.note = index; continue }
            if result.account == nil, hit(accountKeys) { result.account = index; continue }
        }
        // 「分类」这类模糊表头兜底
        if result.major == nil {
            for (index, cell) in header.enumerated() where cell.contains("分类") {
                result.major = index
                break
            }
        }
        return result
    }

    // MARK: 小星记账导入模板（一张表混排）

    /// 表头里有「类型 + 大类/小类/账户2」就是小星那套导入模板
    private static func isTemplateSheet(_ header: [String]) -> Bool {
        let cells = Set(header)
        guard cells.contains("类型") else { return false }
        return cells.contains("大类") || cells.contains("小类") || cells.contains("账户2")
    }

    /// 小星收入只有一个「收入」大类，真正的一级信息在小类名里，这里还原回去
    private static let incomeMajorByMinor: [String: String] = [
        "营业收入": "生意", "二维码收款": "生意", "经营收入": "生意",
        "兼职外快": "兼职", "外快": "兼职", "稿费": "兼职",
        "工资薪水": "工资", "工资": "工资", "月薪": "工资",
        "奖金": "奖金", "年终奖": "奖金", "提成": "奖金",
        "礼金红包": "红包", "红包": "红包", "微信红包": "红包", "转账红包": "红包",
        "退款返款": "退款", "退款": "退款", "平台返现": "退款",
        "投资理财": "理财", "股票": "理财", "利息": "理财", "基金": "理财",
        "福利补贴": "福利", "生活费": "生活费", "报销款": "报销",
        "中奖": "中奖", "转账": "其他", "其它": "其他", "其他": "其他",
        "应收款": "其他", "漏记款": "其他", "收入": "其他"
    ]

    private static func resolvedMajor(kind: TxnKind, major: String, minor: String) -> String {
        let name = major.trimmingCharacters(in: .whitespaces)
        let generic = name.isEmpty || name == "收入" || name == "支出" || name == "其他" || name == "其它"

        if kind == .income || kind == .refund {
            if !generic { return name }
            return incomeMajorByMinor[minor] ?? "其他"
        }
        if !generic { return name }
        // 支出：从「餐饮其它」这种小类名里把一级还原出来
        for suffix in ["其它", "其他"] where minor.count > suffix.count && minor.hasSuffix(suffix) {
            return String(minor.dropLast(suffix.count))
        }
        return "其它支出"
    }

    private static func templateRows(
        _ body: ArraySlice<[String]>,
        columns: Columns,
        into doc: inout ImportDocument
    ) -> Int {
        var used = 0

        for row in body {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }

            let typeText = normalize(cellText(row, columns.kind) ?? "")
            let note = columns.note.flatMap { cellText(row, $0) } ?? ""
            let merchant = columns.merchant.flatMap { cellText(row, $0) } ?? ""
            let reimburse = columns.reimburse.flatMap { cellText(row, $0) } ?? ""
            let currency = columns.currency.flatMap { cellText(row, $0) } ?? ""

            // 小星模板自带的示例行，别导进去
            if note.contains("示例数据") || merchant == "示例商家" {
                doc.exampleRows += 1
                continue
            }

            guard let date = columns.date.flatMap({
                parseDate(at(row, $0), time: columns.time.flatMap { cellText(row, $0) })
            }), let amount = columns.amount.flatMap({ parseAmount(at(row, $0)) }), abs(amount) > 0 else {
                doc.unreadableRows += 1
                continue
            }

            let major = columns.major.flatMap { cellText(row, $0) } ?? ""
            let minor = columns.minor.flatMap { cellText(row, $0) } ?? ""
            let account = columns.account.flatMap { cellText(row, $0) } ?? ""
            let second = columns.to.flatMap { cellText(row, $0) } ?? ""

            // 转账：账户 = 转出，账户2 = 转入
            if typeText.contains("转账") {
                guard !account.isEmpty, !second.isEmpty else {
                    doc.unreadableRows += 1
                    continue
                }
                doc.transfers.append(ImportTransferRow(
                    date: date,
                    amount: abs(amount),
                    flow: minor.isEmpty ? "账户互转" : minor,
                    from: account,
                    to: second,
                    note: trimNote(note)
                ))
                used += 1
                continue
            }

            var kind: TxnKind = .expense
            var loanPeer = ""
            var owner = account

            if typeText.contains("借贷") {
                // 借入/收款：账户是借贷对象，账户2 是自己的账户；借出/还款反过来
                let moneyIn = minor.contains("借入") || minor.contains("收款")
                owner = moneyIn ? second : account
                loanPeer = moneyIn ? account : second
                if owner.isEmpty { owner = moneyIn ? account : second }
                kind = moneyIn ? .income : .expense
            } else if typeText.contains("退款") {
                kind = .refund
            } else if typeText.contains("收") || typeText.contains("入") {
                kind = .income
            } else if typeText.contains("支") || typeText.contains("出") {
                kind = .expense
            } else {
                kind = amount < 0 ? .expense : .income
            }

            var text = note
            if reimburse == "待报销" || reimburse == "已报销" {
                text = "【\(reimburse)】" + text
            }
            if !currency.isEmpty, currency != "人民币" {
                text += (text.isEmpty ? "" : " · ") + currency
            }
            if !loanPeer.isEmpty {
                text += (text.isEmpty ? "" : " · ") + "借贷对象：\(loanPeer)"
            }
            if !merchant.isEmpty, text.isEmpty {
                text = merchant
            }

            let tags = (columns.tags.flatMap { cellText(row, $0) } ?? "")
                .split(whereSeparator: { ",，、/ ".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            let countedText = columns.counted.flatMap { cellText(row, $0) } ?? ""
            let resolved = resolvedMajor(kind: kind, major: major, minor: minor)

            doc.bills.append(ImportBillRow(
                date: date,
                amount: abs(amount),
                kind: kind,
                major: resolved,
                minor: minor,
                accountName: owner,
                note: trimNote(text),
                tagNames: tags,
                counted: !(countedText == "否" || countedText == "false" || countedText == "0"),
                sourceMajor: major,
                sourceMinor: minor
            ))
            used += 1
        }
        return used
    }

    private static func bill(from row: [String], columns: Columns) -> ImportBillRow? {
        guard let amountIndex = columns.amount,
              let amount = parseAmount(at(row, amountIndex)), amount > 0 else { return nil }
        guard let dateIndex = columns.date,
              let date = parseDate(at(row, dateIndex),
                                   time: columns.time.flatMap { cellText(row, $0) }) else { return nil }

        let kindText = columns.kind.flatMap { cellText(row, $0) } ?? ""
        var kind: TxnKind
        if kindText.contains("退款") {
            kind = .refund
        } else if kindText.contains("转") || kindText.contains("往来") || kindText.contains("互转") {
            kind = .transfer
        } else if kindText.contains("收") || kindText.contains("入") {
            kind = .income
        } else if kindText.contains("支") || kindText.contains("出") {
            kind = .expense
        } else {
            kind = amount < 0 ? .expense : .income
        }

        let tags = (columns.tags.flatMap { cellText(row, $0) } ?? "")
            .split(whereSeparator: { ",，、/ ".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let countedText = columns.counted.flatMap { cellText(row, $0) } ?? ""

        return ImportBillRow(
            date: date,
            amount: abs(amount),
            kind: kind,
            major: columns.major.flatMap { cellText(row, $0) } ?? "",
            minor: columns.minor.flatMap { cellText(row, $0) } ?? "",
            accountName: columns.account.flatMap { cellText(row, $0) } ?? "",
            note: trimNote(columns.note.flatMap { cellText(row, $0) } ?? ""),
            tagNames: tags,
            counted: !(countedText == "否" || countedText == "false" || countedText == "0")
        )
    }

    /// 有没有「类型」列时，看这一行自己是不是转账。
    /// 认「转账 / 互转 / 往来 / 余额调整 / 借入借出 / 还款」这几种叫法。
    private static func rowLooksLikeTransfer(_ row: [String], columns: Columns) -> Bool {
        let kindText = normalize(columns.kind.flatMap { cellText(row, $0) } ?? "")
        guard !kindText.isEmpty else {
            // 类型列空着，就看转出 / 转入列填没填
            let fromText = columns.from.flatMap { cellText(row, $0) } ?? ""
            let toText = columns.to.flatMap { cellText(row, $0) } ?? ""
            return !fromText.isEmpty || !toText.isEmpty
        }
        return kindText.contains("转") || kindText.contains("往来") || kindText.contains("调整")
            || kindText.hasPrefix("借") || kindText.contains("还款")
    }

    private static func transfer(from row: [String], columns: Columns) -> ImportTransferRow? {
        guard let amountIndex = columns.amount,
              let amount = parseAmount(at(row, amountIndex)), amount != 0 else { return nil }
        guard let dateIndex = columns.date,
              let date = parseDate(at(row, dateIndex),
                                   time: columns.time.flatMap { cellText(row, $0) }) else { return nil }

        let flow = columns.kind.flatMap { cellText(row, $0) } ?? "账户互转"
        // 小账自己导出的表把转出方写在「账户」列，没有「转出账户」列，这里回退过去
        let fromText = columns.from.flatMap { cellText(row, $0) }
            ?? columns.account.flatMap { cellText(row, $0) }
            ?? ""
        return ImportTransferRow(
            date: date,
            amount: abs(amount),
            flow: flow.isEmpty ? "账户互转" : flow,
            from: fromText,
            to: columns.to.flatMap { cellText(row, $0) } ?? "",
            note: trimNote(columns.note.flatMap { cellText(row, $0) } ?? "")
        )
    }

    // MARK: 单元格

    private static func at(_ row: [String], _ index: Int?) -> String {
        guard let index, index >= 0, index < row.count else { return "" }
        return row[index]
    }

    private static func cellText(_ row: [String], _ index: Int?) -> String? {
        let raw = at(row, index).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }

    private static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{3000}", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func trimNote(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > 200 ? String(text.prefix(200)) : text
    }

    static func parseAmount(_ raw: String) -> Double? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var negative = false
        if text.hasPrefix("(") && text.hasSuffix(")") {
            negative = true
            text = String(text.dropFirst().dropLast())
        }
        for junk in ["¥", "￥", "元", ",", "，", " ", "\u{00A0}"] {
            text = text.replacingOccurrences(of: junk, with: "")
        }
        if text.hasPrefix("-") {
            negative = true
            text.removeFirst()
        }
        guard let value = Double(text) else { return nil }
        return negative ? -value : value
    }

    /// 支持 2026-09-23 / 2026/9/23 / 2026年9月23日 / 20260923 / Excel 序列号
    static func parseDate(_ raw: String, time: String?) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let numbers = text.split(whereSeparator: { !$0.isNumber }).map(String.init)
        var year = 0
        var month = 0
        var day = 0

        if numbers.count >= 3,
           let y = Int(numbers[0]), let m = Int(numbers[1]), let d = Int(numbers[2]) {
            year = y; month = m; day = d
        } else if numbers.count == 1, let single = numbers.first, single.count == 8,
                  let y = Int(single.prefix(4)), let m = Int(single.dropFirst(4).prefix(2)),
                  let d = Int(single.suffix(2)) {
            year = y; month = m; day = d
        } else if let serial = Double(text), serial > 20_000, serial < 80_000 {
            // Excel 序列号：整数部分是从 1900 年起的第几天，小数部分是当天的时刻。
            // 不能先换成 Date 再取「本地年月日」——东八区下 16:00 以后会被算成次日。
            // 所以用 UTC 日历取出那天的年月日，再按本地时区拼回时分。
            let dayPart = serial.rounded(.down)
            var secondsInDay = Int(((serial - dayPart) * 86_400).rounded())
            if secondsInDay >= 86_400 { secondsInDay -= 86_400 }

            var utcCalendar = Calendar(identifier: .gregorian)
            utcCalendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let base = Date(timeIntervalSince1970: (dayPart - 25_569) * 86_400)
            let ymd = utcCalendar.dateComponents([.year, .month, .day], from: base)

            var comps = DateComponents()
            comps.year = ymd.year
            comps.month = ymd.month
            comps.day = ymd.day
            comps.hour = secondsInDay / 3_600
            comps.minute = (secondsInDay % 3_600) / 60
            comps.second = 0
            return Calendar.current.date(from: comps)
        }

        guard year > 1900, year < 2200, (1...12).contains(month), (1...31).contains(day) else {
            return nil
        }

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day

        let timeText = (time ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = timeText.split(whereSeparator: { !$0.isNumber }).map { Int($0) ?? 0 }
        if parts.isEmpty, numbers.count >= 5 {
            // 日期列里自带时间：「2026-09-23 19:21:14」
            parts = numbers.dropFirst(3).prefix(3).compactMap { Int($0) }
        }
        comps.hour = parts.count > 0 ? min(parts[0], 23) : 0
        comps.minute = parts.count > 1 ? min(parts[1], 59) : 0
        comps.second = parts.count > 2 ? min(parts[2], 59) : 0

        return Calendar.current.date(from: comps)
    }
}

// MARK: - 映射结果

struct ImportPlan {
    /// 源账户名 → 已有账户 id；没有条目表示「新建同名账户」
    var accountChoice: [String: UUID] = [:]
    /// "kind|一级名" → 目标一级分类 id
    var categoryChoice: [String: UUID] = [:]
    var skipDuplicates = true
    var importTransfers = true
    var includeBalanceAdjust = false
    var includeNotCounted = false
    /// 空账户落到哪个已有账户（nil 表示新建「未指定账户」）
    var emptyAccountID: UUID?
    /// 非主账本的记录，把账本名记成标签（小账只有一个账本）
    var tagBooks = true
    /// 支出行自带退款时，补一条退款账单，净额才对得上
    var writeRefunds = true
    /// 导入的流水不计入账户余额：账单里照常显示，但不加减任何账户的余额
    var excludeFromBalance = false
}

struct ImportOutcome {
    var inserted = 0
    var transfers = 0
    var duplicates = 0
    var notCounted = 0
    var balanceAdjust = 0
    var newAccounts = 0
    var newTags = 0
    var unreadable = 0
    var exampleRows = 0
    var refunds = 0
    /// 有多少笔被标成「不计入余额」
    var excludedFromBalance = 0

    var total: Int { inserted + transfers }
}

// MARK: - 默认映射规则

enum ImportMapping {

    /// 一级分类同义词 → 小账里的一级名字
    static let majorAlias: [String: String] = [
        "其他支出": "其它支出",
        "其它": "其它支出",
        "杂项支出": "其它支出",
        "餐饮美食": "餐饮",
        "吃饭": "餐饮",
        "交通出行": "交通",
        "购物消费": "购物",
        "居家生活": "居家",
        "生活缴费": "居家",
        "医疗": "医疗健康",
        "娱乐休闲": "休闲娱乐",
        "学习": "学习办公",
        "办公": "学习办公",
        "人情往来": "人情",
        "经营收入": "生意",
        "营业收入": "生意",
        "二手买卖": "二手",
        "闲置交易": "二手",
        "职业收入": "工资",
        "工资收入": "工资",
        "其他收入": "其他",
        "其它收入": "其他",
        "投资理财": "理财",
        "红包礼金": "红包",
        "奖金补贴": "奖金"
    ]

    /// 二级分类同义词
    static let minorAlias: [String: String] = [
        "做饭食材": "买菜原料",
        "买菜": "买菜原料",
        "火锅": "小吃",
        "烧烤": "小吃",
        "奶茶": "饮料",
        "咖啡": "饮料",
        "饮品": "饮料",
        "酒水饮料": "酒水",
        "早点": "早餐",
        "午饭": "午餐",
        "晚饭": "晚餐",
        "生活用品": "日用",
        "日用品": "日用",
        "数码电器": "电子数码",
        "电子产品": "电子数码",
        "服饰鞋包": "服饰",
        "衣服鞋包": "衣服",
        "个护服务": "美妆",
        "公共交通": "公交",
        "打车租车": "打车",
        "城际出行": "火车",
        "爱车养车": "保养维修",
        "汽车养护": "保养维修",
        "数字娱乐": "游戏",
        "线下娱乐": "娱乐其它",
        "旅游度假": "旅游",
        "运动健身": "健身",
        "看病买药": "看病买药",
        "图书文具": "文具",
        "话费网费": "话费网费",
        "物业水电": "水电燃气",
        "水电物业": "水电燃气",
        "房租房贷": "房租房贷",
        "人情往来": "红包",
        "还款": "借入",
        "借款": "借出",
        "个体经营": "营业收入",
        "副业兼职": "外快",
        "自由职业": "外快",
        "兼职外快": "外快",
        "工资薪水": "月薪",
        "礼金红包": "礼金",
        "报销款": "费用报销",
        "平台返现": "平台返现",
        "他人还款": "借入",
        "退款返现": "平台返现"
    ]

    /// 「源一级/源二级」→「目标一级/目标二级」，处理跨一级的搬迁
    static let minorOverride: [String: String] = [
        "住房/物业水电": "居家/水电燃气",
        "住房/话费网费": "通讯/话费网费",
        "住房/房租房贷": "住房/房租房贷",
        "购物/运费": "购物/购物其它",
        "休闲娱乐/数字娱乐": "娱乐/游戏",
        "休闲娱乐/线下娱乐": "娱乐/娱乐其它",
        "休闲娱乐/旅游度假": "休闲娱乐/旅游",
        "休闲娱乐/运动健身": "运动/健身",
        "医疗健康/看病买药": "医疗/看病买药",
        "学习办公/图书文具": "学习办公/文具",
        "资金往来/人情往来": "人情/红包",
        "资金往来/还款": "资金往来/借入",
        "资金往来/借款": "资金往来/借出",
        "资金往来/退款返现": "退款/平台返现",
        "资金往来/他人还款": "资金往来/借入",
        "经营收入/个体经营": "生意/营业收入",
        "经营收入/副业兼职": "兼职/外快",
        "经营收入/自由职业": "兼职/外快",
        "职业收入/": "工资",
        "二手买卖/": "二手"
    ]

    /// 账户名同义词 → 小账里的账户名
    static let accountAlias: [String: String] = [
        "微信": "微信钱包",
        "微信零钱": "微信钱包",
        "微信支付": "微信钱包",
        "支付宝余额": "支付宝",
        "余额宝": "支付宝",
        "现金钱包": "现金"
    ]

    /// 兜底一级分类
    static func fallbackMajor(for kind: TxnKind) -> String {
        kind == .income ? "其他" : "其它支出"
    }

    static func guessAccountKind(_ name: String) -> AccountKind {
        if name.contains("花呗") || name.contains("白条") || name.contains("信用卡") { return .credit }
        if name.contains("微信") || name.contains("支付宝") || name.contains("QQ") { return .virtual }
        if name.contains("现金") { return .cash }
        if name.contains("银行") || name.contains("卡") { return .debit }
        if name.contains("基金") || name.contains("股票") || name.contains("理财") { return .invest }
        return .virtual
    }

    // MARK: 自动匹配

    /// 源一级名 → 目标一级（按名字、同义词、包含关系依次尝试）
    static func matchMajor(_ source: String, kind: TxnKind, in categories: [Category]) -> UUID? {
        let name = source.trimmingCharacters(in: .whitespaces)
        let pool = categories.filter { $0.kindRaw == kind.rawValue && $0.parentID == nil && !$0.isArchived }

        let candidates = [name, majorAlias[name] ?? ""].filter { !$0.isEmpty }
        for candidate in candidates {
            if let hit = pool.first(where: { $0.name == candidate }) { return hit.id }
        }
        for candidate in candidates {
            if let hit = pool.first(where: { $0.name.contains(candidate) || candidate.contains($0.name) }) {
                return hit.id
            }
        }
        return pool.first(where: { $0.name == fallbackMajor(for: kind) })?.id ?? pool.first?.id
    }

    /// 源二级名 → 目标二级（先在同一一级里找，再按同义词去全表找）
    static func matchMinor(
        _ source: String,
        kind: TxnKind,
        majorID: UUID?,
        majorName: String,
        in categories: [Category]
    ) -> UUID? {
        let name = source.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }

        if let moved = minorOverride["\(majorName)/\(name)"], !moved.isEmpty {
            let pieces = moved.split(separator: "/").map(String.init)
            if pieces.count >= 2,
               let targetMajor = categories.first(where: {
                   $0.kindRaw == kind.rawValue && $0.parentID == nil && $0.name == pieces[0]
               }),
               let child = categories.first(where: { $0.parentID == targetMajor.id && $0.name == pieces[1] }) {
                return child.id
            }
        }

        let alias = minorAlias[name] ?? name
        if let majorID {
            if let child = categories.first(where: { $0.parentID == majorID && $0.name == name }) {
                return child.id
            }
            if let child = categories.first(where: { $0.parentID == majorID && $0.name == alias }) {
                return child.id
            }
        }

        // 同一一级里没有，就在同类别里找同名二级（例如 数字娱乐 → 娱乐/游戏）
        if let child = categories.first(where: {
            $0.kindRaw == kind.rawValue && $0.parentID != nil && $0.name == alias
        }) {
            return child.id
        }
        // 再不行就看同类别里有没有同名的「一级」（例如收入的钱 人情往来 → 红包）
        if let major = categories.first(where: {
            $0.kindRaw == kind.rawValue && $0.parentID == nil && $0.name == alias
        }) {
            return major.id
        }
        return nil
    }

    static func matchAccount(_ source: String, in accounts: [Account]) -> Account? {
        let name = source.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        if let hit = accounts.first(where: { $0.name == name && !$0.isArchived }) { return hit }
        if let alias = accountAlias[name],
           let hit = accounts.first(where: { $0.name == alias && !$0.isArchived }) {
            return hit
        }
        return accounts.first(where: {
            !$0.isArchived && ($0.name.contains(name) || name.contains($0.name))
        })
    }
}

// MARK: - 落库

@MainActor
enum ImportRunner {

    static func run(
        document: ImportDocument,
        plan: ImportPlan,
        context: ModelContext,
        accounts: [Account],
        categories: [Category],
        existing: [Txn],
        progress: (Double) -> Void
    ) async throws -> ImportOutcome {
        var outcome = ImportOutcome()
        outcome.unreadable = document.unreadableRows
        outcome.exampleRows = document.exampleRows

        // 1. 账户：能对上就用已有的，对不上就新建（名字照抄，类型按关键字猜）
        var accountID: [String: UUID] = [:]
        var created = accounts
        for item in document.accountUsage {
            let name = item.name
            if name == BillImporter.emptyAccountName {
                if let id = plan.emptyAccountID {
                    accountID[name] = id
                    continue
                }
            }
            if let id = plan.accountChoice[name] {
                accountID[name] = id
                continue
            }
            if let hit = ImportMapping.matchAccount(name, in: created) ?? created.first(where: { $0.name == name }) {
                accountID[name] = hit.id
                continue
            }
            // 没得选才新建
            let account = Account(
                name: name,
                kind: ImportMapping.guessAccountKind(name),
                initialBalance: 0,
                iconName: ImportMapping.guessAccountKind(name).defaultSymbol,
                colorHex: ImportMapping.guessAccountKind(name).defaultColor,
                sortIndex: created.count
            )
            account.includeInAssets = name != BillImporter.emptyAccountName
            if name == BillImporter.emptyAccountName {
                account.note = "导入时原文件没填账户"
            }
            context.insert(account)
            created.append(account)
            accountID[name] = account.id
            outcome.newAccounts += 1
        }

        // 2. 分类：先用用户在界面上选的，没有再走自动匹配
        var majorID: [String: UUID] = [:]
        for item in document.categoryUsage {
            let key = "\(item.kind.rawValue)|\(item.name)"
            if let chosen = plan.categoryChoice[key], categories.contains(where: { $0.id == chosen }) {
                majorID[key] = chosen
                continue
            }
            if let matched = ImportMapping.matchMajor(item.name, kind: item.kind, in: categories) {
                majorID[key] = matched
            }
        }

        // 3. 标签：有就补一个「导入标签」分组（非主账本的账本名也当成标签）
        var tagID: [String: UUID] = [:]
        var tagNames = Set(document.bills.flatMap(\.tagNames))
        if plan.tagBooks {
            for name in document.bookNames.dropFirst() { tagNames.insert(name) }
        }
        if !tagNames.isEmpty {
            var groupID: UUID?
            if let found = try? context.fetch(FetchDescriptor<TagGroup>()).first(where: { $0.name == "导入标签" }) {
                groupID = found.id
            } else {
                let group = TagGroup(name: "导入标签", sortIndex: 99)
                context.insert(group)
                groupID = group.id
            }
            let existingTags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
            if let groupID {
                for name in tagNames {
                    if let hit = existingTags.first(where: { $0.name == name }) {
                        tagID[name] = hit.id
                    } else {
                        let tag = Tag(name: name, groupID: groupID, colorHex: "#3F5C86", sortIndex: tagID.count)
                        context.insert(tag)
                        tagID[name] = tag.id
                        outcome.newTags += 1
                    }
                }
            }
        }

        // 4. 去重指纹：日期到分钟 + 金额分 + 类型 + 账户 + 备注
        // 类型和账户必须进去，否则同一分钟的现金支出 100 和银行卡收入 100 会被当成同一笔
        var fingerprints = Set<String>()
        if plan.skipDuplicates {
            for txn in existing where !txn.isDeleted {
                fingerprints.insert(fingerprint(
                    date: txn.date,
                    amount: txn.amount,
                    note: txn.note,
                    kind: txn.kind,
                    accountID: txn.accountID,
                    targetID: txn.targetAccountID
                ))
            }
        }

        // 5. 写流水
        let bills = plan.includeNotCounted ? document.bills : document.bills.filter(\.counted)
        outcome.notCounted = document.bills.count - bills.count

        let totalSteps = max(bills.count + (plan.importTransfers ? document.transfers.count : 0), 1)
        var step = 0

        for row in bills {
            let key = row.key
            let category = row.minor.isEmpty ? nil : ImportMapping.matchMinor(
                row.minor,
                kind: row.kind,
                majorID: majorID[key],
                majorName: row.major,
                in: categories
            )
            let categoryID = category ?? majorID[key]

            let accountKey = BillImporter.displayAccount(row.accountName)
            guard let ownerID = accountID[accountKey] else { continue }

            let kind: TxnKind = row.kind == .transfer ? .expense : row.kind

            if plan.skipDuplicates {
                let stamp = fingerprint(
                    date: row.date,
                    amount: row.amount,
                    note: row.note,
                    kind: kind,
                    accountID: ownerID,
                    targetID: nil
                )
                if fingerprints.contains(stamp) {
                    outcome.duplicates += 1
                    step += 1
                    continue
                }
                fingerprints.insert(stamp)
            }

            let txn = Txn(
                amount: row.amount,
                kind: kind,
                date: row.date,
                note: row.note,
                accountID: ownerID,
                categoryID: categoryID
            )
            var names = row.tagNames
            if plan.tagBooks, !row.bookName.isEmpty, row.bookName != document.mainBook,
               !names.contains(row.bookName) {
                names.append(row.bookName)
            }
            if !names.isEmpty {
                txn.setTagIDs(names.compactMap { tagID[$0] })
            }
            // 「不计入余额」是整批定的：照常显示，但不加减账户余额
            if plan.excludeFromBalance {
                txn.countsInBalance = false
                outcome.excludedFromBalance += 1
            }
            context.insert(txn)
            outcome.inserted += 1

            // 源表里这笔支出退过款，补一条退款账单，否则支出会虚高
            if plan.writeRefunds, let refund = row.refund, refund.amount > 0 {
                let targetName = BillImporter.displayAccount(refund.accountName)
                let target = accountID[targetName] ?? ownerID
                let back = Txn(
                    amount: refund.amount,
                    kind: .refund,
                    date: refund.date ?? row.date,
                    note: row.note,
                    accountID: target,
                    categoryID: nil
                )
                back.refundOfID = txn.id
                // 原支出不计余额，退款也不能单方面加余额
                back.countsInBalance = txn.countsInBalance
                context.insert(back)
                outcome.refunds += 1
            }

            step += 1
            if step % 150 == 0 {
                progress(Double(step) / Double(totalSteps))
                // 让出主线程，进度条才走得动（2700 多笔不能一口气插完）
                await Task.yield()
            }
        }

        // 6. 内部转账：账户互转写成 transfer；余额调整默认跳过（那是校准，不是真花钱）
        if plan.importTransfers {
            for row in document.transfers {
                let isBalance = row.flow.contains("余额")
                if isBalance && !plan.includeBalanceAdjust {
                    outcome.balanceAdjust += 1
                    step += 1
                    continue
                }
                let fromKey = BillImporter.displayAccount(row.from)
                let toKey = BillImporter.displayAccount(row.to)
                guard let fromID = accountID[fromKey], let toID = accountID[toKey] else {
                    outcome.balanceAdjust += 1
                    step += 1
                    continue
                }
                // 转账也要去重，否则同一份账单导入两次，转账会被再记一遍
                if plan.skipDuplicates {
                    let stamp = fingerprint(
                        date: row.date,
                        amount: row.amount,
                        note: row.note,
                        kind: .transfer,
                        accountID: fromID,
                        targetID: toID
                    )
                    if fingerprints.contains(stamp) {
                        outcome.duplicates += 1
                        step += 1
                        continue
                    }
                    fingerprints.insert(stamp)
                }

                let txn = Txn(
                    amount: row.amount,
                    kind: .transfer,
                    date: row.date,
                    note: row.note,
                    accountID: fromID,
                    targetAccountID: toID
                )
                if plan.excludeFromBalance {
                    txn.countsInBalance = false
                    outcome.excludedFromBalance += 1
                }
                context.insert(txn)
                outcome.transfers += 1
                step += 1
                if step % 150 == 0 {
                    progress(Double(step) / Double(totalSteps))
                    await Task.yield()
                }
            }
        } else {
            outcome.transfers = 0
            outcome.balanceAdjust = document.transfers.count
        }

        progress(1)
        // 写库失败要往上报，不能 try? 吞掉——界面会照着笔数显示「共写入 N 笔」
        try context.save()
        return outcome
    }

    /// 指纹：日期到分钟 + 金额分 + 类型 + 账户 + 备注前 24 字。
    /// 光标挪一下都不至于撞，撞了才是真重复。
    private static func fingerprint(
        date: Date,
        amount: Double,
        note: String,
        kind: TxnKind,
        accountID: UUID?,
        targetID: UUID?
    ) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let minutes = String(format: "%04d%02d%02d%02d%02d",
                             comps.year ?? 0, comps.month ?? 0, comps.day ?? 0,
                             comps.hour ?? 0, comps.minute ?? 0)
        let owner = accountID?.uuidString.prefix(8) ?? "-"
        let target = targetID?.uuidString.prefix(8) ?? "-"
        return "\(minutes)|\(Int((amount * 100).rounded()))|\(kind.rawValue)|\(owner)|\(target)|\(note.prefix(24))"
    }
}
