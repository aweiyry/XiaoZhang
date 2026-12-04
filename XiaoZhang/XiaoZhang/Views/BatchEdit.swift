import SwiftUI
import SwiftData
import Observation

// MARK: - 勾选圈

/// 多选模式下每行左侧那个圈
struct SelectMark: View {
    let on: Bool

    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(on ? Theme.primary : Theme.hairline)
            .frame(width: 22)
    }
}

// MARK: - 顶部选择条

/// 多选时替换掉原来的顶栏：取消 / 已选 N 笔 / 全选
struct BatchHeader: View {
    let count: Int
    let total: Int
    let allSelected: Bool
    var onCancel: () -> Void
    var onToggleAll: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("取消", action: onCancel)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .frame(height: 32)

            Spacer()

            Text(count == 0 ? "选择要处理的流水" : "已选 \(count) / \(total) 笔")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()

            Spacer()

            Button(allSelected ? "取消全选" : "全选", action: onToggleAll)
                .font(.system(size: 14))
                .foregroundStyle(count == 0 ? Theme.textTertiary : Theme.primary)
                .disabled(total == 0)
                .frame(height: 32)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.bg)
    }
}

// MARK: - 底部操作条

/// 多选时的底部工具条：分类 / 账户 / 删除
struct BatchActionBar: View {
    let count: Int
    let amount: Double

    var onCategory: (() -> Void)?
    var onAccount: (() -> Void)?
    var onDelete: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.hairline.opacity(0.5))
                .frame(height: 0.5)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已选 \(count) 笔")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text(amount.money)
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let onCategory {
                    item("分类", "square.grid.2x2", Theme.textSecondary, enabled: count > 0, action: onCategory)
                }
                if let onAccount {
                    item("账户", "creditcard", Theme.textSecondary, enabled: count > 0, action: onAccount)
                }
                item("删除", "trash", Theme.expense, enabled: count > 0, action: onDelete)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
        }
        .background(Theme.card)
    }

    private func item(
        _ title: String,
        _ symbol: String,
        _ tint: Color,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .regular))
                Text(title)
                    .font(.system(size: 10))
            }
            .foregroundStyle(enabled ? tint : tint.opacity(0.35))
            .frame(width: 54, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 批量操作

enum BatchOps {

    /// 软删除进回收站
    @MainActor
    static func moveToTrash(_ items: [Txn], context: ModelContext) -> Int {
        guard !items.isEmpty else { return 0 }
        let now = Date()
        for txn in items where !txn.isDeleted {
            txn.isDeleted = true
            txn.deletedAt = now
        }
        try? context.save()
        return items.count
    }

    /// 批量改分类（转账没有分类，跳过）
    @MainActor
    static func setCategory(_ items: [Txn], to category: Category, context: ModelContext) -> Int {
        var changed = 0
        for txn in items where txn.kind != .transfer {
            txn.categoryID = category.id
            changed += 1
        }
        try? context.save()
        return changed
    }

    /// 批量改账户：转账只动转出方
    @MainActor
    static func setAccount(_ items: [Txn], to account: Account, context: ModelContext) -> Int {
        for txn in items { txn.accountID = account.id }
        try? context.save()
        return items.count
    }

    /// 这批记录能不能一起改分类：收支混在一起就没法共用一份分类表
    static func commonKind(_ items: [Txn]) -> TxnKind? {
        let kinds = Set(items.filter { $0.kind != .transfer }.map { $0.kind == .refund ? TxnKind.income : $0.kind })
        return kinds.count == 1 ? kinds.first : nil
    }
}

// MARK: - 多选状态

/// 三个列表页共用的多选状态机
@Observable
final class BatchState {
    var isActive = false
    var ids: Set<UUID> = []

    var count: Int { ids.count }

    func begin(with id: UUID) {
        isActive = true
        ids = [id]
    }

    func toggle(_ id: UUID) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }

    func toggleAll(_ items: [Txn]) {
        let all = Set(items.map(\.id))
        if ids == all { ids = [] } else { ids = all }
    }

    func end() {
        isActive = false
        ids = []
    }
}
