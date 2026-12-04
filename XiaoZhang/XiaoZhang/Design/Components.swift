import SwiftUI

// MARK: - 金额
//
// 规范的排版规则：整数与小数拆成两个 Text（主字号 + 小一号），全部等宽数字，
// 符号与数字同字号，行内单行 + minimumScaleFactor 兜住长金额。

struct AmountLabel: View {
    enum Tone {
        case neutral
        case income
        case expense
        case white
        case custom(Color)
    }

    let value: Double
    var size: CGFloat = 14
    var weight: Font.Weight = .medium
    var tone: Tone = .neutral
    /// 正数是否显示「+」
    var showPlus: Bool = false
    var masked: Bool = false
    /// 小数相对主字号的比例
    var decimalScale: CGFloat = 0.72

    private var color: Color {
        switch tone {
        case .neutral: return Theme.textPrimary
        case .income: return Theme.income
        case .expense: return Theme.expense
        case .white: return .white
        case .custom(let c): return c
        }
    }

    /// 每行金额都会调到这里，NumberFormatter 必须复用，不然滚动就是一路掉帧
    private static let integerFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    private var parts: (sign: String, int: String, dec: String) {
        if masked { return ("", "****", "") }
        let abs = Swift.abs(value)
        let whole = floor(abs)
        let intPart: String
        if whole < 1000 {
            intPart = String(Int(whole))
        } else {
            intPart = AmountLabel.integerFormatter.string(from: NSNumber(value: whole)) ?? String(Int(whole))
        }
        let cents = Int(((abs - whole) * 100).rounded())
        let decPart = String(format: "%02d", cents % 100)
        let sign = value < 0 ? "−" : (showPlus ? "+" : "")
        return (sign, intPart, decPart)
    }

    var body: some View {
        let p = parts
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            if !p.sign.isEmpty {
                Text(p.sign)
                    .font(.system(size: size, weight: weight))
                    .monospacedDigit()
            }
            Text(p.int)
                .font(.system(size: size, weight: weight))
                .monospacedDigit()
            if !p.dec.isEmpty {
                Text("." + p.dec)
                    .font(.system(size: max(size * decimalScale, 9), weight: weight))
                    .monospacedDigit()
                    .opacity(0.9)
            }
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .contentTransition(.numericText())
        .accessibilityLabel(Text("金额 \(value.money) 元"))
    }
}

// MARK: - 头图卡（首页 / 账户页共用）

struct HeroCard<Background: View>: View {
    var caption: String
    var main: Double
    var leftLabel: String?
    var leftValue: Double = 0
    var rightLabel: String?
    var rightValue: Double = 0
    var masked: Bool = false
    var height: CGFloat = 176
    /// 右下 / 顶部的附加控件（眼睛、提示胶囊）
    var accessory: AnyView? = nil
    @ViewBuilder var background: () -> Background

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background()
            Theme.heroMask

            VStack(alignment: .leading, spacing: 0) {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.8))

                AmountLabel(
                    value: main,
                    size: 26,
                    weight: .semibold,
                    tone: .white,
                    masked: masked
                )
                .padding(.top, 2)

                if leftLabel != nil || rightLabel != nil {
                    HStack(spacing: 18) {
                        if let leftLabel {
                            heroStat(leftLabel, leftValue, masked: masked)
                        }
                        if let rightLabel {
                            heroStat(rightLabel, rightValue, masked: masked)
                        }
                    }
                    .padding(.top, 12)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if let accessory {
                accessory
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusHero, style: .continuous))
        .padding(.horizontal, Theme.cardMargin)
    }

    private func heroStat(_ label: String, _ value: Double, masked: Bool) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.9))
            AmountLabel(value: value, size: 14, tone: .white, masked: masked)
        }
    }
}

// MARK: - 三数卡

struct StatCard: View {
    let title: String
    let value: Double
    var tone: AmountLabel.Tone = .neutral
    var masked: Bool = false
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
            Spacer(minLength: 6)
            AmountLabel(value: value, size: 15, tone: tone, masked: masked)
            if let caption {
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .topLeading)
        .card()
    }
}

struct StatRow: View {
    let income: Double
    let expense: Double
    let balance: Double
    var masked: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            StatCard(title: "收入", value: income, tone: .income, masked: masked)
            StatCard(title: "支出", value: expense, tone: .expense, masked: masked)
            StatCard(title: "结余", value: balance, tone: .neutral, masked: masked)
        }
        .padding(.horizontal, Theme.cardMargin)
    }
}

// MARK: - 提示条

struct TipBanner: View {
    let text: String
    var symbol: String = "externaldrive.badge.timemachine"
    var background: Color = Theme.bannerPink
    var ink: Color = Theme.bannerInk
    var onClose: (() -> Void)? = nil
    var onTap: () -> Void = {}

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
            Text(text)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .pressable()
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 空态

struct EmptyState: View {
    var symbol: String = "tray"
    var text: String
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.hairline)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.primary)
                }
                .pressable()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

// MARK: - 进度条（预算 / 占比）

struct ProgressBar: View {
    let ratio: Double
    var height: CGFloat = 6
    var tint: Color = Theme.primary
    var warnAbove: Double = 0.9

    private var over: Bool { ratio > 1 }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.chip)
                Capsule()
                    .fill(over ? Theme.expense : tint)
                    .frame(width: max(0, geo.size.width * Swift.min(ratio, 1)))
            }
        }
        .frame(height: height)
    }
}

// MARK: - 圆形主按钮

struct CircleActionButton: View {
    var symbol: String
    var size: CGFloat = 40
    var background: Color = Theme.card
    var tint: Color = Theme.textSecondary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(background)
                .clipShape(Circle())
                .overlay {
                    Circle().stroke(Theme.hairline.opacity(0.35), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.06), radius: 4, y: 1)
        }
        .pressable()
    }
}

// MARK: - 分组小标题（设置类页面）

struct GroupHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

// MARK: - 金额输入（系统键盘兜底）

/// 点记账页金额时弹出的输入面板，避免自绘键盘在某些机型上点不动就完全改不了数
struct AmountInputSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var text: String
    var onConfirm: (String) -> Void

    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    Text("¥")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)

                    TextField("0.00", text: $text)
                        .font(.system(size: 32, weight: .semibold))
                        .monospacedDigit()
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                        .fill(Theme.card)
                )

                Text("小数点后最多两位，留空表示清零")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)

                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Theme.bg)
            .navigationTitle("输入金额")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        onConfirm(normalized)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                // 让系统键盘先弹出来，用户不用再点一次输入框
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    focused = true
                }
            }
            .presentationDetents([.height(230)])
        }
    }

    private var normalized: String {
        let clean = text
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Double(clean), value > 0 else { return "" }
        return String(format: "%.2f", value)
    }
}
