import SwiftUI
import SwiftData

/// 报销管理：垫出去的钱先挂「待报销」，报回来了再点一下。
/// 数据不额外存一份，直接挂在流水上（`Txn.reimburseRaw`），
/// 所以金额、账户、分类永远跟账本一致，不会出现两套数。
struct ReimburseView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse)
    private var allTxns: [Txn]

    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var segment = 0
    @State private var editing: Txn?
    @State private var toast: String?

    private var pending: [Txn] {
        allTxns.filter { $0.reimburseState == .pending && $0.kind == .expense }
    }

    private var done: [Txn] {
        allTxns.filter { $0.reimburseState == .done }
    }

    private var rows: [Txn] { segment == 0 ? pending : done }

    private var pendingTotal: Double {
        pending.reduce(0) { $0 + $1.amount }
    }

    private var doneThisMonthTotal: Double {
        let cal = Calendar.current
        let now = Date()
        return done
            .filter { txn in
                let stamp = txn.reimbursedAt ?? txn.date
                return cal.isDate(stamp, equalTo: now, toGranularity: .month)
            }
            .reduce(0) { $0 + $1.amount }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "报销管理")

            ScrollView {
                VStack(spacing: 10) {
                    summaryCard
                    segmentBar

                    if rows.isEmpty {
                        FormCard {
                            EmptyState(
                                symbol: segment == 0 ? "tray" : "checkmark.circle",
                                text: segment == 0
                                    ? "没有待报销的支出\n在流水详情里点「报销」就能挂到这里"
                                    : "还没有已报销的记录"
                            )
                            .padding(.vertical, 6)
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    } else {
                        FormCard {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, txn in
                                if index > 0 { CardDivider(leading: 52) }
                                row(txn)
                            }
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    }

                    Footnote(text: "报销只改变这一笔的标记，金额和账户余额仍按真实支出计算；报回来的钱建议在记账页记一笔收入。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .sheet(item: $editing) { txn in
            ReimburseSheet(txn: txn)
        }
        .toast($toast)
    }

    // MARK: - 汇总

    private var summaryCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("待报销")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                AmountLabel(value: pendingTotal, size: 20, weight: .semibold, tone: .expense)
                Text("\(pending.count) 笔")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Theme.divider)
                .frame(width: 0.5, height: 40)

            VStack(alignment: .leading, spacing: 4) {
                Text("本月已报")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                AmountLabel(value: doneThisMonthTotal, size: 20, weight: .semibold, tone: .income)
                Text("累计 \(done.count) 笔")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .rowCard()
        .padding(.horizontal, Theme.cardMargin)
    }

    private var segmentBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<2, id: \.self) { index in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { segment = index }
                } label: {
                    Text(index == 0 ? "待报销 \(pending.count)" : "已报销 \(done.count)")
                        .font(.system(size: 13, weight: segment == index ? .medium : .regular))
                        .foregroundStyle(segment == index ? Theme.onSelected : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(segment == index ? Theme.selectedFill : Theme.chip)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 行

    private func row(_ txn: Txn) -> some View {
        let category = categories.first { $0.id == txn.categoryID }
        let account = accounts.first { $0.id == txn.accountID }

        return Button {
            editing = txn
        } label: {
            HStack(spacing: 10) {
                CategoryIcon(
                    symbol: category?.iconName ?? "doc.text",
                    pair: category?.pair ?? TypePair.at(6),
                    size: 26
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(txn.note.isEmpty ? (category?.name ?? "未分类") : txn.note)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Text(subtitle(txn, account: account))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 5) {
                    AmountLabel(value: txn.amount, size: 14, tone: .expense)
                    if segment == 0 {
                        Text("标记已报")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Theme.primarySoft))
                    } else {
                        Text(txn.reimbursedAt.map { DateText.shortDayFormatter.string(from: $0) } ?? "已报")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.income)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if segment == 0 {
                Button {
                    markDone(txn)
                } label: {
                    Label("标记为已报销", systemImage: "checkmark.circle")
                }
                Button {
                    txn.reimburseState = .none
                    txn.reimbursedAt = nil
                    try? context.save()
                    toast = "已取消报销标记"
                } label: {
                    Label("不再报销", systemImage: "xmark.circle")
                }
            } else {
                Button {
                    txn.reimburseState = .pending
                    txn.reimbursedAt = nil
                    try? context.save()
                    toast = "已退回待报销"
                } label: {
                    Label("退回待报销", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    private func subtitle(_ txn: Txn, account: Account?) -> String {
        var parts: [String] = []
        if !txn.reimburseNote.isEmpty { parts.append(txn.reimburseNote) }
        if let account { parts.append(account.name) }
        parts.append(DateText.dayStamp(txn.date))
        return parts.joined(separator: " · ")
    }

    private func markDone(_ txn: Txn) {
        txn.reimburseState = .done
        txn.reimbursedAt = Date()
        try? context.save()
        toast = "已报销 \(txn.amount.money)"
    }
}

// MARK: - 报销设置面板

/// 流水详情和报销管理共用一个面板
struct ReimburseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let txn: Txn

    @State private var state: ReimburseState = .pending
    @State private var note = ""
    @State private var didLoad = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("报销")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("保存") { save() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.primary)
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.toolbarHeight)

            ScrollView {
                VStack(spacing: 10) {
                    FormCard {
                        HStack {
                            Text("这笔金额")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            AmountLabel(value: txn.amount, size: 16, weight: .semibold, tone: .expense)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 50)

                        CardDivider()

                        FieldRow(title: "报销对象", text: $note, placeholder: "公司 / 项目 / 谁给报")
                    }

                    FormCard {
                        ForEach(Array(ReimburseState.allCases.enumerated()), id: \.element.id) { index, item in
                            Button {
                                state = item
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(state == item ? Theme.primary : Theme.textTertiary)
                                        .frame(width: 22)
                                    Text(item.title)
                                        .font(.system(size: 14))
                                        .foregroundStyle(Theme.textPrimary)
                                    Spacer()
                                    if state == item {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.primary)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .frame(height: 50)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if index < ReimburseState.allCases.count - 1 {
                                CardDivider(leading: 44)
                            }
                        }
                    }

                    Footnote(text: "标记只影响这一笔的归类，不会改动账本里的支出金额。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 20)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 6)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            state = txn.reimburseState == .none ? .pending : txn.reimburseState
            note = txn.reimburseNote
        }
    }

    private func save() {
        txn.reimburseState = state
        txn.reimburseNote = note
        if state == .done {
            if txn.reimbursedAt == nil { txn.reimbursedAt = Date() }
        } else {
            txn.reimbursedAt = nil
        }
        try? context.save()
        dismiss()
    }
}
