import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// 备份与恢复：导出一份 JSON，换手机或误删之后从这份文件整库恢复。
struct BackupView: View {
    @Environment(\.modelContext) private var context

    @Query private var accounts: [Account]
    @Query private var categories: [Category]
    @Query private var txns: [Txn]
    @Query private var rules: [RecurringRule]
    @Query private var debts: [Debt]
    @Query private var tags: [Tag]

    @State private var backupURL: URL?
    @State private var files: [URL] = []
    @State private var picking = false
    @State private var picked: BackupDocument?
    @State private var pickedName = ""
    @State private var mode: BackupService.Mode = .merge
    @State private var showReplaceConfirm = false
    @State private var restoring = false
    @State private var resultText: String?
    @State private var toast: String?

    private var lastBackup: Date? { BackupService.lastBackupAt }

    var body: some View {
        VStack(spacing: 0) {
            PageTopBar(title: "备份与恢复")

            ScrollView {
                VStack(spacing: 10) {
                    dataCard
                    backupCard
                    fileCard
                    restoreCard

                    Footnote(text: "备份是一份 JSON 文件，含账户、分类、标签、全部流水、周期规则和应收应付。文件只在你手里，不上传任何服务器。生成的备份就存在本机「文件」App → 我的 iPhone → 小账 里，最多留最近 6 份。")
                        .padding(.horizontal, Theme.cardMargin)

                    Color.clear.frame(height: 30)
                }
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .data], allowsMultipleSelection: false) { result in
            handlePick(result)
        }
        .alert("覆盖本机数据？", isPresented: $showReplaceConfirm) {
            Button("取消", role: .cancel) {}
            Button("覆盖", role: .destructive) { runRestore() }
        } message: {
            Text("会先清空本机现有的全部流水、账户、分类，再写入备份内容。这一步不能用「撤销」还原。")
        }
        .toast($toast)
        .onAppear { reloadFiles() }
    }

    // MARK: - 现有数据

    private var dataCard: some View {
        FormCard {
            HStack(spacing: 0) {
                miniStat("流水", "\(txns.count)")
                miniStat("账户", "\(accounts.count)")
                miniStat("分类", "\(categories.count)")
            }
            .padding(.vertical, 12)

            CardDivider(leading: 0)

            HStack(spacing: 0) {
                miniStat("标签", "\(tags.count)")
                miniStat("周期", "\(rules.count)")
                miniStat("应收应付", "\(debts.count)")
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    private func miniStat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 备份

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "备份")

            FormCard {
                NavRow(
                    title: "上次备份",
                    subtitle: lastBackup == nil ? "还没备份过，建议现在就存一份" : nil,
                    value: lastBackup.map { DateText.stamp($0) } ?? "无",
                    showsChevron: false
                )

                CardDivider()

                VStack(spacing: 8) {
                    if let backupURL {
                        ShareLink(item: backupURL) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("保存备份文件")
                                    .font(.system(size: 15, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.primary)
                            )
                        }
                        .pressable()

                        Button {
                            self.backupURL = nil
                        } label: {
                            Text("重新生成")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(height: 26)
                        }
                        .buttonStyle(.plain)
                    } else {
                        FillButton(title: "生成备份文件", symbol: "externaldrive.badge.checkmark") {
                            makeBackup()
                        }
                    }
                }
                .padding(12)
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 已生成的备份文件

    private var fileCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "备份文件")

            FormCard {
                if files.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textTertiary)
                        Text("还没有备份文件")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                    }
                    .padding(12)
                } else {
                    ForEach(files, id: \.self) { url in
                        ShareLink(item: url) {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.primary)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(url.lastPathComponent)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(stampText(url)) · \(BackupService.sizeText(of: url))")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                Spacer(minLength: 6)
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if url != files.last {
                            CardDivider(leading: 44)
                        }
                    }
                }

                CardDivider(leading: 0)

                HStack(spacing: 6) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    Text("在「文件」App → 我的 iPhone → 小账 里")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 恢复

    private var restoreCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "恢复")

            FormCard {
                if let picked {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.primary)
                            Text(pickedName)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }
                        Text("备份时间 \(DateText.stamp(picked.exportedAt)) · 流水 \(picked.txns.count) 笔 · 账户 \(picked.accounts.count) 个 · 分类 \(picked.categories.count) 个")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)

                    CardDivider()

                    HStack(spacing: 6) {
                        ForEach(0..<2, id: \.self) { index in
                            let item: BackupService.Mode = index == 0 ? .merge : .replace
                            Button {
                                mode = item
                            } label: {
                                Text(index == 0 ? "合并（保留现有）" : "覆盖（清空后写入）")
                                    .font(.system(size: 12.5, weight: mode == item ? .medium : .regular))
                                    .foregroundStyle(mode == item ? Theme.onSelected : Theme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(mode == item ? Theme.selectedFill : Theme.chip)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)

                    CardDivider()

                    VStack(spacing: 8) {
                        FillButton(
                            title: restoring ? "正在写入…" : "开始恢复",
                            symbol: restoring ? nil : "arrow.down.doc",
                            enabled: !restoring
                        ) {
                            if mode == .replace {
                                showReplaceConfirm = true
                            } else {
                                runRestore()
                            }
                        }

                        Button {
                            self.picked = nil
                            resultText = nil
                        } label: {
                            Text("换一个文件")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(height: 26)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                } else {
                    VStack(spacing: 8) {
                        FillButton(title: "选择备份文件", symbol: "doc.badge.plus") {
                            picking = true
                        }
                        Text("支持小账导出的 .json 备份")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(12)
                }

                if let resultText {
                    CardDivider()
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.income)
                        Text(resultText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
            }
        }
        .padding(.horizontal, Theme.cardMargin)
    }

    // MARK: - 动作

    private func makeBackup() {
        do {
            let doc = BackupService.makeDocument(context: context)
            backupURL = try BackupService.write(doc)
            reloadFiles()
            toast = "备份已生成"
        } catch {
            toast = "生成失败，请重试"
        }
    }

    private func reloadFiles() {
        files = BackupService.existing()
    }

    private func stampText(_ url: URL) -> String {
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        return DateText.stamp(date)
    }

    private func handlePick(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let doc = try BackupService.read(url: url)
                picked = doc
                pickedName = url.lastPathComponent
                resultText = nil
                mode = .merge
            } catch {
                picked = nil
                toast = "这个文件读不出来，确认是小账的备份"
            }
        case .failure:
            toast = "没能打开文件"
        }
    }

    private func runRestore() {
        guard let doc = picked else { return }
        restoring = true
        do {
            let result = try BackupService.restore(doc, mode: mode, context: context)
            resultText = result.summary
            toast = "恢复了 \(result.inserted) 条记录"
        } catch {
            toast = "恢复失败，数据未改动"
        }
        restoring = false
    }
}
