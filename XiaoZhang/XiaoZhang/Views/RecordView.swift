import SwiftUI
import SwiftData

/// 记账页：对齐小星的「手动添加」——四个页签、分类胶囊、付款账户、备注、
/// 元信息标签，底部是自绘数字键盘 + 再记 / 保存。
struct RecordView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query private var accounts: [Account]
    @Query private var categories: [Category]
    @Query private var tags: [Tag]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var allTxns: [Txn]

    /// 0 支出 / 1 收入 / 2 转账 / 3 借贷
    @State private var tabIndex: Int = 0
    @State private var amountText: String = ""
    @State private var selectedCategoryID: UUID?
    @State private var majorID: UUID?
    @State private var selectedTagIDs: [UUID] = []
    @State private var showCategoryPicker = false
    @State private var showTagPicker = false
    @State private var accountID: UUID?
    @State private var targetAccountID: UUID?
    @State private var note: String = ""
    @State private var date: Date = Date()
    @State private var didPrepare = false

    @State private var showDatePicker = false
    @State private var showAmountInput = false
    @State private var amountInput = ""
    @State private var hint: String?
    @State private var flash: String?
    @State private var saveError: String?

    // 优惠 / 付款 / 计收支 三个元信息
    @State private var discountText = ""
    @State private var showDiscountInput = false
    @State private var discountInput = ""
    @State private var isPaid = true
    @State private var countsInStats = true
    @State private var showRefund = false

    /// 由快捷指令识别后传入的预填数据，手动记账时为 nil
    private let prefill: ParsedPayment?
    private let bannerText: String?
    /// 从账户详情进来时，默认选中的付款账户
    private let presetAccountID: UUID?
    /// 传入则是「编辑这一笔」，nil 是新建
    private let editing: Txn?

    init(prefill: ParsedPayment? = nil, accountID: UUID? = nil, editing: Txn? = nil) {
        self.prefill = prefill
        self.bannerText = prefill.map { PrefillResolver.draft(from: $0).banner }
        self.presetAccountID = accountID
        self.editing = editing
    }

    private var isEditing: Bool { editing != nil }

    private let tabTitles = ["支出", "收入", "转账", "借贷"]

    // MARK: - 派生数据

    private var kind: TxnKind {
        // 编辑退款单时，收入页签维持退款语义，避免保存后变成普通收入
        if let editing, editing.kind == .refund, tabIndex == 1 { return .refund }
        switch tabIndex {
        case 1: return .income
        case 2: return .transfer
        default: return .expense
        }
    }

    private var isDebt: Bool { tabIndex == 3 }

    private var kindCategories: [Category] {
        categories
            .filter { $0.kindRaw == kind.rawValue && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// 一级分类
    private var majorCategories: [Category] {
        kindCategories.filter { $0.parentID == nil }
    }

    /// 当前一级下的二级；没有二级时退化成一级本身，保证老数据也能记账
    private var childCategories: [Category] {
        guard let major = majorCategories.first(where: { $0.id == majorID }) ?? majorCategories.first else {
            return []
        }
        let children = kindCategories.filter { $0.parentID == major.id }
        return children.isEmpty ? [major] : children
    }

    private var selectedTags: [Tag] {
        tags.filter { selectedTagIDs.contains($0.id) }
    }

    /// 优惠金额（元）
    private var discountValue: Double { Double(discountText) ?? 0 }

    /// 编辑已有支出时，这笔账已经退回来的总额
    private var refundedAlready: Double {
        guard let editing, editing.kind == .expense else { return 0 }
        return allTxns.filter { $0.refundOfID == editing.id }.reduce(0) { $0 + $1.amount }
    }

    /// 底部标签 chip 的文案
    private var tagChipTitle: String {
        let picked = selectedTags
        guard !picked.isEmpty else { return "无标签" }
        if picked.count == 1 { return picked[0].name }
        return "标签 \(picked.count) 个"
    }

    private var availableAccounts: [Account] {
        accounts.filter { !$0.isArchived }.sorted { $0.sortIndex < $1.sortIndex }
    }

    private var selectedCategory: Category? {
        kindCategories.first { $0.id == selectedCategoryID }
    }

    private var selectedMajor: Category? {
        if let major = majorCategories.first(where: { $0.id == majorID }) { return major }
        guard let category = selectedCategory else { return majorCategories.first }
        return majorCategories.first { $0.id == category.parentID } ?? majorCategories.first
    }

    private var amountValue: Double { Double(amountText) ?? 0 }

    private var amountDisplay: String {
        amountText.isEmpty ? "0.00" : amountText
    }

    private var canSave: Bool {
        guard !isDebt, amountValue > 0, accountID != nil else { return false }
        // 退款没有分类，不要求选分类
        if kind == .refund { return true }
        if kind == .transfer {
            guard let target = targetAccountID else { return false }
            return target != accountID
        }
        return selectedCategoryID != nil
    }

    private var accent: Color { Theme.amountColor(kind) }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            navBar
            kindTabs

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let bannerText {
                        banner(bannerText)
                    }

                    if isDebt {
                        debtPlaceholder
                    } else {
                        headRow

                        if kind == .transfer {
                            transferSection
                        } else {
                            if majorCategories.count > 1 {
                                majorChipRow
                            }
                            categoryGrid
                            accountLine
                        }

                        noteLine
                        tagFlow
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .zIndex(0)

            keypad
                .zIndex(2)
        }
        .background(Theme.bg)
        .overlay(alignment: .top) { flashView }
        .onAppear(perform: prepare)
        .sheet(isPresented: $showDatePicker) {
            datePickerSheet
        }
        .sheet(isPresented: $showCategoryPicker) {
            CategoryPickerView(kind: kind, selectedID: selectedCategoryID) { picked in
                selectedCategoryID = picked.id
                majorID = picked.parentID ?? picked.id
            }
        }
        .sheet(isPresented: $showAmountInput) {
            AmountInputSheet(text: $amountInput) { value in
                amountText = value
            }
        }
        .sheet(isPresented: $showDiscountInput) {
            AmountInputSheet(text: $discountInput) { value in
                discountText = value
            }
        }
        .sheet(isPresented: $showTagPicker) {
            TagPickerView(initialSelection: selectedTagIDs) { ids in
                selectedTagIDs = ids
            }
        }
        .fullScreenCover(isPresented: $showRefund) {
            if let editing, editing.kind == .expense {
                RefundView(source: editing)
            }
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
        .alert(
            "保存失败",
            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } }),
            presenting: saveError
        ) { _ in
            Button("知道了", role: .cancel) { saveError = nil }
        } message: { text in
            Text(text)
        }
    }

    // MARK: - 顶栏

    private var navBar: some View {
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

            HStack(spacing: 3) {
                Text(isEditing ? "编辑明细" : "日常账本")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            Button {
                hint = "添到星标"
            } label: {
                Image(systemName: "heart")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "记账设置"
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 类型页签

    private var kindTabs: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabTitles.indices, id: \.self) { index in
                    Button {
                        if index == 3 {
                            hint = "借贷记账"
                            return
                        }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            tabIndex = index
                            selectedCategoryID = kindCategories.first?.id
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Text(tabTitles[index])
                                .font(.system(size: 14, weight: tabIndex == index ? .semibold : .regular))
                                .foregroundStyle(tabIndex == index ? Theme.primary : Theme.textSecondary)

                            Capsule()
                                .fill(tabIndex == index ? Theme.primary : Color.clear)
                                .frame(width: 20, height: 2.5)
                        }
                        .padding(.horizontal, 14)
                    }
                    .buttonStyle(.plain)

                    if index == 3 { Spacer(minLength: 0) }
                }
            }
            .padding(.leading, 6)
            .padding(.top, 2)

            Rectangle()
                .fill(Theme.divider)
                .frame(height: 0.5)
        }
    }

    // MARK: - 分类 + 金额

    private var headRow: some View {
        HStack(spacing: 8) {
            if kind == .transfer {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.primary))

                Text("账户互换")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            } else if let category = selectedCategory {
                Button {
                    showCategoryPicker = true
                } label: {
                    HStack(spacing: 6) {
                        CategoryIcon(symbol: category.iconName, pair: category.pair, size: 20)

                        Text(category.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    showCategoryPicker = true
                } label: {
                    Text("选择分类")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 8)

            // 点金额可以直接用系统键盘输入，作为自绘键盘的兜底
            Button {
                amountInput = amountText
                showAmountInput = true
            } label: {
                HStack(spacing: 5) {
                    Text(amountDisplay)
                        .font(.system(size: 26, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(amountText.isEmpty ? Theme.textTertiary : Theme.textPrimary)

                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .opacity(amountText.isEmpty ? 1 : 0)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }

    private func banner(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.primary.opacity(0.09))
        )
    }

    // MARK: - 分类胶囊

    /// 大类胶囊：点一下就在大类之间切换，二级网格跟着换，不用再开全屏选择器
    private var majorChipRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(majorCategories) { major in
                    let active = major.id == (selectedMajor?.id ?? majorCategories.first?.id)
                    Button {
                        majorID = major.id
                        selectedCategoryID = kindCategories.first { $0.parentID == major.id }?.id ?? major.id
                    } label: {
                        Text(major.name)
                            .font(.system(size: 12, weight: active ? .medium : .regular))
                            .foregroundStyle(active ? Theme.onSelected : Theme.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Capsule().fill(active ? Theme.selectedFill : Theme.chip))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 2)
        }
        .scrollIndicators(.hidden)
    }

    private var categoryGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                spacing: 6
            ) {
                ForEach(childCategories) { category in
                    Button {
                        selectedCategoryID = category.id
                    } label: {
                        Text(category.name)
                            .font(.system(size: 12, weight: selectedCategoryID == category.id ? .medium : .regular))
                            .foregroundStyle(selectedCategoryID == category.id ? Theme.onSelected : Theme.textSecondary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(selectedCategoryID == category.id ? Theme.selectedFill : Theme.chip)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 2)
        }
        .frame(height: 32 * 3 + 12)
        .scrollIndicators(.hidden)
    }

    // MARK: - 付款账户

    private var accountLine: some View {
        HStack(spacing: 6) {
            Text(kind == .income ? "收款账户" : "付款账户")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)

            Spacer()

            Menu {
                ForEach(availableAccounts) { account in
                    Button {
                        accountID = account.id
                    } label: {
                        Label(account.name, systemImage: account.iconName)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    RoundIcon(symbol: currentAccount?.iconName ?? "creditcard.fill",
                              colorHex: currentAccount?.colorHex ?? "#3B7BDA",
                              size: 16)
                    Text(currentAccount?.name ?? "选择账户")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    private var currentAccount: Account? {
        availableAccounts.first { $0.id == accountID }
    }

    // MARK: - 备注

    private var noteLine: some View {
        HStack(spacing: 8) {
            TextField("备注…", text: $note)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .textInputAutocapitalization(.never)

            Button {
                hint = "拍照记一笔"
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    // MARK: - 元信息标签

    private var tagFlow: some View {
        FlowLayout(spacing: 7, lineSpacing: 7) {
            TagChip(title: "今天 \(DateText.weekday(date))") { showDatePicker = true }
            TagChip(title: DateText.clock(date)) { showDatePicker = true }
            TagChip(title: "自己")
            TagChip(title: tagChipTitle) { showTagPicker = true }
            TagChip(title: "无商家") { hint = "商家" }
            if kind != .transfer {
                TagChip(title: discountChipTitle, highlighted: discountValue > 0) { discountTapped() }
            }
            TagChip(title: "人民币")
            TagChip(title: "非报销")
            if kind == .expense {
                TagChip(title: refundChipTitle, highlighted: refundedAlready > 0) { refundTapped() }
            }
            if kind != .transfer {
                TagChip(title: isPaid ? "已付款" : "未付款", highlighted: !isPaid) { isPaid.toggle() }
                TagChip(title: countsInStats ? "计入收支" : "不计收支", highlighted: !countsInStats) { countsInStats.toggle() }
            }
            if prefill != nil {
                TagChip(title: "截图识别", symbol: "wand.and.stars")
            }
        }
    }

    private var discountChipTitle: String {
        discountValue > 0 ? "优惠 \(discountValue.money)" : "无优惠"
    }

    private func discountTapped() {
        discountInput = discountText
        showDiscountInput = true
    }

    private var refundChipTitle: String {
        refundedAlready > 0 ? "已退款 \(refundedAlready.money)" : "无退款"
    }

    private func refundTapped() {
        // 只有编辑已有支出时才有退款对象；新建时先存好这笔再退
        if let editing, editing.kind == .expense {
            showRefund = true
        } else {
            hint = "保存后可退款"
        }
    }

    // MARK: - 借贷占位

    private var debtPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.left.arrow.right.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text("借贷记账还没做")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("需要单独的数据模型，先把收支记账用顺")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }

    // MARK: - 转账

    private var transferSection: some View {
        VStack(spacing: 8) {
            accountPickRow(title: "转出账户", selection: $accountID, fallback: "选择账户")
            accountPickRow(title: "转入账户", selection: $targetAccountID, fallback: "选择账户")
        }
    }

    private func accountPickRow(title: String, selection: Binding<UUID?>, fallback: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)

            Spacer()

            Menu {
                ForEach(availableAccounts) { account in
                    Button(account.name) { selection.wrappedValue = account.id }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(availableAccounts.first { $0.id == selection.wrappedValue }?.name ?? fallback)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    // MARK: - 键盘

    private var keypad: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(spacing: 6) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { key in
                            keyButton(key)
                        }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .onTapGesture { hint = "键盘" }

                    keyButton("0")
                    keyButton(".")
                }
            }

            VStack(spacing: 6) {
                Image(systemName: "delete.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(hex: "#8E5F86"))
                    .frame(width: 62, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#F7E3F1")))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onTapGesture {
                        if !amountText.isEmpty { amountText.removeLast() }
                    }

                if isEditing {
                    Button {
                        dismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 62, height: 69)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.chip))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        save(keepEditing: true)
                    } label: {
                        Text("再记")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 62, height: 69)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.chip))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.5)
                }

                Button {
                    save(keepEditing: false)
                } label: {
                    Text("保存")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primaryDeep)
                        .frame(width: 62, height: 69)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.primarySoft))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.6)
            }
        }
        .frame(height: 44 * 4 + 18)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Theme.bg)
    }

    private func keyButton(_ key: String) -> some View {
        Text(key)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture { tap(key) }
    }

    private func tap(_ key: String) {
        switch key {
        case ".":
            if amountText.isEmpty {
                amountText = "0."
            } else if !amountText.contains(".") {
                amountText += "."
            }
        default:
            if let dot = amountText.firstIndex(of: ".") {
                let decimals = amountText.distance(from: amountText.index(after: dot), to: amountText.endIndex)
                guard decimals < 2 else { return }
            } else if amountText.count >= 9 {
                return
            }
            if amountText == "0" {
                amountText = key
            } else {
                amountText += key
            }
        }
    }

    // MARK: - 日期选择

    private var datePickerSheet: some View {
        NavigationStack {
            VStack {
                DatePicker("时间", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding()
                Spacer()
            }
            .background(Theme.bg)
            .navigationTitle("选择时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showDatePicker = false }
                        .foregroundStyle(Theme.primary)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var flashView: some View {
        Group {
            if let flash {
                Text(flash)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.primaryDeep))
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - 初始化与保存

    private func prepare() {
        guard !didPrepare else { return }
        didPrepare = true

        if let editing {
            loadEditing(editing)
            return
        }

        accountID = presetAccountID ?? availableAccounts.first?.id
        targetAccountID = availableAccounts.dropFirst().first?.id
        majorID = majorCategories.first?.id
        selectedCategoryID = childCategories.first?.id

        guard let payment = prefill else { return }
        apply(payment)
    }

    /// 把已有流水填回表单，包括一二级分类与标签
    private func loadEditing(_ txn: Txn) {
        tabIndex = txn.kind == .transfer ? 2 : (txn.kind == .expense ? 0 : 1)
        amountText = String(format: "%.2f", txn.amount)
        note = txn.note
        date = txn.date
        accountID = txn.accountID
        targetAccountID = txn.targetAccountID
        selectedTagIDs = txn.tagIDs
        discountText = txn.discount > 0 ? String(format: "%.2f", txn.discount) : ""
        isPaid = txn.isPaid
        countsInStats = txn.countsInStats

        if let categoryID = txn.categoryID,
           let category = categories.first(where: { $0.id == categoryID }) {
            selectedCategoryID = category.id
            if let parentID = category.parentID {
                majorID = parentID
            } else {
                majorID = category.id
            }
        } else {
            majorID = majorCategories.first?.id
            selectedCategoryID = childCategories.first?.id
        }
    }

    private func apply(_ payment: ParsedPayment) {
        let draft = PrefillResolver.draft(from: payment)
        tabIndex = draft.kind == .income ? 1 : 0
        amountText = draft.amountText
        note = draft.note

        if let account = availableAccounts.first(where: { $0.name == draft.accountName }) {
            accountID = account.id
        }

        let pool = categories.filter { $0.kindRaw == kind.rawValue && !$0.isArchived }
        if let major = pool.first(where: { $0.name == draft.categoryName }) {
            majorID = major.id
            selectedCategoryID = pool.first { $0.parentID == major.id }?.id ?? major.id
        }

        if let occurred = payment.occurredAt {
            date = occurred
        }
    }

    /// 编辑保存：所有可改字段写回原流水
    @discardableResult
    private func update(_ txn: Txn) -> Bool {
        txn.amount = amountValue
        txn.kindRaw = kind.rawValue
        txn.date = date
        txn.note = note
        if let accountID { txn.accountID = accountID }
        txn.targetAccountID = kind == .transfer ? targetAccountID : nil
        txn.categoryID = kind == .transfer ? nil : selectedCategoryID
        txn.setTagIDs(selectedTagIDs)
        txn.discount = discountValue
        txn.isPaid = isPaid
        txn.countsInStats = countsInStats
        do {
            try context.save()
            return true
        } catch {
            // 改到一半失败就把这堆改动撤掉，账本还是改之前的样子
            context.rollback()
            saveError = "改动没有保存：\(error.localizedDescription)"
            return false
        }
    }

    private func save(keepEditing: Bool) {
        guard canSave else { return }

        if let editing {
            if update(editing) { dismiss() }
            return
        }

        let txn = Txn(
            amount: amountValue,
            kind: kind,
            date: date,
            note: note,
            accountID: accountID ?? UUID(),
            targetAccountID: kind == .transfer ? targetAccountID : nil,
            categoryID: kind == .transfer ? nil : selectedCategoryID
        )
        txn.setTagIDs(selectedTagIDs)
        txn.discount = discountValue
        txn.isPaid = isPaid
        txn.countsInStats = countsInStats
        context.insert(txn)

        do {
            try context.save()
        } catch {
            // 存不进去就撤掉这条，别让界面以为记上了
            context.delete(txn)
            saveError = "这笔没有记上：\(error.localizedDescription)"
            return
        }

        guard keepEditing else {
            dismiss()
            return
        }

        // 再记：保留分类与账户，清空金额和备注
        withAnimation(.easeOut(duration: 0.15)) {
            amountText = ""
            note = ""
            flash = "已保存 1 笔"
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.easeIn(duration: 0.2)) { flash = nil }
        }
    }
}

#Preview {
    RecordView()
        .modelContainer(for: [Account.self, Category.self, Txn.self], inMemory: true)
}
