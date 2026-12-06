import SwiftUI
import SwiftData
import Observation

/// 明细页：月视图——上半月历（每天带支出/收入小字），
/// 下半是选中那天的流水；长按流水可进多选批量处理。
struct LedgerView: View {
    @Environment(\.modelContext) private var context

    var onClose: (() -> Void)? = nil

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var accounts: [Account]
    @Query private var categories: [Category]

    @State private var month: Date = Date()
    @State private var selectedDay: Date = Date()
    @State private var mode: LedgerMode = .both
    @State private var showMonthPicker = false
    @State private var showRecord = false
    @State private var hint: String?
    @State private var refundTxn: Txn?
    @State private var detailTxn: Txn?
    @State private var showSearch = false

    @State private var batch = BatchState()
    @State private var pickCategory = false
    @State private var pickAccount = false
    @State private var confirmTrash = false
    @State private var toast: String?

    private var calendar: Calendar { Calendar.current }

    enum LedgerMode: String, CaseIterable, Identifiable {
        case both, expense, income, balance
        var id: String { rawValue }
        var title: String {
            switch self {
            case .both: return "收支"
            case .expense: return "支出"
            case .income: return "收入"
            case .balance: return "结余"
            }
        }
    }

    // MARK: - 数据

    /// 一屏要用的所有数字，一次遍历算完。
    /// 以前这些是各自独立的计算属性，日历 42 个格子每格都把全库流水扫一遍
    /// （40 多个格子 × 4800 笔 ≈ 20 万次），滑动、点日期都会顿一下。
    private struct LedgerData {
        var monthItems: [Txn] = []
        var monthIncome: Double = 0
        var monthExpense: Double = 0
        var bookedDays: Int = 0
        var dailyTotals: [Date: (income: Double, expense: Double)] = [:]
        var cells: [Date?] = []
        var dayItems: [Txn] = []
        var dayNet: Double = 0
    }

    private var ledgerData: LedgerData {
        var data = LedgerData()
        let interval = calendar.dateInterval(of: .month, for: month)
        var booked: Set<Date> = []
        var totals: [Date: (income: Double, expense: Double)] = [:]
        var dayIncome = 0.0
        var dayExpense = 0.0

        for txn in allTxns {
            let sameDay = calendar.isDate(txn.date, inSameDayAs: selectedDay)

            if interval?.contains(txn.date) == true {
                data.monthItems.append(txn)
                if txn.kind != .transfer && txn.countsInStats {
                    let day = calendar.startOfDay(for: txn.date)
                    var current = totals[day] ?? (0, 0)
                    if txn.kind == .income || txn.kind == .refund {
                        current.income += txn.amount
                        data.monthIncome += txn.amount
                        if sameDay { dayIncome += txn.amount }
                    } else {
                        current.expense += txn.amount
                        data.monthExpense += txn.amount
                        if sameDay { dayExpense += txn.amount }
                    }
                    totals[day] = current
                    booked.insert(day)
                } else if sameDay {
                    // 转账不算收支，但「当天结余」里也不用它
                }
            } else if sameDay, txn.kind != .transfer, txn.countsInStats {
                if txn.kind == .income || txn.kind == .refund { dayIncome += txn.amount }
                else { dayExpense += txn.amount }
            }

            if sameDay {
                switch mode {
                case .expense: if txn.kind == .expense { data.dayItems.append(txn) }
                case .income: if txn.kind == .income || txn.kind == .refund { data.dayItems.append(txn) }
                default: data.dayItems.append(txn)
                }
            }
        }

        data.dayItems.sort { $0.date > $1.date }
        data.bookedDays = booked.count
        data.dailyTotals = totals
        data.dayNet = dayIncome - dayExpense
        data.cells = calendarCells
        return data
    }

    private func dailyAverage(_ data: LedgerData) -> Double {
        guard data.bookedDays > 0 else { return 0 }
        return data.monthExpense / Double(data.bookedDays)
    }

    /// 选中的这批流水
    private func pickedAmount(_ items: [Txn]) -> Double {
        items.filter { batch.ids.contains($0.id) }.reduce(0) { $0 + $1.amount }
    }

