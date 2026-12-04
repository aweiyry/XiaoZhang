import SwiftUI
import UIKit

/// 已激活：本地版没有账号体系，「激活」= 这台设备上全部功能可用。
/// 写清楚到底解锁了什么，比只放一个皇冠图标有用。
struct ActivationView: View {
    @State private var toast: String?

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.5"
    }

    /// 设备码：只取 UUID 前 8 位，够区分设备又不涉及隐私
    private var deviceCode: String {
        let raw = UIDevice.current.identifierForVendor?.uuidString ?? "UNKNOWN"
        return String(raw.prefix(8)).uppercased()
    }

    private var features: [(String, String)] {
        [
            ("全部功能已解锁", "记账、报表、导入导出、周期记账、应收应付"),
            ("无内购、无广告", "这一版没有任何付费点，也不会推广告"),
            ("数据只在设备上", "不注册、不登录、不上传服务器"),
            ("离线可用", "飞行模式下照常记账、看报表"),
            ("不限条数", "流水、账户、分类、标签都不设上限"),
            ("免费更新", "后续版本的功能同样直接可用")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "已激活")

            ScrollView {
                VStack(spacing: 10) {
                    heroCard
                    featureCard
                    infoCard

                    Footnote(text: "这一版是本地优先的版本，激活状态跟设备绑定，换手机后在新设备上同样是已激活。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .toast($toast)
    }

    private var heroCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "crown.fill")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#E4B218"), Color(hex: "#E49110")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(Circle())

            Text("本机已永久激活")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Text("所有功能已解锁，没有到期时间")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .rowCard()
        .padding(.horizontal, Theme.cardMargin)
    }

    private var featureCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "已解锁")

            FormCard {
                ForEach(Array(features.enumerated()), id: \.offset) { index, item in
                    if index > 0 { CardDivider(leading: 44) }

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.income)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.0)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textPrimary)
                            Text(item.1)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, Theme.cardMargin)
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "激活信息")

            FormCard {
                NavRow(title: "版本", value: appVersion, showsChevron: false)
                CardDivider()
                NavRow(title: "设备码", value: deviceCode, showsChevron: false)
                CardDivider()
                NavRow(
                    title: "记下这串设备码",
                    subtitle: "以后要找回激活状态，把这串发给开发者就行",
                    symbol: "number",
                    showsChevron: false,
                    action: {
                        UIPasteboard.general.string = deviceCode
                        toast = "设备码已复制"
                    }
                )
            }
            .padding(.horizontal, Theme.cardMargin)
        }
    }
}
