import SwiftUI
import SwiftData

/// 搜索与筛选（原始 APK 的 search_common_filter_item / chart_action_dialog）
/// 关键词 + 类型 + 时间 + 账户 + 分类 + 金额区间，结果按天分组。
struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var keyword = ""
    @State private var kindFilter: KindFilter = .all
    @State private var range: RangeOption = .thisMonth
    @State private var accountID: UUID?
    @State private var majorID: UUID?
    @State private var minAmount = ""
    @State private var maxAmount = ""
    @State private var showFilter = false
    @State private var detailTxn: Txn?
    @State private var showRecord = false

    @State private var batch = BatchState()
    @State private var pickCategory = false
    @State private var pickAccount = false
    @State private var confirmTrash = false
    @State private var toast: String?

    @FocusState private var searchFocused: Bool

    private var calendar: Calendar { Calendar.current }

    // MARK: - 枚举

    enum KindFilter: String, CaseIterable, Identifiable {
        case all, expense, income, transfer, refund

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "全部"
            case .expense: return "支出"
            case .income: return "收入"
            case .transfer: return "转账"
            case .refund: return "退款"
            }
        }

        func match(_ txn: Txn) -> Bool {
            switch self {
            case .all: return true
            case .expense: return txn.kind == .expense
            case .income: return txn.kind == .income
            case .transfer: return txn.kind == .transfer
            case .refund: return txn.kind == .refund
            }
        }
    }

    enum RangeOption: String, CaseIterable, Identifiable {
        case thisMonth, last30, thisYear, all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .thisMonth: return "本月"
            case .last30: return "近 30 天"
            case .thisYear: return "今年"
            case .all: return "全部时间"
            }
        }
    }

    // MARK: - 数据

    private var startDate: Date? {
        let now = Date()
        switch range {
        case .thisMonth:
            return calendar.date(from: calendar.dateComponents([.year, .month], from: now))
        case .last30:
            return calendar.date(byAdding: .day, value: -30, to: now)
        case .thisYear:
            return calendar.date(from: calendar.dateComponents([.year], from: now))
        case .all:
            return nil
        }
    }

    private var lowerBound: Double { Double(minAmount) ?? 0 }
    private var upperBound: Double { Double(maxAmount) ?? .greatestFiniteMagnitude }

    /// 一屏的搜索结果一次算完：流水条数、按天分组、收支合计都在同一遍里出，
    /// 以前每个数字各自把全库筛一遍，输入一个字要筛十几次。
    private struct SearchData {
        var items: [Txn] = []
        var blocks: [DayBlock] = []
        var income: Double = 0
        var expense: Double = 0
    }

    private var searchData: SearchData {
        let items = results
        var income = 0.0
        var expense = 0.0
        var grouped: [Date: [Txn]] = [:]

        for txn in items {
            switch txn.kind {
            case .expense: expense += txn.amount
            case .income, .refund: income += txn.amount
            default: break
            }
            grouped[calendar.startOfDay(for: txn.date), default: []].append(txn)
        }

        return SearchData(
            items: items,
            blocks: grouped.keys.sorted(by: >).map { DayBlock(id: $0, items: grouped[$0] ?? []) },
            income: income,
            expense: expense
        )
    }

    /// allTxns 已是日期倒序，筛出来自然也是倒序，不用再 sort 一遍
    private var results: [Txn] {
        let key = keyword.trimmingCharacters(in: .whitespaces)
        let start = startDate
        let categoryByID = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accountByID = Dictionary(accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        return allTxns.filter { txn in
            guard !txn.isDeleted else { return false }
            guard kindFilter.match(txn) else { return false }
            if let start, txn.date < start { return false }
            if let accountID, txn.accountID != accountID, txn.targetAccountID != accountID { return false }
            if let majorID {
                guard let category = txn.categoryID.flatMap({ categoryByID[$0] }) else { return false }
                let parent = category.parentID ?? category.id
                guard parent == majorID else { return false }
            }
            if txn.amount < lowerBound || txn.amount > upperBound { return false }
            guard !key.isEmpty else { return true }
            return matchesKeyword(txn, key: key, categoryByID: categoryByID, accountByID: accountByID)
        }
    }

    private var picked: [Txn] {
        allTxns.filter { batch.ids.contains($0.id) }
    }

    private var pickedAmount: Double {
        picked.reduce(0) { $0 + $1.amount }
    }

    private func matchesKeyword(
        _ txn: Txn,
        key: String,
        categoryByID: [UUID: Category],
        accountByID: [UUID: Account]
    ) -> Bool {
        if txn.note.localizedCaseInsensitiveContains(key) { return true }

        if let category = txn.categoryID.flatMap({ categoryByID[$0] }) {
            if category.name.localizedCaseInsensitiveContains(key) { return true }
            if let parentID = category.parentID,
               let parent = categoryByID[parentID],
               parent.name.localizedCaseInsensitiveContains(key) {
                return true
            }
        }

        if let account = accountByID[txn.accountID],
           account.name.localizedCaseInsensitiveContains(key) {
            return true
        }

        // 金额：12 / 12.5 都能命中 12.50
        if let value = Double(key) {
            return abs(txn.amount - value) < 0.005 || String(format: "%.2f", txn.amount).contains(key)
        }

        let stamp = DateText.stamp(txn.date)
        return stamp.contains(key)
    }

    private struct DayBlock: Identifiable {
        let id: Date
        let items: [Txn]
    }

    private var majorCategories: [Category] {
        categories
            .filter { $0.parentID == nil && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    private var activeFilterCount: Int {
        var count = 0
        if accountID != nil { count += 1 }
        if majorID != nil { count += 1 }
        if !minAmount.isEmpty || !maxAmount.isEmpty { count += 1 }
        return count
    }

    // MARK: - 视图

    var body: some View {
        let data = searchData

        return VStack(spacing: 0) {
            searchBar

            if batch.isActive {
                BatchHeader(
                    count: batch.count,
                    total: data.items.count,
                    allSelected: !data.items.isEmpty && batch.ids.count == data.items.count,
                    onCancel: { withAnimation(.easeOut(duration: 0.15)) { batch.end() } },
                    onToggleAll: { withAnimation(.easeOut(duration: 0.15)) { batch.toggleAll(data.items) } }
                )
            } else {
                chips
            }

            ScrollView {
                VStack(spacing: 10) {
                    summary(data)

                    if data.blocks.isEmpty {
                        emptyState
                    } else {
                        ForEach(data.blocks) { block in
                            dayCard(block)
                        }
                    }

                    Color.clear.frame(height: 40)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
            .onTapGesture { searchFocused = false }
        }
        .background(Theme.bg)
        .sheet(isPresented: $showFilter) {
            filterSheet
        }
        .fullScreenCover(item: $detailTxn) { txn in
            TxnDetailView(txn: txn)
        }
        .fullScreenCover(isPresented: $showRecord) {
            RecordView()
        }
        .overlay(alignment: .bottom) {
            if batch.isActive {
                BatchActionBar(
                    count: batch.count,
                    amount: pickedAmount,
                    onCategory: { pickCategory = true },
                    onAccount: { pickAccount = true },
                    onDelete: { confirmTrash = true }
                )
                .transition(.move(edge: .bottom))
            }
        }
        .overlay(alignment: .top) { toastView }
        .sheet(isPresented: $pickCategory) { categorySheet }
        .sheet(isPresented: $pickAccount) { accountSheet }
        .alert("移到回收站？", isPresented: $confirmTrash) {
            Button("取消", role: .cancel) {}
            Button("移到回收站", role: .destructive) { trashPicked() }
        } message: {
            Text("\(batch.count) 笔流水会被移进回收站，30 天内可还原。")
        }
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
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.orange)
                Text("这批记录里收支混在一起了")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text("收入和支出用的是两套分类，请分开选择后再改分类。")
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
            }
            .padding(24)
            .presentationDetents([.height(230)])
            .presentationBackground(Theme.card)
        }
    }

    private var accountSheet: some View {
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

    // MARK: - 顶栏

    private var searchBar: some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .pressable()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)

                TextField("备注、分类、账户、金额", text: $keyword)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .submitLabel(.search)

                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.chip)
            )

            Button {
                showFilter = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(activeFilterCount > 0 ? Theme.primary : Theme.textPrimary)
                        .frame(width: 34, height: 34)

                    if activeFilterCount > 0 {
                        Text("\(activeFilterCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 14, height: 14)
                            .background(Circle().fill(Theme.expense))
                            .offset(x: 4, y: -1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    private var chips: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(KindFilter.allCases) { item in
                        chip(item.title, active: kindFilter == item) {
                            kindFilter = item
                        }
                    }
                }
                .padding(.horizontal, Theme.cardMargin)
            }
            .scrollIndicators(.hidden)

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(RangeOption.allCases) { item in
                        chip(item.title, active: range == item) {
                            range = item
                        }
                    }
                }
                .padding(.horizontal, Theme.cardMargin)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.bottom, 8)
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: active ? .medium : .regular))
                .foregroundStyle(active ? Theme.onSelected : Theme.textSecondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    Capsule().fill(active ? Theme.selectedFill : Theme.chip)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 汇总

    private func summary(_ data: SearchData) -> some View {
        HStack(spacing: 8) {
            Text("共 \(data.items.count) 笔")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)

            if !batch.isActive, let first = data.items.first {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { batch.begin(with: first.id) }
                } label: {
                    Text("选择")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.primarySoft))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if data.income > 0 {
                Text("收 \(data.income.money)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.income)
            }

            if data.expense > 0 {
                Text("支 \(data.expense.money)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.expense)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - 结果

    private func dayCard(_ block: DayBlock) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(DateText.dayHeader(block.id))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)

                Spacer()

                let expense = block.items.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
                let income = block.items.filter { $0.kind != .expense }.reduce(0) { $0 + $1.amount }

                if income > 0 {
                    Text("收 \(income.money)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.income)
                }
                if expense > 0 {
                    Text("支 \(expense.money)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.expense)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 32)

            ForEach(block.items) { txn in
                TxnRow(
                    txn: txn,
                    category: categories.first { $0.id == txn.categoryID },
                    accountText: accountText(txn),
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
                        Button(role: .destructive) {
                            batch.begin(with: txn.id)
                        } label: {
                            Label("移入回收站", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(.bottom, 4)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.textTertiary)

            Text(keyword.isEmpty ? "没有符合条件的记录" : "没找到「\(keyword)」")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)

            Text("换个关键词，或放宽时间与筛选条件")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)

            Button {
                showRecord = true
            } label: {
                Text("记一笔")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .frame(height: 36)
                    .background(Capsule().fill(Theme.primary))
            }
            .pressable()
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func accountText(_ txn: Txn) -> String {
        if txn.kind == .transfer {
            let from = accounts.first { $0.id == txn.accountID }?.name ?? "-"
            let to = accounts.first { $0.id == txn.targetAccountID }?.name ?? "-"
            return "\(from) → \(to)"
        }
        return accounts.first { $0.id == txn.accountID }?.name ?? "未指定"
    }

    // MARK: - 筛选面板

    private var filterSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        GroupHeader(title: "账户")
                        VStack(spacing: 0) {
                            pickRow("全部账户", active: accountID == nil) {
                                accountID = nil
                            }
                            ForEach(accounts.filter { !$0.isArchived }.sorted { $0.sortIndex < $1.sortIndex }) { account in
                                Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 12)
                                pickRow(account.name, active: accountID == account.id) {
                                    accountID = account.id
                                }
                            }
                        }
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        GroupHeader(title: "分类（一级）")
                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                                Button {
                                    majorID = nil
                                } label: {
                                    Text("全部分类")
                                        .font(.system(size: 12, weight: majorID == nil ? .medium : .regular))
                                        .foregroundStyle(majorID == nil ? Theme.onSelected : Theme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .fill(majorID == nil ? Theme.selectedFill : Theme.chip)
                                        )
                                }
                                .buttonStyle(.plain)

                                ForEach(majorCategories) { category in
                                    Button {
                                        majorID = category.id
                                    } label: {
                                        Text(category.name)
                                            .font(.system(size: 12, weight: majorID == category.id ? .medium : .regular))
                                            .foregroundStyle(majorID == category.id ? Theme.onSelected : Theme.textSecondary)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 32)
                                            .background(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .fill(majorID == category.id ? Theme.selectedFill : Theme.chip)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxHeight: 168)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        GroupHeader(title: "金额区间")
                        HStack(spacing: 8) {
                            TextField("最低", text: $minAmount)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 14))
                                .padding(.horizontal, 10)
                                .frame(height: 40)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))

                            Text("—")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)

                            TextField("最高", text: $maxAmount)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 14))
                                .padding(.horizontal, 10)
                                .frame(height: 40)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
                        }
                    }

                    Button {
                        resetFilter()
                    } label: {
                        Text("重置筛选")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.chip))
                    }
                    .pressable()
                }
                .padding(Theme.cardMargin)
            }
            .background(Theme.bg)
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showFilter = false }
                        .fontWeight(.semibold)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func pickRow(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func resetFilter() {
        accountID = nil
        majorID = nil
        minAmount = ""
        maxAmount = ""
    }
}
