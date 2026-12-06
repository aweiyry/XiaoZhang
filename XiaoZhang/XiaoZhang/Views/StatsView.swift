import SwiftUI
import SwiftData

/// 统计页的六种口径
enum StatDim: String, CaseIterable, Identifiable {
    case sub, major, tag, kind, merchant, account

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sub: return "小类"
        case .major: return "大类"
        case .tag: return "标签"
        case .kind: return "类型"
        case .merchant: return "商家"
        case .account: return "账户"
        }
    }
}

/// 统计页：环形占比 + 逐月走势 + 日均/笔数
struct StatsView: View {
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]
    @Query private var tags: [Tag]

    @State private var month: Date = Date()
    @State private var dim: StatDim = .sub
    @State private var target: StatTarget?
    @State private var showMonthPicker = false

    var onOpenSettings: () -> Void = {}

    private var calendar: Calendar { Calendar.current }

    private struct StatSlice: Identifiable {
        let id: String
        let name: String
        let value: Double
        let color: Color
    }

    // MARK: - 数据

    /// 两个块要的数字，一次遍历全算出来。
    /// 以前 total / count / dailyAverage / previous / slices / series 各扫一遍全库，
    /// 还要逐笔按名字找分类（300 个分类 × 4800 笔），一滑动就掉帧。
    private struct KindStats {
        var total: Double = 0
        var count: Int = 0
        var previous: Double = 0
        var slices: [StatSlice] = []
        var series: [Double] = []
    }

    private struct StatsData {
        var expense = KindStats()
        var income = KindStats()
        var months: [Date] = []
        /// 本月有记账（支出或收入）的天数，日均用它除而不是当月总天数
        var bookedDays: Int = 0
    }

    private var statsData: StatsData {
        let lookup = StatLookup(categories: categories, accounts: accounts, tags: tags)
        let monthInterval = calendar.dateInterval(of: .month, for: month)
        let previousInterval = calendar.date(byAdding: .month, value: -1, to: month)
            .flatMap { calendar.dateInterval(of: .month, for: $0) }
        let months = self.months
        let monthStarts = months.map { calendar.dateInterval(of: .month, for: $0)?.start ?? $0 }

        var expenseBuckets: [String: Double] = [:]
        var incomeBuckets: [String: Double] = [:]
        var expenseSeries = Array(repeating: 0.0, count: months.count)
        var incomeSeries = Array(repeating: 0.0, count: months.count)
        var data = StatsData()
        data.months = months
        var booked: Set<Date> = []

        for txn in allTxns {
            guard txn.countsInStats else { continue }
            let isIncome = txn.fallsIn(.income)
            let isExpense = txn.kind == .expense
            guard isIncome || isExpense else { continue }

            if monthInterval?.contains(txn.date) == true {
                booked.insert(calendar.startOfDay(for: txn.date))
                if isExpense {
                    data.expense.total += txn.amount
                    data.expense.count += 1
                    for key in lookup.keys(for: txn, dim: dim) {
                        expenseBuckets[key.name, default: 0] += txn.amount
                    }
                } else {
                    data.income.total += txn.amount
                    data.income.count += 1
                    for key in lookup.keys(for: txn, dim: dim) {
                        incomeBuckets[key.name, default: 0] += txn.amount
                    }
                }
            }

            if previousInterval?.contains(txn.date) == true {
                if isExpense { data.expense.previous += txn.amount }
                else { data.income.previous += txn.amount }
            }

            if let index = monthStarts.firstIndex(where: {
                calendar.isDate(txn.date, equalTo: $0, toGranularity: .month)
            }) {
                if isExpense { expenseSeries[index] += txn.amount }
                else { incomeSeries[index] += txn.amount }
            }
        }

        data.expense.slices = makeSlices(expenseBuckets, kind: .expense)
        data.income.slices = makeSlices(incomeBuckets, kind: .income)
        data.expense.series = expenseSeries
        data.income.series = incomeSeries
        data.bookedDays = booked.count
        return data
    }

    private func makeSlices(_ buckets: [String: Double], kind: TxnKind) -> [StatSlice] {
        let palette = kind == .expense ? Theme.chartExpense : Theme.chartIncome
        let sorted = buckets.sorted { $0.value > $1.value }
        let limit = min(sorted.count, 5)

        var result: [StatSlice] = []
        for (index, item) in sorted.prefix(limit).enumerated() {
            result.append(
                StatSlice(
                    id: "\(kind.rawValue)-\(item.key)",
                    name: item.key,
                    value: item.value,
                    color: palette[index % palette.count]
                )
            )
        }

        let restValue = sorted.dropFirst(limit).reduce(0) { $0 + $1.value }
        if restValue > 0 {
            result.append(
                StatSlice(
                    id: "\(kind.rawValue)-rest",
                    name: "其他 \(sorted.count - limit) 项",
                    value: restValue,
                    color: palette[palette.count - 1]
                )
            )
        }
        return result
    }

    /// 日均按本月「有记账的天数」算（跟月历页口径一致），不是当月总天数
    private func dailyAverage(_ stats: KindStats, bookedDays: Int) -> Double {
        guard bookedDays > 0 else { return 0 }
        return stats.total / Double(bookedDays)
    }

    /// 截止当前月的近 6 个月
    private var months: [Date] {
        (0..<6).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -offset, to: month)
        }
    }

    // MARK: - 视图

    var body: some View {
        let data = statsData

        return VStack(spacing: 0) {
            topBar
            dimTabs

            ScrollView {
                VStack(spacing: 8) {
                    compareBars(expense: data.expense.total, income: data.income.total)
                    block(kind: .expense, stats: data.expense, months: data.months, bookedDays: data.bookedDays)
                    block(kind: .income, stats: data.income, months: data.months, bookedDays: data.bookedDays)
                }
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fullScreenCover(item: $target) { item in
            StatDetailView(dim: item.dim, kind: item.kind, month: month)
        }
        .sheet(isPresented: $showMonthPicker) { monthPicker }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                shiftMonth(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26, height: 30)
            }
            .buttonStyle(.plain)

            Button {
                showMonthPicker = true
            } label: {
                HStack(spacing: 3) {
                    Text(monthKey)
                        .font(.system(size: 14, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(minWidth: 76)
            }
            .buttonStyle(.plain)

            Button {
                shiftMonth(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 26, height: 30)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { month = Date() }
            } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isCurrentMonth ? Theme.textTertiary : Theme.primary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var monthKey: String { DateText.monthKey(month) }

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    private func shiftMonth(_ value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        withAnimation(.easeInOut(duration: 0.15)) { month = next }
    }

    private var monthPicker: some View {
        // 月份范围跟着库里最早一笔账走，不再写死 24 个月
        let pickable = MonthOptions.list(earliest: allTxns.last?.date, calendar: calendar)

        return NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(pickable, id: \.self) { date in
                        let active = calendar.isDate(date, equalTo: month, toGranularity: .month)
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { month = date }
                            showMonthPicker = false
                        } label: {
                            Text(DateText.yearMonth(date))
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? Theme.onSelected : Theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(active ? Theme.selectedFill : Theme.chip)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
            .background(Theme.bg)
            .navigationTitle("选择月份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showMonthPicker = false }
                        .foregroundStyle(Theme.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("本月") {
                        withAnimation(.easeInOut(duration: 0.15)) { month = Date() }
                        showMonthPicker = false
                    }
                    .foregroundStyle(Theme.primary)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var startOfThisMonth: Date {
        let comps = calendar.dateComponents([.year, .month], from: Date())
        return calendar.date(from: comps) ?? Date()
    }

    // MARK: - 口径切换

    private var dimTabs: some View {
        HStack(spacing: 0) {
            ForEach(StatDim.allCases) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { dim = item }
                } label: {
                    VStack(spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 12, weight: dim == item ? .semibold : .regular))
                            .foregroundStyle(dim == item ? Theme.primary : Theme.textSecondary)
                        Capsule()
                            .fill(dim == item ? Theme.primary : .clear)
                            .frame(width: 18, height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .background(Theme.card)
    }

    // MARK: - 对比统计

    /// 报表顶部那三根横条：支出 / 收入 / 结余（结余 = 收入 - 支出）
    private func compareBars(expense: Double, income: Double) -> some View {
        let balance = income - expense
        let maxValue = max(expense, income, 0.0001)

        return VStack(alignment: .leading, spacing: 12) {
            Text("对比统计")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            compareRow(label: "支出", value: expense, ratio: expense / maxValue, color: Theme.expense)
            compareRow(label: "收入", value: income, ratio: income / maxValue, color: Theme.income)
            compareRow(label: "结余", value: balance, ratio: abs(balance) / maxValue, color: Theme.textTertiary, signed: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
    }

    private func compareRow(label: String, value: Double, ratio: Double, color: Color, signed: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.chip)
                    if ratio > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: max(geo.size.width * ratio, 3))
                    }
                }
            }
            .frame(height: 6)

            Text(signed && value > 0 ? "+" + value.money : value.money)
                .font(.system(size: 11.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 82, alignment: .trailing)
        }
    }

    // MARK: - 支出 / 收入 区块

    private func block(kind: TxnKind, stats: KindStats, months: [Date], bookedDays: Int) -> some View {
        let isExpense = kind == .expense
        let items = stats.slices
        let totalValue = stats.total
        let tint = isExpense ? Theme.expense : Theme.income

        return VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                emptyBlock(kind: kind)
            } else {
                HStack(alignment: .center, spacing: 14) {
                    DonutChart(
                        slices: items.map { DonutSlice(id: hash(of: $0.id), value: $0.value, color: $0.color) },
                        lineWidth: 14,
                        centerTitle: isExpense ? "总支出" : "总收入",
                        centerValue: totalValue.money
                    )
                    .frame(width: 104, height: 104)

                    VStack(spacing: 7) {
                        ForEach(items) { item in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(item.color)
                                    .frame(width: 5, height: 5)
                                Text(item.name)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 6)
                                Text(item.value.money)
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textPrimary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 14)
                .contentShape(Rectangle())
                .onTapGesture { target = StatTarget(dim: dim, kind: kind) }

                HStack(spacing: 4) {
                    Text(isExpense ? "逐月支出" : "逐月收入")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)

                    Spacer()

                    Button {
                        target = StatTarget(dim: dim, kind: kind)
                    } label: {
                        HStack(spacing: 2) {
                            Text("占比排行")
                                .font(.system(size: 11))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                AreaTrendChart(values: stats.series, tint: tint)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)

                HStack(spacing: 0) {
                    ForEach(monthLabels(months), id: \.self) { label in
                        Text(label)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 2)

                HStack(spacing: 5) {
                    Circle()
                        .fill(tint)
                        .frame(width: 4.5, height: 4.5)
                    Text(summaryText(kind, stats: stats, bookedDays: bookedDays))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 4)

                    if let delta = monthDelta(kind, stats: stats) {
                        Text(delta)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(delta.hasPrefix("+") ? Theme.expense : Theme.income)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
    }

    /// 和上个月比多了还是少了
    private func monthDelta(_ kind: TxnKind, stats: KindStats) -> String? {
        let current = stats.total
        let previous = stats.previous
        guard previous > 0, current > 0 else { return nil }
        let ratio = (current - previous) / previous
        let text = String(format: "%.0f%%", abs(ratio) * 100)
        return (ratio >= 0 ? "+" : "-") + text
    }

    private func emptyBlock(kind: TxnKind) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "chart.pie")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text("这个月还没有\(kind.title)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            if dim == .tag {
                Text("给流水打上标签后，这里就能按标签看分布")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 42)
    }

    private func monthLabels(_ months: [Date]) -> [String] {
        months.map { "\(calendar.component(.month, from: $0))月" }
    }

    private func summaryText(_ kind: TxnKind, stats: KindStats, bookedDays: Int) -> String {
        "\(kind.title) \(stats.total.money)，日均 \(dailyAverage(stats, bookedDays: bookedDays).money)，共计\(stats.count)笔"
    }

    /// DonutSlice 的 id 是 Int，用稳定哈希避免每次刷新动画抖动
    private func hash(of text: String) -> Int {
        var value = 5381
        for scalar in text.unicodeScalars {
            value = (value &* 33) &+ Int(scalar.value)
        }
        return abs(value)
    }
}

#Preview {
    StatsView()
        .modelContainer(for: [Account.self, Category.self, Txn.self, Tag.self, TagGroup.self], inMemory: true)
}
