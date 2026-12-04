import SwiftUI
import SwiftData

/// 导入导出：三件事放一页——导出现有流水、从小星/咔皮/台皮导进来、拿一份模板。
struct DataHubView: View {
    @Environment(\.modelContext) private var context

    @Query private var txns: [Txn]

    @State private var showExport = false
    @State private var showImport = false
    @State private var templateURL: URL?
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "导入导出")

            ScrollView {
                VStack(spacing: 10) {
                    FormCard {
                        NavRow(
                            title: "导出明细",
                            subtitle: "存成 CSV，Excel / Numbers / WPS 都能打开",
                            value: "\(txns.count) 笔",
                            symbol: "square.and.arrow.up",
                            action: { showExport = true }
                        )

                        CardDivider(leading: 46)

                        NavRow(
                            title: "导入账单",
                            subtitle: "小星记账、咔皮记账、台皮记账的导出文件",
                            symbol: "square.and.arrow.down",
                            action: { showImport = true }
                        )

                        CardDivider(leading: 46)

                        NavRow(
                            title: "下载导入模板",
                            subtitle: "跟小星记账官方模板一致，表头在第 26 行",
                            symbol: "doc.text",
                            showsChevron: false,
                            action: { makeTemplate() }
                        )

                        if let templateURL {
                            CardDivider(leading: 46)

                            ShareLink(item: templateURL) {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.up.on.square")
                                        .font(.system(size: 13, weight: .medium))
                                    Text("保存模板文件")
                                        .font(.system(size: 13.5, weight: .medium))
                                    Spacer()
                                }
                                .foregroundStyle(Theme.primary)
                                .padding(.horizontal, 12)
                                .frame(height: 46)
                                .contentShape(Rectangle())
                            }
                        }
                    }
                    .padding(.horizontal, Theme.cardMargin)

                    Footnote(text: "导入前会先让你核对账户和分类的对应关系，对不上可以逐条改；重复的流水会按「日期 + 金额 + 备注」自动跳过。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fullScreenCover(isPresented: $showExport) {
            ExportView()
        }
        .fullScreenCover(isPresented: $showImport) {
            ImportView()
        }
        .toast($toast)
    }

    private func makeTemplate() {
        do {
            templateURL = try ImportTemplate.makeFile()
            toast = "模板已生成"
        } catch {
            toast = "生成失败，请重试"
        }
    }
}
