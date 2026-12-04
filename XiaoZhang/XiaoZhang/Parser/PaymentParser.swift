import Foundation

// MARK: - 场景

public enum PaymentScene: String, CaseIterable, Codable {
    case xianyu = "闲鱼"
    case wechat = "微信"
    case alipay = "支付宝"
    case unknown = "未知"

    /// 这张截图是否自带可信的订单号（决定能不能做严格判重）
    public var carriesOrderID: Bool {
        switch self {
        case .xianyu: return true
        case .alipay: return false
        case .wechat: return false
        case .unknown: return false
        }
    }
}

public enum MoneyDirection: String, Codable {
    case income = "收入"
    case expense = "支出"
}

// MARK: - 解析结果

public struct ParsedPayment: Codable {
    public var scene: PaymentScene
    public var direction: MoneyDirection
    /// 记账金额（净额：已扣手续费）
    public var amount: Decimal
    /// 原始金额（页面上写的总额）
    public var gross: Decimal?
    /// 手续费（绝对值）
    public var fee: Decimal?
    public var title: String
    public var counterparty: String
    public var orderID: String?
    public var occurredAt: Date?
    public var confidence: Double
    /// 给人看的提示，比如“手续费已扣除”“未识别到订单号”
    public var notes: [String]

    public init(scene: PaymentScene,
                direction: MoneyDirection,
                amount: Decimal,
                gross: Decimal? = nil,
                fee: Decimal? = nil,
                title: String = "",
                counterparty: String = "",
                orderID: String? = nil,
                occurredAt: Date? = nil,
                confidence: Double = 0.5,
                notes: [String] = []) {
        self.scene = scene
        self.direction = direction
        self.amount = amount
        self.gross = gross
        self.fee = fee
        self.title = title
        self.counterparty = counterparty
        self.orderID = orderID
        self.occurredAt = occurredAt
        self.confidence = confidence
        self.notes = notes
    }
}

// MARK: - 解析器

/// 支付截图解析。
///
/// 结构上是两层的：
/// 1. **结构化标签**（成交价 / 预估到手 / 实付款）—— 有就优先用，因为这类标签
///    在页面上只会指向一个金额，比任何位置推断都可靠；
/// 2. **通用金额定位**（`AmountLocator`）—— 没有标签时按字号找整页最大的那个数字。
///
/// 场景（微信 / 支付宝 / 闲鱼）只影响手续费处理和文案，不决定能不能解析：
/// 认不出是哪个 App，只要找得到主金额，照样出结果，只是置信度低一些。
public enum PaymentParser {

    // MARK: 主金额标签

    /// 净额标签：页面上写的已经是到手金额
    private static let netLabels = ["预估到手", "预计到手", "实际到账", "实际收入"]

    /// 总额标签
    private static let grossLabels = ["成交价", "实付款", "实付金额", "付款金额",
                                      "支付金额", "转账金额", "收款金额", "到账金额", "退款金额"]

    /// 订单号标签，按可信度排序（交易单号 > 转账单号 > 收款单号 > 订单编号 > 商户单号）
    private static let orderLabels = ["交易单号", "转账单号", "收款单号", "订单编号",
                                      "支付单号", "交易流水号", "商户单号"]

    /// 标题区要跳过的词：页面导航、状态词，以及明细区的字段标签
    private static let titleBanned = ["零钱明细", "微信支付", "全部账单", "账单详情", "交易详情",
                                      "当前状态", "支付成功", "已存入零钱", "交易成功",
                                      "使用零钱支付", "使用银行卡支付", "零钱", "银行卡",
                                      "关闭", "返回", "明细", "账单服务",
                                      // 明细区字段标签：金额正上方常常是它们，不是商户名
                                      "成交价", "预估到手", "预计到手", "软件服务费", "服务费",
                                      "手续费", "订单编号", "商品说明", "创建时间", "商户全称",
                                      "收单机构", "支付方式", "交易单号", "转账单号", "收款单号",
                                      "商户单号", "支付时间", "转账时间", "到账时间", "当前状态"]

    // MARK: 场景判定

