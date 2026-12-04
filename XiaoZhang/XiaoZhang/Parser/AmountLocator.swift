import Foundation

/// 页面上的一个金额候选。
public struct AmountCandidate {
    public let line: OCRLine
    public let token: MoneyToken
    public let score: Double
    /// 该行字号 / 全页中位字号，用来区分“主金额”和正文里的金额
    public let heightRatio: Double

    public var signed: Decimal { token.value }

    /// 主金额的字号通常是正文的 1.7~2.4 倍，正文里的金额（余额、备注）都在 1.2 倍以内
    public var isLarge: Bool { heightRatio >= AmountLocator.largeRatio }
}

/// 通用主金额定位。
///
/// 不依赖“某个 App 的固定布局”，只用三条任何人都逃不掉的视觉规律：
/// 1. **字号**——主金额一定是整页最大的那行数字，余额、备注、订单金额都是正文大小；
/// 2. **符号**——`+ / -` 是方向与“这是本次金额”的双重信号，`¥` 次之；
/// 3. **语义排除**——同行（或左侧标签）出现“余额 / 优惠 / 红包”，一律不是本次交易额。
///
/// 微信、支付宝、闲鱼、银行 App 在这三条上是共通的，所以这套规则可以跨场景使用。
public enum AmountLocator {

    /// 认定为“大字”的字号比阈值。实测主金额 1.7~2.4x，正文最大 1.2x，取中间值。
    public static let largeRatio: Double = 1.35

    private static let minScore: Double = 2.2

    /// 出现这些词时，该行的数字不是本次交易金额
    private static let excludedWords = [
        "余额", "额度", "可用", "剩余", "优惠", "红包", "立减",
        "抵扣", "积分", "原价", "运费", "税费", "手续费", "服务费"
    ]

    public struct Result {
        public let candidate: AmountCandidate
        public let notes: [String]
    }

    public static func locate(in page: OCRPage) -> Result? {
        guard !page.lines.isEmpty else { return nil }

        let heights = page.lines.map { $0.h }.sorted()
        let median = max(heights[heights.count / 2], 0.0001)

        var candidates: [AmountCandidate] = []

        for line in page.lines {
            let tokens = MoneyParser.tokens(in: line.text)
            guard !tokens.isEmpty else { continue }
            // 一行里有多个金额时取绝对值最大的那个，其他多是“数量 / 单价”
            guard let token = tokens.max(by: { abs($0.value) < abs($1.value) }) else { continue }

            let ratio = line.h / median
            var score = 0.0

            if ratio >= largeRatio {
                score += 3.0
            } else if ratio >= 1.18 {
                score += 0.8
            }

            if token.explicitSign { score += 1.2 }
            if token.currencyMarked { score += 1.0 }

            // 整行除了金额几乎没有别的字 → 它是“独立展示的金额”
            if residue(in: line.text) <= 1 { score += 1.2 }

            // 页面纵向位置：0.30~0.90 是正文区，顶部是状态栏，底部是按钮 / 营销位
            if (0.30...0.90).contains(line.centerY) {
                score += 0.4
            } else {
                score -= 1.5
            }

            // 明细区的标签都在最左侧，金额不该出现在那里
            if line.x < 0.32 { score -= 1.0 }

            // 账单列表里一屏有多笔时，用户想看的那笔通常在屏幕中间
            score += 0.6 * (1 - min(1.0, abs(line.centerY - 0.5) * 2))

            let rowText = page.row(of: line).map { $0.text }.joined(separator: " ")
            if excludedWords.contains(where: { rowText.contains($0) }) { score -= 4.0 }

            candidates.append(AmountCandidate(line: line,
                                              token: token,
                                              score: score,
                                              heightRatio: ratio))
        }

        candidates.sort { $0.score > $1.score }
        guard let best = candidates.first, best.score >= minScore else { return nil }

        // 出现多个大字金额 → 这是账单列表，不是单笔详情
        var notes: [String] = []
        let large = candidates.filter { $0.isLarge }
        let others = large.filter { abs($0.line.centerY - best.line.centerY) > 0.01 }
        if let second = others.first, best.score - second.score < 1.0 {
            notes.append("这一屏有多笔账单，已按中间那一笔识别，请确认金额")
        }

        return Result(candidate: best, notes: notes)
    }

    /// 去掉数字、符号、货币单位和空白后还剩多少字。
    /// 结果为 0~1 说明这行基本只是“一个金额”。
    private static func residue(in text: String) -> Int {
        let cleaned = text.replacingOccurrences(of: "[0-9,.\\s¥￥$+\\-−–元]",
                                                with: "",
                                                options: .regularExpression)
        return cleaned.count
    }
}
