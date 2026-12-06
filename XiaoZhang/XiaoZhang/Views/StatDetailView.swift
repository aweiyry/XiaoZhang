import SwiftUI
import SwiftData

/// 按 id 查分类 / 账户 / 标签。
/// 统计要对每一笔流水查一次，用字典而不是 `first { $0.id == … }`——
/// 300 个分类 × 4800 笔是百万级比较，滚动时就是这么掉帧的。
struct StatLookup {
    let categories: [UUID: Category]
    let accounts: [UUID: Account]
    let tags: [UUID: Tag]

    init(categories: [Category] = [], accounts: [Account] = [], tags: [Tag] = []) {
        self.categories = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.accounts = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.tags = Dictionary(tags.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 一笔流水可能落进多个桶（标签就是），所以返回数组
    func keys(for txn: Txn, dim: StatDim) -> [StatAggregate.Key] {
        switch dim {
        case .sub:
            let category = txn.categoryID.flatMap { categories[$0] }
            return [StatAggregate.Key(
                name: category?.name ?? "未分类",
                pair: category?.pair ?? TypePair.at(10),
                symbol: category?.iconName ?? "questionmark"
            )]
        case .major:
            let category = txn.categoryID.flatMap { categories[$0] }
            let parent = category?.parentID.flatMap { categories[$0] }
            let target = parent ?? category
            return [StatAggregate.Key(
                name: target?.name ?? "未分类",
                pair: target?.pair ?? TypePair.at(10),
                symbol: target?.iconName ?? "questionmark"
            )]
        case .tag:
            let names = txn.tagIDs.compactMap { tags[$0]?.name }
            guard !names.isEmpty else {
                return [StatAggregate.Key(name: "无标签", pair: TypePair.at(8), symbol: "tag")]
            }
            return names.map { StatAggregate.Key(name: $0, pair: TypePair.at(8), symbol: "tag") }
        case .kind:
            let account = accounts[txn.accountID]
            return [StatAggregate.Key(
                name: account?.kind.title ?? "未指定账户",
                pair: TypePair.at(9),
                symbol: account?.kind.defaultSymbol ?? "creditcard"
            )]
        case .merchant:
            return [StatAggregate.Key(
                name: StatAggregate.merchantName(txn.note),
                pair: TypePair.at(9),
                symbol: "storefront"
            )]
        case .account:
            let account = accounts[txn.accountID]
            return [StatAggregate.Key(
                name: account?.name ?? "未知账户",
                pair: TypePair.at(9),
                symbol: account?.iconName ?? "creditcard.fill"
            )]
        }
    }
}

// MARK: - 统计口径聚合

/// 把一条流水归到一个统计口径的桶里（小类 / 大类 / 商家 / 账户）
enum StatAggregate {
    struct Key {
        let name: String
        let pair: TypePair
        let symbol: String
    }

    /// 商家名从备注里挤出来：去掉括号补充说明、取「-」后的店铺名、截断到 10 字
    static func merchantName(_ note: String) -> String {
        var text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "未填写" }

        // 以前用正则去括号，每笔都要现编一个 NSRegularExpression（几百笔就明显卡）
        text = strippingBrackets(text)

        if text.contains("-"), let shop = text.split(separator: "-").last, shop.count >= 2 {
            text = String(shop)
        }
        for junk in ["支付成功", "付款成功", "交易成功", "消费", "扣费", "收款成功"] where text.count > junk.count {
            text = text.replacingOccurrences(of: junk, with: "")
        }
        text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? "未填写" : String(text.prefix(10))
    }

    /// 去掉（…）和 (…) 里的补充说明，包括嵌套
    private static func strippingBrackets(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var depth = 0
        for character in text {
            switch character {
            case "（", "(":
                depth += 1
            case "）", ")":
                if depth > 0 { depth -= 1 }
            default:
                if depth == 0 { result.append(character) }
            }
        }
        return result
    }
}

struct StatGroupItem: Identifiable {
    let id: String
    let name: String
    let amount: Double
    let count: Int
    /// 图标底色 + 前景色（分类自己的色对）
    let pair: TypePair
    /// 环图与排行条的颜色（按名次取调色板）
    let barHex: String
    let symbol: String
}

struct StatTarget: Identifiable {
    let dim: StatDim
    let kind: TxnKind
    var id: String { "\(dim.rawValue)-\(kind.rawValue)" }
}

// MARK: - 二级：某个口径的占比排行

struct StatDetailView: View {
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]
    @Query private var tags: [Tag]

