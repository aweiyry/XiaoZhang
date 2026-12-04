import SwiftUI

// MARK: - Token
//
// 全部数值取自小星记账 APK v4.0.8 的 colors.xml / dimens.xml / styles.xml（1dp = 1pt）。
// 与截图目测相比，这里的关键差别：
//   · 页面底色是微冷的 #F8F9FF（不是中性灰），白卡浮在上面
//   · 品牌主色 #35618E（比之前用的 #3F5C86 更沉）
//   · 支出 #BA1A1A / 收入 #0D7A5F（Material3 语义色，比之前更暗）
//   · 卡片圆角 16、头图卡 24、不用投影、只用 0.5pt 描边
// 深色模式的取值按规范的「深色模式」一节给出，跟随系统自动切换。

enum Theme {

    // MARK: 品牌 / 容器
    static let primary = Color.adaptive(light: "#35618E", dark: "#A8C8F0")
    static let primaryDeep = Color.adaptive(light: "#184974", dark: "#A8C8F0")
    /// 主色容器：标签底、剩余块、选中胶囊底
    static let primarySoft = Color.adaptive(light: "#D1E4FF", dark: "#184974")
    /// 选中态的填充色（深色模式下不能直接用提亮后的 primary 铺底）
    static let selectedFill = Color.adaptive(light: "#35618E", dark: "#3A6E9E")
    static let onSelected = Color.adaptive(light: "#FFFFFF", dark: "#F2F6FB")

    // MARK: 表面
    static let bg = Color.adaptive(light: "#F8F9FF", dark: "#121418")
    static let card = Color.adaptive(light: "#FFFFFF", dark: "#1C1F24")
    /// 下沉面：未选中胶囊、分组底、键帽
    static let chip = Color.adaptive(light: "#ECEEF4", dark: "#2A2E34")

    // MARK: 文字
    static let textPrimary = Color.adaptive(light: "#191C20", dark: "#E6E8EC")
    static let textSecondary = Color.adaptive(light: "#42474E", dark: "#A8AEB8")
    static let textTertiary = Color.adaptive(light: "#73777F", dark: "#7C838D")
    static let divider = Color.adaptive(light: "#E3E6ED", dark: "#2A2E34")
    /// 卡片描边
    static let hairline = Color.adaptive(light: "#C3C7CF", dark: "#2A2E34")

    // MARK: 语义色（钱的方向，只有这两个）
    static let income = Color.adaptive(light: "#0D7A5F", dark: "#5DD4B1")
    static let expense = Color.adaptive(light: "#BA1A1A", dark: "#FFB4AB")

    // 兼容旧命名
    static let green = income
    static let red = expense
    static let orange = Color(hex: "#E49110")
    static let blue = Color(hex: "#237FD9")

    static let heroMask = Color.black.opacity(0.15)

    // MARK: 尺寸
    /// 普通卡片圆角
    static let cornerRadius: CGFloat = 16
    static let radiusHero: CGFloat = 24
    static let radiusSmall: CGFloat = 4

    static let cardMargin: CGFloat = 12       // 头卡 / 三数卡左右
    static let cardMarginList: CGFloat = 10   // 列表卡左右
    static let cardPadding: CGFloat = 12
    static let pageSide: CGFloat = 24         // 区块标题内收
    static let toolbarHeight: CGFloat = 56
    static let tabBarHeight: CGFloat = 56
    static let fabSize: CGFloat = 56
    static let listBottomInset: CGFloat = 96

    static let iconSize: CGFloat = 28
    static let iconBox: CGFloat = 37          // 28 + 4.5 × 2

    // MARK: 封面
    /// 默认封面：小星的蓝色底图 + 铅笔笔触
    static let coverStops: [Gradient.Stop] = [
        .init(color: Color(hex: "#4A7BAE"), location: 0.00),
        .init(color: Color(hex: "#35618E"), location: 0.48),
        .init(color: Color(hex: "#1E4470"), location: 1.00)
    ]

    // MARK: 提示条
    /// 备份提示（截图里是淡粉）
    static let bannerPink = Color(hex: "#FBE7F8")
    static let bannerInk = Color(hex: "#8A5A86")
    /// 规范里的通用提示条（浅蓝底 + 深蓝字）
    static let tipBg = primarySoft
    static let tipInk = primaryDeep

