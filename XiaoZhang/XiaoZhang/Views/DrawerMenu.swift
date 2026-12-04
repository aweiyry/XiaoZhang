import SwiftUI
import SwiftData

/// 左侧抽屉（原始 APK 的 main_left_drawer_menu）
/// 头部 logo + 使用天数，四组入口：功能 / 设置 / 数据 / 产品
struct DrawerMenu: View {
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]
    @Query private var rules: [RecurringRule]

    var onAutoRecord: () -> Void = {}
    var onRecurring: () -> Void = {}
    var onReimburse: () -> Void = {}
    var onDebt: () -> Void = {}
    var onSettings: () -> Void = {}
    var onBackup: () -> Void = {}
    var onDataHub: () -> Void = {}
    var onRecycle: () -> Void = {}
    var onHelp: () -> Void = {}
    var onActivation: () -> Void = {}

    private var usedDays: Int {
        let key = "xiaozhang.firstLaunch"
        let defaults = UserDefaults.standard
        if defaults.object(forKey: key) == nil {
            defaults.set(Date(), forKey: key)
        }
        let start = defaults.object(forKey: key) as? Date ?? Date()
        let days = Calendar.current.dateComponents([.day], from: start, to: Date()).day ?? 0
        return max(days + 1, 1)
    }

    /// 待报销笔数，挂在「报销管理」右边
    private var pendingReimburse: Int {
        txns.filter { $0.reimburseState == .pending }.count
    }

    private var activeRules: Int {
        rules.filter { !$0.isPaused }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            VStack(spacing: 0) {
                item("自动记账", "wand.and.stars", tint: Theme.primary, action: onAutoRecord)
                item("周期记账", "arrow.triangle.2.circlepath", tint: Theme.primary,
                     badge: activeRules > 0 ? "\(activeRules)" : nil, action: onRecurring)
                item("报销管理", "doc.text.fill", tint: Theme.primary,
                     badge: pendingReimburse > 0 ? "\(pendingReimburse)" : nil, action: onReimburse)
                item("应收应付", "arrow.left.arrow.right", tint: Theme.primary, action: onDebt)
                item("设置", "gearshape.fill", tint: Theme.primary, action: onSettings)
            }
            .padding(.top, 8)

            groupTitle("数据")
            VStack(spacing: 0) {
                item("备份与恢复", "icloud.and.arrow.up", action: onBackup)
                item("导入导出", "square.and.arrow.up.on.square", action: onDataHub)
                item("回收站", "trash", action: onRecycle)
            }

            groupTitle("产品")
            VStack(spacing: 0) {
                item("帮助与反馈", "questionmark.bubble", action: onHelp)
                item("已激活", "crown.fill", badge: "永久", badgeTint: Theme.income, action: onActivation)
            }

            Spacer(minLength: 12)

            Text("小账 \(appVersion) · 本地优先，数据只在设备上")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.card)
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: 0,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 24,
            topTrailingRadius: 24,
            style: .continuous
        ))
        .shadow(color: .black.opacity(0.12), radius: 18, x: 6, y: 0)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.5"
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.and.outline")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Theme.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                Text("小账")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()
            }

            Text("使用 \(usedDays) 天")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 10)
        }
        .padding(.horizontal, 24)
        .padding(.top, 64)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg)
    }

    private func groupTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 24)
            .frame(height: 40, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func item(
        _ title: String,
        _ symbol: String,
        tint: Color = Theme.textSecondary,
        badge: String? = nil,
        badgeTint: Color = Theme.primary,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()

                if let badge {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(badgeTint)
                        .padding(.horizontal, 6)
                        .frame(height: 17)
                        .background(Capsule().fill(badgeTint.opacity(0.12)))
                }
            }
            .padding(.horizontal, 24)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .pressable()
    }
}
