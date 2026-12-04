import Foundation

// MARK: - 场景

public enum PaymentScene: String, CaseIterable, Codable {
    case xianyu = "闲鱼"
    case wechat = "微信"
    case alipay = "支付宝"
    case taobao = "淘宝"
    case jingdong = "京东"
    case douyin = "抖音"
    case meituan = "美团"
    case unknown = "未知"

    /// 这张截图是否自带可信的订单号（决定能不能做严格判重）
    public var carriesOrderID: Bool {
        switch self {
        case .xianyu, .taobao, .jingdong, .douyin, .meituan: return true
        case .alipay, .wechat, .unknown: return false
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

    /// 最终实付标签：电商 / 外卖订单的「实付款 / 实付 / 合计 / 到手价」。
    /// 同行右侧可能出现「共减 ¥1.46 合计 ¥16.54」两个金额，实付是绝对值最大的那个。
    /// 顺序讲究：长词在前，避免「实付」这个子串抢在「实付款 / 实付金额」之前匹配。
    private static let finalPayLabels = ["实付款", "实付金额", "实付", "到手价", "合计"]

    /// 总额标签
    private static let grossLabels = ["成交价", "付款金额", "支付金额",
                                      "转账金额", "收款金额", "到账金额", "退款金额"]

    /// 订单号标签，按可信度排序（交易单号 > 转账单号 > 收款单号 > 订单编号 > 商户单号）
    private static let orderLabels = ["交易单号", "转账单号", "收款单号", "订单编号", "订单号",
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

    /// 电商 / 外卖订单页里、不带金额却又夹在商品名和金额之间的 UI 词。
    /// 不排除的话，「实付款」上方的「再买一单 / 赠品 / 已签收 / 平台优惠」会被当成商户名。
    private static let ecommerceBanned = ["交易完成", "已签收", "签收", "再买一单", "再来一单",
                                          "再次购买", "加购物车", "申请售后", "追加评价",
                                          "删除订单", "评价", "晒单", "去报销", "联系商家",
                                          "联系骑手", "联系骑士", "取消订单", "立即领取",
                                          "7天无理由", "无理由退货", "价保", "准时宝", "放心吃",
                                          "保障", "赠品", "数量", "规格", "收货人", "收货地址",
                                          "下单时间", "付款时间", "发货时间", "成交时间",
                                          "物流", "配送", "发票", "热卖", "加倍补", "限时福利",
                                          // 价格明细与营销字段
                                          "优惠", "运费", "总价", "立减", "京豆", "PLUS",
                                          "自营", "红包", "粉丝群", "元券", "专享"]

    // MARK: 场景判定

    public static func detectScene(_ page: OCRPage) -> PaymentScene {
        // 闲鱼：成交价 / 预估到手 是它独有的字段（先判，避免被淘宝系误收）
        if page.has("成交价") || page.has("预估到手") { return .xianyu }
        if page.has("交易成功") && page.has("订单编号") { return .xianyu }

        // 微信 / 支付宝排在电商平台前：给京东、抖音、美团付款时，微信/支付宝的
        // 支付结果页也会出现这些商户名，别抢判成电商平台。
        if page.has("零钱明细") || page.has("微信支付") || page.has("当前状态")
            || page.has("已存入零钱") || page.has("支付成功") || page.has("收款到账")
            || page.has("转账成功") {
            return .wechat
        }
        if page.has("账单详情") { return .alipay }
        if page.has("创建时间") && page.has("商品说明") { return .alipay }

        // 电商 / 外卖订单页
        if page.has("抖音") { return .douyin }
        if page.has("京东") { return .jingdong }
        if page.has("美团") { return .meituan }
        // 淘宝闪购（蜂鸟 / 准时达 / 骑士是外卖配送信号）与淘宝购物归同一个场景
        if page.has("闪购") || page.has("蜂鸟") || page.has("准时达") || page.has("骑士")
            || page.has("淘宝") || page.has("天猫") {
            return .taobao
        }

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
        let isEcommerce = scene == .taobao || scene == .jingdong || scene == .douyin || scene == .meituan
        var title = isEcommerce ? ecommerceTitle(page, amountLine: hit.line)
                                : titleAbove(page, amountLine: hit.line)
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
        // 电商 / 外卖订单的「实付」优先：同行可能同时有「共减 X 合计 Y」，取绝对值最大
        if let hit = finalPayAmount(page) {
            notes.append("按「\(hit.label)」记账")
            return AmountHit(signed: hit.value, hasSign: hit.hasSign, line: hit.line)
        }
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
    /// `preferMax`：同一行有多个金额时取绝对值最大的（用于「实付款 共减X 合计Y」这种）。
    private static func labeledAmount(_ page: OCRPage,
                                      labels: [String],
                                      preferMax: Bool = false) -> LabelHit? {
        for label in labels {
            guard let labelLine = page.lines.first(where: {
                $0.text.contains(label) && $0.x < 0.40
            }) else { continue }

            let row = page.row(of: labelLine)
            let rightPieces = row.filter { $0.x > labelLine.x + 0.02 }
            let rightText = rightPieces.map { $0.text }.joined(separator: " ")

            let rightTokens = MoneyParser.tokens(in: rightText)
            if !rightTokens.isEmpty {
                let token = preferMax
                    ? rightTokens.max(by: { abs($0.value) < abs($1.value) })!
                    : rightTokens.first!
                let valueLine = rightPieces.first { !MoneyParser.tokens(in: $0.text).isEmpty }
                return LabelHit(value: token.value,
                                hasSign: token.explicitSign,
                                line: valueLine ?? labelLine,
                                label: label)
            }
            // 标签和金额被 OCR 合成同一行
            let sameLineTokens = MoneyParser.tokens(in: labelLine.text)
            if !sameLineTokens.isEmpty {
                let token = preferMax
                    ? sameLineTokens.max(by: { abs($0.value) < abs($1.value) })!
                    : sameLineTokens.last!
                return LabelHit(value: token.value,
                                hasSign: token.explicitSign,
                                line: labelLine,
                                label: label)
            }
        }
        return nil
    }

    /// 电商 / 外卖订单的最终实付金额。
    /// 先走经典布局（标签靠左、金额靠右），再兜底「实付¥21.62」「合计¥12.35」这种
    /// 标签和金额被 OCR 合并成一行、整行靠右的情况（靠右行会被 `labeledAmount` 的
    /// `x < 0.40` 条件挡掉）。
    private static func finalPayAmount(_ page: OCRPage) -> LabelHit? {
        for label in finalPayLabels {
            // 经典布局：标签靠左
            if let hit = labeledAmount(page, labels: [label], preferMax: true) {
                // 「合计收款」是收入备注（微信零钱明细里常见），不是电商实付，跳过
                if label == "合计" && hit.line.text.contains("收款") { continue }
                return hit
            }
            // 兜底：标签 + 金额合并成一行（不限横向位置），跳过优惠 / 原价这类干扰行
            for line in page.lines {
                guard line.text.contains(label) else { continue }
                let text = line.text
                if ["优惠", "原价", "余额", "红包", "立减", "共减", "运费", "总价", "收款"]
                    .contains(where: { text.contains($0) }) { continue }
                let tokens = MoneyParser.tokens(in: text)
                guard !tokens.isEmpty else { continue }
                let token = tokens.max(by: { abs($0.value) < abs($1.value) })!
                return LabelHit(value: token.value,
                                hasSign: token.explicitSign,
                                line: line,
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
        // 只留数字和 ASCII 字母：订单号行常被 OCR 拼上「复制 / 粘贴」这类中文按钮文字，
        // isLetter 对中文也返回 true，必须额外限定 ASCII。
        var digits = value.trimmed.filter { $0.isNumber || ($0.isASCII && $0.isLetter) }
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

    /// 电商 / 外卖订单的标题：优先取店铺名（含「旗舰 / 药房 / 烧烤」等辨识词），
    /// 找不到再退回金额上方最近的一行文字。店铺名比商品卖点 / 功效更稳定，
    /// 也更容易让分类命中（例如「京东大药房」里的「药」能归到医疗）。
    private static func ecommerceTitle(_ page: OCRPage, amountLine: OCRLine) -> String {
        let lower = amountLine.centerY + 0.012
        let upper = min(amountLine.centerY + 0.45, 0.93)

        func isCandidate(_ line: OCRLine) -> Bool {
            let text = line.text
            guard line.centerY > lower, line.centerY < upper else { return false }
            guard !line.trimmed.isEmpty else { return false }
            guard MoneyParser.tokens(in: text).isEmpty else { return false }
            guard !titleBanned.contains(where: { text.contains($0) }) else { return false }
            guard !ecommerceBanned.contains(where: { text.contains($0) }) else { return false }
            guard text.range(of: "(共|合计)?\\s*[0-9]+\\s*件", options: .regularExpression) == nil else { return false }
            guard text.range(of: "^x\\s*[0-9]+", options: [.regularExpression, .caseInsensitive]) == nil else { return false }
            return true
        }

        let candidates = page.lines.filter(isCandidate)

        // 店铺 / 商品名关键词，辨识度高的在前，「店」放最后兜底
        let shopKeywords = ["旗舰", "大药房", "药房", "烧烤", "火锅", "超市", "商城",
                            "便利店", "餐厅", "食堂", "面馆", "饭店", "酒楼", "专营",
                            "官方", "店"]
        for kw in shopKeywords {
            if let line = candidates.first(where: { $0.text.contains(kw) }) {
                return line.trimmed
            }
        }

        // 没有店铺名特征，取金额上方最近的一行
        if let nearest = candidates.min(by: { $0.centerY < $1.centerY }) {
            return nearest.trimmed
        }
        return ""
    }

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
            if ecommerceBanned.contains(where: { text.contains($0) }) { continue }
            // 数量 / 件数行：共10件、x1、1盒
            if text.range(of: "(共|合计)?\\s*[0-9]+\\s*件", options: .regularExpression) != nil { continue }
            if text.range(of: "^x\\s*[0-9]+", options: [.regularExpression, .caseInsensitive]) != nil { continue }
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
