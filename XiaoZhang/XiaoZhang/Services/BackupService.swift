import Foundation
import SwiftData

// MARK: - 备份文件格式
//
// 一份 JSON 存全库：账户、分类、标签、流水、周期规则、应收应付。
// 不用 SwiftData 的 store 文件直接拷贝——那种格式跟系统版本绑，
// 换机器、换系统容易打不开；JSON 十年后还能读。

struct BackupDocument: Codable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var appVersion: String = "1.0.0"

    var accounts: [AccountRow] = []
    var categories: [CategoryRow] = []
    var tagGroups: [TagGroupRow] = []
    var tags: [TagRow] = []
    var txns: [TxnRow] = []
    var recurring: [RecurringRow] = []
    var debts: [DebtRow] = []

    struct AccountRow: Codable {
        var id: UUID
        var name: String
        var kindRaw: String
        var initialBalance: Double
        var iconName: String
        var colorHex: String
        var sortIndex: Int
        var isArchived: Bool
        var includeInAssets: Bool
        var hideWhenZero: Bool
        var note: String
        var cardNumber: String
        var extraInfo: String
        var currency: String
    }

    struct CategoryRow: Codable {
        var id: UUID
        var name: String
        var kindRaw: String
        var iconName: String
        var colorHex: String
        var pairIndex: Int
        var sortIndex: Int
        var isArchived: Bool
        var parentID: UUID?
    }

    struct TagGroupRow: Codable {
        var id: UUID
        var name: String
        var sortIndex: Int
        var isArchived: Bool
    }

    struct TagRow: Codable {
        var id: UUID
        var name: String
        var groupID: UUID
        var colorHex: String
        var sortIndex: Int
        var isArchived: Bool
    }

    struct TxnRow: Codable {
        var id: UUID
        var amount: Double
        var kindRaw: String
        var date: Date
        var note: String
        var accountID: UUID
        var targetAccountID: UUID?
        var categoryID: UUID?
        var createdAt: Date
        var refundOfID: UUID?
        var isDeleted: Bool
        var deletedAt: Date?
        var tagStorage: String
        var reimburseRaw: String
        var reimburseNote: String
        var reimbursedAt: Date?
        /// 可选：老备份里没有这个字段，缺省按「计入余额」处理
        var countsInBalance: Bool?
        /// 可选：优惠金额，缺省 0
        var discount: Double?
        /// 可选：是否已付款，缺省 true
        var isPaid: Bool?
        /// 可选：是否计入收支统计，缺省 true
        var countsInStats: Bool?
    }

    struct RecurringRow: Codable {
        var id: UUID
        var amount: Double
        /// 可选：老备份里没有这个字段，缺省按固定金额处理
        var amountModeRaw: String?
        var kindRaw: String
        var categoryID: UUID?
        var accountID: UUID?
        var targetAccountID: UUID?
        var note: String
        var freqRaw: String
        var weekday: Int
        var dayOfMonth: Int
        var startDate: Date
        var isPaused: Bool
        var lastRun: Date?
        var createdAt: Date
    }

    struct DebtRow: Codable {
        var id: UUID
        var directionRaw: String
        var person: String
        var amount: Double
        var settledAmount: Double
        var date: Date
        var dueDate: Date?
        var isSettled: Bool
        var note: String
        var createdAt: Date
    }
}

// MARK: - 生成 / 读取 / 写回

enum BackupService {

    static let fileNamePrefix = "小账备份"

    // MARK: 生成

