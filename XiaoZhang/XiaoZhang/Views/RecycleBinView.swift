import SwiftUI
import SwiftData

/// 回收站（原始 APK 的 recycle_list_activity）
/// 删除的流水先放这里，30 天内可还原，也可以一键彻底清空。
struct RecycleBinView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Txn> { $0.isDeleted }, sort: \Txn.date, order: .reverse)
    private var deleted: [Txn]

    @Query private var categories: [Category]
    @Query private var accounts: [Account]

    @State private var acting: Txn?
    @State private var showClearConfirm = false
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 10) {
                    TipBanner(
                        text: "回收站保留 30 天，可还原或彻底删除",
                        background: Theme.chip,
                        ink: Theme.textSecondary
                    )
                    .padding(.horizontal, Theme.cardMargin)

                    if deleted.isEmpty {
                        emptyState
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(deleted.enumerated()), id: \.element.id) { index, txn in
                                if index > 0 {
                                    Rectangle()
                                        .fill(Theme.divider)
                                        .frame(height: 0.5)
                                        .padding(.leading, 52)
                                }
                                row(txn)
                            }
                        }
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
                        }
                        .padding(.horizontal, Theme.cardMargin)
                    }

                    Color.clear.frame(height: 40)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .confirmationDialog(
            "这笔怎么处理？",
            isPresented: Binding(get: { acting != nil }, set: { if !$0 { acting = nil } }),
            presenting: acting
        ) { txn in
            Button("还原到账本") { restore(txn) }
            Button("彻底删除", role: .destructive) { destroy(txn) }
            Button("取消", role: .cancel) { acting = nil }
        } message: { txn in
            Text("\(title(txn)) \(txn.amount.money) 元")
        }
        .alert("清空回收站？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("全部删除", role: .destructive) { clearAll() }
        } message: {
            Text("共 \(deleted.count) 笔，删除后不可恢复。")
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

            Text("回收站")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Button {
                showClearConfirm = true
            } label: {
                Text("清空")
                    .font(.system(size: 14))
                    .foregroundStyle(deleted.isEmpty ? Theme.textTertiary : Theme.expense)
                    .frame(height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(deleted.isEmpty)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    // MARK: - 行

    private func row(_ txn: Txn) -> some View {
        let category = categories.first { $0.id == txn.categoryID }

        return HStack(spacing: 10) {
            CategoryIcon(
                symbol: category?.iconName ?? "trash",
                pair: category?.pair ?? TypePair.at(10),
                size: 24
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(title(txn))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Text(subtitle(txn))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                AmountLabel(
                    value: txn.kind == .expense ? -txn.amount : txn.amount,
                    size: 14,
                    tone: txn.kind == .expense ? .expense : .income
                )

                Text("删于 \(DateText.dayHeader(txn.deletedAt ?? txn.date).prefix(5))")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { acting = txn }
        .contextMenu {
            Button {
                restore(txn)
            } label: {
                Label("还原", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) {
                destroy(txn)
            } label: {
                Label("彻底删除", systemImage: "trash.slash")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.textTertiary)

            Text("回收站是空的")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)

            Text("删除的流水会先放这里，30 天内都能还原")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 70)
    }

    // MARK: - 数据

    private func title(_ txn: Txn) -> String {
        if txn.kind == .transfer { return "账户转账" }
        if txn.kind == .refund { return "退款" }
        return categories.first { $0.id == txn.categoryID }?.name ?? "未分类"
    }

    private func subtitle(_ txn: Txn) -> String {
        var parts: [String] = []
        let name = accounts.first { $0.id == txn.accountID }?.name
        if let name { parts.append(name) }
        if !txn.note.isEmpty { parts.append(txn.note) }
        parts.append(DateText.dayHeader(txn.date))
        return parts.joined(separator: " · ")
    }

    // MARK: - 动作

    private func restore(_ txn: Txn) {
        txn.isDeleted = false
        txn.deletedAt = nil
        try? context.save()
        acting = nil
        flash("已还原")
    }

    private func destroy(_ txn: Txn) {
        context.delete(txn)
        try? context.save()
        acting = nil
        flash("已彻底删除")
    }

    private func clearAll() {
        for txn in deleted {
            context.delete(txn)
        }
        try? context.save()
        flash("回收站已清空")
    }

    private func flash(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            withAnimation(.easeOut(duration: 0.2)) { toast = nil }
        }
    }
}
