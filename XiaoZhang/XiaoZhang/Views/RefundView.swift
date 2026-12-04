import SwiftUI
import SwiftData

/// 退款页：把某笔支出的钱退回来，余额加、支出抵减
struct RefundView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    /// 从哪笔支出发起的退款，可为空（手动记一笔退款）
    let source: Txn?

    @Query private var accounts: [Account]
    /// 已经退过多少要算出来，否则同一笔支出能反复退全额
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]

    @State private var amountText = ""
    @State private var accountID: UUID?
    @State private var date = Date()
    @State private var note = ""
    @State private var lockAccount = false
    @State private var picker: PickerKind?
    @State private var showAmountInput = false
    @State private var amountInput = ""
    @State private var showNote = false
    @State private var hint: String?
    @State private var saveError: String?

    private enum PickerKind: String, Identifiable {
        case date, time
        var id: String { rawValue }
    }

    private var sortedAccounts: [Account] {
        accounts.filter { !$0.isArchived }.sorted { $0.sortIndex < $1.sortIndex }
    }

    private var amountValue: Double { Double(amountText) ?? 0 }
    private var amountDisplay: String { amountText.isEmpty ? "0.00" : amountText }

    /// 这笔支出已经退回来的总额
    private var refundedAlready: Double {
        guard let source else { return 0 }
        return txns.filter { $0.refundOfID == source.id }.reduce(0) { $0 + $1.amount }
    }

    /// 还能退多少：原额减去已退，退超了就不让存
    private var refundable: Double {
        guard let source else { return .greatestFiniteMagnitude }
        return max(source.amount - refundedAlready, 0)
    }

    private var overLimit: Bool {
        source != nil && amountValue > refundable + 0.005
    }

    private var canSave: Bool { amountValue > 0 && accountID != nil && !overLimit }

    private var accountName: String {
        sortedAccounts.first { $0.id == accountID }?.name ?? "选择账户"
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar

            VStack(spacing: 2) {
                Text("退款金额")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)

                Button {
                    amountInput = amountText
                    showAmountInput = true
                } label: {
                    Text(amountDisplay)
                        .font(.system(size: 32, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if source != nil {
                    Text(limitText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(overLimit ? Theme.expense : Theme.textTertiary)
                        .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
            .padding(.bottom, 18)

            formCard

            lockRow

            Spacer(minLength: 0)

            keypad
        }
        .background(Theme.bg)
        .onAppear(perform: prepare)
        .sheet(isPresented: $showAmountInput) {
            AmountInputSheet(text: $amountInput) { value in
                amountText = value
            }
        }
        .sheet(item: $picker) { kind in
            pickerSheet(kind)
        }
        .alert("备注", isPresented: $showNote) {
            TextField("填点说明", text: $note)
            Button("取消", role: .cancel) {}
            Button("好") {}
        }
        .alert(
            "还在做",
            isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } }),
            presenting: hint
        ) { _ in
            Button("知道了", role: .cancel) { hint = nil }
        } message: { title in
            Text("「\(title)」下一版补上。")
        }
        .alert(
            "保存失败",
            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } }),
            presenting: saveError
        ) { _ in
            Button("知道了", role: .cancel) { saveError = nil }
        } message: { text in
            Text(text)
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)

            Text("退款")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - 表单

    private var formCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("转入账户")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()

                Menu {
                    ForEach(sortedAccounts) { account in
                        Button(account.name) { accountID = account.id }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(accountName)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(lockAccount)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)

            divider

            formRow("退款日期", value: dateText) {
                picker = .date
            }

            divider

            formRow("退款时间", value: DateText.clock(date)) {
                picker = .time
            }

            divider

            formRow("备注", value: note.isEmpty ? "" : note) {
                showNote = true
            }
        }
        .background(Theme.card)
    }

    private func formRow(_ title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)

                Spacer()

                if !value.isEmpty {
                    Text(value)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var lockRow: some View {
        HStack(spacing: 8) {
            Button {
                lockAccount.toggle()
            } label: {
                Image(systemName: lockAccount ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(lockAccount ? Theme.primary : Theme.textTertiary)
            }
            .buttonStyle(.plain)

            Text("锁定退款转入账户")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textPrimary)

            Button {
                hint = "锁定说明"
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 14)
    }

    private func pickerSheet(_ kind: PickerKind) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") { picker = nil }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(kind == .date ? "退款日期" : "退款时间")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("确定") { picker = nil }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.primary)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            DatePicker(
                "",
                selection: $date,
                displayedComponents: kind == .date ? .date : .hourAndMinute
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            Spacer(minLength: 0)
        }
        .presentationDetents([.height(300)])
        .background(Theme.bg)
    }

    // MARK: - 键盘

    private var keypad: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(spacing: 6) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { key in
                            keyButton(key)
                        }
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        picker = .date
                    } label: {
                        Image(systemName: "calendar")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
                    }
                    .buttonStyle(.plain)

                    keyButton("0")
                    keyButton(".")
                }
            }

            VStack(spacing: 6) {
                Image(systemName: "delete.left")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(hex: "#8E5F86"))
                    .frame(width: 62, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#F7E3F1")))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onTapGesture {
                        if !amountText.isEmpty { amountText.removeLast() }
                    }

                Text("清空")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.primaryDeep)
                    .frame(width: 62, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#E7EEF9")))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onTapGesture { amountText = "" }

                Button {
                    save()
                } label: {
                    Text("保存")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.primaryDeep)
                        .frame(width: 62, height: 96)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.primarySoft))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.55)
            }
        }
        .frame(height: 44 * 4 + 18)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Theme.bg)
    }

    private func keyButton(_ key: String) -> some View {
        Text(key)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture { tap(key) }
    }

    private func tap(_ key: String) {
        if key == "." {
            guard !amountText.contains(".") else { return }
            amountText = amountText.isEmpty ? "0." : amountText + "."
            return
        }
        guard let dot = amountText.firstIndex(of: ".") else {
            if amountText == "0" {
                amountText = key
            } else if amountText.count < 9 {
                amountText += key
            }
            return
        }
        guard amountText.distance(from: dot, to: amountText.endIndex) <= 2 else { return }
        amountText += key
    }

    // MARK: - 动作

    private func prepare() {
        guard accountID == nil else { return }
        accountID = source?.accountID ?? sortedAccounts.first?.id
        if let source {
            // 预填「还能退多少」，不是原始全额——同一笔支出退第二次时不会又填一次原额
            amountText = refundable > 0 ? String(format: "%.2f", refundable) : ""
            note = source.note
        }
    }

    /// 金额下方那行提示
    private var limitText: String {
        if refundedAlready > 0 {
            return overLimit
                ? "超过可退金额，最多还能退 \(refundable.money)"
                : "最多可退 \(refundable.money)（已退 \(refundedAlready.money)）"
        }
        return overLimit ? "超过原支出，最多可退 \(refundable.money)" : "最多可退 \(refundable.money)"
    }

    private func save() {
        guard canSave, let accountID else { return }

        let refund = Txn(
            amount: amountValue,
            kind: .refund,
            date: date,
            note: note,
            accountID: accountID,
            categoryID: source?.categoryID,
            refundOfID: source?.id
        )
        // 原支出不计入余额时，退款也不能单方面往账户里加钱
        if let source {
            refund.countsInBalance = source.countsInBalance
        }
        context.insert(refund)

        do {
            try context.save()
            dismiss()
        } catch {
            // 存不进去就把这条撤掉，别留一条只在内存里的假账
            context.delete(refund)
            saveError = "这笔退款没有写进账本：\(error.localizedDescription)"
        }
    }
}
