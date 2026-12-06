import SwiftUI
import SwiftData

/// 一条流水的行样式（首页、明细页、账户详情共用）
struct TxnRow: View {
    let txn: Txn
    let category: Category?
    let accountText: String

    var showsDate: Bool = true
    /// 只显示「几点几分」（月历页按天分组，日期已在组头，避免重复）
    var showsTimeOnly: Bool = false
    var showsCard: Bool = true

    /// 多选态：左侧显示勾选圈
    var selecting: Bool = false
    var selected: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if selecting {
                SelectMark(on: selected)
                    .padding(.top, 2)
            }

            CategoryIcon(
                symbol: symbol,
                pair: category?.pair ?? TypePair(fgHex: "#73777F"),
                size: 22
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    AmountLabel(
                        value: signedAmount,
                        size: 14.5,
                        weight: .medium,
                        tone: amountTone,
                        showPlus: txn.kind != .expense
                    )
                }

                HStack(spacing: 8) {
                    if showsTimeOnly {
                        Text(DateText.clock(txn.date))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textTertiary)
                    } else if showsDate {
                        Text(DateText.stamp(txn.date))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if !accountText.isEmpty {
                        Text(accountText)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }

                if !txn.note.isEmpty {
                    Text(txn.note)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(showsCard ? Theme.card : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            if showsCard {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }
        }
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
}
