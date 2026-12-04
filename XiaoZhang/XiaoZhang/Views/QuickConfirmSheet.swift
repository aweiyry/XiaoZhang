import SwiftUI
import SwiftData

/// 识别后的「确认记一笔」面板。
///
/// 对齐小星的支付结果浮层：上面是被遮住的账单页，下面升起一张可拖动的面板，
/// 类型、分类、金额、账户、备注、时间全都能改，确认无误再点保存。
/// 面板支持三档高度：64pt 迷你条（"临时收起"）/ 74% / 全屏。
struct QuickConfirmSheet: View {

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \Account.sortIndex) private var accounts: [Account]
    @Query(sort: \Category.sortIndex) private var categories: [Category]
    @Query(sort: \Tag.sortIndex) private var tags: [Tag]

    /// 保存成功后的回执，交给根视图弹 toast
    var onSaved: (String) -> Void

    @State private var draft: PendingDraft

    @State private var detent: PresentationDetent = QuickConfirmSheet.panelDetent
    @State private var showTip: Bool = !UserDefaults.standard.bool(forKey: "xiaozhang.hideConfirmTip")

    @State private var showCategoryPicker = false
    @State private var showTagPicker = false
    @State private var showDatePicker = false
    @State private var showAmountInput = false
    @State private var amountInput = ""

    @State private var hint: String?

    /// 三档高度：64pt 迷你条 / 74% / 全屏
    static let miniDetent: PresentationDetent = .height(64)
    static let panelDetent: PresentationDetent = .fraction(0.74)

    private let tabTitles = ["支出", "收入", "转账", "借贷"]

    init(draft: PendingDraft, onSaved: @escaping (String) -> Void) {
        self.onSaved = onSaved
        _draft = State(initialValue: draft)
    }

    // MARK: - 派生数据

    private var kind: TxnKind { draft.kind }

    private var kindCategories: [Category] {
        categories
            .filter { $0.kindRaw == kind.rawValue && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    private var majorCategories: [Category] {
        kindCategories.filter { $0.parentID == nil }
    }

    private var selectedCategory: Category? {
        kindCategories.first { $0.id == draft.categoryID }
    }

    /// 当前一级：优先用选中的二级所属的一级
    private var currentMajor: Category? {
        if let id = draft.majorID, let hit = majorCategories.first(where: { $0.id == id }) {
            return hit
        }
        if let parentID = selectedCategory?.parentID,
           let hit = majorCategories.first(where: { $0.id == parentID }) {
            return hit
        }
        return majorCategories.first
    }

    /// 一级下的二级；没有二级时退化成一级本身
    private var childCategories: [Category] {
        guard let major = currentMajor else { return [] }
        let kids = kindCategories.filter { $0.parentID == major.id }
        return kids.isEmpty ? [major] : kids
    }

    private var availableAccounts: [Account] {
        accounts.filter { !$0.isArchived }.sorted { $0.sortIndex < $1.sortIndex }
    }

    private var currentAccount: Account? {
        availableAccounts.first { $0.id == draft.accountID } ?? availableAccounts.first
    }

    private var pickedTags: [Tag] {
        tags.filter { draft.tagIDs.contains($0.id) }
    }

    private var tagChipTitle: String {
        if pickedTags.isEmpty { return "无标签" }
        if pickedTags.count == 1 { return "#" + pickedTags[0].name }
        return "标签 \(pickedTags.count) 个"
    }

    private var headTitle: String {
        if kind == .refund { return "退款" }
        return currentMajor?.name ?? "选择分类"
    }

    private var headIcon: (symbol: String, pair: TypePair) {
        if kind == .refund { return ("arrow.uturn.left", TypePair.at(2)) }
        if let category = currentMajor ?? selectedCategory {
            return (category.iconName, category.pair)
        }
        return ("questionmark", TypePair.at(10))
    }

    private var canSave: Bool {
        guard draft.amount > 0, currentAccount != nil else { return false }
        if kind == .refund { return true }
        return draft.categoryID != nil || !childCategories.isEmpty
    }

    private var dateChipTitle: String {
        "\(DateText.friendlyDay(draft.date)) \(DateText.weekday(draft.date)) \(DateText.clock(draft.date))"
    }

    // MARK: - 视图

    var body: some View {
        GeometryReader { geo in
            if geo.size.height < 120 {
                miniBar
            } else {
                panel
            }
        }
        .background(Theme.bg)
        .presentationDetents([Self.miniDetent, Self.panelDetent, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
        .onAppear(perform: resolve)
        .sheet(isPresented: $showCategoryPicker) {
            CategoryPickerView(kind: kind, selectedID: draft.categoryID) { picked in
                draft.categoryID = picked.id
                draft.majorID = picked.parentID ?? picked.id
            }
        }
        .sheet(isPresented: $showTagPicker) {
            TagPickerView(initialSelection: draft.tagIDs) { ids in
                draft.tagIDs = ids
            }
        }
        .sheet(isPresented: $showDatePicker) { datePickerSheet }
        .sheet(isPresented: $showAmountInput) {
            AmountInputSheet(text: $amountInput) { value in
                draft.amountText = value
            }
        }
        .alert("提示", isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } })) {
            Button("知道了", role: .cancel) { hint = nil }
        } message: {
            Text(hint ?? "")
        }
    }

    // MARK: 收起态

    private var miniBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.compress.vertical")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.primary)

            Text("待确认")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Text(draft.note.isEmpty ? headTitle : draft.note)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)

            Spacer(minLength: 6)

            AmountLabel(value: draft.amount,
                        size: 15,
                        weight: .semibold,
                        tone: .custom(Theme.amountColor(kind)))

            Text("展开")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.primary)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.2)) { detent = Self.panelDetent }
        }
    }

    // MARK: 展开态

    private var panel: some View {
        VStack(spacing: 0) {
            grabber
            header
            if showTip { tip }
            tabs
            content
            bottomBar
        }
    }

    private var grabber: some View {
        Capsule()
            .fill(Theme.hairline.opacity(0.8))
            .frame(width: 34, height: 4)
            .padding(.top, 7)
            .padding(.bottom, 5)
    }

    private var header: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.primary)
                .frame(width: 21, height: 21)
                .overlay {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                }

            Text("日常账本")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Theme.textSecondary)

            Spacer(minLength: 4)

            if !draft.source.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9, weight: .medium))
                    Text(draft.source)
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(Theme.primaryDeep)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(Theme.primarySoft))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private var tip: some View {
        HStack(spacing: 7) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 11, weight: .medium))

            Text("下滑可临时收起面板，回看支付截图")
                .font(.system(size: 11.5))
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeOut(duration: 0.18)) { showTip = false }
                UserDefaults.standard.set(true, forKey: "xiaozhang.hideConfirmTip")
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Color.adaptive(light: "#6D4A86", dark: "#DFC4F5"))
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: 32)
        .background(Color.adaptive(light: "#F3E7FB", dark: "#2C2136"))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(tabTitles.indices, id: \.self) { index in
                Button {
                    pickTab(index)
                } label: {
                    VStack(spacing: 5) {
                        Text(tabTitles[index])
                            .font(.system(size: 13.5, weight: activeTab == index ? .semibold : .regular))
                            .foregroundStyle(activeTab == index ? Theme.primary : Theme.textSecondary)
                        Capsule()
                            .fill(activeTab == index ? Theme.primary : Color.clear)
                            .frame(width: 18, height: 2.5)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 2)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 0.5)
        }
    }

    private var activeTab: Int {
        switch kind {
        case .expense: return 0
        case .income, .refund: return 1
        case .transfer: return 2
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                amountRow

                if kind != .refund, !majorCategories.isEmpty {
                    chipGrid
                }

                accountRow
                noteRow
                metaRow
                actionChips

                if let fee = draft.feeText, !fee.isEmpty {
                    Text("截图里带手续费 \(fee) 元，已按净额 \(draft.amountText) 记账")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: 分类 + 金额

    private var amountRow: some View {
        HStack(spacing: 8) {
            Button {
                guard kind != .refund else {
                    hint = "退款不挂分类，直接保存就行"
                    return
                }
                showCategoryPicker = true
            } label: {
                HStack(spacing: 6) {
                    CategoryIcon(symbol: headIcon.symbol, pair: headIcon.pair, size: 20)

                    Text(headTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 6)

            Button {
                amountInput = draft.amountText
                showAmountInput = true
            } label: {
                HStack(spacing: 4) {
                    AmountLabel(value: draft.amount,
                                size: 26,
                                weight: .semibold,
                                tone: .custom(Theme.amountColor(kind)))
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }

    // MARK: 分类（一级全展示 + 二级细选）

    private var chipGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                          spacing: 6) {
                    ForEach(majorCategories) { major in
                        let on = currentMajor?.id == major.id
                        Button {
                            pickMajor(major)
                        } label: {
                            Text(major.name)
                                .font(.system(size: 12, weight: on ? .medium : .regular))
                                .foregroundStyle(on ? Theme.onSelected : Theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(Capsule().fill(on ? Theme.selectedFill : Theme.chip))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 66)
            .scrollIndicators(.hidden)

            if hasChildren {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(childCategories) { child in
                            let on = draft.categoryID == child.id
                            Button {
                                draft.categoryID = child.id
                                draft.majorID = child.parentID ?? child.id
                            } label: {
                                Text(child.name)
                                    .font(.system(size: 11.5, weight: on ? .medium : .regular))
                                    .foregroundStyle(on ? Theme.primaryDeep : Theme.textTertiary)
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .background(
                                        Capsule().fill(on ? Theme.primarySoft : Theme.chip.opacity(0.65))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 2)
                }
                .frame(height: 26)
            }
        }
    }

    /// 当前一级是否真有二级（只有二级时那行不显示，免得重复）
    private var hasChildren: Bool {
        guard let major = currentMajor else { return false }
        return childCategories.count > 1 || childCategories.first?.id != major.id
    }

    private func pickMajor(_ major: Category) {
        draft.majorID = major.id
        let child = kindCategories.first { $0.parentID == major.id }
        draft.categoryID = child?.id ?? major.id
    }

    // MARK: 账户 / 备注

    private var accountRow: some View {
        HStack(spacing: 6) {
            Text(kind == .expense ? "付款账户" : "收款账户")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)

            Spacer()

            Menu {
                ForEach(availableAccounts) { account in
                    Button {
                        draft.accountID = account.id
                        draft.accountName = account.name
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
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    private var noteRow: some View {
        HStack(spacing: 10) {
            TextField("备注", text: $draft.note)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)

            Button {
                hint = "表情"
            } label: {
                Image(systemName: "face.smiling")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)

            Button {
                hint = "票据照片"
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    // MARK: 元信息（日期 / 成员 / 标签 / 商家）

    private var metaRow: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            TagChip(title: dateChipTitle) { showDatePicker = true }
            TagChip(title: "自己")
            TagChip(title: tagChipTitle, highlighted: !pickedTags.isEmpty) { showTagPicker = true }
            TagChip(title: "无商家") { hint = "商家" }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
    }

    // MARK: 动作（已收款 / 计入收支 / 退款 …）

    private var actionChips: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            MiniChip(title: draft.received ? "已收款" : "待收款",
                     active: draft.received,
                     symbol: draft.received ? "checkmark.circle.fill" : "clock") {
                draft.received.toggle()
            }

            MiniChip(title: draft.inStats ? "计入收支" : "不计入收支",
                     active: draft.inStats,
                     symbol: "chart.pie") {
                draft.inStats.toggle()
            }

            MiniChip(title: "记为退款", active: kind == .refund, symbol: "arrow.uturn.left") {
                toggleRefund()
            }

            MiniChip(title: "记为报销", active: false, symbol: "doc.text") {
                hint = "报销"
            }

            MiniChip(title: "拆分", active: false, symbol: "square.split.2x1") {
                hint = "拆分"
            }
        }
    }

    // MARK: 底部按钮

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                cancel()
            } label: {
                Text("取消")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 84, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Theme.card)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Theme.hairline.opacity(0.6), lineWidth: 0.5)
                    }
            }
            .buttonStyle(.plain)

            Button {
                saveAsDraft()
            } label: {
                Text("存成草稿")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 104, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Theme.card)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Theme.hairline.opacity(0.6), lineWidth: 0.5)
                    }
            }
            .buttonStyle(.plain)

            Button {
                save()
            } label: {
                Text("保存")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(canSave ? Theme.primary : Theme.primary.opacity(0.4))
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Theme.bg)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 0.5)
        }
    }

    private var datePickerSheet: some View {
        NavigationStack {
            VStack {
                DatePicker("时间", selection: $draft.date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding()
                Spacer(minLength: 0)
            }
            .background(Theme.bg)
            .navigationTitle("记账时间")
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

    // MARK: - 初始化与动作

    /// 识别结果只带名字，进入面板时按账本里的实际数据回查 id
    private func resolve() {
        if currentAccount == nil || availableAccounts.first(where: { $0.id == draft.accountID }) == nil {
            draft.accountID = availableAccounts.first { $0.name == draft.accountName }?.id
                ?? availableAccounts.first?.id
        }

        if draft.categoryID == nil {
            let pool = categories.filter { $0.kindRaw == kind.rawValue && !$0.isArchived }

            // 猜出来的是「一级」名字（例如 二手），落到具体记账用它下面的第一个二级
            if let major = pool.first(where: { $0.name == draft.categoryName })
                ?? pool.first(where: { $0.name == "其他" })
                ?? pool.first(where: { $0.name == "其它支出" }) {
                let child = pool.first { $0.parentID == major.id }
                draft.categoryID = child?.id ?? major.id
                draft.majorID = major.id
            } else {
                draft.categoryID = childCategories.first?.id
                draft.majorID = majorCategories.first?.id
            }
        }

        if draft.majorID == nil {
            draft.majorID = currentMajor?.id
        }
    }

    private func pickTab(_ index: Int) {
        switch index {
        case 0: switchKind(.expense)
        case 1: switchKind(.income)
        case 2: hint = "转账要在完整记账页填转出 / 转入两个账户"
        default: hint = "借贷记账还没做"
        }
    }

    private func switchKind(_ next: TxnKind) {
        guard draft.kind != next else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            draft.kind = next
            let pool = categories.filter { $0.kindRaw == next.rawValue && !$0.isArchived }
            let first = pool.first { $0.parentID == nil } ?? pool.first
            draft.majorID = first?.id
            draft.categoryID = pool.first { $0.parentID == first?.id }?.id ?? first?.id
        }
    }

    private func toggleRefund() {
        withAnimation(.easeInOut(duration: 0.15)) {
            if kind == .refund {
                draft.kind = .income
                draft.categoryID = nil
                draft.majorID = nil
                resolve()
            } else {
                draft.kind = .refund
                draft.categoryID = nil
                draft.majorID = nil
            }
        }
    }

    private func save() {
        guard canSave, let account = currentAccount else {
            hint = "金额和账户要都填上才能保存"
            return
        }

        let categoryID: UUID? = kind == .refund
            ? nil
            : (draft.categoryID ?? childCategories.first?.id ?? currentMajor?.id)

        let txn = Txn(
            amount: draft.amount,
            kind: kind,
            date: draft.date,
            note: draft.note,
            accountID: account.id,
            categoryID: categoryID
        )
        txn.setTagIDs(draft.tagIDs)
        context.insert(txn)

        do {
            try context.save()
        } catch {
            hint = "保存失败：\(error.localizedDescription)"
            return
        }

        DraftStore.shared.clear()
        onSaved("已记账 · \(kind.title) \(draft.amount.money) 元")
        dismiss()
    }

    private func saveAsDraft() {
        var copy = draft
        copy.isDraft = true
        if let account = currentAccount { copy.accountID = account.id }
        if let category = selectedCategory { copy.categoryID = category.id }
        DraftStore.shared.update(copy)
        onSaved("已存成草稿，点首页「待确认」继续")
        dismiss()
    }

    private func cancel() {
        DraftStore.shared.clear()
        dismiss()
    }
}

// MARK: - 小胶囊

/// 动作行的小胶囊：已收款 / 计入收支 / 记为退款 这类开关
struct MiniChip: View {
    let title: String
    var active: Bool = false
    var symbol: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 11.5))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Theme.primaryDeep : Theme.textSecondary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Capsule().fill(active ? Theme.primarySoft : Theme.chip))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    Text("确认面板")
        .sheet(isPresented: .constant(true)) {
            QuickConfirmSheet(draft: PendingDraft()) { _ in }
        }
        .modelContainer(for: [Account.self, Category.self, Txn.self, Tag.self], inMemory: true)
}
