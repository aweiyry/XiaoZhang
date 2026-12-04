import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// 导入账单（台皮记账 / 小账 CSV / 通用表格）
/// 选文件 → 解析 → 核对账户与分类映射 → 写库
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @Query private var accounts: [Account]
    @Query private var categories: [Category]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var allTxns: [Txn]

    @State private var pickingFile = false
    @State private var parsing = false
    @State private var document: ImportDocument?
    @State private var accountUsage: [AccountUsage] = []
    @State private var categoryUsage: [CategoryUsage] = []
    @State private var plan = ImportPlan()

    @State private var errorText: String?
    @State private var outcome: ImportOutcome?

    @State private var pickingAccount: AccountRow?
    @State private var pickingCategory: CategoryRow?

    @State private var isImporting = false
    @State private var progress: Double = 0
    @State private var templateURL: URL?

    // MARK: - 行模型

    private struct AccountUsage: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    private struct CategoryUsage: Identifiable {
        let kind: TxnKind
        let name: String
        let count: Int
        /// 源文件里的叫法（小星的「微信」「支付宝」这种渠道大类）
        let sources: [String]
        var id: String { kind.rawValue + "|" + name }

        var sourceText: String {
            sources.isEmpty ? name : sources.joined(separator: " / ")
        }
        /// 源名和目标名一样时不用画箭头
        var showsArrow: Bool { !sources.isEmpty || name != sourceText }
    }

    struct AccountRow: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    struct CategoryRow: Identifiable {
        let key: String
        let kind: TxnKind
        let name: String
        let count: Int
        var id: String { key }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 12) {
                    if let outcome {
                        resultCards(outcome)
                    } else if document == nil {
                        pickCard
                        formatCard
                    } else {
                        summaryCard
                        accountCard
                        categoryCard
                        optionCard
                        warningText
                    }

                    Color.clear.frame(height: 16)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)

            if outcome == nil {
                bottomBar
            }
        }
        .background(Theme.bg)
        .onAppear {
            if templateURL == nil { templateURL = try? ImportTemplate.makeFile() }
        }
        .fileImporter(
            isPresented: $pickingFile,
            allowedContentTypes: allowedTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                load(url: url)
            case .failure(let error):
                errorText = "打开文件失败：\(error.localizedDescription)"
            }
        }
        .sheet(item: $pickingAccount) { row in
            AccountPickSheet(
                sourceName: row.name,
                currentID: plan.accountChoice[row.name],
                emptyTargetID: plan.emptyAccountID,
                onPick: { choice in
                    if row.name == BillImporter.emptyAccountName {
                        plan.emptyAccountID = choice
                    } else if let choice {
                        plan.accountChoice[row.name] = choice
                    } else {
                        plan.accountChoice.removeValue(forKey: row.name)
                    }
                }
            )
        }
        .sheet(item: $pickingCategory) { row in
            CategoryPickerView(
                kind: row.kind,
                selectedID: plan.categoryChoice[row.key]
            ) { picked in
                plan.categoryChoice[row.key] = picked.parentID ?? picked.id
            }
        }
        .overlay { busyOverlay }
        .alert(
            "出问题了",
            isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } }),
            presenting: errorText
        ) { _ in
            Button("知道了", role: .cancel) { errorText = nil }
        } message: { text in
            Text(text)
        }
    }

    private var allowedTypes: [UTType] {
        var types: [UTType] = []
        if let xlsx = UTType(filenameExtension: "xlsx") { types.append(xlsx) }
        if let xls = UTType(filenameExtension: "xls") { types.append(xls) }
        types.append(.commaSeparatedText)
        types.append(.plainText)
        types.append(.spreadsheet)
        return types
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .pressable()

            Spacer()

            Text("导入账单")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Color.clear.frame(width: 34, height: 34)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    // MARK: 选文件

    private var pickCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.primary)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.primarySoft))

            Text("选一份账单文件")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)

            Text("支持小星记账、台皮记账导出的表格，也支持小星那套导入模板")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)

            Button {
                pickingFile = true
            } label: {
                Text("选择文件")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.primary))
            }
            .pressable()
            .padding(.top, 2)

            if let templateURL {
                ShareLink(item: templateURL) {
                    Text("下载导入模板")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.primarySoft)
                        )
                }
                .pressable()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
        .padding(.top, 20)
    }

    private var formatCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "它是怎么认的")

            VStack(alignment: .leading, spacing: 6) {
                bullet("按表头名字找列，不看列的先后顺序", "text.alignleft")
                bullet("小星那套模板可以直接用：前 25 行说明自动跳过，第 26 行是表头", "tablecells")
                bullet("一张表里混着支出 / 收入 / 转账 / 借贷，按「类型」列分开处理", "tablecells.badge.ellipsis")
                bullet("转账认「账户 → 账户2」，借贷按「借入/收款」「借出/还款」判方向", "arrow.left.arrow.right")
                bullet("模板里的示例行（备注含「示例数据」）不会导进去", "checkmark.seal")
                bullet("导入前会先跟你确认账户和分类怎么对，对不上可以手动改", "checklist")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        }
    }

    private func bullet(_ text: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.primary)
                .frame(width: 14, height: 16)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: 摘要

    private var summaryCard: some View {
        VStack(spacing: 0) {
            if let document {
                infoRow("文件", document.fileName)
                divider
                infoRow("收支记录", "\(document.bills.count) 笔")
                if !document.transfers.isEmpty {
                    divider
                    infoRow("内部转账", "\(document.transfers.count) 笔")
                }
                if let range = document.dateRange {
                    divider
                    infoRow("时间范围", "\(Self.day.string(from: range.start)) ~ \(Self.day.string(from: range.end))")
                }
                if document.bookNames.count > 1 {
                    divider
                    infoRow("账本", "\(document.bookNames.count) 个")
                }
                if document.refundCount > 0 {
                    divider
                    infoRow("带退款", "\(document.refundCount) 笔 · \(document.refundTotal.money)")
                }
                divider
                infoRow("支出合计", document.totals.expense.money, tone: Theme.expense)
                divider
                infoRow("收入合计", document.totals.income.money, tone: Theme.income)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    // MARK: 账户映射

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupHeader(title: "账户对照 · \(accountUsage.count) 个")

            VStack(spacing: 0) {
                ForEach(accountUsage) { item in
                    if item.id != accountUsage.first?.id { divider }

                    Button {
                        pickingAccount = AccountRow(name: item.name, count: item.count)
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.name)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text("\(item.count) 笔")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)

                            Spacer(minLength: 6)

                            Image(systemName: "arrow.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.hairline)

                            Text(accountTargetText(item.name))
                                .font(.system(size: 13))
                                .foregroundStyle(accountTargetTint(item.name))
                                .lineLimit(1)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.hairline)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .contentShape(Rectangle())
                    }
                    .pressable()
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }
        }
    }

    private func accountTargetText(_ source: String) -> String {
        if source == BillImporter.emptyAccountName, plan.emptyAccountID == nil {
            return "新建「未指定账户」"
        }
        let id = source == BillImporter.emptyAccountName ? plan.emptyAccountID : plan.accountChoice[source]
        if let id, let account = accounts.first(where: { $0.id == id }) {
            return account.name
        }
        return "新建同名账户"
    }

    private func accountTargetTint(_ source: String) -> Color {
        let id = source == BillImporter.emptyAccountName ? plan.emptyAccountID : plan.accountChoice[source]
        return id == nil ? Theme.textTertiary : Theme.textPrimary
    }

    // MARK: 分类映射

    private var categoryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupHeader(title: "分类对照 · 按一级分类")

            VStack(spacing: 0) {
                ForEach(categoryUsage) { item in
                    if item.id != categoryUsage.first?.id { divider }

                    Button {
                        pickingCategory = CategoryRow(key: item.id, kind: item.kind, name: item.name, count: item.count)
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.kind.title)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(item.kind == .income ? Theme.income : Theme.expense)
                                .frame(width: 26, height: 18)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill((item.kind == .income ? Theme.income : Theme.expense).opacity(0.1))
                                )

                            Text(item.sourceText.isEmpty ? "（空）" : item.sourceText)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                                .layoutPriority(1)
                            Text("\(item.count)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)

                            Spacer(minLength: 6)

                            Image(systemName: "arrow.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.hairline)
                                .opacity(item.showsArrow ? 1 : 0)

                            Text(majorTargetText(item))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.hairline)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .contentShape(Rectangle())
                    }
                    .pressable()
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }

            Text("小星的「微信 / 支付宝」这类渠道大类，二级能还原成正经分类的已经还原了；点任意一行可以改。")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 4)
                .padding(.top, 2)
        }
    }

    private func majorTargetText(_ item: CategoryUsage) -> String {
        if let id = plan.categoryChoice[item.id],
           let category = categories.first(where: { $0.id == id }) {
            return category.name
        }
        return "未选择"
    }

    // MARK: 选项

    private var optionCard: some View {
        VStack(spacing: 0) {
            toggleRow("跳过重复记录", "同一天同一分钟、金额和备注都一样的视为重复", $plan.skipDuplicates)

            divider
            toggleRow("不计入账户余额", "这 \(plannedCount) 笔账单照常出现，但不加减账户余额", $plan.excludeFromBalance)

            if let document, !document.transfers.isEmpty {
                divider
                toggleRow("导入内部转账", "\(document.transfers.count) 笔账户互转写成「转账」", $plan.importTransfers)

                if plan.importTransfers, document.balanceAdjustCount > 0 {
                    divider
                    toggleRow("包含余额调整", "\(document.balanceAdjustCount) 笔是校准余额，不是真花钱", $plan.includeBalanceAdjust)
                }
            }

            if let document, document.refundCount > 0 {
                divider
                toggleRow("退款项写成退款账单", "\(document.refundCount) 笔支出带退款，补一条退款记录净额才准", $plan.writeRefunds)
            }

            if let document, document.bookNames.count > 1 {
                divider
                toggleRow("账本记成标签", "「\(document.mainBook)」以外的 \(document.bookNames.count - 1) 个账本记成标签", $plan.tagBooks)
            }

            if let document, document.notCountedCount > 0 {
                divider
                toggleRow("包含「不计入收支」的 \(document.notCountedCount) 笔", "这些记录在原 App 里不参与收支统计", $plan.includeNotCounted)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var warningText: some View {
        Text("导入是追加写入，不会动已有流水。如果库里已经有这批数据，先开着「跳过重复记录」。")
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    // MARK: 底部

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if document != nil {
                Button {
                    startImport()
                } label: {
                    Text(importButtonTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.primary))
                }
                .pressable()
                .disabled(isImporting || document == nil)
                .opacity(isImporting ? 0.6 : 1)

                Button {
                    reset()
                } label: {
                    Text("换一个文件")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(height: 34)
                }
                .pressable()
            } else {
                Button {
                    pickingFile = true
                } label: {
                    Text("选择文件")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.primary))
                }
                .pressable()
            }
        }
        .padding(.horizontal, Theme.cardMargin)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.bg)
    }

    private var importButtonTitle: String {
        guard document != nil else { return "开始导入" }
        return "导入 \(plannedCount) 笔"
    }

    /// 这次点下去大概会写多少笔（只用于展示）
    private var plannedCount: Int {
        guard let document else { return 0 }
        var count = plan.includeNotCounted ? document.bills.count : document.bills.filter(\.counted).count
        if plan.importTransfers {
            count += plan.includeBalanceAdjust ? document.transfers.count
                : document.transfers.count - document.balanceAdjustCount
        }
        return count
    }

    // MARK: 结果

    private func resultCards(_ outcome: ImportOutcome) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Theme.income)
                Text("导入完成")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("共写入 \(outcome.total) 笔")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .padding(.top, 24)

            VStack(spacing: 0) {
                infoRow("收支流水", "\(outcome.inserted) 笔", tone: Theme.income)
                if outcome.transfers > 0 {
                    divider
                    infoRow("内部转账", "\(outcome.transfers) 笔")
                }
                if outcome.refunds > 0 {
                    divider
                    infoRow("退款账单", "\(outcome.refunds) 笔", tone: Theme.textSecondary)
                }
                if outcome.excludedFromBalance > 0 {
                    divider
                    infoRow("不计入余额", "\(outcome.excludedFromBalance) 笔", tone: Theme.textSecondary)
                }
                if outcome.duplicates > 0 {
                    divider
                    infoRow("跳过重复", "\(outcome.duplicates) 笔", tone: Theme.textTertiary)
                }
                if outcome.notCounted > 0 {
                    divider
                    infoRow("未计入收支", "\(outcome.notCounted) 笔", tone: Theme.textTertiary)
                }
                if outcome.balanceAdjust > 0 {
                    divider
                    infoRow("余额调整未导入", "\(outcome.balanceAdjust) 笔", tone: Theme.textTertiary)
                }
                if outcome.newAccounts > 0 {
                    divider
                    infoRow("新建账户", "\(outcome.newAccounts) 个")
                }
                if outcome.exampleRows > 0 {
                    divider
                    infoRow("跳过示例行", "\(outcome.exampleRows) 行", tone: Theme.textTertiary)
                }
                if outcome.unreadable > 0 {
                    divider
                    infoRow("跳过异常行", "\(outcome.unreadable) 行（金额为 0 或日期缺失）", tone: Theme.orange)
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }

            Button {
                dismiss()
            } label: {
                Text("回首页看看")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.primary))
            }
            .pressable()
            .padding(.top, 4)
        }
    }

    private var busyOverlay: some View {
        Group {
            if parsing {
                mask("正在读表格…", 0)
            } else if isImporting {
                mask("正在写入…", progress)
            }
        }
    }

    private func mask(_ title: String, _ value: Double) -> some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                ProgressBar(ratio: value)
                    .frame(width: 160)
            }
            .padding(20)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .transition(.opacity)
    }

    // MARK: - 逻辑

    private func load(url: URL) {
        parsing = true
        errorText = nil
        outcome = nil

        DispatchQueue.main.async {
            do {
                let doc = try BillImporter.parse(url: url)
                guard !doc.bills.isEmpty || !doc.transfers.isEmpty else {
                    parsing = false
                    errorText = doc.exampleRows > 0
                        ? "这份模板里只有示例行。\n把第 27 行起的示例数据删掉，换成自己的账单再导。"
                        : "这份表格里没读到可导入的记录。\n确认里面是账单明细（有日期、金额、分类这些列）。"
                    return
                }
                apply(doc)
            } catch {
                parsing = false
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func apply(_ doc: ImportDocument) {
        document = doc
        accountUsage = doc.accountUsage.map { AccountUsage(name: $0.name, count: $0.count) }
        categoryUsage = doc.categoryUsage.map {
            CategoryUsage(kind: $0.kind, name: $0.name, count: $0.count, sources: $0.sources)
        }

        var fresh = ImportPlan()

        // 账户先按名字/同义词自动对一遍，对不上的留「新建同名」
        for item in accountUsage where item.name != BillImporter.emptyAccountName {
            if let hit = ImportMapping.matchAccount(item.name, in: accounts) {
                fresh.accountChoice[item.name] = hit.id
            }
        }

        // 分类先自动匹配，界面上还能改
        for item in categoryUsage {
            if let id = ImportMapping.matchMajor(item.name, kind: item.kind, in: categories) {
                fresh.categoryChoice[item.id] = id
            }
        }

        plan = fresh

        // 空账户：如果库里正好有个叫「未指定账户」的，就直接用
        if accountUsage.contains(where: { $0.name == BillImporter.emptyAccountName }),
           let hit = accounts.first(where: { $0.name == BillImporter.emptyAccountName }) {
            plan.emptyAccountID = hit.id
        }

        parsing = false
    }

    private func startImport() {
        guard let doc = document else { return }
        isImporting = true
        progress = 0

        Task { @MainActor in
            // 先让遮罩画出来，再开始写库
            try? await Task.sleep(nanoseconds: 60_000_000)
            do {
                let result = try await ImportRunner.run(
                    document: doc,
                    plan: plan,
                    context: context,
                    accounts: accounts,
                    categories: categories,
                    existing: allTxns
                ) { value in
                    progress = value
                }
                isImporting = false
                withAnimation(.easeOut(duration: 0.2)) {
                    outcome = result
                }
            } catch {
                // 存不进去就当整批没发生，别让界面报「共写入 N 笔」
                context.rollback()
                isImporting = false
                progress = 0
                errorText = "写入失败，账本没有改动：\(error.localizedDescription)"
            }
        }
    }

    private func reset() {
        document = nil
        accountUsage = []
        categoryUsage = []
        plan = ImportPlan()
        outcome = nil
        progress = 0
    }

    // MARK: - 小组件

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    private func infoRow(_ label: String, _ value: String, tone: Color = Theme.textPrimary) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 13.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tone)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
    }

    private func toggleRow(_ title: String, _ subtitle: String, _ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(Theme.primary)
        }
        .padding(.horizontal, 12)
        .frame(height: 58)
    }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy/M/d"
        return formatter
    }()
}

