import SwiftUI
import SwiftData

/// 周期记账：房租、宽带、会员这类每月固定的一笔，配一条规则让它自己记。
struct RecurringView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \RecurringRule.createdAt, order: .reverse) private var rules: [RecurringRule]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var editTarget: EditTarget?
    @State private var toast: String?

    private struct EditTarget: Identifiable {
        let id = UUID()
        let rule: RecurringRule?
    }

    private var activeRules: [RecurringRule] { rules.filter { !$0.isPaused } }

    /// 已经到期但还没补记的笔数（进页面时提示一下）
    private var dueCount: Int {
        activeRules.reduce(0) { $0 + RecurringRunner.dueDates(rule: $1).count }
    }

    private var monthlyExpense: Double {
        activeRules
            .filter { $0.kind == .expense }
            .reduce(0) { sum, rule in
                switch rule.freq {
                case .daily: return sum + rule.amount * 30
                case .weekly: return sum + rule.amount * 4.3
                case .monthly: return sum + rule.amount
                }
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "周期记账", actionSymbol: "plus", onAction: { editTarget = EditTarget(rule: nil) })

            ScrollView {
                VStack(spacing: 10) {
                    summaryCard

                    if dueCount > 0 {
                        Button {
                            catchUp()
                        } label: {
                            TipBanner(
                                text: "有 \(dueCount) 笔到期了，点这里补记",
                                symbol: "clock.arrow.circlepath",
                                background: Theme.primarySoft,
                                ink: Theme.primaryDeep
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, Theme.cardMargin)
                    }

                    if rules.isEmpty {
                        emptyCard
                    } else {
                        FormCard {
                            ForEach(Array(rules.enumerated()), id: \.element.id) { index, rule in
                                if index > 0 { CardDivider(leading: 52) }
                                row(rule)
                            }
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    }

                    Footnote(text: "到期的规则会在打开 App 或从后台切回来时自动补记，只补到今天，不会预先生成未来的账。\n转账类规则可以选「全部余额」，适合支付宝每天凌晨自动归集到银行卡这种金额不固定的事——每次按转出账户当时的余额记，转完即归零。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)

            FillButton(title: "立即补记到期规则", symbol: "arrow.clockwise", enabled: dueCount > 0) {
                catchUp()
            }
            .padding(.horizontal, Theme.cardMargin)
            .padding(.bottom, 10)
        }
        .background(Theme.bg)
        .sheet(item: $editTarget) { target in
            RecurringEditor(rule: target.rule)
        }
        .toast($toast)
    }

    // MARK: - 汇总

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("每月固定支出")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    AmountLabel(value: monthlyExpense, size: 22, weight: .semibold, tone: .expense)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(activeRules.count) 条启用")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.primary)
                    Text("\(rules.count - activeRules.count) 条暂停")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rowCard()
        .padding(.horizontal, Theme.cardMargin)
    }

    private var emptyCard: some View {
        FormCard {
            EmptyState(
                symbol: "arrow.triangle.2.circlepath",
                text: "还没有周期记账\n房租、话费、会员这类固定开销\n配一条规则就自动记",
                actionTitle: "新增规则"
            ) {
                editTarget = EditTarget(rule: nil)
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 行

    private func row(_ rule: RecurringRule) -> some View {
        let category = categories.first { $0.id == rule.categoryID }
        let account = accounts.first { $0.id == rule.accountID }

        return Button {
            editTarget = EditTarget(rule: rule)
        } label: {
            HStack(spacing: 10) {
                CategoryIcon(
                    symbol: category?.iconName ?? (rule.kind == .transfer ? "arrow.left.arrow.right" : "arrow.triangle.2.circlepath"),
                    pair: category?.pair ?? TypePair.at(9),
                    size: 26
                )
                .opacity(rule.isPaused ? 0.45 : 1)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(title(rule, category: category))
                            .font(.system(size: 14))
                            .foregroundStyle(rule.isPaused ? Theme.textTertiary : Theme.textPrimary)
                            .lineLimit(1)

                        if rule.isPaused {
                            Text("已暂停")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Theme.chip))
                        }
                    }

                    Text(subtitle(rule, account: account))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if rule.isFullBalance {
                    Text("全额转出")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.primary)
                } else {
                    AmountLabel(
                        value: rule.amount,
                        size: 14,
                        weight: .medium,
                        tone: rule.kind == .expense ? .expense : (rule.kind == .income ? .income : .neutral)
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                rule.isPaused.toggle()
                try? context.save()
                toast = rule.isPaused ? "已暂停" : "已恢复"
            } label: {
                Label(rule.isPaused ? "恢复" : "暂停", systemImage: rule.isPaused ? "play.circle" : "pause.circle")
            }

            Button {
                if let value = RecurringRunner.record(rule: rule, context: context) {
                    toast = "已记一笔 \(value.money)"
                } else {
                    toast = "余额是 0，这笔没记"
                }
            } label: {
                Label("立即记一笔", systemImage: "square.and.pencil")
            }

            Button(role: .destructive) {
                context.delete(rule)
                try? context.save()
                toast = "规则已删除"
            } label: {
                Label("删除规则", systemImage: "trash")
            }
        }
    }

    private func title(_ rule: RecurringRule, category: Category?) -> String {
        if !rule.note.isEmpty { return rule.note }
        if rule.kind == .transfer { return "周期转账" }
        return category?.name ?? "未分类"
    }

    private func subtitle(_ rule: RecurringRule, account: Account?) -> String {
        var parts: [String] = [rule.scheduleText]
        if rule.kind == .transfer, let target = accounts.first(where: { $0.id == rule.targetAccountID }) {
            // 转账把两个账户写成一条线，比分开列省地方
            parts.append("\(account?.name ?? "?") → \(target.name)")
        } else if let account {
            parts.append(account.name)
        }
        if let next = rule.nextDate, !rule.isPaused {
            parts.append("下次 " + DateText.shortDayFormatter.string(from: next))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 动作

    private func catchUp() {
        let made = RecurringRunner.run(context: context)
        toast = made > 0 ? "补记了 \(made) 笔" : "没有到期的规则"
    }
}

// MARK: - 编辑页

private struct RecurringEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    let rule: RecurringRule?

    @State private var kind: TxnKind = .expense
    @State private var amountText = ""
    @State private var amountMode: RecurAmountMode = .fixed
    @State private var categoryID: UUID?
    @State private var accountID: UUID?
    @State private var targetAccountID: UUID?
    @State private var note = ""
    @State private var freq: RecurFreq = .monthly
    @State private var weekday = 2
    @State private var dayOfMonth = 1
    @State private var startDate = Date()
    @State private var isPaused = false

    @State private var showCategoryPicker = false
    @State private var toast: String?
    @State private var didLoad = false

    private let weekNames = ["日", "一", "二", "三", "四", "五", "六"]

    private var amount: Double { Double(amountText) ?? 0 }

    /// 只有转账才谈得上「全额转出」
    private var fullBalance: Bool { kind == .transfer && amountMode == .fullBalance }

    private var canSave: Bool { fullBalance ? true : amount > 0 }

    private var pickedCategory: Category? {
        categories.first { $0.id == categoryID }
    }

    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(rule == nil ? "新增周期记账" : "编辑规则")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                HStack {
                    Button("取消") { dismiss() }
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("保存") { save() }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(canSave ? Theme.primary : Theme.textTertiary)
                        .disabled(!canSave)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: Theme.toolbarHeight)

            ScrollView {
                VStack(spacing: 10) {
                    amountCard
                    baseCard
                    scheduleCard

                    if rule != nil {
                        GhostButton(title: "删除这条规则", symbol: "trash", tint: Theme.expense) {
                            if let rule {
                                context.delete(rule)
                                try? context.save()
                            }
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
        .sheet(isPresented: $showCategoryPicker) {
            CategoryPickerView(kind: kind, selectedID: categoryID) { picked in
                categoryID = picked.id
            }
        }
        .toast($toast)
        .onAppear(perform: load)
        .onChange(of: kind) { _, newValue in
            // 换类型后旧分类不再成立，清掉让人重选
            if let id = categoryID, categories.first(where: { $0.id == id })?.kind != newValue {
                categoryID = nil
            }
            // 「全部余额」只属于转账，换成收支就退回固定金额
            if newValue != .transfer { amountMode = .fixed }
        }
    }

    // MARK: - 卡片

    private var amountCard: some View {
        FormCard {
            HStack(spacing: 8) {
                ForEach([TxnKind.expense, .income, .transfer], id: \.rawValue) { item in
                    Button {
                        kind = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: kind == item ? .medium : .regular))
                            .foregroundStyle(kind == item ? Theme.onSelected : Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(kind == item ? Theme.selectedFill : Theme.chip)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)

            CardDivider()

            // 转账可以选「固定金额 / 全部余额」——余额每天转走的那种就得用后者
            if kind == .transfer {
                HStack(spacing: 8) {
                    ForEach(RecurAmountMode.allCases) { item in
                        Button {
                            amountMode = item
                        } label: {
                            Text(item.title)
                                .font(.system(size: 13, weight: amountMode == item ? .medium : .regular))
                                .foregroundStyle(amountMode == item ? Theme.onSelected : Theme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(amountMode == item ? Theme.selectedFill : Theme.chip)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)

                CardDivider()
            }

            HStack(spacing: 8) {
                Text("金额")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if fullBalance {
                    Text("跟随账户余额")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.primary)
                } else {
                    TextField("0.00", text: $amountText)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                        .frame(maxWidth: 160)
                    Text("元")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 56)

            if fullBalance {
                CardDivider()
                Text("到日子就记一笔转账，金额取转出账户当天 0 点的余额，转完这个账户归零。余额本来就是 0 的日子不记。\n开启前先把转出账户的余额校准一次，否则第一笔会把过去的差额一起转走。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var baseCard: some View {
        FormCard {
            NavRow(
                title: "分类",
                value: pickedCategory?.name ?? "未选择",
                valueTint: pickedCategory == nil ? Theme.textTertiary : Theme.textPrimary,
                action: { showCategoryPicker = true }
            )

            CardDivider()

            Menu {
                ForEach(activeAccounts, id: \.id) { account in
                    Button(account.name) { accountID = account.id }
                }
            } label: {
                rowLabel(
                    "账户",
                    value: activeAccounts.first { $0.id == accountID }?.name ?? "请选择",
                    tint: accountID == nil ? Theme.textTertiary : Theme.textPrimary
                )
            }

            if kind == .transfer {
                CardDivider()
                Menu {
                    ForEach(activeAccounts, id: \.id) { account in
                        Button(account.name) { targetAccountID = account.id }
                    }
                } label: {
                    rowLabel(
                        "转入账户",
                        value: activeAccounts.first { $0.id == targetAccountID }?.name ?? "请选择",
                        tint: targetAccountID == nil ? Theme.textTertiary : Theme.textPrimary
                    )
                }
            }

            CardDivider()

            FieldRow(title: "备注", text: $note, placeholder: "房租、宽带…")
        }
    }

    private var scheduleCard: some View {
        FormCard {
            HStack(spacing: 8) {
                ForEach(RecurFreq.allCases) { item in
                    Button {
                        freq = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: freq == item ? .medium : .regular))
                            .foregroundStyle(freq == item ? Theme.onSelected : Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(freq == item ? Theme.selectedFill : Theme.chip)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)

            if freq == .weekly {
                CardDivider()
                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { index in
                        let value = index + 1
                        Button {
                            weekday = value
                        } label: {
                            Text(weekNames[index])
                                .font(.system(size: 12.5, weight: weekday == value ? .semibold : .regular))
                                .foregroundStyle(weekday == value ? Theme.onSelected : Theme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(weekday == value ? Theme.selectedFill : Theme.chip)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            if freq == .monthly {
                CardDivider()
                HStack(spacing: 10) {
                    Text("每月几号")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("", selection: $dayOfMonth) {
                        ForEach(1...28, id: \.self) { day in
                            Text("\(day) 日").tag(day)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.primary)
                }
                .padding(.horizontal, 12)
                .frame(height: 48)
            }

            CardDivider()

            HStack(spacing: 10) {
                Text("从哪天开始")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                DatePicker("", selection: $startDate, displayedComponents: .date)
                    .labelsHidden()
            }
            .padding(.horizontal, 12)
            .frame(height: 48)

            if rule != nil {
                CardDivider()
                SwitchRow(title: "暂停这条规则", subtitle: "暂停后不再自动补记，已记的流水不受影响", isOn: $isPaused)
            }
        }
    }

    private func rowLabel(_ title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(tint)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.hairline)
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .contentShape(Rectangle())
    }

    // MARK: - 存取

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        guard let rule else {
            if accountID == nil { accountID = activeAccounts.first?.id }
            return
        }
        kind = rule.kind
        amountMode = rule.amountMode
        amountText = rule.isFullBalance ? "" : String(format: "%.2f", rule.amount)
        categoryID = rule.categoryID
        accountID = rule.accountID
        targetAccountID = rule.targetAccountID
        note = rule.note
        freq = rule.freq
        weekday = rule.weekday
        dayOfMonth = rule.dayOfMonth
        startDate = rule.startDate
        isPaused = rule.isPaused
    }

    private func save() {
        guard fullBalance || amount > 0 else {
            toast = "金额需要大于 0"
            return
        }
        guard let accountID else {
            toast = "先选一个账户"
            return
        }
        if kind == .transfer, targetAccountID == nil {
            toast = "转账要选转入账户"
            return
        }
        if kind == .transfer, targetAccountID == accountID {
            toast = "转出和转入不能是同一个账户"
            return
        }

        // 全额模式下金额是现算的，这里只留个 0 占位
        let finalAmount = fullBalance ? 0 : amount
        let finalMode: RecurAmountMode = kind == .transfer ? amountMode : .fixed

        if let rule {
            rule.amount = finalAmount
            rule.amountModeRaw = finalMode.rawValue
            rule.kindRaw = kind.rawValue
            rule.categoryID = categoryID
            rule.accountID = accountID
            rule.targetAccountID = targetAccountID
            rule.note = note
            rule.freqRaw = freq.rawValue
            rule.weekday = weekday
            rule.dayOfMonth = dayOfMonth
            rule.startDate = startDate
            rule.isPaused = isPaused
        } else {
            let fresh = RecurringRule(
                amount: finalAmount,
                kind: kind,
                categoryID: categoryID,
                accountID: accountID,
                targetAccountID: targetAccountID,
                note: note,
                freq: freq,
                weekday: weekday,
                dayOfMonth: dayOfMonth,
                startDate: startDate,
                amountMode: finalMode
            )
            context.insert(fresh)
        }
        try? context.save()
        dismiss()
    }
}
