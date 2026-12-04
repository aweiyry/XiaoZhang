import SwiftUI
import SwiftData

/// 账户详情：余额封面 + 逐月流入流出，点月份展开这个月的流水（带每笔之后的余额）。
struct AccountDetailView: View {
    @Environment(\.dismiss) private var dismiss

    let account: Account

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query private var categories: [Category]

    @State private var expanded: Set<String> = []
    @State private var hint: String?
    @State private var didPrepare = false
    @State private var showEditor = false
    @State private var showRecord = false
    @State private var detailTxn: Txn?

    private var calendar: Calendar { Calendar.current }

    // MARK: - 汇总

    /// 一条流水对这个账户的增减
    private func delta(_ txn: Txn) -> Double {
        // 不计入余额 / 未付款的流水只在列表里显示，不动余额
        guard txn.affectsBalance else { return 0 }
        switch txn.kind {
        case .income, .refund:
            return txn.accountID == account.id ? txn.amount : 0
        case .expense:
            return txn.accountID == account.id ? -txn.amount : 0
        case .transfer:
            if txn.accountID == account.id { return -txn.amount }
            if txn.targetAccountID == account.id { return txn.amount }
            return 0
        }
    }

    private struct MonthBlock: Identifiable {
        let id: String
        let month: Date
        let income: Double
        let expense: Double
        let items: [Txn]
    }

    /// 这一屏的数字一次算完。
    /// runningBalances 以前是每次都重排全库、而且每一行都要再算一次（O(n²)），
    /// 账户里几百笔流水就会明显卡；现在跟着月份一起遍历一次搞定。
    private struct AccountData {
        var balance: Double = 0
        var totalIn: Double = 0
        var totalOut: Double = 0
        var months: [MonthBlock] = []
        var runningBalances: [UUID: Double] = [:]
    }

    private var accountData: AccountData {
        var value = account.initialBalance
        var running: [UUID: Double] = [:]
        var buckets: [Date: [Txn]] = [:]
        var monthIncome: [Date: Double] = [:]
        var monthExpense: [Date: Double] = [:]
        var data = AccountData()

        // allTxns 是倒序的，翻过来按时间正序走，才能算出「每笔之后的余额」
        for txn in allTxns.reversed() {
            let change = delta(txn)
            if change != 0 {
                value += change
                running[txn.id] = value
                if change > 0 { data.totalIn += change } else { data.totalOut += -change }
            }

            guard txn.accountID == account.id || txn.targetAccountID == account.id else { continue }
            let month = calendar.dateInterval(of: .month, for: txn.date)?.start ?? txn.date
            buckets[month, default: []].append(txn)
            if change > 0 { monthIncome[month, default: 0] += change }
            if change < 0 { monthExpense[month, default: 0] += -change }
        }

        // 本月没有记录也留一块，方便对照
        let currentMonth = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        if buckets[currentMonth] == nil { buckets[currentMonth] = [] }

        data.balance = value
        data.runningBalances = running
        data.months = buckets.keys.sorted(by: >).prefix(36).map { month in
            MonthBlock(
                id: DateText.monthKey(month),
                month: month,
                income: monthIncome[month] ?? 0,
                expense: monthExpense[month] ?? 0,
                items: buckets[month] ?? []
            )
        }
        return data
    }

    // MARK: - 视图