    @State private var dim: StatDim
    @State private var kind: TxnKind
    @State private var month: Date

    @State private var showPercent = true
    @State private var showMonthPicker = false
    @State private var selected: StatGroupItem?
    @State private var hint: String?

    private var calendar: Calendar { Calendar.current }

    init(dim: StatDim, kind: TxnKind, month: Date) {
        _dim = State(initialValue: dim)
        _kind = State(initialValue: kind)
        _month = State(initialValue: month)
    }

    // MARK: - 数据

    /// 环图与排行条的配色（按名次取，跟截图一样红→黄→橙→蓝）
    private var paletteHex: [String] {
        kind == .expense
            ? ["#E55A42", "#E4B218", "#E49110", "#2AA6DA", "#237FD9", "#B4CD0E", "#0C8F85"]
            : ["#0C8F85", "#B4CD0E", "#237FD9", "#E4B218", "#9AA3AE"]
    }

    /// 一屏的数字一次算完：以前 groups / total / donutItems 各自重算，
    /// 每算一次都要扫全库 + 逐笔按名字找分类。
    private struct DetailData {
        var groups: [StatGroupItem] = []
        var total: Double = 0
        var maxAmount: Double = 1
        var donutItems: [DonutLabel] = []
    }

    private var detailData: DetailData {
        let lookup = StatLookup(categories: categories, accounts: accounts, tags: tags)
        let interval = calendar.dateInterval(of: .month, for: month)
        var buckets: [String: (amount: Double, count: Int, key: StatAggregate.Key)] = [:]
        var total = 0.0

        for txn in allTxns where txn.countsInStats && txn.fallsIn(kind) && interval?.contains(txn.date) == true {
            total += txn.amount
            for key in lookup.keys(for: txn, dim: dim) {
                var bucket = buckets[key.name] ?? (0, 0, key)
                bucket.amount += txn.amount
                bucket.count += 1
                buckets[key.name] = bucket
            }
        }

        let palette = paletteHex
        var data = DetailData()
        data.total = total
        data.groups = buckets
            .sorted { $0.value.amount > $1.value.amount }
            .enumerated()
            .map { index, item in
                StatGroupItem(
                    id: item.key,
                    name: item.key,
                    amount: item.value.amount,
                    count: item.value.count,
                    pair: item.value.key.pair,
                    barHex: palette[index % palette.count],
                    symbol: item.value.key.symbol
                )
            }
        data.maxAmount = max(data.groups.first?.amount ?? 0, 0.0001)
        data.donutItems = makeDonutItems(data.groups)
        return data
    }

    /// 环图最多画 5 段，剩下的合成「其他」
    private func makeDonutItems(_ groups: [StatGroupItem]) -> [DonutLabel] {
        guard !groups.isEmpty else { return [] }
        if groups.count <= 5 {
            return groups.enumerated().map { index, item in
                DonutLabel(id: index, name: item.name, value: item.amount, color: Color(hex: item.barHex))
            }
        }
        var result: [DonutLabel] = groups.prefix(4).enumerated().map { index, item in
            DonutLabel(id: index, name: item.name, value: item.amount, color: Color(hex: item.barHex))
        }
        let rest = groups.dropFirst(4).reduce(0) { $0 + $1.amount }
        result.append(DonutLabel(id: 4, name: "其他", value: rest, color: Theme.pieFallback))
        return result
    }

    private var tint: Color {
        kind == .expense ? Theme.expense : Theme.income
    }

    private var monthKey: String { DateText.monthKey(month) }

    // MARK: - 视图