    static let softIconBg = Color.adaptive(light: "#F2F5F9", dark: "#242830")

    // MARK: 图表色（7 色，按金额降序取）
    static let pieColors: [Color] = [
        Color(hex: "#E55A42"), Color(hex: "#E4B218"), Color(hex: "#E49110"),
        Color(hex: "#2AA6DA"), Color(hex: "#237FD9"), Color(hex: "#B4CD0E"),
        Color(hex: "#0C8F85")
    ]
    static let pieFallback = Color(hex: "#9AA3AE")

    static let chartExpense: [Color] = pieColors
    static let chartIncome: [Color] = [
        Color(hex: "#0C8F85"), Color(hex: "#B4CD0E"), Color(hex: "#237FD9"),
        Color(hex: "#E4B218"), Color(hex: "#9AA3AE")
    ]

    static func slice(_ index: Int) -> Color {
        index < pieColors.count ? pieColors[index] : pieFallback
    }

    // MARK: 账户图标色（7 个）
    static let accountColors: [String] = [
        "#4DB6AC", "#F28B82", "#FFB74D", "#BA68C8", "#64B5F6", "#FF8A65", "#F48FB1"
    ]

    static func amountColor(_ kind: TxnKind) -> Color {
        switch kind {
        case .expense: return expense
        case .income, .refund: return income
        case .transfer: return textPrimary
        }
    }
}

// MARK: - Color

