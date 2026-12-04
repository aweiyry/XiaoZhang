import SwiftUI
import UIKit

/// 自动记账：把「双击背面 → 截屏 → 识别」这条链路的说明、开关和自测放在一页。
struct AutoRecordView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(ScreenshotCleaner.enabledKey) private var deleteShot = true

    @State private var testing = false
    @State private var toast: String?
    @State private var lastHit = DraftStore.lastHitAt
    @State private var hits = DraftStore.hitCount

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "自动记账")

            ScrollView {
                VStack(spacing: 10) {
                    statusCard
                    switchCard
                    stepsCard
                    testCard

                    Footnote(text: "识别全部在本机完成（Vision 文字识别 + 位置规则），截图不会上传；识别结果只生成一张可改的单据，点保存才记进账本。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .toast($toast)
        .onAppear {
            lastHit = DraftStore.lastHitAt
            hits = DraftStore.hitCount
        }
    }

    // MARK: - 状态

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Theme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text("双击手机背面即可记账")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)

                Text(detailLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }

            Spacer(minLength: 6)

            Text("已启用")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.income)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Theme.income.opacity(0.12)))
        }
        .padding(14)
        .rowCard()
        .padding(.horizontal, Theme.cardMargin)
    }

    private var detailLine: String {
        if let lastHit {
            return "最近一次 \(DateText.stamp(lastHit)) · 累计识别 \(hits) 次"
        }
        return hits > 0 ? "累计识别 \(hits) 次" : "还没用过，先按下面三步配一次"
    }

    // MARK: - 开关

    private var switchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "识别选项")

            FormCard {
                SwitchRow(
                    title: "识别后删除截图",
                    subtitle: "记账完顺手把相册里那张截图删掉，省得越堆越多",
                    isOn: $deleteShot
                )
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 步骤

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "怎么配")

            FormCard {
                stepRow(1, "打开「快捷指令」，新建一个快捷指令", "先加动作「截屏」，再加「小账 · 识别支付截图」")
                CardDivider(leading: 44)
                stepRow(2, "把截屏的结果交给「识别支付截图」", "把「截屏」的输出拖进这个动作的「截图」参数里")
                CardDivider(leading: 44)
                stepRow(3, "绑定到轻点背面", "设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下")

                CardDivider(leading: 12)

                Button {
                    openSystemSettings()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gear")
                            .font(.system(size: 13, weight: .medium))
                        Text("打开系统设置去绑轻点背面")
                            .font(.system(size: 13))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    private func stepRow(_ index: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.primarySoft))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
    }

    // MARK: - 自测

    private var testCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "先试试")

            FormCard {
                VStack(spacing: 8) {
                    FillButton(
                        title: testing ? "正在识别相册最新一张…" : "识别相册里最新一张图",
                        symbol: testing ? nil : "photo.on.rectangle",
                        enabled: !testing
                    ) {
                        runTest()
                    }

                    Text("不用配快捷指令也能验证识别管不管用：先截一张支付页，再点这里。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(12)
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 动作

    private func runTest() {
        testing = true
        Task {
            let brief = await AutoRecordRunner.stageLatestPhoto()
            testing = false
            lastHit = DraftStore.lastHitAt
            hits = DraftStore.hitCount
            toast = brief.replacingOccurrences(of: "\n", with: "，")
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
