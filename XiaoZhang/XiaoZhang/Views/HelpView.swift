import SwiftUI
import SwiftData
import UIKit

/// 帮助与反馈：常见问题 + 一键复制诊断信息。
struct HelpView: View {
    @Query private var txns: [Txn]
    @Query private var accounts: [Account]
    @Query private var categories: [Category]
    @Query private var tags: [Tag]

    @State private var expanded: Set<Int> = [0]
    @State private var toast: String?

    private struct QA: Identifiable {
        let id: Int
        let question: String
        let answer: String
    }

    private var items: [QA] {
        [
            QA(id: 0,
               question: "双击背面没反应",
               answer: "先在「设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下」里确认选的是小账那个快捷指令。\n\n如果一按就弹出「不允许」，是 iOS 对截屏的权限提示，允许一次之后就不再问。\n\n也可以直接在小账里点右下角的加号手动记一笔。"),
            QA(id: 1,
               question: "识别不出金额或商户",
               answer: "识别靠的是文字在屏幕上的位置，所以要截「付款成功」「账单详情」这种带金额和商户名的整屏。\n\n营销海报、只有一串数字的通知横幅、被裁掉一半的截图都读不准。\n\n识别结果不对时，面板里可以直接改金额、分类、备注再保存。"),
            QA(id: 2,
               question: "数据存在哪？会不会丢",
               answer: "全部存在本机的 App 沙盒里，不上传任何服务器，卸载 App 会一起删掉。\n\n要换手机或怕误删，去「备份与恢复」生成一份 JSON 备份，存到「文件」或网盘里。恢复时选「合并」不会覆盖现有数据。"),
            QA(id: 3,
               question: "怎么把别的记账 App 的数据搬过来",
               answer: "去「导入导出 → 导入账单」，选对方 App 导出的 xlsx / xls / csv。\n\n小星记账、咔皮记账、台皮记账的导出格式都认，导入前会让你核对账户和分类怎么对应。\n\n对方没提供导出的，可以用「下载导入模板」按模板填好再导。"),
            QA(id: 4,
               question: "导入后账户余额对不上",
               answer: "余额 = 初始余额 + 收支流水。别的 App 里那种「余额调整」记录不是真实收支，导入时会跳过，所以余额会有偏差。\n\n在账户详情里手动改一次当前余额就行，改完之后的收支会自动往后算。"),
            QA(id: 5,
               question: "周期记账什么时候才会记",
               answer: "打开 App、或者从后台切回前台时，把到今天为止该记的都补上，不会预先生成未来的账。\n\n所以即使几天没开 App，一打开也会补齐；想立刻补也可以进「周期记账」点「立即补记」。")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "帮助与反馈")

            ScrollView {
                VStack(spacing: 10) {
                    faqCard
                    feedbackCard
                    aboutCard

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .toast($toast)
    }

    // MARK: - 常见问题

    private var faqCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "常见问题")

            FormCard {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { CardDivider(leading: 12) }

                    Button {
                        withAnimation(.easeOut(duration: 0.16)) {
                            if expanded.contains(item.id) {
                                expanded.remove(item.id)
                            } else {
                                expanded.insert(item.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.question)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textPrimary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: expanded.contains(item.id) ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if expanded.contains(item.id) {
                        Text(item.answer)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                    }
                }
            }
            .padding(.horizontal, Theme.cardMargin)
        }
    }

    // MARK: - 反馈

    private var feedbackCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "反馈")

            FormCard {
                NavRow(
                    title: "复制诊断信息",
                    subtitle: "版本、机型、数据量。反馈问题时贴给对方，能省很多来回",
                    symbol: "doc.on.doc",
                    showsChevron: false,
                    action: { copyDiagnostics() }
                )

                CardDivider(leading: 46)

                NavRow(
                    title: "备份一份数据再反馈",
                    subtitle: "涉及数据错乱时，把备份文件一起发过去最快",
                    symbol: "externaldrive",
                    showsChevron: false,
                    action: { toast = "去「备份与恢复」生成文件" }
                )
            }
            .padding(.horizontal, Theme.cardMargin)
        }
    }

    // MARK: - 关于

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "关于")

            FormCard {
                NavRow(title: "版本", value: appVersion, showsChevron: false)
                CardDivider()
                NavRow(title: "数据条数", value: "\(txns.count) 笔流水", showsChevron: false)
                CardDivider()
                NavRow(title: "数据存放", value: "仅本机", showsChevron: false)
            }
            .padding(.horizontal, Theme.cardMargin)
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.3"
    }

    // MARK: - 动作

    private func copyDiagnostics() {
        let device = UIDevice.current
        let firstLaunch = UserDefaults.standard.object(forKey: "xiaozhang.firstLaunch") as? Date
        var lines: [String] = []
        lines.append("小账 \(appVersion)")
        lines.append("系统 \(device.systemName) \(device.systemVersion)")
        lines.append("机型 \(device.model)")
        lines.append("流水 \(txns.count) 笔 / 账户 \(accounts.count) 个 / 分类 \(categories.count) 个 / 标签 \(tags.count) 个")
        if let firstLaunch {
            let days = Calendar.current.dateComponents([.day], from: firstLaunch, to: Date()).day ?? 0
            lines.append("已使用 \(max(days + 1, 1)) 天")
        }
        if let hit = DraftStore.lastHitAt {
            lines.append("最近识别 \(DateText.stamp(hit))，累计 \(DraftStore.hitCount) 次")
        }

        UIPasteboard.general.string = lines.joined(separator: "\n")
        toast = "已复制，直接粘贴即可"
    }
}
