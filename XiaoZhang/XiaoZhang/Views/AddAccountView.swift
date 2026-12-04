import SwiftUI
import SwiftData

/// 新建账户：先选类型（小星的「添加账户」列表），再填表单。
struct AddAccountView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedKind: AccountKind?

    var body: some View {
        Group {
            if let kind = selectedKind {
                AccountFormView(kind: kind, onBack: { selectedKind = nil }, onDone: { dismiss() })
            } else {
                typeList
            }
        }
        .background(Theme.bg)
    }

    // MARK: - 类型列表

    private var typeList: some View {
        VStack(spacing: 0) {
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

                Text("添加账户")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()

                Button {
                    selectedKind = .cash
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(AccountKind.allCases) { kind in
                        Button {
                            selectedKind = kind
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color(hex: kind.defaultColor))
                                    Image(systemName: kind.defaultSymbol)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.white)
                                }
                                .frame(width: 26, height: 26)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(kind.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.textTertiary)
                                }

                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                            .padding(.leading, 52)
                    }
                }
                .background(Theme.card)
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - 表单（新建 / 编辑共用）

struct AccountFormView: View {
    var editingAccount: Account?
    var onBack: () -> Void
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @Query private var accounts: [Account]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]

    @State private var kindState: AccountKind
    @State private var name: String
    @State private var balanceText: String
    @State private var iconName: String
    @State private var currency: String
    @State private var includeInAssets: Bool
    @State private var hideWhenZero: Bool
    @State private var hideWhenZeroAuto: Bool = false
    @State private var note: String
    @State private var cardNumber: String
    @State private var extraInfo: String

    @State private var showBalanceEditor = false
    @State private var balanceInput = ""
    @State private var showDeleteConfirm = false

    private let symbols = [
        "creditcard.fill", "building.columns.fill", "banknote.fill",
        "message.fill", "a.circle.fill", "wallet.pass.fill",
        "giftcard.fill", "chart.line.uptrend.xyaxis", "leaf.fill"
    ]

    private var kind: AccountKind { kindState }
    private var isEditing: Bool { editingAccount != nil }

    // MARK: 初始化

    init(kind: AccountKind, onBack: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.editingAccount = nil
        self.onBack = onBack
        self.onDone = onDone
        _kindState = State(initialValue: kind)
        _name = State(initialValue: "")
        _balanceText = State(initialValue: "")
        _iconName = State(initialValue: kind.defaultSymbol)
        _currency = State(initialValue: "人民币")
        _includeInAssets = State(initialValue: true)
        _hideWhenZero = State(initialValue: false)
        _note = State(initialValue: "")
        _cardNumber = State(initialValue: "")
        _extraInfo = State(initialValue: "")
    }

    init(account: Account, onBack: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.editingAccount = account
        self.onBack = onBack
        self.onDone = onDone
        _kindState = State(initialValue: account.kind)
        _name = State(initialValue: account.name)
        _balanceText = State(initialValue: "")
        _iconName = State(initialValue: account.iconName)
        _currency = State(initialValue: account.currency)
        _includeInAssets = State(initialValue: account.includeInAssets)
        _hideWhenZero = State(initialValue: account.hideWhenZero)
        _note = State(initialValue: account.note)
        _cardNumber = State(initialValue: account.cardNumber)
        _extraInfo = State(initialValue: account.extraInfo)
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(isEditing ? "编辑账户" : "添加\(kind.title)")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.top, 2)

                    basicSection
                    accountSettings
                    extraSection
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)

            saveBar
        }
        .background(Theme.bg)
        .alert("修改账户余额", isPresented: $showBalanceEditor) {
            TextField("例如 -835.26", text: $balanceInput)
                .keyboardType(.numbersAndPunctuation)
            Button("取消", role: .cancel) {}
            Button("确定") { applyBalanceInput() }
        } message: {
            Text("会把差额记为这个账户的余额调整，历史流水不变。")
        }
        .alert("删除账户", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { deleteAccount() }
        } message: {
            Text("账户下的流水也会一起删掉，这个操作不能撤销。")
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: save) {
                Image(systemName: "checkmark")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 基本信息

    private var basicSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("基本信息")

            floatingField("账户名称", text: $name, placeholder: "\(kind.title)")

            VStack(spacing: 0) {
                if isEditing {
                    settingRow("账户类型") {
                        Menu {
                            ForEach(AccountKind.allCases) { item in
                                Button {
                                    kindState = item
                                } label: {
                                    Label(item.title, systemImage: item.defaultSymbol)
                                }
                            }
                        } label: {
                            rowTrailing(kind.title)
                        }
                        .buttonStyle(.plain)
                    }

                    divider
                }

                settingRow("账户图标") {
                    Menu {
                        ForEach(symbols, id: \.self) { symbol in
                            Button {
                                iconName = symbol
                            } label: {
                                Label(symbol, systemImage: symbol)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .stroke(Color(hex: kind.defaultColor), lineWidth: 1.2)
                                    .frame(width: 22, height: 22)
                                Image(systemName: iconName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(hex: kind.defaultColor))
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }

                divider

                settingRow("账户币种") {
                    Menu {
                        ForEach(["人民币", "美元", "港币", "日元"], id: \.self) { item in
                            Button(item) { currency = item }
                        }
                    } label: {
                        rowTrailing(currency)
                    }
                    .buttonStyle(.plain)
                }

                divider

                if isEditing {
                    settingRow("账户余额") {
                        Button {
                            balanceInput = String(format: "%.2f", currentBalance)
                            showBalanceEditor = true
                        } label: {
                            rowTrailing(currentBalance.money)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    settingRow("账户余额") {
                        TextField("0.00", text: $balanceText)
                            .font(.system(size: 12.5))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numbersAndPunctuation)
                            .frame(width: 130)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    // MARK: - 账户设置

    private var accountSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("账户设置")

            VStack(spacing: 0) {
                settingRow("适用账本", sub: "设置此账户可在哪些账本中使用") {
                    rowTrailing("全部")
                }

                divider

                settingRow("计入净资产") {
                    Toggle("", isOn: $includeInAssets)
                        .labelsHidden()
                        .tint(Theme.primary)
                }

                divider

                settingRow("隐藏账户") {
                    Toggle("", isOn: $hideWhenZero)
                        .labelsHidden()
                        .tint(Theme.primary)
                }

                divider

                Button {
                    hideWhenZeroAuto.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hideWhenZeroAuto ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15))
                            .foregroundStyle(hideWhenZeroAuto ? Theme.primary : Theme.textTertiary)
                        Text("余额为0时自动隐藏，非0时自动显示")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    // MARK: - 扩展信息

    private var extraSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("扩展信息（选填）")

            plainField("备注", text: $note)
            plainField("卡号", text: $cardNumber)
            plainField("其他信息", text: $extraInfo)
        }
    }

    // MARK: - 底部按钮

    private var saveBar: some View {
        HStack(spacing: 10) {
            if isEditing {
                Button {
                    showDeleteConfirm = true
                } label: {
                    Text("删除")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 23, style: .continuous)
                                .fill(Theme.card)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 23, style: .continuous)
                                .stroke(Theme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }

            Button(action: save) {
                Text("保存")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 23, style: .continuous)
                            .fill(Theme.primary)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Theme.bg)
    }

    // MARK: - 组件

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(hex: "#6C87A8"))
            .padding(.leading, 2)
    }

    private func rowTrailing(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.system(size: 12.5))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func floatingField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(Theme.textSecondary)
            TextField(placeholder, text: text)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
        .padding(6)
    }

    private func plainField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
    }

    private func settingRow<Trailing: View>(
        _ title: String,
        sub: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                if let sub {
                    Text(sub)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            Spacer(minLength: 8)

            trailing()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    // MARK: - 余额

    private var currentBalance: Double {
        guard let account = editingAccount else { return Double(balanceText) ?? 0 }
        var value = account.initialBalance
        for txn in txns where txn.countsInBalance {
            switch txn.kind {
            case .income, .refund:
                if txn.accountID == account.id { value += txn.amount }
            case .expense:
                if txn.accountID == account.id { value -= txn.amount }
            case .transfer:
                if txn.accountID == account.id { value -= txn.amount }
                if txn.targetAccountID == account.id { value += txn.amount }
            }
        }
        return value
    }

    private func applyBalanceInput() {
        guard let account = editingAccount else { return }
        let target = Double(balanceInput.replacingOccurrences(of: ",", with: "")) ?? currentBalance
        account.initialBalance += target - currentBalance
        try? context.save()
    }

    // MARK: - 保存 / 删除

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)

        if let account = editingAccount {
            account.name = trimmed.isEmpty ? kind.title : trimmed
            account.kindRaw = kindState.rawValue
            account.iconName = iconName
            account.colorHex = kindState.defaultColor
            account.currency = currency
            account.includeInAssets = includeInAssets
            account.hideWhenZero = hideWhenZero || hideWhenZeroAuto
            account.note = note
            account.cardNumber = cardNumber
            account.extraInfo = extraInfo
            try? context.save()
            onDone()
            return
        }

        let account = Account(
            name: trimmed.isEmpty ? kind.title : trimmed,
            kind: kind,
            initialBalance: Double(balanceText) ?? 0,
            iconName: iconName,
            colorHex: kind.defaultColor,
            sortIndex: (accounts.map(\.sortIndex).max() ?? 0) + 1
        )
        account.includeInAssets = includeInAssets
        account.hideWhenZero = hideWhenZero || hideWhenZeroAuto
        account.currency = currency
        account.note = note
        account.cardNumber = cardNumber
        account.extraInfo = extraInfo

        context.insert(account)
        try? context.save()
        onDone()
    }

    private func deleteAccount() {
        guard let account = editingAccount else { return }
        for txn in txns where txn.accountID == account.id || txn.targetAccountID == account.id {
            context.delete(txn)
        }
        context.delete(account)
        try? context.save()
        onDone()
    }
}
