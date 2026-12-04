import SwiftUI
import SwiftData

/// 一二级分类选择面板：左边一级分类，右边二级分类（小星记账同款）
struct CategoryPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let kind: TxnKind
    let selectedID: UUID?
    var onPick: (Category) -> Void

    @Query private var categories: [Category]

    @State private var majorID: UUID?
    @State private var search = ""
    @State private var showSearch = false
    @State private var hint: String?

    @State private var addTarget: AddTarget?
    @State private var newName = ""

    private enum AddTarget: Identifiable {
        case child(UUID)
        case major

        var id: String {
            switch self {
            case .child(let id): return id.uuidString
            case .major: return "major"
            }
        }
    }

    // MARK: - 数据

    private var active: [Category] {
        categories
            .filter { $0.kindRaw == kind.rawValue && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    private var majors: [Category] {
        active.filter { $0.parentID == nil }
    }

    private var currentMajor: Category? {
        majors.first { $0.id == majorID } ?? majors.first
    }

    /// 当前一级下的二级；没有二级时把一级本身当可选项
    private var children: [Category] {
        guard let major = currentMajor else { return [] }
        let list = active.filter { $0.parentID == major.id }
        return list.isEmpty ? [major] : list
    }

    private var searchResults: [Category] {
        let keyword = search.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return [] }
        return active.filter { $0.name.localizedCaseInsensitiveContains(keyword) }
    }

    // MARK: - 视图

    var body: some View {
        VStack(spacing: 0) {
            topBar

            if showSearch {
                searchBar
            }

            HStack(spacing: 0) {
                majorColumn
                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 0.5)

                if showSearch && !search.isEmpty {
                    resultColumn
                } else {
                    childColumn
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.bg)
        .onAppear(perform: prepare)
        .alert(
            addTarget?.id == "major" ? "新增大类" : "新增分类",
            isPresented: Binding(
                get: { addTarget != nil },
                set: { if !$0 { addTarget = nil } }
            )
        ) {
            TextField("分类名称", text: $newName)
            Button("取消", role: .cancel) { newName = "" }
            Button("保存") { commitAdd() }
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
    }

    // MARK: - 顶栏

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

            Text(kind.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSearch.toggle()
                    if !showSearch { search = "" }
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                newName = ""
                addTarget = .child(currentMajor?.id ?? UUID())
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "分类管理"
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
            TextField("搜索分类", text: $search)
                .font(.system(size: 13))
                .textInputAutocapitalization(.never)
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.card))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    // MARK: - 一级列表

    private var majorColumn: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(majors) { major in
                        majorRow(major)
                    }
                }
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)

            Button {
                newName = ""
                addTarget = .major
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13))
                    Text("大类")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 104)
        .background(Theme.bg)
    }

    private func majorRow(_ major: Category) -> some View {
        let isSelected = currentMajor?.id == major.id

        return Button {
            withAnimation(.easeInOut(duration: 0.12)) {
                majorID = major.id
            }
        } label: {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isSelected ? Theme.primary : .clear)
                    .frame(width: 3, height: 14)
                    .padding(.leading, 2)

                Text(major.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.leading, 10)

                Spacer(minLength: 4)
            }
            .frame(height: 46)
            .background(isSelected ? Theme.bg : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 二级列表

    private var childColumn: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(children) { child in
                    childRow(child)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
    }

    private func childRow(_ category: Category) -> some View {
        let isSelected = selectedID == category.id

        return Button {
            onPick(category)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                CategoryIcon(symbol: category.iconName, pair: category.pair, size: 18)

                Text(category.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var resultColumn: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(searchResults) { item in
                    childRow(item)
                }
                if searchResults.isEmpty {
                    Text("没找到相关分类")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 30)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
    }

    // MARK: - 动作

    private func prepare() {
        guard majorID == nil else { return }
        if let selected = active.first(where: { $0.id == selectedID }) {
            majorID = selected.parentID ?? selected.id
        } else {
            majorID = majors.first?.id
        }
    }

    private func commitAdd() {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        defer {
            newName = ""
            addTarget = nil
        }
        guard !trimmed.isEmpty else { return }

        switch addTarget {
        case .major:
            let major = Category(
                name: trimmed,
                kind: kind,
                iconName: "circle.fill",
                colorHex: TypePair.at(10).hexFallback,
                pairIndex: 10,
                sortIndex: (majors.map(\.sortIndex).max() ?? 0) + 1
            )
            context.insert(major)
            try? context.save()
            majorID = major.id
        case .child(let parentID):
            guard let parent = active.first(where: { $0.id == parentID }) else { return }
            let child = Category(
                name: trimmed,
                kind: kind,
                iconName: parent.iconName,
                colorHex: parent.colorHex,
                pairIndex: parent.pairIndex,
                sortIndex: (children.map(\.sortIndex).max() ?? 0) + 1,
                parentID: parent.id
            )
            context.insert(child)
            try? context.save()
        case .none:
            break
        }
    }
}
