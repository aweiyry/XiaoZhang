import SwiftUI
import SwiftData

/// 分类管理：一二级分类的查看、新增、改名、归档
struct CategoryManageView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @Query private var categories: [Category]
    @Query(filter: #Predicate<Txn> { !$0.isDeleted }) private var txns: [Txn]

    @State private var kind: TxnKind = .expense
    @State private var expanded: Set<UUID> = []
    @State private var prompt: NamePrompt?
    @State private var archiving: Category?
    @State private var toast: String?

    // MARK: - 数据

    private var majors: [Category] {
        categories
            .filter { $0.kindRaw == kind.rawValue && $0.parentID == nil && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    private func children(of major: Category) -> [Category] {
        categories
            .filter { $0.parentID == major.id && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// 每个分类被多少笔流水用到（算一次，别在行里重复过滤）
    private var usage: [UUID: Int] {
        var map: [UUID: Int] = [:]
        for txn in txns {
            guard let id = txn.categoryID else { continue }
            map[id, default: 0] += 1
        }
        return map
    }

    private func count(of major: Category, usage map: [UUID: Int]) -> Int {
        (map[major.id] ?? 0) + children(of: major).reduce(0) { $0 + (map[$1.id] ?? 0) }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar
            kindSwitch

            ScrollView {
                LazyVStack(spacing: 10) {
                    let map = usage

                    ForEach(majors) { major in
                        majorCard(major, usage: map)
                    }

                    Button {
                        prompt = NamePrompt(
                            title: "新增\(kind.title)一级分类",
                            placeholder: "分类名，例如 宠物医疗",
                            text: ""
                        ) { name in
                            addMajor(name)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("新增一级分类")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Theme.card)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                                .stroke(Theme.primary.opacity(0.3), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                        }
                    }
                    .pressable()

                    Text("归档的分类不再出现在记账选择器里，已经用它的历史流水不受影响。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)

                    Color.clear.frame(height: 24)
                }
                .padding(.horizontal, Theme.cardMargin)
                .padding(.top, 10)
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.bg)
        .overlay(alignment: .top) { toastView }
        .sheet(item: $prompt) { item in
            NamePromptSheet(prompt: item)
        }
        .alert(
            "归档「\(archiving?.name ?? "")」？",
            isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } })
        ) {
            Button("取消", role: .cancel) { archiving = nil }
            Button("归档", role: .destructive) { archive() }
        } message: {
            Text("归档后记账时选不到它，历史流水仍然保留原名。")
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

            Text("分类管理")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Color.clear.frame(width: 34, height: 34)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.toolbarHeight)
    }

    private var kindSwitch: some View {
        HStack(spacing: 6) {
            ForEach([TxnKind.expense, TxnKind.income], id: \.rawValue) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) { kind = item }
                } label: {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: kind == item ? .semibold : .regular))
                        .foregroundStyle(kind == item ? Theme.onSelected : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(kind == item ? Theme.selectedFill : Theme.chip)
                        )
                }
                .buttonStyle(.plain)
            }

            Text("\(majors.count) 个一级 · \(categories.filter { $0.kindRaw == kind.rawValue && $0.parentID != nil && !$0.isArchived }.count) 个二级")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
        }
        .padding(.horizontal, Theme.cardMargin)
        .padding(.bottom, 8)
    }

    private func majorCard(_ major: Category, usage map: [UUID: Int]) -> some View {
        let kids = children(of: major)
        let open = expanded.contains(major.id)

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    if open { expanded.remove(major.id) } else { expanded.insert(major.id) }
                }
            } label: {
                HStack(spacing: 10) {
                    CategoryIcon(symbol: major.iconName, pair: major.pair, size: 20)

                    Text(major.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)

                    Text("\(kids.count)")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Capsule().fill(Theme.chip))

                    Spacer()

                    Text("\(count(of: major, usage: map)) 笔")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.hairline)
                        .rotationEffect(.degrees(open ? 0 : -90))
                }
                .padding(.horizontal, 12)
                .frame(height: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    prompt = NamePrompt(title: "重命名一级分类", placeholder: "新的名字", text: major.name) { name in
                        rename(major, to: name)
                    }
                } label: {
                    Label("重命名", systemImage: "pencil")
                }
                Button {
                    prompt = NamePrompt(title: "在「\(major.name)」下新增二级", placeholder: "二级分类名", text: "") { name in
                        addChild(name, under: major)
                    }
                } label: {
                    Label("新增二级分类", systemImage: "plus")
                }
                Button(role: .destructive) {
                    archiving = major
                } label: {
                    Label("归档", systemImage: "archivebox")
                }
            }

            if open {
                Rectangle()
                    .fill(Theme.divider)
                    .frame(height: 0.5)
                    .padding(.leading, 12)

                ForEach(kids) { child in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(child.pair.fg.opacity(0.5))
                            .frame(width: 5, height: 5)
                            .padding(.leading, 6)

                        Text(child.name)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textPrimary)

                        Spacer()

                        Text("\(map[child.id] ?? 0) 笔")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        prompt = NamePrompt(title: "重命名二级分类", placeholder: "新的名字", text: child.name) { name in
                            rename(child, to: name)
                        }
                    }
                    .contextMenu {
                        Button {
                            prompt = NamePrompt(title: "重命名二级分类", placeholder: "新的名字", text: child.name) { name in
                                rename(child, to: name)
                            }
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            archiving = child
                        } label: {
                            Label("归档", systemImage: "archivebox")
                        }
                    }
                }

                Button {
                    prompt = NamePrompt(title: "在「\(major.name)」下新增二级", placeholder: "二级分类名", text: "") { name in
                        addChild(name, under: major)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("新增二级")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .stroke(Theme.hairline.opacity(0.3), lineWidth: 0.5)
        }
    }

    private var toastView: some View {
        Group {
            if let toast {
                Text(toast)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Color.black.opacity(0.8))
                    .clipShape(Capsule())
                    .padding(.top, 8)
            }
        }
    }

    // MARK: - 动作

    private func addMajor(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard !majors.contains(where: { $0.name == trimmed }) else {
            flash("已经有叫「\(trimmed)」的分类了")
            return
        }
        let pairIndex = (majors.map(\.pairIndex).max() ?? 0) % 14 + 1
        let category = Category(
            name: trimmed,
            kind: kind,
            iconName: "circle.fill",
            colorHex: TypePair.at(pairIndex).hexFallback,
            pairIndex: pairIndex,
            sortIndex: (majors.map(\.sortIndex).max() ?? 0) + 1
        )
        context.insert(category)
        try? context.save()
        flash("已新增「\(trimmed)」")
    }

    private func addChild(_ name: String, under major: Category) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let kids = children(of: major)
        guard !kids.contains(where: { $0.name == trimmed }) else {
            flash("「\(major.name)」下已经有「\(trimmed)」了")
            return
        }
        let child = Category(
            name: trimmed,
            kind: kind,
            iconName: major.iconName,
            colorHex: major.colorHex,
            pairIndex: major.pairIndex,
            sortIndex: (kids.map(\.sortIndex).max() ?? 0) + 1,
            parentID: major.id
        )
        context.insert(child)
        try? context.save()
        expanded.insert(major.id)
        flash("已新增「\(trimmed)」")
    }

    private func rename(_ category: Category, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != category.name else { return }
        category.name = trimmed
        try? context.save()
        flash("已改名为「\(trimmed)」")
    }

    private func archive() {
        guard let target = archiving else { return }
        target.isArchived = true
        // 一级分类归档时，下面的二级一起收起来
        for child in children(of: target) { child.isArchived = true }
        try? context.save()
        archiving = nil
        flash("已归档「\(target.name)」")
    }

    private func flash(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeIn(duration: 0.2)) { toast = nil }
        }
    }
}

// MARK: - 输入弹层

struct NamePrompt: Identifiable {
    let id = UUID()
    let title: String
    let placeholder: String
    let text: String
    var onCommit: (String) -> Void
}

private struct NamePromptSheet: View {
    @Environment(\.dismiss) private var dismiss

    let prompt: NamePrompt
    @State private var text: String
    @FocusState private var focused: Bool

    init(prompt: NamePrompt) {
        self.prompt = prompt
        _text = State(initialValue: prompt.text)
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(prompt.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            TextField(prompt.placeholder, text: $text)
                .font(.system(size: 15))
                .focused($focused)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.chip)
                )
                .submitLabel(.done)
                .onSubmit { commit() }

            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Theme.chip)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    commit()
                } label: {
                    Text("保存")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(text.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.hairline : Theme.primary)
                        )
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .presentationDetents([.height(240)])
        .presentationBackground(Theme.card)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focused = true }
        }
    }

    private func commit() {
        let value = text.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        prompt.onCommit(value)
        dismiss()
    }
}

#Preview {
    CategoryManageView()
        .modelContainer(for: [Category.self, Txn.self, Account.self], inMemory: true)
}