    /// 日历格子：先在前面补空位，保证 1 号落在正确的星期
    private var calendarCells: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let firstDay = interval.start
        let weekday = calendar.component(.weekday, from: firstDay)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 30

        var cells: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<days {
            cells.append(calendar.date(byAdding: .day, value: offset, to: firstDay))
        }
        return cells
    }

    // MARK: - 视图

    var body: some View {
        let data = ledgerData

        return VStack(spacing: 0) {
            if batch.isActive {
                BatchHeader(
                    count: batch.count,
                    total: data.dayItems.count,
                    allSelected: !data.dayItems.isEmpty && batch.ids.count == data.dayItems.count,
                    onCancel: { withAnimation(.easeOut(duration: 0.15)) { batch.end() } },
                    onToggleAll: { withAnimation(.easeOut(duration: 0.15)) { batch.toggleAll(data.dayItems) } }
                )
            } else {
                topBar
            }

            if !batch.isActive {
                summaryLine(data)
                calendarBlock(data)
                modeSwitch
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        dayHeader(data)

                        if data.dayItems.isEmpty {
                            emptyState(monthIsEmpty: data.monthItems.isEmpty)
                        } else {
                            ForEach(data.dayItems) { txn in
                                row(txn)

                                Rectangle()
                                    .fill(Theme.divider)
                                    .frame(height: 0.5)
                                    .padding(.leading, batch.isActive ? 72 : 50)
                            }
                        }
                    }
                    .padding(.bottom, batch.isActive ? 20 : 90)
                }
                .onChange(of: selectedDay) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("top", anchor: .top) }
                }
            }
            .background(Theme.card)

            if batch.isActive {
                BatchActionBar(
                    count: batch.count,
                    amount: pickedAmount(data.dayItems),
                    onCategory: { pickCategory = true },
                    onAccount: { pickAccount = true },
                    onDelete: { confirmTrash = true }
                )
            }
        }
        .background(Theme.bg)
        .onAppear(perform: prepare)
        .sheet(isPresented: $showMonthPicker) { monthPicker }
        .fullScreenCover(isPresented: $showRecord) { RecordView() }
        .fullScreenCover(item: $refundTxn) { txn in RefundView(source: txn) }
        .fullScreenCover(item: $detailTxn) { txn in TxnDetailView(txn: txn) }
        .fullScreenCover(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $pickCategory) { categorySheet }
        .sheet(isPresented: $pickAccount) { batchAccountSheet }
        .alert("移到回收站？", isPresented: $confirmTrash) {
            Button("取消", role: .cancel) {}
            Button("移到回收站", role: .destructive) { trashPicked() }
        } message: {
            Text("\(batch.count) 笔流水会被移进回收站，30 天内可还原。")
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
        .overlay(alignment: .bottomTrailing) { if !batch.isActive { floatButtons } }
        .overlay(alignment: .top) { toastView }
    }

    private func row(_ txn: Txn) -> some View {
        TxnRow(
            txn: txn,
            category: categories.first { $0.id == txn.categoryID },
            accountText: accountText(txn),
            showsDate: false,
            showsTimeOnly: true,
            showsCard: false,
            selecting: batch.isActive,
            selected: batch.ids.contains(txn.id)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if batch.isActive {
                withAnimation(.easeOut(duration: 0.12)) { batch.toggle(txn.id) }
            } else {
                detailTxn = txn
            }
        }
        .onLongPressGesture(minimumDuration: 0.3) {
            guard !batch.isActive else { return }
            withAnimation(.easeOut(duration: 0.15)) { batch.begin(with: txn.id) }
        }
        .contextMenu {
            if !batch.isActive {
                Button {
                    detailTxn = txn
                } label: {
                    Label("查看详情", systemImage: "doc.text.magnifyingglass")
                }
                Button {
                    refundTxn = txn
                } label: {
                    Label("退款", systemImage: "arrow.uturn.backward")
                }
                Button(role: .destructive) {
                    batch.begin(with: txn.id)
                } label: {
                    Label("选择", systemImage: "checkmark.circle")
                }
            }
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 6) {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }

            Button {
                showMonthPicker = true
            } label: {
                HStack(spacing: 3) {
                    Text(DateText.yearMonth(month))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            if !isCurrentMonth {
                Button {
                    shift(to: Date())
                } label: {
                    Text("今天")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Capsule().fill(Theme.primarySoft))
                }
                .buttonStyle(.plain)
            }

            Button {
                showSearch = true
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "账本设置"
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 月汇总

    private func summaryLine(_ data: LedgerData) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 0) {
                summaryItem("支出", data.monthExpense, Theme.expense)
                summaryDivider
                summaryItem("收入", data.monthIncome, Theme.income)
                summaryDivider
                summaryItem("结余", data.monthIncome - data.monthExpense, Theme.textPrimary)
            }
            .padding(.horizontal, 4)

            HStack(spacing: 5) {
                Text("\(data.monthItems.count) 笔")
                Text("·")
                Text("记账 \(data.bookedDays) 天")
                Text("·")
                Text("日均支出 \(dailyAverage(data).money)")
                Spacer(minLength: 4)
            }
            .font(.system(size: 10))
            .monospacedDigit()
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 2)
    }

    private func summaryItem(_ title: String, _ value: Double, _ tone: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
            Text(value.money)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tone)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(width: 0.5, height: 20)
    }

    // MARK: - 月历

    private func calendarBlock(_ data: LedgerData) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { weekday in
                    Text(weekday)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 2)
            .padding(.top, 12)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(data.cells.indices, id: \.self) { index in
                    if let day = data.cells[index] {
                        dayCell(day, totals: data.dailyTotals)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                    shiftMonth(value.translation.width < 0 ? 1 : -1)
                }
        )
    }

    private func dayCell(_ day: Date, totals: [Date: (income: Double, expense: Double)]) -> some View {
        let dayTotal = totals[calendar.startOfDay(for: day)]
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let isToday = calendar.isDateInToday(day)
        let hasData = (dayTotal?.income ?? 0) > 0 || (dayTotal?.expense ?? 0) > 0

        return Button {
            withAnimation(.easeInOut(duration: 0.12)) { selectedDay = day }
        } label: {
            VStack(spacing: 0) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 11.5, weight: isToday ? .bold : .regular))
                    .foregroundStyle(hasData || isSelected ? Theme.textPrimary : Theme.textTertiary)
                    .frame(height: 16)

                if let dayTotal, dayTotal.expense > 0 {
                    Text(shortMoney(dayTotal.expense))
                        .font(.system(size: 7.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.expense)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(height: 10)
                }

                if let dayTotal, dayTotal.income > 0 {
                    Text(shortMoney(dayTotal.income))
                        .font(.system(size: 7.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.income)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(height: 10)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Theme.primary.opacity(0.08) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isSelected ? Theme.primary : Color.clear, lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
    }

    private func shortMoney(_ value: Double) -> String {
        if value >= 10000 {
            return String(format: "%.1f万", value / 10000)
        }
        if value >= 1000 {
            return String(format: "%.0f", value)
        }
        return value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }

    // MARK: - 收支切换

    private var modeSwitch: some View {
        HStack(spacing: 6) {
            ForEach(LedgerMode.allCases) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) { mode = item }
                } label: {
                    Text(item.title)
                        .font(.system(size: 11.5, weight: mode == item ? .semibold : .regular))
                        .foregroundStyle(mode == item ? Theme.onSelected : Theme.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background(
                            Capsule().fill(mode == item ? Theme.selectedFill : Theme.chip)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    // MARK: - 当天明细

    private func dayHeader(_ data: LedgerData) -> some View {
        HStack(spacing: 6) {
            Text(DateText.dayStamp(selectedDay))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)

            Text("\(data.dayItems.count) 笔")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)

            Spacer()

            Text("结余 \(data.dayNet.money)")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)

            if !batch.isActive, let first = data.dayItems.first {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        batch.begin(with: first.id)
                    }
                } label: {
                    Text("选择")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Theme.chip)
    }

    private func emptyState(monthIsEmpty: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text(monthIsEmpty ? "这个月还没记账" : "这天没有记账")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    /// 多选后真正要动的那批（只在点按钮时算一次）
    private var picked: [Txn] {
        allTxns.filter { batch.ids.contains($0.id) }
    }

    private var floatButtons: some View {
        HStack(spacing: 10) {
            Button {
                hint = "从截图/模板快记"
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.card))
                    .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
            }
            .buttonStyle(.plain)

            Button {
                showRecord = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.primary))
                    .shadow(color: Color.black.opacity(0.08), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        }
        .padding(.trailing, 14)
        .padding(.bottom, 26)
    }

    // MARK: - 月份选择

    private var monthPicker: some View {
        // 范围跟着库里最早一笔账走，本月排最前。
        // 以前写死「往前 24 个月」，2023 年的账单选不到。
        let months = MonthOptions.list(earliest: allTxns.last?.date, calendar: calendar)

        return NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(months, id: \.self) { date in
                        let isCurrent = calendar.isDate(date, equalTo: month, toGranularity: .month)
                        Button {
                            shift(to: date)
                            showMonthPicker = false
                        } label: {
                            Text(DateText.yearMonth(date))
                                .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? Theme.onSelected : Theme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(isCurrent ? Theme.selectedFill : Theme.chip)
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
                    Button("回到本月") {
                        shift(to: Date())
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

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    // MARK: - 批量操作

    @ViewBuilder
    private var categorySheet: some View {
        if let kind = BatchOps.commonKind(picked) {
            CategoryPickerView(kind: kind, selectedID: nil) { category in
                let changed = BatchOps.setCategory(picked, to: category, context: context)
                batch.end()
                flash("\(changed) 笔已改为「\(category.name)」")
            }
        } else {
            cannotMixSheet
        }
    }

    private var cannotMixSheet: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.orange)
            Text("这批记录里收支混在一起了")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            Text("收入和支出用的是两套分类，请分开选择后再改分类。\n账户和删除不受影响。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
            Button {
                pickCategory = false
            } label: {
                Text("知道了")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .frame(height: 40)
                    .background(Capsule().fill(Theme.primary))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(24)
        .presentationDetents([.height(240)])
        .presentationBackground(Theme.card)
    }

    private var batchAccountSheet: some View {
        NavigationStack {
            List {
                Section("把选中的 \(batch.count) 笔改到") {
                    ForEach(accounts.filter { !$0.isArchived }) { account in
                        Button {
                            let changed = BatchOps.setAccount(picked, to: account, context: context)
                            pickAccount = false
                            batch.end()
                            flash("\(changed) 笔已改到「\(account.name)」")
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: account.iconName)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color(hex: account.colorHex)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.name).foregroundStyle(Theme.textPrimary)
                                    Text(account.kind.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("批量改账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { pickAccount = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func trashPicked() {
        let count = BatchOps.moveToTrash(picked, context: context)
        withAnimation(.easeOut(duration: 0.15)) { batch.end() }
        flash("\(count) 笔已移到回收站")
    }

    private var toastView: some View {
        Group {
            if let toast {
                Text(toast)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.black.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.top, 8)
            }
        }
    }

    private func flash(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeIn(duration: 0.2)) { toast = nil }
        }
    }

    // MARK: - 月份切换

    private func shiftMonth(_ value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        shift(to: next)
    }

    /// 换月时把选中日一起挪过去，否则下半部分还停在旧日期、日历也没有高亮
    private func shift(to newMonth: Date) {
        withAnimation(.easeInOut(duration: 0.15)) {
            month = newMonth
            selectedDay = anchorDay(in: newMonth)
        }
    }

    private func anchorDay(in date: Date) -> Date {
        if calendar.isDate(date, equalTo: Date(), toGranularity: .month) {
            return Date()
        }
        // 其他月份落到月末，能看到当月最后几天的账
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return date }
        return calendar.date(byAdding: .day, value: -1, to: interval.end) ?? date
    }

    // MARK: - 工具

    private func prepare() {
        // 选中日必须落在当前月，否则下半部分和日历对不上
        if !calendar.isDate(selectedDay, equalTo: month, toGranularity: .month) {
            selectedDay = anchorDay(in: month)
        }
    }

    private func accountText(_ txn: Txn) -> String {
        if txn.kind == .transfer {
            let from = accounts.first { $0.id == txn.accountID }?.name ?? "-"
            let to = accounts.first { $0.id == txn.targetAccountID }?.name ?? "-"
            return "\(from) → \(to)"
        }
        return accounts.first { $0.id == txn.accountID }?.name ?? ""
    }
}

#Preview {
    LedgerView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