    static func makeDocument(context: ModelContext) -> BackupDocument {
        var doc = BackupDocument()
        doc.exportedAt = Date()
        doc.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.6"

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        doc.accounts = accounts.map { item in
            BackupDocument.AccountRow(
                id: item.id,
                name: item.name,
                kindRaw: item.kindRaw,
                initialBalance: item.initialBalance,
                iconName: item.iconName,
                colorHex: item.colorHex,
                sortIndex: item.sortIndex,
                isArchived: item.isArchived,
                includeInAssets: item.includeInAssets,
                hideWhenZero: item.hideWhenZero,
                note: item.note,
                cardNumber: item.cardNumber,
                extraInfo: item.extraInfo,
                currency: item.currency
            )
        }

        let categories = (try? context.fetch(FetchDescriptor<Category>())) ?? []
        doc.categories = categories.map { item in
            BackupDocument.CategoryRow(
                id: item.id,
                name: item.name,
                kindRaw: item.kindRaw,
                iconName: item.iconName,
                colorHex: item.colorHex,
                pairIndex: item.pairIndex,
                sortIndex: item.sortIndex,
                isArchived: item.isArchived,
                parentID: item.parentID
            )
        }

        let groups = (try? context.fetch(FetchDescriptor<TagGroup>())) ?? []
        doc.tagGroups = groups.map { item in
            BackupDocument.TagGroupRow(
                id: item.id,
                name: item.name,
                sortIndex: item.sortIndex,
                isArchived: item.isArchived
            )
        }

        let tags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        doc.tags = tags.map { item in
            BackupDocument.TagRow(
                id: item.id,
                name: item.name,
                groupID: item.groupID,
                colorHex: item.colorHex,
                sortIndex: item.sortIndex,
                isArchived: item.isArchived
            )
        }

        let txns = (try? context.fetch(FetchDescriptor<Txn>())) ?? []
        doc.txns = txns.map { item in
            BackupDocument.TxnRow(
                id: item.id,
                amount: item.amount,
                kindRaw: item.kindRaw,
                date: item.date,
                note: item.note,
                accountID: item.accountID,
                targetAccountID: item.targetAccountID,
                categoryID: item.categoryID,
                createdAt: item.createdAt,
                refundOfID: item.refundOfID,
                isDeleted: item.isDeleted,
                deletedAt: item.deletedAt,
                tagStorage: item.tagStorage ?? "",
                reimburseRaw: item.reimburseRaw,
                reimburseNote: item.reimburseNote,
                reimbursedAt: item.reimbursedAt,
                countsInBalance: item.countsInBalance,
                discount: item.discount,
                isPaid: item.isPaid,
                countsInStats: item.countsInStats
            )
        }

        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        doc.recurring = rules.map { item in
            BackupDocument.RecurringRow(
                id: item.id,
                amount: item.amount,
                amountModeRaw: item.amountModeRaw,
                kindRaw: item.kindRaw,
                categoryID: item.categoryID,
                accountID: item.accountID,
                targetAccountID: item.targetAccountID,
                note: item.note,
                freqRaw: item.freqRaw,
                weekday: item.weekday,
                dayOfMonth: item.dayOfMonth,
                startDate: item.startDate,
                isPaused: item.isPaused,
                lastRun: item.lastRun,
                createdAt: item.createdAt
            )
        }

        let debts = (try? context.fetch(FetchDescriptor<Debt>())) ?? []
        doc.debts = debts.map { item in
            BackupDocument.DebtRow(
                id: item.id,
                directionRaw: item.directionRaw,
                person: item.person,
                amount: item.amount,
                settledAmount: item.settledAmount,
                date: item.date,
                dueDate: item.dueDate,
                isSettled: item.isSettled,
                note: item.note,
                createdAt: item.createdAt
            )
        }

        return doc
    }

