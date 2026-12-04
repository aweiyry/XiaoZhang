import SwiftUI
import SwiftData

enum RootTab: Int, CaseIterable {
    case home, accounts, stats

    var symbol: String {
        switch self {
        case .home: return "house"
        case .accounts: return "creditcard"
        case .stats: return "chart.pie"
        }
    }

    var symbolActive: String {
        switch self {
        case .home: return "house.fill"
        case .accounts: return "creditcard.fill"
        case .stats: return "chart.pie.fill"
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var drafts = DraftStore.shared

    @State private var tab: RootTab = .home
    @State private var showRecord = false
    @State private var showSettings = false
    @State private var showLedger = false
    @State private var showSearch = false
    @State private var showRecycle = false
    @State private var showDrawer = false
    /// 抽屉里那几页统一走一个 sheet，避免多个 .sheet 抢同一个视图
    @State private var drawerPage: DrawerPage?
    @State private var didSeed = false
    /// 首页进多选时收起 FAB，别和底部操作条打架
    @State private var homeSelecting = false

    /// 待确认单据（识别完浮起确认面板）
    @State private var confirmDraft: PendingDraft?
    @State private var toast: String?
    /// 旧库打不开时提示一次（数据被挪到 BrokenStore-xxx 留证）
    @State private var storeWarning: String?

    enum DrawerPage: String, Identifiable {
        case autoRecord, recurring, reimburse, debt, backup, dataHub, help, activation

        var id: String { rawValue }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if drafts.pending != nil, confirmDraft == nil, !drafts.recognizing {
                pendingPill
            }

            if tab == .home, !homeSelecting {
                floatingButton
            }

            tabBar
        }
        .background(Theme.bg)
        .overlay { drawerLayer }
        .overlay(alignment: .top) { toastView }
        .overlay { recognizingLayer }
        .onAppear {
            guard !didSeed else { return }
            didSeed = true
            SeedData.seedIfNeeded(context: context)
            // 周期记账：把到今天为止该补的都补上
            RecurringRunner.run(context: context)
            storeWarning = AppStore.quarantineNote
            // 冷启动兜底：快捷指令先写完单据，界面随后才起来。
            // 稍等一拍再弹，避开「启动首帧还没准备好就 present」的丢弹窗问题。
            if let pending = drafts.pending {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if confirmDraft == nil { confirmDraft = pending }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // 从后台回来也补一次，跨天没开 App 的情况就靠这里
            if phase == .active {
                let made = RecurringRunner.run(context: context)
                if made > 0 { flash("周期记账补记了 \(made) 笔") }
            }
        }
        .onReceive(drafts.$pending) { value in
            guard value != nil, confirmDraft == nil else { return }
            DispatchQueue.main.async { confirmDraft = value }
        }
        .onReceive(drafts.$recognizing) { on in
            guard on else { return }
            armRecognizeTimeout()
        }
        .fullScreenCover(isPresented: $showRecord) {
            RecordView()
        }
        .sheet(item: $confirmDraft) { draft in
            QuickConfirmSheet(draft: draft) { message in
                flash(message)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(onOpenAccounts: {
                showSettings = false
                tab = .accounts
            })
        }
        .fullScreenCover(isPresented: $showLedger) {
            LedgerView(onClose: { showLedger = false })
        }
        .fullScreenCover(isPresented: $showSearch) {
            SearchView()
        }
        .fullScreenCover(isPresented: $showRecycle) {
            RecycleBinView()
        }
        .alert(
            "识别没成功",
            isPresented: Binding(get: { drafts.errorText != nil },
                                 set: { if !$0 { drafts.errorText = nil } })
        ) {
            Button("手动记一笔") {
                drafts.errorText = nil
                showRecord = true
            }
            Button("知道了", role: .cancel) { drafts.errorText = nil }
        } message: {
            Text(drafts.errorText ?? "")
        }
        .sheet(item: $drawerPage) { page in
            pageView(page)
        }
        .alert(
            "旧数据没能直接打开",
            isPresented: Binding(get: { storeWarning != nil }, set: { if !$0 { storeWarning = nil } })
        ) {
            Button("知道了", role: .cancel) { storeWarning = nil }
        } message: {
            Text("原始文件已原样另存在 App 的 BrokenStore 目录里（\(storeWarning ?? "")），没有被覆盖。\n先用「备份与恢复」导一份现在的空库备份，再联系开发者尝试找回。")
        }
    }

    // MARK: - 抽屉里的六个页面

    @ViewBuilder
    private func pageView(_ page: DrawerPage) -> some View {
        switch page {
        case .autoRecord: AutoRecordView()
        case .recurring: RecurringView()
        case .reimburse: ReimburseView()
        case .debt: DebtView()
        case .backup: BackupView()
        case .dataHub: DataHubView()
        case .help: HelpView()
        case .activation: ActivationView()
        }
    }

    // MARK: - 抽屉

    @ViewBuilder
    private var drawerLayer: some View {
        if showDrawer {
            ZStack(alignment: .leading) {
                Color.black.opacity(0.32)
                    .ignoresSafeArea()
                    .onTapGesture { closeDrawer() }

                GeometryReader { geo in
                    HStack(spacing: 0) {
                        DrawerMenu(
                            onAutoRecord: { openFromDrawer(.autoRecord) },
                            onRecurring: { openFromDrawer(.recurring) },
                            onReimburse: { openFromDrawer(.reimburse) },
                            onDebt: { openFromDrawer(.debt) },
                            onSettings: {
                                closeDrawer()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                                    showSettings = true
                                }
                            },
                            onBackup: { openFromDrawer(.backup) },
                            onDataHub: { openFromDrawer(.dataHub) },
                            onRecycle: {
                                closeDrawer()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                                    showRecycle = true
                                }
                            },
                            onHelp: { openFromDrawer(.help) },
                            onActivation: { openFromDrawer(.activation) }
                        )
                        .frame(width: geo.size.width * 0.82)
                        .ignoresSafeArea(edges: .bottom)

                        Spacer(minLength: 0)
                    }
                    .transition(.move(edge: .leading))
                }
            }
            .transition(.opacity)
        }
    }

    private func closeDrawer() {
        withAnimation(.easeOut(duration: 0.24)) { showDrawer = false }
    }

    /// 先收抽屉再推页面，否则抽屉还在动画里、sheet 已经开始升起来，观感很怪
    private func openFromDrawer(_ page: DrawerPage) {
        closeDrawer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            drawerPage = page
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .home:
            HomeView(
                onRecord: { showRecord = true },
                onOpenLedger: { showLedger = true },
                onOpenReports: { tab = .stats },
                onOpenAccounts: { tab = .accounts },
                onOpenSettings: { showSettings = true },
                onOpenDrawer: { withAnimation(.easeOut(duration: 0.26)) { showDrawer = true } },
                onOpenSearch: { showSearch = true },
                onBatchChanged: { homeSelecting = $0 }
            )
        case .accounts:
            AccountsView(onOpenSettings: { showSettings = true })
        case .stats:
            StatsView(onOpenSettings: { showSettings = true })
        }
    }

