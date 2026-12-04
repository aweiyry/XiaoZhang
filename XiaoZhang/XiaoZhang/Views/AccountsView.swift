import SwiftUI
import SwiftData

/// 账户页：净资产封面 + 按类型分组（信用账户 / 现金 / 储蓄卡 / 网络账户）
struct AccountsView: View {
    @Environment(\.modelContext) private var context
    @Query private var accounts: [Account]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]

    @State private var hideAmount = false
    @State private var collapsed: Set<String> = []
    @State private var hint: String?

    @State private var showAdd = false
    @State private var detailAccount: Account?

    var onOpenSettings: () -> Void = {}

    private let kindOrder: [AccountKind] = [.credit, .cash, .debit, .virtual, .invest, .prepaid, .points, .loan]

    // MARK: - 数据

    private struct AccountGroup: Identifiable {
        let id: String
        let kind: AccountKind
        let items: [Account]
    }

    /// 所有账户余额一次遍历算完（以前每个账户、每次访问都要把全库流水扫一遍）
    private var balanceMap: [UUID: Double] {
        var map: [UUID: Double] = [:]
        for account in accounts { map[account.id] = account.initialBalance }
        for txn in txns where txn.countsInBalance {
            switch txn.kind {
            case .income, .refund:
                map[txn.accountID, default: 0] += txn.amount
            case .expense:
                map[txn.accountID, default: 0] -= txn.amount
            case .transfer:
                map[txn.accountID, default: 0] -= txn.amount
                if let target = txn.targetAccountID { map[target, default: 0] += txn.amount }
            }
        }
        return map
    }

    private func groups(_ balances: [UUID: Double]) -> [AccountGroup] {
        kindOrder.compactMap { kind in
            let items = accounts
                .filter { !$0.isArchived && $0.kind == kind }
                .filter { !($0.hideWhenZero && (balances[$0.id] ?? $0.initialBalance) == 0) }
                .sorted { $0.sortIndex < $1.sortIndex }
            return items.isEmpty ? nil : AccountGroup(id: kind.rawValue, kind: kind, items: items)
        }
    }

    private func totalAssets(_ balances: [UUID: Double]) -> Double {
        countedAccounts.reduce(0) { $0 + (balances[$1.id] ?? $1.initialBalance) } + totalDebt(balances)
    }

    private func totalDebt(_ balances: [UUID: Double]) -> Double {
        countedAccounts
            .filter { $0.kind == .credit }
            .reduce(0) { $0 + max(-(balances[$1.id] ?? $1.initialBalance), 0) }
    }

    /// 关掉「计入净资产」的账户不算进封面数字；
    /// 外币账户也不算——没有汇率就没法换算，硬加只是把面额拼在一起。
    private var countedAccounts: [Account] {
        accounts.filter { !$0.isArchived && $0.includeInAssets && $0.currency == Self.mainCurrency }
    }

    /// 计入净资产、但是外币的账户：单独提示「未计入」
    private var foreignAccounts: [Account] {
        accounts.filter { !$0.isArchived && $0.includeInAssets && $0.currency != Self.mainCurrency }
    }

    /// 净资产的主币种
    static let mainCurrency = "人民币"

    /// 封面下方那行说明
    private var foreignNote: String {
        let names = foreignAccounts.prefix(3)
            .map { "\($0.name)（\($0.currency)）" }
            .joined(separator: "、")
        let more = foreignAccounts.count > 3 ? " 等 \(foreignAccounts.count) 个" : ""
        return "净资产只算人民币账户，\(names)\(more)未计入"
    }

    private var activeAccounts: [Account] {
        accounts.filter { !$0.isArchived }
    }

    // MARK: - 视图

    var body: some View {
        let balances = balanceMap

        return VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 10) {
                    coverCard(balances)

                    if !foreignAccounts.isEmpty {
                        Text(foreignNote)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Theme.cardMarginList)
                            .padding(.top, -4)
                    }

                    ForEach(groups(balances)) { group in
                        accountGroup(group, balances)
                            .padding(.horizontal, Theme.cardMarginList)
                    }
                }
                .padding(.top, 2)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .sheet(isPresented: $showAdd) {
            AddAccountView()
        }
        .fullScreenCover(item: $detailAccount) { account in
            AccountDetailView(account: account)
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
        HStack(spacing: 12) {
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)

            HStack(spacing: 3) {
                Text("账户")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            Button {
                showAdd = true
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)

            Button {
                hint = "账户变动流水"
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)

            Button {
                hint = "账户排序与归档"
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.bg)
    }

    // MARK: - 封面

    private func coverCard(_ balances: [UUID: Double]) -> some View {
        let assets = totalAssets(balances)
        let debt = totalDebt(balances)

        return HeroCard(
            caption: "净资产",
            main: assets - debt,
            leftLabel: "总资产",
            leftValue: assets,
            rightLabel: "总负债",
            rightValue: debt,
            masked: hideAmount,
            accessory: AnyView(eyeButton)
        ) {
            CoverBackdrop()
        }
    }

    private var eyeButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { hideAmount.toggle() }
        } label: {
            Image(systemName: hideAmount ? "eye.slash" : "eye")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.black.opacity(0.16)))
                .contentShape(Circle())
        }
        .pressable()
    }

    // MARK: - 分组

    private func accountGroup(_ group: AccountGroup, _ balances: [UUID: Double]) -> some View {
        let kind = group.kind
        let items = group.items
        let isCollapsed = collapsed.contains(kind.rawValue)
        let sum = items.reduce(0) { $0 + (balances[$1.id] ?? $1.initialBalance) }

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    if isCollapsed {
                        collapsed.remove(kind.rawValue)
                    } else {
                        collapsed.insert(kind.rawValue)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(kind.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)

                    Spacer()

                    AmountLabel(value: sum, size: 12, tone: .neutral, masked: hideAmount)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                ForEach(items.indices, id: \.self) { index in
                    if index > 0 {
                        Rectangle()
                            .fill(Theme.divider)
                            .frame(height: 0.5)
                            .padding(.leading, 56)
                    }
                    accountRow(items[index], balances)
                }
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private func accountRow(_ account: Account, _ balances: [UUID: Double]) -> some View {
        let value = balances[account.id] ?? account.initialBalance
        let sub = subtitle(for: account, value: value)

        return Button {
            detailAccount = account
        } label: {
            HStack(spacing: 12) {
                RoundIcon(symbol: account.iconName, colorHex: account.colorHex, size: 30)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(account.name)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        // 外币账户标出来，免得跟人民币余额混着看
                        if account.currency != Self.mainCurrency {
                            Text(account.currency)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Theme.chip)
                                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        }
                    }

                    if let sub {
                        Text(sub)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                AmountLabel(value: value, size: 14.5, tone: .neutral, masked: hideAmount)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subtitle(for account: Account, value: Double) -> String? {
        guard account.kind == .credit else { return nil }
        return value < 0 ? "本期待还 \((-value).money)" : "本期已还清"
    }

}
#Preview {
    AccountsView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