extension Color {
    init(hex: String) {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        raw = raw.replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    /// 浅色 / 深色两套取值，跟随系统外观
    static func adaptive(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { trait in
            UIColor(Color(hex: trait.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

// MARK: - 类别色对（14 组：浅底 + 深字）

/// 图标容器 = 浅底 + 前景色 tint；同一分类的图标、文字标签、图表共用这一对色。
struct TypePair: Hashable {
    let bg: Color
    let fg: Color
    /// 前景色的十六进制原值，老数据字段 colorHex 用它回填
    let fgHex: String

    init(bg: Color, fg: Color, fgHex: String) {
        self.bg = bg
        self.fg = fg
        self.fgHex = fgHex
    }

    /// 兜底：只有前景色时，用 14% 透明度当前景做底
    init(fgHex: String) {
        self.bg = Color(hex: fgHex).opacity(0.14)
        self.fg = Color(hex: fgHex)
        self.fgHex = fgHex
    }

    /// 给 Category.colorHex 兜底用
    var hexFallback: String { fgHex }
}

extension TypePair {
    static let all: [TypePair] = [
        .init(bg: Color(hex: "#F9DEDC"), fg: Color(hex: "#B3261E"), fgHex: "#B3261E"), // 1  珊瑚红 餐饮
        .init(bg: Color(hex: "#D6EEEB"), fg: Color(hex: "#006A60"), fgHex: "#006A60"), // 2  青绿   交通
        .init(bg: Color(hex: "#FFDBD1"), fg: Color(hex: "#723523"), fgHex: "#723523"), // 3  砖橙   购物
        .init(bg: Color(hex: "#FFDBD1"), fg: Color(hex: "#5D4037"), fgHex: "#5D4037"), // 4  陶土棕 居家
        .init(bg: Color(hex: "#F5E1A7"), fg: Color(hex: "#534619"), fgHex: "#534619"), // 5  麦黄   娱乐
        .init(bg: Color(hex: "#CDEDA3"), fg: Color(hex: "#354E16"), fgHex: "#354E16"), // 6  草绿   医疗
        .init(bg: Color(hex: "#DCE7C8"), fg: Color(hex: "#404A33"), fgHex: "#404A33"), // 7  苔绿   教育
        .init(bg: Color(hex: "#BCECE7"), fg: Color(hex: "#1F4E4B"), fgHex: "#1F4E4B"), // 8  湖蓝   通讯
        .init(bg: Color(hex: "#D6E3FF"), fg: Color(hex: "#284777"), fgHex: "#284777"), // 9  天蓝   人情
        .init(bg: Color(hex: "#DAE2F9"), fg: Color(hex: "#3E4759"), fgHex: "#3E4759"), // 10 灰蓝   其它
        .init(bg: Color(hex: "#FAD8FD"), fg: Color(hex: "#573E5C"), fgHex: "#573E5C"), // 11 藕紫   服饰
        .init(bg: Color(hex: "#F8E287"), fg: Color(hex: "#534600"), fgHex: "#534600"), // 12 柠檬   工资
        .init(bg: Color(hex: "#EEE2BC"), fg: Color(hex: "#4E472A"), fgHex: "#4E472A"), // 13 米色   还款
        .init(bg: Color(hex: "#EBDDFB"), fg: Color(hex: "#503D6E"), fgHex: "#503D6E")  // 14 淡紫   投资
    ]

    /// 1...14；0 或越界走灰蓝（type_10）
    static func at(_ index: Int) -> TypePair {
        guard index >= 1, index <= all.count else { return all[9] }
        return all[index - 1]
    }
}

// MARK: - 金额格式化

extension Double {
    /// NumberFormatter 创建一次要 0.5ms 以上，每行金额都 new 一个就是滑动掉帧的元凶，
    /// 所以这里复用两个实例；1000 以下的常见金额直接拼字符串，连 formatter 都不用。
    private static let moneyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.groupingSeparator = ","
        return formatter
    }()

    private static let moneyShortFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.groupingSeparator = ","
        return formatter
    }()

    /// 千分位两位小数，例如 1234.5 -> "1,234.50"
    var money: String {
        let magnitude = Swift.abs(self)
        if magnitude < 1000 {
            // 快路径：整数部分不用分组，直接拼（999.999 这种进位到四位数的，退回 formatter）
            let cents = Int((magnitude * 100).rounded())
            if cents < 100_000 {
                let sign = self < 0 ? "-" : ""
                return sign + "\(cents / 100)." + String(format: "%02d", cents % 100)
            }
        }
        return Double.moneyFormatter.string(from: NSNumber(value: self))
            ?? String(format: "%.2f", self)
    }

    /// 去掉多余的 .00，用于「共 12 笔」这类汇总
    var moneyShort: String {
        return Double.moneyShortFormatter.string(from: NSNumber(value: self))
            ?? String(format: "%g", self)
    }
}

// MARK: - 卡片

struct CardBackground: ViewModifier {
    var padding: CGFloat
    var radius: CGFloat
    var bordered: Bool

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                if bordered {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(Theme.hairline.opacity(0.35), lineWidth: 0.5)
                }
            }
            .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
    }
}

extension View {
    func card(
        padding: CGFloat = Theme.cardPadding,
        radius: CGFloat = Theme.cornerRadius,
        bordered: Bool = true
    ) -> some View {
        modifier(CardBackground(padding: padding, radius: radius, bordered: bordered))
    }

    /// 流水行 / 设置分组：白卡 + 0.5pt 描边
    func rowCard() -> some View {
        background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.35), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
    }

    func hideSystemBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.bg)
    }
}

/// 按下反馈：0.98 + 0.9，120ms（规范 6.1）
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func pressable() -> some View { buttonStyle(PressStyle()) }
}

// MARK: - 日期工具

enum DateText {
    static let monthFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    /// "12-04" —— 小星日期分组用的格式
    static let shortDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd"
        return f
    }()

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEE"
        return f
    }()

    static let longWeekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func monthTitle(_ date: Date) -> String { monthFormatter.string(from: date) }
    static func dayTitle(_ date: Date) -> String { dayFormatter.string(from: date) }
    static func weekday(_ date: Date) -> String { weekdayFormatter.string(from: date) }
    static func clock(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func groupTitle(_ date: Date) -> String { shortDayFormatter.string(from: date) }
    static func yearMonth(_ date: Date) -> String { monthFormatter.string(from: date) }

    /// "12月4日 星期四" —— 列表日组头
    static func dayHeader(_ date: Date) -> String {
        "\(dayFormatter.string(from: date)) \(longWeekdayFormatter.string(from: date))"
    }

    /// "2025-09-01周一"
    static func dayStamp(_ date: Date) -> String {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d%@",
            comps.year ?? 0,
            comps.month ?? 1,
            comps.day ?? 1,
            weekday(date)
        )
    }

    /// 今天 / 昨天 / M月d日
    static func friendlyDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        return dayTitle(date)
    }

    /// "04-01 17:29"
    static func stamp(_ date: Date) -> String {
        "\(shortDayFormatter.string(from: date)) \(timeFormatter.string(from: date))"
    }

    /// "2026-03" —— 统计页的月份键
    static func monthKey(_ date: Date) -> String { monthKeyFormatter.string(from: date) }

    /// 分组、统计会按笔调用这个函数，千万不能每次 new 一个 DateFormatter（一次约 1ms，几百笔就卡住了）
    private static let monthKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()
}

