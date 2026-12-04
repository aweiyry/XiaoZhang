import SwiftUI
import SwiftData

/// 设置首页（原始 APK 的 setting_home_activity）：8 张分组卡，组内行高 52，右侧显示当前值
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]
    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var showClearConfirm = false
    @State private var showRecycle = false
    @State private var showExport = false
    @State private var showImport = false
    @State private var showCategoryManage = false
    @State private var showBackup = false
    @State private var showRecurring = false
    @State private var showAutoRecord = false
    @State private var hint: String?

    /// 「账户管理」不是弹窗，而是关掉设置、切到账户页签
    var onOpenAccounts: () -> Void = {}

    /// 识别完是否把相册里那张截图删掉（默认开）
    @AppStorage(ScreenshotCleaner.enabledKey) private var deleteShot = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    card("账本") {
                        row("当前账本", "日常账本") { hint = "账本管理" }
                        divider
                        row("默认账本", "日常账本") { hint = "默认账本" }
                    }

                    card("显示与外观") {
                        row("深色模式", "跟随系统") { hint = "深色模式" }
                        divider
                        row("主题色", "深蓝") { hint = "主题色" }
                        divider
                        row("金额颜色", "红绿") { hint = "金额颜色" }
                        divider
                        row("字体与字号", "标准") { hint = "字体与字号" }
                    }

                    card("记账") {
                        row("默认页签", "支出") { hint = "默认页签" }
                        divider
                        row("常用类别个数", "10 个") { hint = "常用类别" }
                        divider
                        row("分类管理", "\(categories.filter { !$0.isArchived }.count) 个") { showCategoryManage = true }
                        divider
                        row("账户管理", "\(accounts.filter { !$0.isArchived }.count) 个") { onOpenAccounts() }
                        divider
                        row("周期记账", "自动记固定开销") { showRecurring = true }
                        divider
                        row("键盘高度", "标准 42%") { hint = "键盘设置" }
                    }

                    card("报表") {
                        row("月起始日", "每月 1 日") { hint = "月起始日" }
                        divider
                        row("周起始日", "周一") { hint = "周起始日" }
                        divider
                        row("图表配色", "七色") { hint = "图表配色" }
                    }

                    card("通知") {
                        row("记账提醒", "未开启") { hint = "记账提醒" }
                        divider
                        row("还款提醒", "未开启") { hint = "还款提醒" }
                    }

                    card("应用锁") {
                        row("手势 / 指纹", "未开启") { hint = "应用锁" }
                        divider
                        row("自动锁定", "5 分钟") { hint = "自动锁定" }
                    }

                    card("自动记账") {
                        row("识别设置与自测", "查看") { showAutoRecord = true }
                        divider
                        row("双击背面记账", "已启用") { hint = "双击背面" }
                        divider
                        row("OCR 识别支付页", "已启用") { hint = "OCR 识别" }
                        divider
                        toggleRow("识别后删除截图", isOn: $deleteShot)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("快捷指令用「截屏 → 小账 · 识别支付截图」，绑到「设置 → 辅助功能 → 触控 → 轻点背面」。识别完会升起确认面板，改完点保存才记账；开着下面这个开关时，相册里那张截图会被顺手删掉（系统会再问一次是否允许删除）。")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                                .padding(12)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.chip.opacity(0.5))
                    }

                    card("数据") {
                        row("回收站", "可还原 30 天") { showRecycle = true }
                        divider
                        row("备份与恢复", backupSummary) { showBackup = true }
                        divider
                        row("清空所有流水", "\(txns.count) 条") { showClearConfirm = true }
                        divider
                        row("导出明细", "CSV") { showExport = true }
                        divider
                        row("导入账单", "小星 / 咔皮 / CSV") { showImport = true }
                    }

                    card("更多") {
                        row("语言", "简体中文") { hint = "语言" }
                        divider
                        row("清除缓存", "0 KB") { hint = "清除缓存" }
                        divider
                        row("关于小账", appVersion) { hint = "关于" }
                    }

                    Text("数据全部保存在本机，不会上传任何服务器。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 8)
            }
            .background(Theme.bg)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.primary)
                }
            }
            .fullScreenCover(isPresented: $showRecycle) {
                RecycleBinView()
            }
            .fullScreenCover(isPresented: $showExport) {
                ExportView()
            }
            .fullScreenCover(isPresented: $showImport) {
                ImportView()
            }
            .fullScreenCover(isPresented: $showCategoryManage) {
                CategoryManageView()
            }
            .fullScreenCover(isPresented: $showBackup) {
                BackupView()
            }
            .fullScreenCover(isPresented: $showRecurring) {
                RecurringView()
            }
            .fullScreenCover(isPresented: $showAutoRecord) {
                AutoRecordView()
            }
            .alert("确定清空所有流水？", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { clearAll() }
            } message: {
                Text("账户和分类会保留，\(txns.count) 条流水将被删除，无法恢复。")
            }
            .alert(
                "还在做",
                isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }),
                presenting: hint
            ) { _ in
                Button("知道了", role: .cancel) { hint = nil }
            } message: { title in
                Text("「\(title)」在后续版本补上。")
            }
        }
    }

    // MARK: - 组件

    private var backupSummary: String {
        guard let date = BackupService.lastBackupAt else { return "未备份" }
        return "上次 " + DateText.shortDayFormatter.string(from: date)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.6"
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }
        }
    }

    private func row(_ title: String, _ value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.hairline)
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .pressable()
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(Theme.primary)
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    private func clearAll() {
        // 连回收站里的一起清掉，所以直接抓全表
        let all = (try? context.fetch(FetchDescriptor<Txn>())) ?? []
        for txn in all {
            context.delete(txn)
        }
        try? context.save()
    }
}

#Preview {
    SettingsView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