// MARK: - 账户选择

/// 把源账户对到已有账户，或者保留「新建同名账户」
private struct AccountPickSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query private var accounts: [Account]

    let sourceName: String
    let currentID: UUID?
    let emptyTargetID: UUID?
    var onPick: (UUID?) -> Void

    private var isPlaceholder: Bool { sourceName == BillImporter.emptyAccountName }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onPick(nil)
                        dismiss()
                    } label: {
                        HStack {
                            Text(isPlaceholder ? "新建「未指定账户」" : "新建同名账户「\(sourceName)」")
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if isPlaceholder ? emptyTargetID == nil : currentID == nil {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.primary)
                            }
                        }
                    }
                } footer: {
                    Text(isPlaceholder
                         ? "原文件里这些记录没填账户。新建的账户不计入资产总额，只是给这些记录一个落点。"
                         : "会按名字和关键字猜一个账户类型，导完可以在账户页里改。")
                }

                Section("对到已有账户") {
                    ForEach(accounts.filter { !$0.isArchived }) { account in
                        Button {
                            onPick(account.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: account.iconName)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color(hex: account.colorHex)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.name)
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(account.kind.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                Spacer()
                                if currentID == account.id || (isPlaceholder && emptyTargetID == account.id) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Theme.primary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("对到账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