    // MARK: - 待确认入口

    private var pendingPill: some View {
        Button {
            if let pending = drafts.pending { confirmDraft = pending }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.primary)

                Text("待确认 1 笔")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                if let pending = drafts.pending {
                    Text(pending.note.isEmpty ? pending.kind.title : pending.note)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: 96, alignment: .leading)

                    AmountLabel(value: pending.amount,
                                size: 12,
                                weight: .semibold,
                                tone: .custom(Theme.amountColor(pending.kind)))
                }

                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.primary)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Capsule().fill(Theme.card))
            .overlay {
                Capsule().stroke(Theme.primary.opacity(0.35), lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.bottom, Theme.tabBarHeight + 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity.combined(with: .move(edge: .leading)))
    }

    // MARK: - 识别中

    @ViewBuilder
    private var recognizingLayer: some View {
        if drafts.recognizing, confirmDraft == nil {
            ZStack {
                Color.black.opacity(0.14).ignoresSafeArea()

                VStack(spacing: 10) {
                    ProgressView()
                        .tint(Theme.primary)
                    Text("正在识别截图…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.card)
                )
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
            }
            .transition(.opacity)
        }
    }

    /// 意图半路挂掉时别让遮罩一直转
    private func armRecognizeTimeout() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            if DraftStore.shared.pending == nil {
                DraftStore.shared.endRecognizing()
            }
        }
    }

    // MARK: - Toast

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Theme.primaryDeep))
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func flash(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeIn(duration: 0.2)) { toast = nil }
        }
    }

    // MARK: - 悬浮记账键

    private var floatingButton: some View {
        Button {
            showRecord = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: Theme.fabSize, height: Theme.fabSize)
                .background(Theme.primary)
                .clipShape(Circle())
                .shadow(color: Theme.primary.opacity(0.35), radius: 10, y: 4)
        }
        .pressable()
        .padding(.trailing, 16)
        .padding(.bottom, Theme.tabBarHeight + 16)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: - 底部页签（纯图标，56pt）

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(RootTab.allCases, id: \.rawValue) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { tab = item }
                } label: {
                    Image(systemName: tab == item ? item.symbolActive : item.symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(tab == item ? Theme.primary : Theme.textTertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .pressable()
            }
        }
        .frame(height: Theme.tabBarHeight)
        .background(Theme.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.hairline.opacity(0.5))
                .frame(height: 0.5)
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
