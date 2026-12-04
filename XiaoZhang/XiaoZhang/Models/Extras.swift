import Foundation
import SwiftData

// MARK: - 报销状态

/// 一笔支出要不要报销：
/// `none` 不报销（默认，绝大多数流水）；`pending` 垫付了还没报回来；`done` 已经报回来。
enum ReimburseState: String, Codable, CaseIterable, Identifiable {
    case none
    case pending
    case done

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不报销"
        case .pending: return "待报销"
        case .done: return "已报销"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "minus.circle"
        case .pending: return "clock.badge.exclamationmark"
        case .done: return "checkmark.circle.fill"
        }
    }
}

extension Txn {

    /// 报销状态（库里存字符串，避免枚举直接进 SwiftData 的迁移风险）
    var reimburseState: ReimburseState {
        get { ReimburseState(rawValue: reimburseRaw) ?? .none }
        set { reimburseRaw = newValue.rawValue }
    }

    /// 这笔该不该出现在「报销管理」里
    var needsReimburse: Bool { reimburseState != .none }
}

// MARK: - 周期

enum RecurFreq: String, Codable, CaseIterable, Identifiable {
    case daily
    case weekly
    case monthly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: return "每天"
        case .weekly: return "每周"
        case .monthly: return "每月"
        }
    }
}

/// 周期规则的金额怎么定
enum RecurAmountMode: String, Codable, CaseIterable, Identifiable {
    /// 固定金额：房租、会员、话费这类
    case fixed
    /// 全部余额：转账专用。支付宝余额每天凌晨自动归集到银行卡就是这种，
    /// 金额不固定，取「转出账户当天 0 点时的余额」，转完这个账户就归零。
    case fullBalance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixed: return "固定金额"
        case .fullBalance: return "全部余额"
        }
    }
}

/// 周期记账规则：到点自动按规则生成一笔真实流水。
///
/// 只存「规则」不存「未来的流水」——未来的账单是算出来的，
/// 这样改规则、暂停、删除都不用回头清理一堆预生成的空账。
@Model
final class RecurringRule {
    var id: UUID = UUID()
    var amount: Double = 0
    /// 见 RecurAmountMode；存字符串，避免 SwiftData 迁移踩枚举的坑
    var amountModeRaw: String = RecurAmountMode.fixed.rawValue
    var kindRaw: String = TxnKind.expense.rawValue
    var categoryID: UUID?
    var accountID: UUID?
    /// 只有转账用得上
    var targetAccountID: UUID?
    var note: String = ""
    var freqRaw: String = RecurFreq.monthly.rawValue
    /// 1 = 周日 … 7 = 周六（Calendar 的 weekday 口径）
    var weekday: Int = 2
    /// 1...28，避开月末不存在的日子
    var dayOfMonth: Int = 1
    var startDate: Date = Date()
    var isPaused: Bool = false
    /// 已经补记到哪一天（nil 表示还没跑过）
    var lastRun: Date?
    var createdAt: Date = Date()

    init(
        amount: Double,
        kind: TxnKind = .expense,
        categoryID: UUID? = nil,
        accountID: UUID? = nil,
        targetAccountID: UUID? = nil,
        note: String = "",
        freq: RecurFreq = .monthly,
        weekday: Int = 2,
        dayOfMonth: Int = 1,
        startDate: Date = Date(),
        amountMode: RecurAmountMode = .fixed
    ) {
        self.id = UUID()
        self.amount = amount
        self.amountModeRaw = amountMode.rawValue
        self.kindRaw = kind.rawValue
        self.categoryID = categoryID
        self.accountID = accountID
        self.targetAccountID = targetAccountID
        self.note = note
        self.freqRaw = freq.rawValue
        self.weekday = weekday
        self.dayOfMonth = dayOfMonth
        self.startDate = startDate
        self.isPaused = false
        self.lastRun = nil
        self.createdAt = Date()
    }

    var kind: TxnKind { TxnKind(rawValue: kindRaw) ?? .expense }

    var amountMode: RecurAmountMode {
        get { RecurAmountMode(rawValue: amountModeRaw) ?? .fixed }
        set { amountModeRaw = newValue.rawValue }
    }

    /// 「全部余额」只在转账上有意义，别的类型一律按固定金额
    var isFullBalance: Bool { amountMode == .fullBalance && kind == .transfer }

    var freq: RecurFreq { RecurFreq(rawValue: freqRaw) ?? .monthly }

    /// 「每月 1 日」「每周三」「每天」
    var scheduleText: String {
        switch freq {
        case .daily:
            return "每天"
        case .weekly:
            let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let index = min(max(weekday, 1), 7)
            return "每" + names[index]
        case .monthly:
            return "每月 \(dayOfMonth) 日"
        }
    }

    /// 下一次要补记的日子
    var nextDate: Date? {
        RecurringRunner.nextDate(after: lastRun, rule: self)
    }
}

// MARK: - 应收应付

enum DebtDirection: String, Codable, CaseIterable, Identifiable {
    /// 别人欠我（应收）
    case receivable
    /// 我欠别人（应付）
    case payable

    var id: String { rawValue }

    var title: String {
        switch self {
        case .receivable: return "应收"
        case .payable: return "应付"
        }
    }

    /// 列表里那句「TA 还欠我 / 我还欠 TA」
    var phrase: String {
        switch self {
        case .receivable: return "待收回"
        case .payable: return "待还出"
        }
    }
}

/// 一笔借出去 / 借进来的钱。跟流水分开记：
/// 借钱那天并没有真的花钱，只有结清时才会影响账户余额。
@Model
final class Debt {
    var id: UUID = UUID()
    var directionRaw: String = DebtDirection.receivable.rawValue
    var person: String = ""
    var amount: Double = 0
    /// 已经还了多少（支持分几次还）
    var settledAmount: Double = 0
    var date: Date = Date()
    var dueDate: Date?
    var isSettled: Bool = false
    var note: String = ""
    var createdAt: Date = Date()

    init(
        direction: DebtDirection,
        person: String,
        amount: Double,
        date: Date = Date(),
        dueDate: Date? = nil,
        note: String = ""
    ) {
        self.id = UUID()
        self.directionRaw = direction.rawValue
        self.person = person
        self.amount = amount
        self.settledAmount = 0
        self.date = date
        self.dueDate = dueDate
        self.isSettled = false
        self.note = note
        self.createdAt = Date()
    }

    var direction: DebtDirection { DebtDirection(rawValue: directionRaw) ?? .receivable }

    /// 还剩多少没结
    var remaining: Double { max(amount - settledAmount, 0) }

    var progress: Double {
        guard amount > 0 else { return 0 }
        return min(settledAmount / amount, 1)
    }

    /// 逾期几天（没约定还款日或已结清返回 nil）
    var overdueDays: Int? {
        guard !isSettled, let dueDate else { return nil }
        let cal = Calendar.current
        let due = cal.startOfDay(for: dueDate)
        let today = cal.startOfDay(for: Date())
        guard today > due else { return nil }
        return cal.dateComponents([.day], from: due, to: today).day
    }
}
