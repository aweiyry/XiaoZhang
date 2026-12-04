import SwiftUI
import SwiftData

/// 标签选择面板：单选 / 多选、分组、无标签、新增标签
struct TagPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let initialSelection: [UUID]
    var onDone: ([UUID]) -> Void

    @Query(sort: \TagGroup.sortIndex) private var groups: [TagGroup]
    @Query(sort: \Tag.sortIndex) private var allTags: [Tag]

    @State private var selection: [UUID] = []
    @State private var groupID: UUID?
    @State private var multiSelect = false
    @State private var hint: String?

    @State private var showAddTag = false
    @State private var showAddGroup = false
    @State private var draftName = ""

    private var activeGroups: [TagGroup] {
        groups.filter { !$0.isArchived }
    }

    private var currentGroup: TagGroup? {
        activeGroups.first { $0.id == groupID } ?? activeGroups.first
    }

    private var tags: [Tag] {
        guard let group = currentGroup else { return [] }
        return allTags
            .filter { $0.groupID == group.id && !$0.isArchived }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            modeSwitch

            Button {
                selection = []
            } label: {
                HStack {
                    Text("无标签")
                        .font(.system(size: 12.5))
                        .foregroundStyle(selection.isEmpty ? Theme.primary : Theme.textSecondary)
                    Spacer()
                    if selection.isEmpty {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.primary)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(Theme.divider)
                .frame(height: 0.5)

            HStack(spacing: 0) {
                groupColumn
                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 0.5)
                tagColumn
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.bg)
        .onAppear {
            selection = initialSelection
            groupID = activeGroups.first?.id
        }
        .onDisappear {
            onDone(selection)
        }
        .alert("新增标签", isPresented: $showAddTag) {
            TextField("标签名称", text: $draftName)
            Button("取消", role: .cancel) { draftName = "" }
            Button("保存") { addTag() }
        }
        .alert("新增分组", isPresented: $showAddGroup) {
            TextField("分组名称", text: $draftName)
            Button("取消", role: .cancel) { draftName = "" }
            Button("保存") { addGroup() }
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

            Text("标签")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            Spacer()

            Button {
                hint = "搜索标签"
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                draftName = ""
                showAddTag = true
            } label: {
                Image(systemName: "plus.circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)

            Button {
                hint = "标签管理"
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

    // MARK: - 单选 / 多选

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            modeItem("单选", active: !multiSelect) { multiSelect = false }
            modeItem("多选", active: multiSelect) { multiSelect = true }
        }
        .padding(2)
        .background(
            Capsule().fill(Theme.card)
                .overlay(Capsule().stroke(Theme.divider, lineWidth: 0.8))
        )
        .padding(.vertical, 6)
    }

    private func modeItem(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Theme.onSelected : Theme.textSecondary)
                .frame(width: 58, height: 26)
                .background(Capsule().fill(active ? Theme.selectedFill : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 分组

    private var groupColumn: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(activeGroups) { group in
                        groupRow(group)
                    }
                }
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)

            Button {
                draftName = ""
                showAddGroup = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13))
                    Text("分组")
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

    private func groupRow(_ group: TagGroup) -> some View {
        let isSelected = currentGroup?.id == group.id

        return Button {
            withAnimation(.easeInOut(duration: 0.12)) { groupID = group.id }
        } label: {
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isSelected ? Theme.primary : .clear)
                    .frame(width: 3, height: 14)
                    .padding(.leading, 2)

                Text(group.name)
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

    // MARK: - 标签

    private var tagColumn: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Button {
                    draftName = ""
                    showAddTag = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.primary)
                        Text("新增标签")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ForEach(tags) { tag in
                    tagRow(tag)
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity)
    }

    private func tagRow(_ tag: Tag) -> some View {
        let isSelected = selection.contains(tag.id)

        return Button {
            toggle(tag)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: tag.colorHex))
                    .frame(width: 6, height: 6)

                Text(tag.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? Theme.primary : Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 动作

    private func toggle(_ tag: Tag) {
        if multiSelect {
            if let index = selection.firstIndex(of: tag.id) {
                selection.remove(at: index)
            } else {
                selection.append(tag.id)
            }
        } else {
            selection = [tag.id]
            dismiss()
        }
    }

    private func addTag() {
        let trimmed = draftName.trimmingCharacters(in: .whitespaces)
        draftName = ""
        guard !trimmed.isEmpty, let group = currentGroup else { return }

        let tag = Tag(
            name: trimmed,
            groupID: group.id,
            colorHex: "#3F5C86",
            sortIndex: (tags.map(\.sortIndex).max() ?? -1) + 1
        )
        context.insert(tag)
        try? context.save()

        if !multiSelect { selection = [tag.id] }
    }

    private func addGroup() {
        let trimmed = draftName.trimmingCharacters(in: .whitespaces)
        draftName = ""
        guard !trimmed.isEmpty else { return }

        let group = TagGroup(
            name: trimmed,
            sortIndex: (activeGroups.map(\.sortIndex).max() ?? -1) + 1
        )
        context.insert(group)
        try? context.save()
        groupID = group.id
    }
}