    public static func detectScene(_ page: OCRPage) -> PaymentScene {
        // 闲鱼：成交价 / 预估到手 是它独有的字段
        if page.has("成交价") || page.has("预估到手") { return .xianyu }
        // 支付宝账单详情
        if page.has("账单详情") { return .alipay }
        if page.has("创建时间") && page.has("商品说明") { return .alipay }
        // 微信：支付成功页与「零钱明细」详情页共用一套结构
        if page.has("零钱明细") || page.has("微信支付") || page.has("当前状态")
            || page.has("已存入零钱") || page.has("支付成功") || page.has("收款到账")
            || page.has("转账成功") {
            return .wechat
        }
        if page.has("交易成功") && page.has("订单编号") { return .xianyu }
        return .unknown
    }

    // MARK: 入口

    public static func parse(_ page: OCRPage) -> ParsedPayment? {
        guard !page.lines.isEmpty else { return nil }
        let scene = detectScene(page)
        var notes: [String] = []

        // ---- 1. 主金额 ----
        guard let hit = resolveAmount(page, notes: &notes) else { return nil }
        let signed = hit.signed
        let magnitude = abs(signed)

        // ---- 2. 方向 ----
        let direction = resolveDirection(page, signed: signed, hasSign: hit.hasSign)

        // ---- 3. 总额与手续费 ----
        var amount = magnitude
        var gross = magnitude
        var fee: Decimal?

        // 页面同时给了成交价和到手价时，成交价就是总额
        if let g = labeledAmount(page, labels: ["成交价"]), abs(g.value) > magnitude {
            gross = abs(g.value)
        }

        // 支付宝账单详情的「分账」是额外扣款，主金额是总额；
        // 而微信零钱明细的备注若写明「合计收款」，说明大字已经是净额，不能再扣。
        if page.has("分账") {
            var feeTotal: Decimal = 0
            for line in page.lines where line.text.contains("分账") {
                if let v = MoneyParser.tokens(in: line.text).last?.value {
                    feeTotal += abs(v)
                }
            }
            let alreadyNet = page.has("合计收款") || page.has("实际到账") || page.has("预估到手")
            if feeTotal > 0, !alreadyNet, feeTotal < magnitude {
                fee = feeTotal
                amount = magnitude - feeTotal
                gross = magnitude
                notes.append("页面另扣手续费 \(feeTotal)，按到手 \(amount) 记账")
            }
        }

        // ---- 4. 订单号 ----
        let orderID = extractOrderID(page)

        // ---- 5. 时间 ----
        let occurredAt = extractDate(page)

        // ---- 6. 标题 ----
        var title = titleAbove(page, amountLine: hit.line)
        // 支付宝「商品说明」比页头标题更具体
        if let label = page.first(containing: "商品说明"),
           let value = page.value(beside: label) {
            let full = value.trimmed + trailingContinuation(page, after: value)
            if full.count > 1 { title = full }
        }
        title = fixOCRTitle(title)

        // ---- 7. 置信度 ----
        var confidence = 0.78
        if hit.hasSign { confidence += 0.05 }
        if orderID != nil { confidence += 0.08 }
        if occurredAt != nil { confidence += 0.04 }
        if scene == .unknown { confidence -= 0.15 }
        if notes.contains(where: { $0.contains("请确认") }) { confidence -= 0.16 }

        if orderID == nil {
            notes.append("未识别到订单号，只能按金额和时间弱判重")
        }

        return ParsedPayment(scene: scene,
                             direction: direction,
                             amount: amount,
                             gross: gross,
                             fee: fee,
                             title: title,
                             counterparty: title,
                             orderID: orderID,
                             occurredAt: occurredAt,
                             confidence: max(0.3, min(confidence, 0.97)),
                             notes: notes)
    }

    // MARK: - 金额来源

    private struct AmountHit {
        let signed: Decimal
        let hasSign: Bool
        let line: OCRLine
    }

    private static func resolveAmount(_ page: OCRPage, notes: inout [String]) -> AmountHit? {
        if let hit = labeledAmount(page, labels: netLabels) {
            notes.append("按「\(hit.label)」记账")
            return AmountHit(signed: hit.value, hasSign: hit.hasSign, line: hit.line)
        }
        if let hit = labeledAmount(page, labels: grossLabels) {
            return AmountHit(signed: hit.value, hasSign: hit.hasSign, line: hit.line)
        }
        if let located = AmountLocator.locate(in: page) {
            notes.append(contentsOf: located.notes)
            return AmountHit(signed: located.candidate.signed,
                             hasSign: located.candidate.token.explicitSign,
                             line: located.candidate.line)
        }
        return nil
    }

