import SwiftUI
import SwiftData

/// 明细详情（原始 APK 的 detail_activity）
/// 金额区 → 信息卡（账户 / 日期 / 类别 / 标签）→ 备注 → 关联 → 操作
struct TxnDetailView: View {
    let txn: Txn

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query private var categories: [Category]
    @Query private var accounts: [Account]
    @Query private var tags: [Tag]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var allTxns: [Txn]

    @State private var showDeleteConfirm = false
    @State private var showRefund = false
    @State private var showAmountEditor = false
    @State private var showEditor = false
    @State private var showReimburse = false
    @State private var amountInput = ""
    @State private var toast: String?

    private var category: Category? {
        categories.first { $0.id == txn.categoryID }
    }

    private var account: Account? {
        accounts.first { $0.id == txn.accountID }
    }

    private var targetAccount: Account? {
        accounts.first { $0.id == txn.targetAccountID }
    }

    private var pickedTags: [Tag] {
        tags.filter { txn.tagIDs.contains($0.id) }
    }

    /// 被退款的原账单（如果这笔是退款）
    private var refundSource: Txn? {
        guard let id = txn.refundOfID else { return nil }
        return allTxns.first { $0.id == id }
    }

    private var signedAmount: Double {
        txn.kind == .expense ? -txn.amount : txn.amount
    }

