import SwiftUI
import UIKit

// MARK: - 二级页通用零件
//
// 抽屉里那六个入口（周期记账 / 报销 / 应收应付 / 备份 / 帮助 / 激活）都是
// 「顶栏 + 白卡分组」这一套版式，抽出来复用，免得每个页面各写一遍。

/// 返回 + 居中标题 + 右侧可选动作
struct PageTopBar: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    var actionSymbol: String? = nil
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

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

                if let onAction {
                    Button(action: onAction) {
                        if let actionSymbol {
                            Image(systemName: actionSymbol)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.primary)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                        } else {
                            Text(actionTitle ?? "")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.primary)
                                .frame(height: 34)
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 34, height: 34)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }
}

/// 白卡分组容器
struct FormCard<Content: View>: View {
    private let content: Content
    private let horizontalPadding: CGFloat

    init(horizontalPadding: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.horizontalPadding = horizontalPadding
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, horizontalPadding)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
            }
    }
}

/// 组内分隔线（与设置页同款：左侧留 12）
struct CardDivider: View {
    var leading: CGFloat = 12

    var body: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, leading)
    }
}

/// 可点的一行：标题（可带副标题）+ 右侧值 + 箭头
struct NavRow: View {
    let title: String
    var subtitle: String? = nil
    var value: String = ""
    var valueTint: Color = Theme.textTertiary
    var symbol: String? = nil
    var symbolTint: Color = Theme.primary
    var showsChevron: Bool = true
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(symbolTint)
                        .frame(width: 22)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }

                Spacer(minLength: 8)

                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(valueTint)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.hairline)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 开关一行
struct SwitchRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(Theme.primary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
    }
}

/// 主按钮（整宽填充）
struct FillButton: View {
    let title: String
    var symbol: String? = nil
    var enabled: Bool = true
    var tint: Color = Theme.primary
    var height: CGFloat = 46
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint)
            )
        }
        .pressable()
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

/// 次级按钮（白底描边）
struct GhostButton: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = Theme.textSecondary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 14))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.hairline.opacity(0.45), lineWidth: 0.5)
            }
        }
        .pressable()
    }
}

/// 表单里的一行输入（左侧标题，右侧输入框）
struct FieldRow: View {
    let title: String
    @Binding var text: String
    var placeholder: String = ""
    var keyboard: UIKeyboardType = .default

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 72, alignment: .leading)

            TextField(placeholder, text: $text)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
    }
}

/// 页面底部一句话说明
struct Footnote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

// MARK: - Toast

/// 统一的轻提示：给个绑定，1.6 秒后自动收
struct ToastOverlay: ViewModifier {
    @Binding var text: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let text {
                    Text(text)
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
            .task(id: text) {
                guard text != nil else { return }
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                withAnimation(.easeOut(duration: 0.2)) { text = nil }
            }
    }
}

extension View {
    func toast(_ text: Binding<String?>) -> some View {
        modifier(ToastOverlay(text: text))
    }
}