    private struct LabelHit {
        let value: Decimal
        let hasSign: Bool
        let line: OCRLine
        let label: String
    }

    /// 找某个标签同一行右侧的金额。
    /// 标签必须靠左（x < 0.40），否则会把正文里顺带提到的词当成标签。
    private static func labeledAmount(_ page: OCRPage, labels: [String]) -> LabelHit? {
        for label in labels {
            guard let labelLine = page.lines.first(where: {
                $0.text.contains(label) && $0.x < 0.40
            }) else { continue }

            let row = page.row(of: labelLine)
            let rightPieces = row.filter { $0.x > labelLine.x + 0.02 }
            let rightText = rightPieces.map { $0.text }.joined(separator: " ")

            if let token = MoneyParser.tokens(in: rightText).first {
                let valueLine = rightPieces.first { !MoneyParser.tokens(in: $0.text).isEmpty }
                return LabelHit(value: token.value,
                                hasSign: token.explicitSign,
                                line: valueLine ?? labelLine,
                                label: label)
            }
            // 标签和金额被 OCR 合成同一行
            if let token = MoneyParser.tokens(in: labelLine.text).last {
                return LabelHit(value: token.value,
                                hasSign: token.explicitSign,
                                line: labelLine,
                                label: label)
            }
        }
        return nil
    }

    // MARK: - 方向

    private static func resolveDirection(_ page: OCRPage,
                                         signed: Decimal,
                                         hasSign: Bool) -> MoneyDirection {
        // 带符号最可靠：-10.00 支出，+35.00 收入
        if hasSign { return signed < 0 ? .expense : .income }

        let incomeWords = ["已存入零钱", "收款到账", "已收款", "转账成功", "收款成功",
                           "已退款", "退款成功", "已到账", "收入"]
        for word in incomeWords where page.has(word) { return .income }

        let expenseWords = ["支付成功", "付款成功", "已支付", "待付款",
                            "使用零钱支付", "使用银行卡支付", "支出"]
        for word in expenseWords where page.has(word) { return .expense }

        // 闲鱼卖家视角
        if page.has("预估到手") || page.has("成交价") { return .income }

        return .expense
    }

    // MARK: - 订单号

    private static func extractOrderID(_ page: OCRPage) -> String? {
        for label in orderLabels {
            guard let labelLine = page.lines.first(where: {
                $0.text.contains(label) && $0.x < 0.40
            }) else { continue }
            if let value = orderValue(page, label: labelLine) { return value }
        }
        return nil
    }

    private static func orderValue(_ page: OCRPage, label: OCRLine) -> String? {
        guard let value = page.value(beside: label) else { return nil }
        var digits = value.trimmed.filter { $0.isNumber || $0.isLetter }
        guard digits.count >= 8 else { return nil }

        // 单号过长会被折到下一行，接上同 x 的纯数字短行
        let tail = page.lines.filter { candidate in
            abs(candidate.x - value.x) < 0.06 &&
            candidate.centerY < value.centerY - 0.004 &&
            candidate.centerY > value.centerY - 0.055 &&
            !candidate.trimmed.isEmpty &&
            candidate.trimmed.allSatisfy { $0.isNumber }
        }.max { $0.centerY < $1.centerY }

        if let tail = tail { digits += tail.trimmed }
        return digits.count >= 8 ? digits : nil
    }

    // MARK: - 时间

    private static let dateRegex = try! NSRegularExpression(
        pattern: "(?<!\\d)(\\d{4})\\s*[-/.年]\\s*(\\d{1,2})\\s*[-/.月]\\s*(\\d{1,2})\\s*日?\\s*(\\d{1,2}):(\\d{2})(?::(\\d{2}))?"
    )

    private static func extractDate(_ page: OCRPage) -> Date? {
        for line in page.lines {
            let ns = line.text as NSString
            let full = NSRange(location: 0, length: ns.length)
            guard let match = dateRegex.firstMatch(in: line.text, range: full) else { continue }

            func group(_ index: Int) -> Int? {
                let range = match.range(at: index)
                guard range.location != NSNotFound else { return nil }
                return Int(ns.substring(with: range))
            }

            guard let year = group(1), let month = group(2), let day = group(3),
                  let hour = group(4), let minute = group(5) else { continue }

            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            comps.second = group(6) ?? 0
            if let date = Calendar.current.date(from: comps) { return date }
        }
        return nil
    }