    var body: some View {
        let data = accountData

        return VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 10) {
                    coverCard(data)

                    ForEach(data.months) { block in
                        monthSection(block, data)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 2)
                .padding(.bottom, 100)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .onAppear(perform: prepare)
        .fullScreenCover(isPresented: $showEditor) {
            AccountFormView(
                account: account,
                onBack: { showEditor = false },
                onDone: { showEditor = false }
            )
        }
        .fullScreenCover(item: $detailTxn) { txn in
            TxnDetailView(txn: txn)
        }
        .fullScreenCover(isPresented: $showRecord) {
            RecordView(accountID: account.id)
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
        .overlay(alignment: .bottomTrailing) {
            Button {
                showRecord = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color(hex: "#E3EDFB"))
                    )
            }
            .buttonStyle(.plain)
            .padding(.trailing, 14)
            .padding(.bottom, 28)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 6) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Text(account.name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

            Spacer()

            Button {
                showEditor = true
            } label: {
                Text("编辑")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(height: 34)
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

    // MARK: - 余额封面

    private func coverCard(_ data: AccountData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(account.currency)余额")
                .font(.system(size: 11))
                .foregroundStyle(coverInk)

            HStack(spacing: 6) {
                AmountLabel(value: data.balance, size: 26, weight: .semibold, tone: .custom(coverInkDeep))

                Button {
                    showEditor = true
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 1)

            Spacer(minLength: 6)

            HStack(spacing: 16) {
                coverStat("流入", data.totalIn)
                coverStat("流出", data.totalOut)
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(height: 116)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(hex: "#BCD3F2"), Color(hex: "#E4EEFB")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func coverStat(_ title: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(coverInk)
            AmountLabel(value: value, size: 12, tone: .custom(coverInkDeep))
        }
    }

    /// 浅蓝渐变卡是固定浅色底，文字不能用自适应色，否则深色模式下会看不清
    private var coverInk: Color { Color(hex: "#35618E") }
    private var coverInkDeep: Color { Color(hex: "#184974") }

    // MARK: - 月份

    private func monthSection(_ block: MonthBlock, _ data: AccountData) -> some View {
        let isOpen = expanded.contains(block.id)
        let net = block.income - block.expense

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    if isOpen {
                        expanded.remove(block.id)
                    } else {
                        expanded.insert(block.id)
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(block.id)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)

                        HStack(spacing: 10) {
                            Text("流入 \(block.income.money)")
                            Text("流出 \(block.expense.money)")
                        }
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                    }

                    Spacer(minLength: 8)

                    Text(net.money)
                        .font(.system(size: 13.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color(hex: "#5C636B"))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .padding(.horizontal, 12)
                .frame(height: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                ForEach(block.items) { txn in
                    if txn.id != block.items.first?.id {
                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                            .padding(.leading, 48)
                    }

                    txnRow(txn, data)
                }

                if block.items.isEmpty {
                    Text("这个月没有流水")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
            }
        }
        .background(isOpen ? Theme.card : Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func txnRow(_ txn: Txn, _ data: AccountData) -> some View {
        let category = categories.first { $0.id == txn.categoryID }
        let change = delta(txn)
        let isTransfer = txn.kind == .transfer

        return HStack(spacing: 10) {
            CategoryIcon(
                symbol: isTransfer ? "arrow.left.arrow.right" : (category?.iconName ?? "questionmark"),
                colorHex: isTransfer ? "#9AA3AE" : (category?.colorHex ?? "#9AA3AE"),
                size: 26
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(title(of: txn, category: category))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Text(subtitle(of: txn))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                if txn.affectsBalance {
                    Text(signedText(change))
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(change >= 0 ? Theme.income : Theme.expense)
                } else {
                    // 这笔不动余额，金额照原样灰着显示，别让人以为算错了
                    Text(txn.signedAmountText)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }

                if !txn.isPaid {
                    Text("未付款")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color(hex: "#D98324"))
                } else if !txn.countsInBalance {
                    Text("不计余额")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                } else if let value = data.runningBalances[txn.id] {
                    Text("余额 \(value.money)")
                        .font(.system(size: 9.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { detailTxn = txn }
    }

    private func signedText(_ value: Double) -> String {
        value >= 0 ? "+\(value.money)" : "-\((-value).money)"
    }

    private func title(of txn: Txn, category: Category?) -> String {
        if txn.kind == .transfer {
            return txn.targetAccountID == account.id ? "转入" : "转出"
        }
        return category?.name ?? "未分类"
    }

    private func subtitle(of txn: Txn) -> String {
        var parts = [DateText.stamp(txn.date)]
        if !txn.note.isEmpty { parts.append(txn.note) }
        return parts.joined(separator: " ")
    }

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true
        if let current = accountData.months.first {
            expanded.insert(current.id)
        }
    }
}
