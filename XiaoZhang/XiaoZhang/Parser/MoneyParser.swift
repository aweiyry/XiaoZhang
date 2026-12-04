import Foundation

/// 从一个文本片段里抽出来的金额。
public struct MoneyToken {
    /// 已带符号的金额：`-¥0.56` → -0.56
    public let value: Decimal
    /// 是否带 ¥ / $ 等货币符号
    public let currencyMarked: Bool
    /// 是否带显式的 + / -
    public let explicitSign: Bool

    public init(value: Decimal, currencyMarked: Bool, explicitSign: Bool) {
        self.value = value
        self.currencyMarked = currencyMarked
        self.explicitSign = explicitSign
    }
}

/// 金额识别。核心原则：宁可漏，不可错。
///
/// 判定为金额必须满足以下之一：
/// - 带货币符号（¥ ￥ $）
/// - 带显式正负号且带小数（+35.00 / -0.56）
/// - 带两位小数（12.35）
///
/// 并额外排除日期、时间、掩码卡号、长串订单号、商品规格（150g）等噪声。
public enum MoneyParser {

    private static let numberRegex: NSRegularExpression = {
        // 负号有三种写法：ASCII 连字符 -、数学减号 −(U+2212)、短破折号 –(U+2013)。
        // 微信「零钱明细」的 -10.00 经常被识别成后两种，只认 ASCII 会漏掉整笔支出。
        let pattern = "(?<![0-9.,])([+\\-−–])?\\s*([¥￥$])?\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)(?![0-9])"
        return try! NSRegularExpression(pattern: pattern)
    }()

    /// 整行含以下特征时不当作金额行
    private static let noiseRegexes: [NSRegularExpression] = {
        let raws: [String] = [
            "[0-9]{4}\\s*[-/.年]\\s*[0-9]{1,2}\\s*[-/.月]\\s*[0-9]{1,2}", // 2026-12-03 / 2026年12月3日
            "[0-9]{1,2}:[0-9]{2}",                                        // 21:48 / 13:07
            "\\*{2,}",                                                     // 183****28
            "[0-9]{13,}",                                                  // 3316601607083029284
            "[0-9]+\\s*(?:g|kg|ml|mL|GB|MB|TB)\\b"                         // 150g
        ]
        return raws.map { try! NSRegularExpression(pattern: $0) }
    }()

    /// 这一行是否整体属于“非金额行”（日期、时间、卡号、编号、规格）
    public static func isNoise(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        for r in noiseRegexes where r.firstMatch(in: text, range: range) != nil {
            return true
        }
        return false
    }

    /// 噪声片段的位置。注意：不能因为整行含噪声就丢掉整行——
    /// 支付宝分账行是「分账-软件服务费（512746214716700… -0.35」，
    /// 编号和金额在同一行，整行丢弃会漏掉真实金额。
    private static func noiseRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var ranges: [NSRange] = []
        for r in noiseRegexes {
            r.enumerateMatches(in: text, range: full) { match, _, _ in
                if let match = match { ranges.append(match.range) }
            }
        }
        return ranges
    }

    /// 抽出文本里所有可信的金额
    public static func tokens(in text: String) -> [MoneyToken] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let blocked = noiseRanges(in: text)
        var result: [MoneyToken] = []

        numberRegex.enumerateMatches(in: text, range: full) { match, _, _ in
            guard let match = match else { return }

            // 落在编号 / 日期片段内部的一律不用
            for r in blocked where NSIntersectionRange(r, match.range).length > 0 { return }

            let signRange = match.range(at: 1)
            let markRange = match.range(at: 2)
            let sign = signRange.location == NSNotFound ? "" : ns.substring(with: signRange)
            let mark = markRange.location == NSNotFound ? "" : ns.substring(with: markRange)
            let raw = ns.substring(with: match.range(at: 3))
            let cleaned = raw.replacingOccurrences(of: ",", with: "")
            let hasDecimal = cleaned.contains(".")
            let hasMark = !mark.isEmpty
            let hasSign = !sign.isEmpty

            // 三个特征全无 → 大概率是数量、编号、时间片段，丢弃
            guard hasMark || hasSign || hasDecimal else { return }

            // 纯整数且位数过多 → 编号
            if !hasDecimal && cleaned.count > 9 { return }

            guard let base = Decimal(string: cleaned), base > 0 else { return }
            guard base < Decimal(string: "1000000")! else { return }

            let value = isMinus(sign) ? -base : base
            result.append(MoneyToken(value: value, currencyMarked: hasMark, explicitSign: hasSign))
        }

        return result
    }

    /// 取第一个可信金额
    public static func firstValue(in text: String) -> Decimal? {
        tokens(in: text).first?.value
    }

    /// 负号的三种 Unicode 写法
    private static func isMinus(_ sign: String) -> Bool {
        sign == "-" || sign == "−" || sign == "–"
    }

    /// 取绝对值最大的可信金额（用于“这一行只有一个金额”的场景）
    public static func largestValue(in text: String) -> Decimal? {
        tokens(in: text).map { abs($0.value) }.max()
    }
}