    // MARK: - 标题

    /// 主金额上方最近的那行文字，就是商户名 / 交易说明。
    /// 搜索范围要够大（0.30），因为金额上方可能先遇到「软件服务费」「预估到手」这类字段，
    /// 真正的商户名往往再往上一两行。
    private static func titleAbove(_ page: OCRPage, amountLine: OCRLine) -> String {
        let candidates = page.lines.filter { line in
            line.centerY > amountLine.centerY + 0.012 &&
            line.centerY < amountLine.centerY + 0.30 &&
            line.centerY < 0.93 &&
            !line.trimmed.isEmpty &&
            MoneyParser.tokens(in: line.text).isEmpty
        }.sorted { $0.centerY < $1.centerY }

        for line in candidates {
            let text = line.trimmed
            if text.count < 2 { continue }
            if titleBanned.contains(where: { text.contains($0) }) { continue }
            if text.allSatisfy({ $0.isNumber || $0 == ":" || $0 == "." }) { continue }

            // 长商品名会被 OCR 拆成两行（上面一行长、下面一行只剩尾巴），
            // 也会把同一行拆成几段。先把折行收进来，再逐行横向拼回去。
            var blockLines = [line]
            var cursorY = line.centerY
            for _ in 0..<2 {
                guard let above = page.lines.filter({ candidate in
                    candidate.centerY > cursorY + 0.005 &&
                    candidate.centerY < cursorY + 0.030 &&
                    abs(candidate.x - line.x) < 0.06 &&
                    MoneyParser.tokens(in: candidate.text).isEmpty &&
                    !candidate.trimmed.isEmpty
                }).min(by: { $0.centerY < $1.centerY }) else { break }
                blockLines.append(above)
                cursorY = above.centerY
            }

            var seen = Set<String>()
            var parts: [String] = []
            for blockLine in blockLines.sorted(by: { $0.centerY > $1.centerY }) {
                let pieces = page.row(of: blockLine, tolerance: 0.012)
                    .filter { $0.x < 0.80 && MoneyParser.tokens(in: $0.text).isEmpty }
                    .sorted { $0.x < $1.x }
                for piece in pieces {
                    let t = piece.trimmed
                    guard !t.isEmpty, !seen.contains(t) else { continue }
                    seen.insert(t)
                    parts.append(t)
                }
            }

            let merged = joinPieces(parts)
            return merged.count >= 2 ? merged : text
        }
        return ""
    }

    /// 中文折行不该补空格（「改id序列」+「号 刷机」→「改id序列号 刷机」），
    /// 只有两边都是 ASCII 时才需要空格分隔。
    private static func joinPieces(_ parts: [String]) -> String {
        var result = ""
        for part in parts {
            if result.isEmpty {
                result = part
                continue
            }
            let needsSpace = (result.last?.isASCII ?? false)
                && (part.first?.isASCII ?? false)
                && result.last != " "
            result += (needsSpace ? " " : "") + part
        }
        return result
    }

    /// OCR 常见的错字，只修明确无歧义的
    private static func fixOCRTitle(_ text: String) -> String {
        text.replacingOccurrences(of: "闹鱼", with: "闲鱼")
    }

    /// 商品说明被折行时，把下面紧跟的续行接上
    private static func trailingContinuation(_ page: OCRPage, after line: OCRLine) -> String {
        var result = ""
        var cursor = line.centerY
        for _ in 0..<3 {
            let next = page.lines.filter { candidate in
                candidate.centerY < cursor - 0.005 &&
                candidate.centerY > cursor - 0.045 &&
                candidate.x > 0.22 &&
                MoneyParser.tokens(in: candidate.text).isEmpty &&
                !candidate.text.contains("关联") &&
                !candidate.trimmed.isEmpty
            }.sorted { $0.centerY > $1.centerY }.first
            guard let n = next else { break }
            result += n.trimmed
            cursor = n.centerY
        }
        return result
    }
}
