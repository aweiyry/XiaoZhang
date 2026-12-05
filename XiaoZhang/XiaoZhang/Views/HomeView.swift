import SwiftUI
import SwiftData

/// 首页「日常账本」：账本顶栏 → 头图卡 → 提示条 → 按天流水 → 更多明细 → 快捷入口
struct HomeView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    var onRecord: () -> Void = {}
    var onOpenLedger: () -> Void = {}
    var onOpenReports: () -> Void = {}
    var onOpenAccounts: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onOpenDrawer: () -> Void = {}
    var onOpenSearch: () -> Void = {}
    /// 多选态要隐藏右下角的记账按钮，交给外层处理
    var onBatchChanged: (Bool) -> Void = { _ in }

    @State private var hint: String?
    @State private var refundTxn: Txn?
    @State private var detailTxn: Txn?
    @State private var newestFirst = true
    @State private var showSortMenu = false
    @State private var bannerClosed = false

    @State private var batch = BatchState()
    @State private var pickCategory = false
    @State private var pickAccount = false
    @State private var confirmTrash = false
    @State private var toast: String?

    private var calendar: Calendar { Calendar.current }
    private var now: Date { Date() }

    // MARK: - 数据

    /// 本月收入 / 支出：一次遍历算完，别让头图卡每个数字各扫一遍全库
    private var monthTotals: (income: Double, expense: Double) {
        let interval = calendar.dateInterval(of: .month, for: now)
        var income = 0.0
        var expense = 0.0
        for txn in allTxns {
            guard interval?.contains(txn.date) == true else { continue }
            guard txn.countsInStats else { continue }
            if txn.kind == .expense { expense += txn.amount }
            else if txn.kind == .income || txn.kind == .refund { income += txn.amount }
        }
        return (income, expense)
    }

    private struct HomeDay: Identifiable {
        let id: Date
        let day: Date
        let items: [Txn]
    }

    /// 首页只露最近 12 笔，按天分组
    private var recentDays: [HomeDay] {
        let recent = Array(allTxns.prefix(12))
        let dict = Dictionary(grouping: recent) { calendar.startOfDay(for: $0.date) }
        return dict.keys
            .sorted(by: newestFirst ? (>) : (<))
            .map { day in
                HomeDay(
                    id: day,
                    day: day,
                    items: (dict[day] ?? []).sorted { newestFirst ? $0.date > $1.date : $0.date < $1.date }
                )
            }
    }

    /// 列表上真正露出来的那些行（最近 12 笔）
    private var visibleTxns: [Txn] {
        recentDays.flatMap(\.items)
    }

    private var picked: [Txn] {
        visibleTxns.filter { batch.ids.contains($0.id) }
    }

    private var pickedAmount: Double {
        picked.reduce(0) { $0 + $1.amount }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            if batch.isActive {
                BatchHeader(
                    count: batch.count,
                    total: visibleTxns.count,
                    allSelected: !visibleTxns.isEmpty && batch.ids.count == visibleTxns.count,
                    onCancel: { withAnimation(.easeOut(duration: 0.15)) { batch.end() } },
                    onToggleAll: { withAnimation(.easeOut(duration: 0.15)) { batch.toggleAll(visibleTxns) } }
                )
            } else {
                toolbar
            }

            ScrollView {
                VStack(spacing: 0) {
                    hero
                        .padding(.top, 4)

                    if !bannerClosed {
                        TipBanner(
                            text: "尚未开启数据自动备份",
                            onClose: { withAnimation(.easeOut(duration: 0.2)) { bannerClosed = true } },
                            onTap: { hint = "数据自动备份" }
                        )
                        .padding(.horizontal, Theme.cardMargin)
                        .padding(.top, 12)
                    }

                    listHeader
                        .padding(.top, 6)

                    if recentDays.isEmpty {
                        emptyCard
                            .padding(.horizontal, Theme.cardMargin)
                            .padding(.top, 4)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(recentDays) { group in
                                daySection(group)
                            }
                        }
                        .padding(.horizontal, Theme.cardMarginList)
                        .padding(.top, 4)
                    }

                    moreRow
                        .padding(.horizontal, Theme.cardMargin)
                        .padding(.top, 10)

                    quickActions
                        .padding(.horizontal, Theme.cardMargin)
                        .padding(.top, 10)

                    Color.clear.frame(height: Theme.listBottomInset)
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fullScreenCover(item: $refundTxn) { txn in
            RefundView(source: txn)
        }
        .fullScreenCover(item: $detailTxn) { txn in
            TxnDetailView(txn: txn)
        }
        .confirmationDialog("排序", isPresented: $showSortMenu, titleVisibility: .hidden) {
            Button("时间：最新优先") { newestFirst = true }
            Button("时间：最早优先") { newestFirst = false }
            Button("取消", role: .cancel) {}
        }
        .alert(
            "还在做",
            isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }),
            presenting: hint
        ) { _ in
            Button("知道了", role: .cancel) { hint = nil }
        } message: { title in
            Text("「\(title)」这个入口下一版补上，先用右下角的 + 记一笔。")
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
                .padding(.bottom, Theme.tabBarHeight)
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
        .onChange(of: batch.isActive) { _, value in
            onBatchChanged(value)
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

    private var toolbar: some View {
        HStack(spacing: 14) {
            Button(action: onOpenDrawer) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .pressable()

            Button {
                hint = "账本切换"
            } label: {
                HStack(spacing: 4) {
                    Text("日常账本")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .pressable()

            Spacer(minLength: 8)

            Button(action: onOpenSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .pressable()

            Button {
                hint = "首页数据项"
            } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .pressable()
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.toolbarHeight)
    }

    // MARK: - 头图卡

    private var hero: some View {
        let totals = monthTotals

        return HeroCard(
            caption: DateText.monthTitle(now),
            main: totals.income - totals.expense,
            leftLabel: "收入",
            leftValue: totals.income,
            rightLabel: "支出",
            rightValue: totals.expense,
            accessory: AnyView(coverPill)
        ) {
            CoverBackdrop()
        }
    }

    private var coverPill: some View {
        Button {
            hint = "首页设置"
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text("点击封面可进入首页设置")
                    .font(.system(size: 10))
            }
            .foregroundStyle(Theme.primaryDeep)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(0.92)))
        }
        .pressable()
    }

    // MARK: - 列表头

    private var listHeader: some View {
        HStack(spacing: 6) {
            Text("明细列表")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)

            Text("共 \(allTxns.count) 笔")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)

            Spacer()

            if batch.isActive {
                Text("长按流水也能多选")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                Button {
                    guard let first = recentDays.first?.items.first else { return }
                    withAnimation(.easeOut(duration: 0.15)) { batch.begin(with: first.id) }
                } label: {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                }
                .pressable()

                Button {
                    showSortMenu = true
                } label: {
                    HStack(spacing: 4) {
                        Text("排序")
                            .font(.system(size: 12))
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Theme.primary)
                }
                .pressable()
            }
        }
        .padding(.horizontal, Theme.pageSide)
        .frame(height: 44)
    }

    // MARK: - 当天流水

    private func daySection(_ group: HomeDay) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(DateText.dayHeader(group.day))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)

                Spacer()

                // 当天全部流水（不只首页露出的最近 12 笔），保证和月历页「当天结余」口径一致
                let dayTxns = allTxns.filter { calendar.isDate($0.date, inSameDayAs: group.day) }
                let income = dayTxns
                    .filter { $0.countsInStats && ($0.kind == .income || $0.kind == .refund) }
                    .reduce(0) { $0 + $1.amount }
                let expense = dayTxns
                    .filter { $0.countsInStats && $0.kind == .expense }
                    .reduce(0) { $0 + $1.amount }

                HStack(spacing: 10) {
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
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            ForEach(group.items) { txn in
                TxnRow(
                    txn: txn,
                    category: categories.first { $0.id == txn.categoryID },
                    accountText: accountText(txn),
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
                            Label("移入回收站", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var emptyCard: some View {
        Button(action: onRecord) {
            EmptyState(
                symbol: "square.and.pencil",
                text: "还没有记账，点这里记第一笔"
            )
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        }
        .pressable()
    }

    // MARK: - 更多入口

    private var moreRow: some View {
        Button(action: onOpenLedger) {
            HStack(spacing: 4) {
                Text("更多明细")
                    .font(.system(size: 13))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .frame(maxWidth: .infinity)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }
        }
        .pressable()
    }

    // MARK: - 快捷入口

    private var quickActions: some View {
        HStack(spacing: 0) {
            quickItem("周期记账", "arrow.triangle.2.circlepath", Theme.primary) { hint = "周期记账" }
            quickItem("报销管理", "doc.text.fill", Color(hex: "#E49110")) { hint = "报销管理" }
            quickItem("应收款", "arrow.down.left.circle.fill", Theme.income) { hint = "应收款" }
            quickItem("应付款", "arrow.up.right.circle.fill", Theme.expense) { hint = "应付款" }
            quickItem("全部", "square.grid.2x2.fill", Theme.textSecondary, action: onOpenLedger)
        }
        .padding(.vertical, 12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private func quickItem(
        _ title: String,
        _ symbol: String,
        _ color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.softIconBg)
                    )
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .pressable()
    }

    // MARK: - 工具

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
    HomeView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
