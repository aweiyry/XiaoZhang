import Foundation
import Combine

/// 一次截图识别结果在「确认面板」里的全部可编辑状态。
///
/// 为什么不再直接入库：双击背面时人还站在收银台前，识别总会有一两处偏差
/// （分类猜错、金额差手续费、备注带了商户全名）。先给一张可改的单据、
/// 确认后再落库，才不会让账本里堆满需要事后收拾的错账。
struct PendingDraft: Codable, Identifiable, Equatable {

    var id: UUID = UUID()

    var kindRaw: String = TxnKind.expense.rawValue
    /// 保留用户敲字的原始文本（"29.5"），不要提前格式化成 29.50，否则没法继续输入
    var amountText: String = ""

    var categoryID: UUID?
    var majorID: UUID?
    var accountID: UUID?
    var tagIDs: [UUID] = []

    var note: String = ""
    var date: Date = Date()

    /// 已收款 / 待收款（只影响这一单的展示语义）
    var received: Bool = true
    /// 计入收支统计
    var inStats: Bool = true

    // 识别出来的名字，用来在没有 id 时回查账本
    var categoryName: String = ""
    var accountName: String = ""

    /// 顶部那行「已识别 微信 收入 29.52 元」
    var banner: String = ""
    /// 来源：微信 / 支付宝 / 闲鱼
    var source: String = ""
    var orderID: String?
    var feeText: String?

    /// 点了「存成草稿」但还没确认
    var isDraft: Bool = false
    var createdAt: Date = Date()

    var kind: TxnKind {
        get { TxnKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var amount: Double { Double(amountText) ?? 0 }

    /// 从解析结果生成初始单据（账户 / 分类只带名字，id 由面板出现时按账本回查）
    static func make(from payment: ParsedPayment) -> PendingDraft {
        let head = PrefillResolver.draft(from: payment)
        var draft = PendingDraft()
        draft.kindRaw = head.kind.rawValue
        draft.amountText = head.amountText
        draft.note = head.note
        draft.date = payment.occurredAt ?? Date()
        draft.categoryName = head.categoryName
        draft.accountName = head.accountName
        draft.banner = head.banner
        draft.source = payment.scene.rawValue
        draft.orderID = payment.orderID
        draft.feeText = payment.fee.map { PrefillResolver.format($0) }
        return draft
    }
}

// MARK: - 待确认区

/// 内存 + 磁盘双份：快捷指令冷启动 App 时 `perform()` 可能先于界面订阅完成，
/// 只靠 `@Published` 会丢事件，所以同时落一份 UserDefaults，界面出现时再兜底取。
final class DraftStore: ObservableObject {

    static let shared = DraftStore()

    private let pendingKey = "xiaozhang.confirmDraft"
    private let busyKey = "xiaozhang.recognizingAt"

    /// 待确认的单据（面板关掉后会一直留着，首页显示「待确认」入口）
    @Published private(set) var pending: PendingDraft?
    /// 快捷指令正在识别：首页显示「正在识别截图」遮罩，避免只闪一下桌面
    @Published private(set) var recognizing = false
    /// 识别失败的说明，界面读走后置 nil
    @Published var errorText: String?

    private init() {
        pending = load()

        // 识别中标记带时间戳：App 被杀导致标记残留时，20 秒后自动失效
        if let stamp = UserDefaults.standard.object(forKey: busyKey) as? Double,
           Date().timeIntervalSince1970 - stamp < 20 {
            recognizing = true
        } else {
            UserDefaults.standard.removeObject(forKey: busyKey)
        }
    }

    // MARK: 单据

    @discardableResult
    func put(_ draft: PendingDraft) -> Bool {
        // 双击了两次（或同一张图被连读两遍）时只留一张单据，不让面板叠着弹两次
        if let old = load(),
           abs(old.amount - draft.amount) < 0.005,
           old.kindRaw == draft.kindRaw,
           old.note == draft.note,
           Date().timeIntervalSince(old.createdAt) < DuplicateGuard.softWindow {
            publish(old)
            return false
        }
        save(draft)
        publish(draft)
        noteHit()
        return true
    }

    /// 「存成草稿」：内容相同也照样覆盖（要更新 isDraft 与用户改过的字段）
    func update(_ draft: PendingDraft) {
        save(draft)
        publish(draft)
    }

    func clear() {
        UserDefaults.standard.removeObject(forKey: pendingKey)
        publish(nil)
    }

    // MARK: 识别中

    func beginRecognizing() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: busyKey)
        onMain { self.recognizing = true }
    }

    func endRecognizing() {
        UserDefaults.standard.removeObject(forKey: busyKey)
        onMain { self.recognizing = false }
    }

    func fail(_ message: String) {
        if Thread.isMainThread {
            errorText = message
        } else {
            DispatchQueue.main.async { self.errorText = message }
        }
    }

    // MARK: 存取

    /// 自动记账用过几次、最后一次是什么时候（「自动记账」页展示用）
    static let lastHitKey = "xiaozhang.autoRecordLastAt"
    static let hitCountKey = "xiaozhang.autoRecordCount"

    static var lastHitAt: Date? {
        let stamp = UserDefaults.standard.double(forKey: lastHitKey)
        guard stamp > 0 else { return nil }
        return Date(timeIntervalSince1970: stamp)
    }

    static var hitCount: Int {
        UserDefaults.standard.integer(forKey: hitCountKey)
    }

    private func noteHit() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.lastHitKey)
        UserDefaults.standard.set(Self.hitCount + 1, forKey: Self.hitCountKey)
    }

    private func publish(_ value: PendingDraft?) {
        if Thread.isMainThread {
            pending = value
        } else {
            DispatchQueue.main.async { self.pending = value }
        }
    }

    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private func save(_ draft: PendingDraft) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        UserDefaults.standard.set(data, forKey: pendingKey)
    }

    private func load() -> PendingDraft? {
        guard let data = UserDefaults.standard.data(forKey: pendingKey) else { return nil }
        return try? JSONDecoder().decode(PendingDraft.self, from: data)
    }
}