    static func write(_ doc: BackupDocument) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let data = try encoder.encode(doc)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let name = "\(fileNamePrefix)-\(formatter.string(from: doc.exportedAt)).json"
        // 存到「文稿」目录而不是 tmp：tmp 会被系统悄悄清掉，
        // 而且「文件」App 里看不到。放这里能直接翻到。
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)

        prune()
        UserDefaults.standard.set(doc.exportedAt.timeIntervalSince1970, forKey: lastBackupKey)
        return url
    }

    // MARK: 备份文件夹

    /// 「文件」App → 我的 iPhone → 小账
    static var folder: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return base ?? FileManager.default.temporaryDirectory
    }

    /// 现有备份，新的排前面
    static func existing() -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let all = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        return all
            .filter { $0.lastPathComponent.hasPrefix(fileNamePrefix) && $0.pathExtension == "json" }
            .sorted { lhs, rhs in
                let a = (try? lhs.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                let b = (try? rhs.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
                return a > b
            }
    }

    /// 只留最近 6 份，别让旧备份一直堆着占地方
    private static func prune(keeping limit: Int = 6) {
        let list = existing()
        guard list.count > limit else { return }
        for url in list.dropFirst(limit) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func sizeText(of url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }

    static func read(url: URL) throws -> BackupDocument {
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BackupDocument.self, from: data)
    }

    // MARK: 写回

    struct Result {
        var accounts = 0
        var categories = 0
        var tags = 0
        var txns = 0
        var recurring = 0
        var debts = 0
        var skipped = 0

        var inserted: Int { accounts + categories + tags + txns + recurring + debts }

        var summary: String {
            "流水 \(txns) 笔 · 账户 \(accounts) 个 · 分类 \(categories) 个" +
            (recurring > 0 ? " · 周期 \(recurring) 条" : "") +
            (debts > 0 ? " · 应收应付 \(debts) 笔" : "") +
            (skipped > 0 ? " · 跳过重复 \(skipped)" : "")
        }
    }

    enum Mode {
        /// 合并：已有的 id 跳过，只补新记录
        case merge
        /// 覆盖：先清空整库再写回
        case replace
    }

    @discardableResult
    static func restore(_ doc: BackupDocument, mode: Mode, context: ModelContext) throws -> Result {
        do {
            return try apply(doc, mode: mode, context: context)
        } catch {
            // 删除和写入必须在一次提交里完成。中途失败就把整批改动丢掉：
            // 删掉的、加上的都回滚，磁盘上还是恢复前的账本，
            // 界面这才有资格说「恢复失败，数据未改动」。
            context.rollback()
            throw error
        }
    }

    private static func apply(_ doc: BackupDocument, mode: Mode, context: ModelContext) throws -> Result {
        var result = Result()

        if mode == .replace {
            // 先删流水，再删挂在它上面的东西，最后删账户/分类。
            // 这里**故意不 save**：留到最后和写入一起提交，中途出错能整批回滚。
            for item in (try? context.fetch(FetchDescriptor<Txn>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<Debt>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<Tag>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<TagGroup>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<Category>())) ?? [] { context.delete(item) }
            for item in (try? context.fetch(FetchDescriptor<Account>())) ?? [] { context.delete(item) }
        }

        // 覆盖模式下整库刚被删干净，已有 id 一律视为不存在（不能依赖 fetch 是否含未提交的删除）
        let existingAccounts: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<Account>())) ?? []).map(\.id))
        let existingCategories: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<Category>())) ?? []).map(\.id))
        let existingGroups: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<TagGroup>())) ?? []).map(\.id))
        let existingTags: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<Tag>())) ?? []).map(\.id))
        let existingTxns: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<Txn>())) ?? []).map(\.id))
        let existingRules: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []).map(\.id))
        let existingDebts: Set<UUID> = mode == .replace ? [] : Set(((try? context.fetch(FetchDescriptor<Debt>())) ?? []).map(\.id))

        for row in doc.accounts where !existingAccounts.contains(row.id) {
            let item = Account(
                name: row.name,
                kind: AccountKind(rawValue: row.kindRaw) ?? .cash,
                initialBalance: row.initialBalance,
                iconName: row.iconName,
                colorHex: row.colorHex,
                sortIndex: row.sortIndex
            )
            item.id = row.id
            item.isArchived = row.isArchived
            item.includeInAssets = row.includeInAssets
            item.hideWhenZero = row.hideWhenZero
            item.note = row.note
            item.cardNumber = row.cardNumber
            item.extraInfo = row.extraInfo
            item.currency = row.currency
            context.insert(item)
            result.accounts += 1
        }
        result.skipped += doc.accounts.count - result.accounts

        for row in doc.categories where !existingCategories.contains(row.id) {
            let item = Category(
                name: row.name,
                kind: TxnKind(rawValue: row.kindRaw) ?? .expense,
                iconName: row.iconName,
                colorHex: row.colorHex,
                pairIndex: row.pairIndex,
                sortIndex: row.sortIndex,
                parentID: row.parentID
            )
            item.id = row.id
            item.isArchived = row.isArchived
            context.insert(item)
            result.categories += 1
        }
        result.skipped += doc.categories.count - result.categories

        for row in doc.tagGroups where !existingGroups.contains(row.id) {
            let item = TagGroup(name: row.name, sortIndex: row.sortIndex)
            item.id = row.id
            item.isArchived = row.isArchived
            context.insert(item)
        }

        for row in doc.tags where !existingTags.contains(row.id) {
            let item = Tag(name: row.name, groupID: row.groupID, colorHex: row.colorHex, sortIndex: row.sortIndex)
            item.id = row.id
            item.isArchived = row.isArchived
            context.insert(item)
            result.tags += 1
        }

        for row in doc.txns where !existingTxns.contains(row.id) {
            let item = Txn(
                amount: row.amount,
                kind: TxnKind(rawValue: row.kindRaw) ?? .expense,
                date: row.date,
                note: row.note,
                accountID: row.accountID,
                targetAccountID: row.targetAccountID,
                categoryID: row.categoryID,
                refundOfID: row.refundOfID
            )
            item.id = row.id
            item.createdAt = row.createdAt
            item.isDeleted = row.isDeleted
            item.deletedAt = row.deletedAt
            item.tagStorage = row.tagStorage
            item.reimburseRaw = row.reimburseRaw
            item.reimburseNote = row.reimburseNote
            item.reimbursedAt = row.reimbursedAt
            item.countsInBalance = row.countsInBalance ?? true
            item.discount = row.discount ?? 0
            item.isPaid = row.isPaid ?? true
            item.countsInStats = row.countsInStats ?? true
            context.insert(item)
            result.txns += 1
        }
        result.skipped += doc.txns.count - result.txns

        for row in doc.recurring where !existingRules.contains(row.id) {
            let item = RecurringRule(
                amount: row.amount,
                kind: TxnKind(rawValue: row.kindRaw) ?? .expense,
                categoryID: row.categoryID,
                accountID: row.accountID,
                targetAccountID: row.targetAccountID,
                note: row.note,
                freq: RecurFreq(rawValue: row.freqRaw) ?? .monthly,
                weekday: row.weekday,
                dayOfMonth: row.dayOfMonth,
                startDate: row.startDate
            )
            item.id = row.id
            item.amountModeRaw = row.amountModeRaw ?? RecurAmountMode.fixed.rawValue
            item.isPaused = row.isPaused
            item.lastRun = row.lastRun
            item.createdAt = row.createdAt
            context.insert(item)
            result.recurring += 1
        }

        for row in doc.debts where !existingDebts.contains(row.id) {
            let item = Debt(
                direction: DebtDirection(rawValue: row.directionRaw) ?? .receivable,
                person: row.person,
                amount: row.amount,
                date: row.date,
                dueDate: row.dueDate,
                note: row.note
            )
            item.id = row.id
            item.settledAmount = row.settledAmount
            item.isSettled = row.isSettled
            item.createdAt = row.createdAt
            context.insert(item)
            result.debts += 1
        }

        try context.save()
        return result
    }

    // MARK: 上次备份时间

    static let lastBackupKey = "xiaozhang.lastBackupAt"

    static var lastBackupAt: Date? {
        let stamp = UserDefaults.standard.double(forKey: lastBackupKey)
        guard stamp > 0 else { return nil }
        return Date(timeIntervalSince1970: stamp)
    }
}
