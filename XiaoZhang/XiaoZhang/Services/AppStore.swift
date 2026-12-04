import Foundation
import SwiftData

/// App 与快捷指令意图共用同一个 SwiftData 容器。
///
/// 意图是在后台被唤起的，拿不到界面里的 `@Environment(\.modelContext)`，
/// 所以必须有一条不依赖 UI 的取库路径。两边都从这里取，指向同一个
/// `Application Support/default.store`，避免出现「意图写了一个库、界面读另一个库」。
enum AppStore {

    static let container: ModelContainer = {
        if let container = make() {
            return container
        }

        // 旧库打不开（多半是升级时 schema 变多了）：
        // 先把旧文件整体挪到一边留证，再用空库起来，绝不直接覆盖掉。
        let movedTo = quarantineStoredFiles()
        if let container = make() {
            quarantineNote = movedTo
            UserDefaults.standard.set(movedTo ?? "", forKey: quarantineKey)
            return container
        }

        // 兜底：连新库都建不起来时退到内存库，至少界面能起来，不会一启动就崩
        let memory = ModelConfiguration(isStoredInMemoryOnly: true)
        return try! ModelContainer(
            for: Account.self, Category.self, Txn.self, Tag.self, TagGroup.self,
            RecurringRule.self, Debt.self,
            configurations: memory
        )
    }()

    static func newContext() -> ModelContext {
        ModelContext(container)
    }

    // MARK: - 建 / 挪

    private static func make() -> ModelContainer? {
        try? ModelContainer(
            for: Account.self, Category.self, Txn.self, Tag.self, TagGroup.self,
            RecurringRule.self, Debt.self
        )
    }

    static let quarantineKey = "xiaozhang.quarantinedStoreAt"

    /// 本次启动是否发生过「旧库被挪走」，RootView 起来后提示用户
    static var quarantineNote: String?

    private static var storeDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    }

    /// 把 default.store 及其 -shm / -wal 挪进一个带时间戳的子目录，返回新位置
    @discardableResult
    private static func quarantineStoredFiles() -> String? {
        guard let dir = storeDirectory else { return nil }
        let fm = FileManager.default
        let stamp = Int(Date().timeIntervalSince1970)
        let target = dir.appendingPathComponent("BrokenStore-\(stamp)", isDirectory: true)
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        var moved = 0
        for name in ["default.store", "default.store-shm", "default.store-wal"] {
            let from = dir.appendingPathComponent(name)
            guard fm.fileExists(atPath: from.path) else { continue }
            do {
                try fm.moveItem(at: from, to: target.appendingPathComponent(name))
                moved += 1
            } catch {
                // 挪不动就算了，交给下次启动再试
            }
        }
        guard moved > 0 else { return nil }
        return target.lastPathComponent
    }
}