    var body: some View {
        let data = detailData

        return VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 12) {
                    headline(data.total)

                    if data.groups.isEmpty {
                        emptyState
                    } else {
                        LabeledDonut(items: data.donutItems, showPercent: $showPercent)
                            .frame(height: 208)
                            .padding(.horizontal, 6)

                        rankList(data)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 100)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .overlay(alignment: .bottom) { monthBar }
        .fullScreenCover(item: $selected) { group in
            StatCategoryDetailView(
                dim: dim,
                kind: kind,
                month: month,
                group: group
            )
        }
        .sheet(isPresented: $showMonthPicker) {
            monthPicker
        }
        .alert(
            "还在做",
            isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }),
            presenting: hint
        ) { _ in
            Button("知道了", role: .cancel) { hint = nil }
        } message: { title in
            Text("「\(title)」下一版补上。")
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 4) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Menu {
                Section("统计口径") {
                    ForEach(StatDim.allCases) { item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { dim = item }
                        } label: {
                            Label(item.title, systemImage: dim == item ? "checkmark" : "circle")
                        }
                    }
                }
                Section("收支") {
                    Button("支出") { kind = .expense }
                    Button("收入") { kind = .income }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(dim.title)\(kind.title)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Spacer()

            Button {
                hint = "筛选"
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "统计设置"
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 金额标题

    private func headline(_ total: Double) -> some View {
        VStack(spacing: 2) {
            Text(total.money)
                .font(.system(size: 27, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)

            Text("\(DateText.monthTitle(month))\(kind.title)")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    // MARK: - 排行列表

    private func rankList(_ data: DetailData) -> some View {
        VStack(spacing: 0) {
            ForEach(data.groups.indices, id: \.self) { index in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.divider)
                        .frame(height: 0.5)
                        .padding(.leading, 48)
                }
                rankRow(data.groups[index], data)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func rankRow(_ item: StatGroupItem, _ data: DetailData) -> some View {
        let share = data.total > 0 ? item.amount / data.total : 0
        let fraction = min(item.amount / data.maxAmount, 1)

        return Button {
            selected = item
        } label: {
            HStack(spacing: 10) {
                CategoryIcon(symbol: item.symbol, pair: item.pair, size: 22)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        Text(item.amount.money)
                            .font(.system(size: 12.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)

                        Text("(\(item.count)笔)")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)

                        Spacer(minLength: 4)
                    }

                    GeometryReader { geo in
                        Capsule()
                            .fill(Color(hex: item.barHex))
                            .frame(width: max(4, geo.size.width * CGFloat(fraction)), height: 3.5)
                    }
                    .frame(height: 3.5)
                }

                Text(String(format: "%.2f%%", share * 100))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 48, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 空状态

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.pie")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text("这个月还没有\(kind.title)记录")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 90)
    }

    // MARK: - 底部月份

    private var monthBar: some View {
        HStack(spacing: 0) {
            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 46, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                showMonthPicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(monthKey)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)

            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 46, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(Theme.card)
                .shadow(color: Color.black.opacity(0.06), radius: 8, y: 2)
        )
        .padding(.horizontal, 26)
        .padding(.bottom, 22)
    }

    private func shiftMonth(_ value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        withAnimation(.easeInOut(duration: 0.15)) { month = next }
    }

    private var monthPicker: some View {
        // 跟着库里最早一笔账走，别把老数据挡在 30 个月之外
        let items = MonthOptions.list(earliest: allTxns.last?.date, calendar: calendar)

        return VStack(spacing: 0) {
            Text("选择月份")
                .font(.system(size: 14, weight: .semibold))
                .padding(.vertical, 12)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(items.indices, id: \.self) { index in
                        Button {
                            month = items[index]
                            showMonthPicker = false
                        } label: {
                            HStack {
                                Text(DateText.monthTitle(items[index]))
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                if calendar.isDate(items[index], equalTo: month, toGranularity: .month) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.primary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 46)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 16)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .background(Theme.bg)
    }
}

// MARK: - 环图（带左右引线标签）

struct DonutLabel: Identifiable {
    let id: Int
    let name: String
    let value: Double
    let color: Color
}

struct LabeledDonut: View {
    let items: [DonutLabel]
    @Binding var showPercent: Bool

    private var total: Double {
        max(items.reduce(0) { $0 + $1.value }, 0.0001)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(min(size.width, size.height) * 0.5 - 40, 34)
            let lineWidth: CGFloat = 23
            let placements = labelPlacements(size: size, center: center, radius: radius)

            ZStack {
                ForEach(items.indices, id: \.self) { index in
                    Circle()
                        .trim(from: start(at: index), to: end(at: index))
                        .stroke(items[index].color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .frame(width: radius * 2, height: radius * 2)
                        .rotationEffect(.degrees(-90))
                }

                ForEach(placements) { placement in
                    Path { path in
                        path.move(to: placement.anchor)
                        path.addLine(to: CGPoint(x: placement.tailX, y: placement.labelY))
                        path.addLine(to: CGPoint(x: placement.tailX + (placement.isRight ? 6 : -6), y: placement.labelY))
                    }
                    .stroke(items[placement.id].color.opacity(0.55), lineWidth: 0.8)

                    Text(placement.text)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .frame(width: 96, alignment: placement.isRight ? .leading : .trailing)
                        .position(x: placement.isRight ? size.width - 48 : 48, y: placement.labelY)
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { showPercent.toggle() }
                } label: {
                    VStack(spacing: 1) {
                        Text(showPercent ? "占比" : "金额")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                .position(center)
            }
        }
    }

    private struct Placement: Identifiable {
        let id: Int
        let text: String
        let anchor: CGPoint
        let tailX: CGFloat
        let labelY: CGFloat
        let isRight: Bool
    }

    private func labelPlacements(size: CGSize, center: CGPoint, radius: CGFloat) -> [Placement] {
        guard !items.isEmpty else { return [] }

        struct Temp {
            let index: Int
            let text: String
            let anchor: CGPoint
            let isRight: Bool
        }

        var temps: [Temp] = []
        for (index, item) in items.enumerated() {
            let mid = (startAngle(index) + endAngle(index)) / 2
            let radians = mid * .pi / 180
            let anchor = CGPoint(
                x: center.x + radius * cos(radians),
                y: center.y + radius * sin(radians)
            )
            let share = item.value / total * 100
            let text = showPercent
                ? "\(item.name) \(String(format: "%.2f%%", share))"
                : "\(item.name) \(item.value.money)"
            temps.append(Temp(index: index, text: text, anchor: anchor, isRight: cos(radians) >= 0))
        }

        var result: [Placement] = []
        for isRight in [true, false] {
            let side = temps.filter { $0.isRight == isRight }.sorted { $0.anchor.y < $1.anchor.y }
            let gap: CGFloat = 20
            let startY = center.y - CGFloat(side.count - 1) * gap / 2
            for (order, temp) in side.enumerated() {
                let labelY = min(max(startY + CGFloat(order) * gap, 12), size.height - 12)
                result.append(
                    Placement(
                        id: temp.index,
                        text: temp.text,
                        anchor: temp.anchor,
                        tailX: isRight ? size.width - 102 : 102,
                        labelY: labelY,
                        isRight: isRight
                    )
                )
            }
        }
        return result
    }

    private func startAngle(_ index: Int) -> CGFloat {
        let before = items.prefix(index).reduce(0) { $0 + $1.value }
        return -90 + 360 * CGFloat(before / total)
    }

    private func endAngle(_ index: Int) -> CGFloat {
        let before = items.prefix(index).reduce(0) { $0 + $1.value }
        return -90 + 360 * CGFloat((before + items[index].value) / total)
    }

    private func start(at index: Int) -> CGFloat {
        let before = items.prefix(index).reduce(0) { $0 + $1.value }
        return CGFloat(before / total)
    }

    private func end(at index: Int) -> CGFloat {
        let before = items.prefix(index).reduce(0) { $0 + $1.value }
        return CGFloat(min((before + items[index].value) / total, 1))
    }
}

// MARK: - 三级：某个分类的明细列表

struct StatCategoryDetailView: View {
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]
    @Query private var tags: [Tag]

    let dim: StatDim
    let kind: TxnKind
    let month: Date
    let group: StatGroupItem

    @State private var hint: String?
    @State private var detailTxn: Txn?

    private var calendar: Calendar { Calendar.current }

    // MARK: - 数据

    private struct DayBlock: Identifiable {
        let id: Date
        let day: Date
        let items: [Txn]
        let income: Double
        let expense: Double
    }

    private struct GroupData {
        var total: Double = 0
        var dayBlocks: [DayBlock] = []
    }

    /// 这一个分类在本月的流水 + 按天分组，一次遍历算完
    private var groupData: GroupData {
        let lookup = StatLookup(categories: categories, accounts: accounts, tags: tags)
        let interval = calendar.dateInterval(of: .month, for: month)
        var items: [Txn] = []
        var total = 0.0

        for txn in allTxns where txn.countsInStats && txn.fallsIn(kind) && interval?.contains(txn.date) == true {
            guard lookup.keys(for: txn, dim: dim).contains(where: { $0.name == group.name }) else { continue }
            items.append(txn)
            total += txn.amount
        }
        items.sort { $0.date > $1.date }

        var dict: [Date: [Txn]] = [:]
        for txn in items {
            dict[calendar.startOfDay(for: txn.date), default: []].append(txn)
        }
        let blocks = dict.keys.sorted(by: >).map { day -> DayBlock in
            let list = dict[day] ?? []
            var income = 0.0
            var expense = 0.0
            for txn in list {
                if txn.kind == .income || txn.kind == .refund { income += txn.amount }
                else if txn.kind == .expense { expense += txn.amount }
            }
            return DayBlock(id: day, day: day, items: list, income: income, expense: expense)
        }

        return GroupData(total: total, dayBlocks: blocks)
    }

    // MARK: - 视图

    var body: some View {
        let data = groupData

        return VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 10) {
                    summaryCards(data.total, bookedDays: data.dayBlocks.count)
                    listHeader(data)

                    if data.dayBlocks.isEmpty {
                        Text("这个月没有记录")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.vertical, 40)
                    } else {
                        ForEach(data.dayBlocks) { block in
                            daySection(block)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fullScreenCover(item: $detailTxn) { txn in
            TxnDetailView(txn: txn)
        }
        .alert(
            "还在做",
            isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }),
            presenting: hint
        ) { _ in
            Button("知道了", role: .cancel) { hint = nil }
        } message: { title in
            Text("「\(title)」下一版补上。")
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Text(group.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

            Spacer()

            Button {
                hint = "搜索"
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "趋势图"
            } label: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "更多操作"
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 三张汇总卡

    private func summaryCards(_ total: Double, bookedDays: Int) -> some View {
        HStack(spacing: 8) {
            summaryCard("收入", value: kind == .income ? total : 0, color: Theme.income, bookedDays: bookedDays)
            summaryCard("支出", value: kind == .expense ? total : 0, color: Theme.expense, bookedDays: bookedDays)
            summaryCard(
                "结余",
                value: (kind == .income ? total : 0) - (kind == .expense ? total : 0),
                color: Theme.textPrimary,
                bookedDays: bookedDays
            )
        }
    }

    private func summaryCard(_ title: String, value: Double, color: Color, bookedDays: Int) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Text(value.money)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("日均 \((value / Double(max(bookedDays, 1))).money)")
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 列表头

    private func listHeader(_ data: GroupData) -> some View {
        HStack(spacing: 6) {
            Text("明细列表")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Text("共\(data.dayBlocks.reduce(0) { $0 + $1.items.count })笔")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary)

            HStack(spacing: 3) {
                Text("时间最新优先")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textSecondary)
            }
            .onTapGesture { hint = "排序" }
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }

    // MARK: - 按天分组

    private func daySection(_ block: DayBlock) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("\(DateText.groupTitle(block.day))\(DateText.weekday(block.day))")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()

                if block.expense > 0 {
                    Text("支 \(block.expense.money)")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.expense)
                }
                if block.income > 0 {
                    Text("收 \(block.income.money)")
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.income)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .rowCard()

            ForEach(block.items) { txn in
                txnRow(txn)
            }
        }
    }

    private func txnRow(_ txn: Txn) -> some View {
        let category = categories.first { $0.id == txn.categoryID }
        let account = accounts.first { $0.id == txn.accountID }

        return HStack(spacing: 10) {
            CategoryIcon(
                symbol: category?.iconName ?? group.symbol,
                pair: category?.pair ?? group.pair,
                size: 22
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(category?.name ?? group.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Text(subtitle(txn))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text(txn.kind == .income ? "+\(txn.amount.money)" : "-\(txn.amount.money)")
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(txn.kind == .income ? Theme.income : Theme.expense)

                Text(account?.name ?? "")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .rowCard()
        .contentShape(Rectangle())
        .onTapGesture { detailTxn = txn }
    }

    private func subtitle(_ txn: Txn) -> String {
        var parts = [DateText.clock(txn.date)]
        if !txn.note.isEmpty { parts.append(txn.note) }
        return parts.joined(separator: " ")
    }
}