// MARK: - 可选月份

/// 「选择月份」面板的月份列表：从本月往回排到有数据的最早那个月。
/// 以前这里写死「往前 24 个月」，导入 2023 年的账单后就选不到那时候。
enum MonthOptions {
    /// 最多排 240 个月（20 年），防止脏数据把列表拉爆
    static let maxCount = 240

    /// 本月排在最前（最近的最顺手），一直排到 earliest 所在月
    static func list(earliest: Date?, calendar: Calendar = .current, now: Date = Date()) -> [Date] {
        let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? now
        // 没数据也至少给两年，跟以前的观感别差太多
        var start = calendar.date(byAdding: .month, value: -23, to: thisMonth) ?? thisMonth
        if let earliest,
           let month = calendar.dateInterval(of: .month, for: earliest)?.start,
           month < start {
            start = month
        }
        if let hardFloor = calendar.date(byAdding: .month, value: -(maxCount - 1), to: thisMonth),
           start < hardFloor {
            start = hardFloor
        }

        var result: [Date] = []
        var cursor = thisMonth
        while cursor >= start && result.count < maxCount {
            result.append(cursor)
            guard let previous = calendar.date(byAdding: .month, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return result
    }
}

// MARK: - 图标

/// 分类图标块：浅底 + 深字（规范 2.2，不是白图标压彩色底）
struct CategoryIcon: View {
    let symbol: String
    let pair: TypePair
    /// 图标本身的大小，容器 = size + 9
    var size: CGFloat = Theme.iconSize

    /// 只有色值的旧调用点：用 14% 透明底兜住
    init(symbol: String, colorHex: String, size: CGFloat = Theme.iconSize) {
        self.symbol = symbol
        self.pair = TypePair(fgHex: colorHex)
        self.size = size
    }

    init(symbol: String, pair: TypePair, size: CGFloat = Theme.iconSize) {
        self.symbol = symbol
        self.pair = pair
        self.size = size
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.62, weight: .medium))
            .foregroundStyle(pair.fg)
            .frame(width: size + 9, height: size + 9)
            .background(pair.bg)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// 账户图标：彩色圆底 + 白图标
struct RoundIcon: View {
    let symbol: String
    let colorHex: String
    var size: CGFloat = 26

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: colorHex))
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 胶囊标签
/// 分类 / 账户这类可选中的胶囊
struct PillChip: View {
    let title: String
    var selected: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Theme.onSelected : Theme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    Capsule().fill(selected ? Theme.selectedFill : Theme.chip)
                )
        }
        .pressable()
    }
}

/// 元信息标签：日期、时间、币种、状态
struct TagChip: View {
    let title: String
    var symbol: String? = nil
    var highlighted: Bool = false
    var onTap: (() -> Void)? = nil

    var body: some View {
        let content = HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .medium))
            }
            Text(title)
                .font(.system(size: 12))
                .lineLimit(1)
        }
        .foregroundStyle(highlighted ? Theme.primaryDeep : Theme.textSecondary)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(highlighted ? Theme.primarySoft : Theme.chip))

        if let onTap {
            Button(action: onTap) { content }
                .pressable()
        } else {
            content
        }
    }
}

/// 行内小标签（待报销 / 退款 / #聚餐）
struct InlineTag: View {
    enum Style { case neutral, brand, green }
    let text: String
    var style: Style = .neutral

    private var bg: Color {
        switch style {
        case .neutral: return Theme.chip
        case .brand: return Theme.primarySoft
        case .green: return Color(hex: "#D6EEEB")
        }
    }

    private var fg: Color {
        switch style {
        case .neutral: return Theme.textSecondary
        case .brand: return Theme.primaryDeep
        case .green: return Color(hex: "#006A60")
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
    }
}

// MARK: - 区块标题

struct SectionLabel: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 自动换行布局

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }

        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