    private var amountTone: AmountLabel.Tone {
        switch txn.kind {
        case .expense: return .expense
        case .income, .refund: return .income
        case .transfer: return .neutral
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 0) {
                    amountBlock
                        .padding(.top, 24)
                        .padding(.bottom, 28)

                    infoCard
                        .padding(.horizontal, Theme.cardMargin)

                    if !txn.note.isEmpty {
                        noteCard
                            .padding(.horizontal, Theme.cardMargin)
                            .padding(.top, 10)
                    }

                    if let refundSource {
                        relationCard(refundSource)
                            .padding(.horizontal, Theme.cardMargin)
                            .padding(.top, 10)
                    }

                    actions
                        .padding(.horizontal, Theme.cardMargin)
                        .padding(.top, 16)

                    Color.clear.frame(height: 40)
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fullScreenCover(isPresented: $showRefund) {
            RefundView(source: txn)
        }
        .fullScreenCover(isPresented: $showEditor) {
            RecordView(editing: txn)
        }
        .sheet(isPresented: $showReimburse) {
            ReimburseSheet(txn: txn)
        }
        .sheet(isPresented: $showAmountEditor) {
            AmountInputSheet(text: $amountInput) { value in
                updateAmount(value)
            }
        }
        .alert("移入回收站？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("移入回收站", role: .destructive) { deleteTxn() }
        } message: {
            Text("\(category?.name ?? "这笔") \(txn.amount.money) 元，删除后可在回收站还原。")
        }
        .overlay(alignment: .top) {
            if let toast {
                Text(toast)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.black.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
    }

    // MARK: - 顶栏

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

            Text("明细详情")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Button {
                showEditor = true
            } label: {
                Text("编辑")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    showEditor = true
                } label: {
                    Label("编辑这笔", systemImage: "square.and.pencil")
                }
                Button {
                    duplicate()
                } label: {
                    Label("复制到今天", systemImage: "doc.on.doc")
                }
                Button {
                    showRefund = true
                } label: {
                    Label("退款", systemImage: "arrow.uturn.backward")
                }
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("移入回收站", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    // MARK: - 金额

    private var amountBlock: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(category?.pair.fg ?? Theme.textSecondary)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }

            // 点金额直接改这一笔的数额
            Button {
                beginAmountEdit()
            } label: {
                HStack(spacing: 6) {
                    AmountLabel(
                        value: signedAmount,
                        size: 32,
                        weight: .semibold,
                        tone: amountTone,
                        showPlus: txn.kind != .expense
                    )

                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if txn.kind == .refund {
                InlineTag(text: "退款", style: .green)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 信息卡

    private var infoCard: some View {
        VStack(spacing: 0) {
            row("账户", value: accountLine)
            divider
            row("日期", value: "\(DateText.dayHeader(txn.date)) \(DateText.clock(txn.date))")
            divider
            row("类别", value: category?.name ?? "未分类")
            divider
            row("标签", value: pickedTags.isEmpty ? "无" : pickedTags.map(\.name).joined(separator: "、"))
            if txn.discount > 0 {
                divider
                row("优惠", value: txn.discount.money)
            }
            if !txn.isPaid {
                divider
                row("付款状态", value: "未付款")
            }
            if !txn.countsInStats {
                divider
                row("收支统计", value: "不计入")
            }
            if !txn.countsInBalance {
                divider
                row("账户余额", value: "不计入")
            }
            if txn.reimburseState != .none {
                divider
                row("报销", value: reimburseLine)
            }
            if let note = account?.note, !note.isEmpty {
                divider
                row("备注说明", value: note)
            }
            if txn.createdAt.timeIntervalSince1970 > 0 {
                divider
                row("记录时间", value: DateText.stamp(txn.createdAt))
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("备注")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
            Text(txn.note)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private func relationCard(_ source: Txn) -> some View {
        Button {
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("关联的原账单")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    Text("\(DateText.stamp(source.date)) · \(source.note.isEmpty ? "无备注" : source.note)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                Spacer()
                AmountLabel(value: -source.amount, size: 13, tone: .expense)
            }
            .padding(12)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        }
        .pressable()
    }

    // MARK: - 操作

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                showEditor = true
            } label: {
                actionLabel("编辑这笔", symbol: "square.and.pencil", tone: Theme.primary)
            }
            .pressable()

            Button {
                beginAmountEdit()
            } label: {
                actionLabel("只改金额", symbol: "yensign.circle", tone: Theme.primary)
            }
            .pressable()

            Button {
                duplicate()
            } label: {
                actionLabel("复制为今天的一笔", symbol: "doc.on.doc", tone: Theme.primary)
            }
            .pressable()

            if txn.kind == .expense {
                Button {
                    showReimburse = true
                } label: {
                    actionLabel(
                        txn.reimburseState == .none ? "标记需要报销" : "报销：\(txn.reimburseState.title)",
                        symbol: "doc.text",
                        tone: Theme.primary
                    )
                }
                .pressable()
            }

            Button {
                togglePaid()
            } label: {
                actionLabel(
                    txn.isPaid ? "改为未付款" : "改为已付款",
                    symbol: "creditcard",
                    tone: Theme.primary
                )
            }
            .pressable()

            Button {
                toggleStats()
            } label: {
                actionLabel(
                    txn.countsInStats ? "改为不计入收支统计" : "改为计入收支统计",
                    symbol: "chart.pie",
                    tone: Theme.primary
                )
            }
            .pressable()

            Button {
                toggleBalance()
            } label: {
                actionLabel(
                    txn.countsInBalance ? "改为不计入余额" : "改为计入余额",
                    symbol: "equal.circle",
                    tone: Theme.primary
                )
            }
            .pressable()

            Button {
                showDeleteConfirm = true
            } label: {
                actionLabel("移入回收站", symbol: "trash", tone: Theme.expense)
            }
            .pressable()
        }
    }

    private func actionLabel(_ text: String, symbol: String, tone: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
            Text(text)
                .font(.system(size: 14))
            Spacer()
        }
        .foregroundStyle(tone)
        .padding(.horizontal, 12)
        .frame(height: 48)
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    // MARK: - 组件

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    private func row(_ label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
    }

    private var reimburseLine: String {
        var parts = [txn.reimburseState.title]
        if !txn.reimburseNote.isEmpty { parts.append(txn.reimburseNote) }
        if let at = txn.reimbursedAt { parts.append(DateText.shortDayFormatter.string(from: at) + " 到账") }
        return parts.joined(separator: " · ")
    }

    private var accountLine: String {
        if txn.kind == .transfer {
            return "\(account?.name ?? "-") → \(targetAccount?.name ?? "-")"
        }
        return account?.name ?? "未指定"
    }

    private var symbol: String {
        if txn.kind == .transfer { return "arrow.left.arrow.right" }
        if txn.kind == .refund { return "arrow.uturn.backward" }
        return category?.iconName ?? "ellipsis"
    }

    private var title: String {
        if txn.kind == .transfer { return "账户转账" }
        if txn.kind == .refund { return "退款" }
        return category?.name ?? "未分类"
    }

    // MARK: - 动作

    /// 切换「计不计入余额」：账单还在，只是不再加减账户余额
    private func toggleBalance() {
        txn.countsInBalance.toggle()
        try? context.save()
        flash(txn.countsInBalance ? "已改为计入余额" : "已改为不计入余额")
    }

    /// 切换付款状态：未付款的钱不扣余额
    private func togglePaid() {
        txn.isPaid.toggle()
        try? context.save()
        flash(txn.isPaid ? "已改为已付款" : "已改为未付款")
    }

    /// 切换「计不计入收支统计」
    private func toggleStats() {
        txn.countsInStats.toggle()
        try? context.save()
        flash(txn.countsInStats ? "已改为计入收支统计" : "已改为不计入收支统计")
    }

    // MARK: - 改金额

    private func beginAmountEdit() {
        amountInput = String(format: "%.2f", txn.amount)
        showAmountEditor = true
    }

    /// 只改数额：类型、分类、账户、日期都不动，账户余额会跟着重算
    private func updateAmount(_ value: String) {
        guard let amount = Double(value), amount > 0 else {
            flash("金额需要大于 0")
            return
        }
        guard abs(amount - txn.amount) > 0.004 else { return }

        let old = txn.amount
        txn.amount = amount
        try? context.save()

        flash("金额已从 \(old.money) 改为 \(amount.money)")
    }

    private func duplicate() {
        let copy = Txn(
            amount: txn.amount,
            kind: txn.kind,
            date: Date(),
            note: txn.note,
            accountID: txn.accountID,
            targetAccountID: txn.targetAccountID,
            categoryID: txn.categoryID
        )
        copy.setTagIDs(txn.tagIDs)
        copy.countsInBalance = txn.countsInBalance
        copy.discount = txn.discount
        copy.isPaid = txn.isPaid
        copy.countsInStats = txn.countsInStats
        context.insert(copy)
        try? context.save()
        flash("已复制到今天")
    }

    /// 软删除：进回收站，30 天内可还原
    private func deleteTxn() {
        txn.isDeleted = true
        txn.deletedAt = Date()
        try? context.save()
        dismiss()
    }

    private func flash(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeOut(duration: 0.2)) { toast = nil }
        }
    }
}
