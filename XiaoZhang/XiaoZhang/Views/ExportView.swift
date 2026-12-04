import SwiftUI
import SwiftData
import UIKit

/// 导出（原始 APK 的 setting_export_fragment）
/// 选范围 → 预览条数与合计 → 生成 CSV → 系统分享。
struct ExportView: View {
    @Environment(\.dismiss) private var dismiss

    @Query(filter: #Predicate<Txn> { !$0.isDeleted }, sort: \Txn.date, order: .reverse)
    private var allTxns: [Txn]

    @Query private var categories: [Category]
    @Query private var accounts: [Account]
    @Query private var tags: [Tag]

    @State private var range: RangeOption = .thisMonth
    @State private var includeDeleted = false
    @State private var fileURL: URL?
    @State private var toast: String?

    @Query(filter: #Predicate<Txn> { $0.isDeleted }, sort: \Txn.date, order: .reverse)
    private var deletedTxns: [Txn]

    private var calendar: Calendar { Calendar.current }

    enum RangeOption: String, CaseIterable, Identifiable {
        case thisMonth, thisYear, all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .thisMonth: return "本月"
            case .thisYear: return "今年"
            case .all: return "全部"
            }
        }
    }

    // MARK: - 数据

    private var source: [Txn] {
        includeDeleted ? allTxns + deletedTxns : allTxns
    }

    private var startDate: Date? {
        let now = Date()
        switch range {
        case .thisMonth:
            return calendar.date(from: calendar.dateComponents([.year, .month], from: now))
        case .thisYear:
            return calendar.date(from: calendar.dateComponents([.year], from: now))
        case .all:
            return nil
        }
    }

    private var picked: [Txn] {
        let start = startDate
        return source
            .filter { txn in
                guard let start else { return true }
                return txn.date >= start
            }
            .sorted { $0.date < $1.date }
    }

    private var totalExpense: Double {
        picked.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
    }

    private var totalIncome: Double {
        picked.filter { $0.kind == .income || $0.kind == .refund }.reduce(0) { $0 + $1.amount }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(spacing: 12) {
                    rangeCard
                    optionCard
                    previewCard

                    Text("导出的文件是 UTF-8 CSV，可直接用 Excel、Numbers 或 WPS 打开。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)

                    Color.clear.frame(height: 20)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)

            bottomBar
        }
        .background(Theme.bg)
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

            Text("导出明细")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Color.clear.frame(width: 34, height: 34)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    private var rangeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeader(title: "导出范围")

            HStack(spacing: 6) {
                ForEach(RangeOption.allCases) { item in
                    Button {
                        range = item
                    } label: {
                        Text(item.title)
                            .font(.system(size: 13, weight: range == item ? .medium : .regular))
                            .foregroundStyle(range == item ? Theme.onSelected : Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(range == item ? Theme.selectedFill : Theme.chip)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var optionCard: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("包含回收站里的记录")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textPrimary)
                    Text("已删除的流水会多带一列「已删除」标记")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                Toggle("", isOn: $includeDeleted)
                    .labelsHidden()
                    .tint(Theme.primary)
            }
            .padding(.horizontal, 12)
            .frame(height: 58)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var previewCard: some View {
        VStack(spacing: 0) {
            infoRow("明细条数", "\(picked.count) 笔")
            divider
            infoRow("支出合计", totalExpense.money, tone: Theme.expense)
            divider
            infoRow("收入合计", totalIncome.money, tone: Theme.income)
            divider
            infoRow("列数", "11 列")
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let fileURL {
                ShareLink(item: fileURL) {
                    Text("分享 CSV 文件")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.primary))
                }
                .pressable()
            } else {
                Button {
                    makeFile()
                } label: {
                    Text("生成 CSV")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.primary))
                }
                .pressable()
                .disabled(picked.isEmpty)
                .opacity(picked.isEmpty ? 0.5 : 1)
            }

            if fileURL != nil {
                Button {
                    fileURL = nil
                } label: {
                    Text("重新生成")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(height: 36)
                }
                .pressable()
            }
        }
        .padding(.horizontal, Theme.cardMargin)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.bg)
    }

    private func infoRow(_ label: String, _ value: String, tone: Color = Theme.textPrimary) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textTertiary)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(tone)
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 12)
    }

    // MARK: - 生成

    private func makeFile() {
        guard !picked.isEmpty else {
            flash("这个范围内没有记录")
            return
        }

        var lines: [String] = []
        lines.append("日期,时间,类型,一级分类,二级分类,金额,账户,目标账户,备注,标签,已删除")

        let stampFormatter = DateFormatter()
        stampFormatter.locale = Locale(identifier: "en_US_POSIX")
        stampFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.dateFormat = "HH:mm"

        for txn in picked {
            let category = categories.first { $0.id == txn.categoryID }
            let parent = category?.parentID.flatMap { id in categories.first { $0.id == id } }
            let tagNames = tags.filter { txn.tagIDs.contains($0.id) }.map(\.name).joined(separator: "/")

            let fields = [
                stampFormatter.string(from: txn.date),
                timeFormatter.string(from: txn.date),
                txn.kind.title,
                parent?.name ?? "",
                category?.name ?? "",
                String(format: "%.2f", txn.amount),
                accounts.first { $0.id == txn.accountID }?.name ?? "",
                txn.targetAccountID.flatMap { id in accounts.first { $0.id == id }?.name } ?? "",
                txn.note,
                tagNames,
                txn.isDeleted ? "是" : ""
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }

        // BOM 让 Excel 正确识别 UTF-8
        let csv = "\u{FEFF}" + lines.joined(separator: "\r\n")
        let name = fileName
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)

        do {
            try csv.data(using: .utf8)?.write(to: url)
            fileURL = url
            flash("已生成 \(name)")
        } catch {
            flash("生成失败，请重试")
        }
    }

    private var fileName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let suffix: String
        switch range {
        case .thisMonth:
            formatter.dateFormat = "yyyyMM"
            suffix = formatter.string(from: Date())
        case .thisYear:
            formatter.dateFormat = "yyyy"
            suffix = formatter.string(from: Date())
        case .all:
            suffix = "all"
        }
        return "小账明细-\(suffix).csv"
    }

    /// CSV 转义：含逗号、引号、换行时用双引号包起来
    private func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return value
    }

    private func flash(_ text: String) {
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            withAnimation(.easeOut(duration: 0.2)) { toast = nil }
        }
    }
}
