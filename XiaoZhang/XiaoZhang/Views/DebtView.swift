import SwiftUI
import SwiftData

/// 应收应付：借出去、借进来的钱单独记，不混进当月收支。
/// 支持分几次还，还清了自动结清。
struct DebtView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \Debt.date, order: .reverse) private var debts: [Debt]

    @State private var segment = 0
    @State private var editTarget: EditTarget?
    @State private var settleTarget: Debt?
    @State private var toast: String?

    private struct EditTarget: Identifiable {
        let id = UUID()
        let debt: Debt?
    }

    private var open: [Debt] { debts.filter { !$0.isSettled } }
    private var closed: [Debt] { debts.filter { $0.isSettled } }
    private var rows: [Debt] { segment == 0 ? open : closed }

    private var receivable: Double {
        open.filter { $0.direction == .receivable }.reduce(0) { $0 + $1.remaining }
    }

    private var payable: Double {
        open.filter { $0.direction == .payable }.reduce(0) { $0 + $1.remaining }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "应收应付", actionSymbol: "plus", onAction: { editTarget = EditTarget(debt: nil) })

            ScrollView {
                VStack(spacing: 10) {
                    summaryCard
                    segmentBar

                    if rows.isEmpty {
                        FormCard {
                            EmptyState(
                                symbol: "arrow.left.arrow.right",
                                text: segment == 0
                                    ? "没有未结清的账\n借出去、欠别人的钱记在这儿\n不占当月收支"
                                    : "还没有结清的记录",
                                actionTitle: segment == 0 ? "记一笔" : nil
                            ) {
                                editTarget = EditTarget(debt: nil)
                            }
                            .padding(.vertical, 6)
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    } else {
                        FormCard {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, debt in
                                if index > 0 { CardDivider(leading: 52) }
                                row(debt)
                            }
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    }

                    Footnote(text: "借钱当天不动账户余额；等对方还了，在还款时用「记一笔收入」把到账记进账本。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .sheet(item: $editTarget) { target in
            DebtEditor(debt: target.debt)
        }
        .sheet(item: $settleTarget) { debt in
            DebtSettleSheet(debt: debt)
        }
        .toast($toast)
    }

    // MARK: - 汇总

    private var summaryCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("别人欠我")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    AmountLabel(value: receivable, size: 20, weight: .semibold, tone: .income)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("我欠别人")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    AmountLabel(value: payable, size: 20, weight: .semibold, tone: .expense)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 6) {
                Text("净额")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                AmountLabel(value: receivable - payable, size: 13, weight: .medium)
                Spacer()
                Text("\(open.count) 笔未结清")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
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
                    Text(index == 0 ? "进行中 \(open.count)" : "已结清 \(closed.count)")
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

    private func row(_ debt: Debt) -> some View {
        let tint: Color = debt.direction == .receivable ? Theme.income : Theme.expense

        return Button {
            if debt.isSettled {
                editTarget = EditTarget(debt: debt)
            } else {
                settleTarget = debt
            }
        } label: {
            HStack(spacing: 10) {
                Text(String(debt.person.prefix(1)))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(tint.opacity(0.12)))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(debt.person.isEmpty ? "未填名字" : debt.person)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        Text(debt.direction.title)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(tint.opacity(0.12)))

                        if let days = debt.overdueDays {
                            Text("逾期 \(days) 天")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.expense)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.expense.opacity(0.12)))
                        }
                    }

                    Text(subtitle(debt))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)

                    if !debt.isSettled, debt.settledAmount > 0 {
                        ProgressBar(ratio: debt.progress, height: 3, tint: tint)
                            .frame(maxWidth: 150)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 3) {
                    AmountLabel(value: debt.remaining, size: 14, tone: .custom(tint))
                    Text(debt.isSettled ? "已结清" : debt.direction.phrase)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !debt.isSettled {
                Button {
                    settleTarget = debt
                } label: {
                    Label("记录还款", systemImage: "banknote")
                }
                Button {
                    debt.settledAmount = debt.amount
                    debt.isSettled = true
                    try? context.save()
                    toast = "已结清"
                } label: {
                    Label("一次结清", systemImage: "checkmark.circle")
                }
            } else {
                Button {
                    debt.isSettled = false
                    debt.settledAmount = 0
                    try? context.save()
                    toast = "已重新打开"
                } label: {
                    Label("重新打开", systemImage: "arrow.uturn.backward")
                }
            }

            Button {
                editTarget = EditTarget(debt: debt)
            } label: {
                Label("编辑", systemImage: "square.and.pencil")
            }

            Button(role: .destructive) {
                context.delete(debt)
                try? context.save()
                toast = "已删除"
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func subtitle(_ debt: Debt) -> String {
        var parts: [String] = [DateText.dayStamp(debt.date)]
        if debt.settledAmount > 0, !debt.isSettled {
            parts.append("已还 \(debt.settledAmount.money)")
        }
        if let due = debt.dueDate {
            parts.append("约定 " + DateText.shortDayFormatter.string(from: due))
        }
        if !debt.note.isEmpty { parts.append(debt.note) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 新增 / 编辑

private struct DebtEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let debt: Debt?

    @State private var direction: DebtDirection = .receivable
    @State private var person = ""
    @State private var amountText = ""
    @State private var date = Date()
    @State private var hasDue = false
    @State private var dueDate = Date()
    @State private var note = ""
    @State private var didLoad = false
    @State private var toast: String?

    private var amount: Double { Double(amountText) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(debt == nil ? "记一笔" : "编辑")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                HStack {
                    Button("取消") { dismiss() }
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("保存") { save() }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(amount > 0 ? Theme.primary : Theme.textTertiary)
                        .disabled(amount <= 0)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.toolbarHeight)

            ScrollView {
                VStack(spacing: 10) {
                    FormCard {
                        HStack(spacing: 6) {
                            ForEach(DebtDirection.allCases) { item in
                                Button {
                                    direction = item
                                } label: {
                                    Text(item == .receivable ? "别人欠我" : "我欠别人")
                                        .font(.system(size: 13, weight: direction == item ? .medium : .regular))
                                        .foregroundStyle(direction == item ? Theme.onSelected : Theme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(direction == item ? Theme.selectedFill : Theme.chip)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)

                        CardDivider()

                        FieldRow(title: "对方", text: $person, placeholder: "姓名 / 昵称")

                        CardDivider()

                        HStack(spacing: 8) {
                            Text("金额")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            TextField("0.00", text: $amountText)
                                .font(.system(size: 18, weight: .semibold))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .frame(maxWidth: 160)
                            Text("元")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 56)

                        CardDivider()

                        FieldRow(title: "备注", text: $note, placeholder: "借钱原因、还款方式…")
                    }

                    FormCard {
                        HStack {
                            Text("借出 / 借入日期")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            DatePicker("", selection: $date, displayedComponents: .date)
                                .labelsHidden()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 50)

                        CardDivider()

                        SwitchRow(title: "约定还款日", subtitle: "到期没还会标红提醒", isOn: $hasDue)

                        if hasDue {
                            CardDivider()
                            HStack {
                                Text("还款日")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                DatePicker("", selection: $dueDate, displayedComponents: .date)
                                    .labelsHidden()
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 50)
                        }
                    }

                    if let debt {
                        GhostButton(title: "删除这笔", symbol: "trash", tint: Theme.expense) {
                            context.delete(debt)
                            try? context.save()
                            dismiss()
                        }
                        .padding(.top, 4)
                    }

                    Color.clear.frame(height: 24)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 6)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .toast($toast)
        .onAppear {
            guard !didLoad, let debt else { didLoad = true; return }
            didLoad = true
            direction = debt.direction
            person = debt.person
            amountText = String(format: "%.2f", debt.amount)
            date = debt.date
            hasDue = debt.dueDate != nil
            dueDate = debt.dueDate ?? Date()
            note = debt.note
        }
    }

    private func save() {
        guard amount > 0 else {
            toast = "金额需要大于 0"
            return
        }
        guard !person.trimmingCharacters(in: .whitespaces).isEmpty else {
            toast = "填一下对方是谁"
            return
        }

        if let debt {
            debt.directionRaw = direction.rawValue
            debt.person = person
            debt.amount = amount
            debt.date = date
            debt.dueDate = hasDue ? dueDate : nil
            debt.note = note
            if debt.settledAmount > amount { debt.settledAmount = amount }
        } else {
            let fresh = Debt(
                direction: direction,
                person: person,
                amount: amount,
                date: date,
                dueDate: hasDue ? dueDate : nil,
                note: note
            )
            context.insert(fresh)
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - 还款

private struct DebtSettleSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let debt: Debt

    @State private var text = ""
    @State private var toast: String?

    private var value: Double { Double(text) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(debt.direction == .receivable ? "对方还款" : "还款给对方")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("保存") { save() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(value > 0 ? Theme.primary : Theme.textTertiary)
                    .disabled(value <= 0)
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.toolbarHeight)

            ScrollView {
                VStack(spacing: 10) {
                    FormCard {
                        HStack {
                            Text(debt.person)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("还欠")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.textTertiary)
                                AmountLabel(value: debt.remaining, size: 16, weight: .semibold)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 56)

                        CardDivider()

                        HStack(spacing: 8) {
                            Text("本次")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            TextField("0.00", text: $text)
                                .font(.system(size: 18, weight: .semibold))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad)
                                .monospacedDigit()
                                .frame(maxWidth: 160)
                            Text("元")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 56)
                    }

                    HStack(spacing: 8) {
                        GhostButton(title: "全部结清", symbol: "checkmark.circle") {
                            text = String(format: "%.2f", debt.remaining)
                        }
                    }

                    Footnote(text: "支持分几次还；还够金额后这笔会自动标成已结清。到账的钱记得在记账页记一笔收入。")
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
        .toast($toast)
    }

    private func save() {
        guard value > 0 else {
            toast = "金额需要大于 0"
            return
        }
        debt.settledAmount = min(debt.settledAmount + value, debt.amount)
        if debt.settledAmount >= debt.amount - 0.005 {
            debt.settledAmount = debt.amount
            debt.isSettled = true
        }
        try? context.save()
        dismiss()
    }
}
