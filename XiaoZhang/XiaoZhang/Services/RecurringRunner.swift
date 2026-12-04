import Foundation
import SwiftData

/// 周期记账的「补记」逻辑。
///
/// 规则只在两种时机跑：App 冷启动、以及从后台切回前台。
/// 不做后台定时——本地库、没有服务器，靠系统唤醒反而不准时；
/// 打开 App 那一刻把该补的补齐，体验上等价，还不费电。
enum RecurringRunner {

    /// 单条规则一次最多补多少笔，防止「开始日填成去年」把库刷爆
    private static let capPerRule = 240

    // MARK: - 算日子

    /// 从 `date` 开始（含当天）第一个符合规则的日子
    static func occurrence(onOrAfter date: Date, rule: RecurringRule, cal: Calendar = .current) -> Date? {
        let base = cal.startOfDay(for: date)

        switch rule.freq {
        case .daily:
            return base

        case .weekly:
            let target = min(max(rule.weekday, 1), 7)
            var cursor = base
            for _ in 0..<8 {
                if cal.component(.weekday, from: cursor) == target { return cursor }
                guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { return nil }
                cursor = next
            }
            return nil

        case .monthly:
            let day = min(max(rule.dayOfMonth, 1), 28)
            var comps = cal.dateComponents([.year, .month], from: base)
            comps.day = day
            guard var candidate = cal.date(from: comps) else { return nil }
            if candidate < base {
                guard let next = cal.date(byAdding: .month, value: 1, to: candidate) else { return nil }
                candidate = next
            }
            return candidate
        }
    }

    /// 下一次该记账的日子（`last` 为 nil 时从开始日算起）
    static func nextDate(after last: Date?, rule: RecurringRule, cal: Calendar = .current) -> Date? {
        let from: Date
        if let last {
            from = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: last)) ?? last
        } else {
            from = cal.startOfDay(for: rule.startDate)
        }
        return occurrence(onOrAfter: from, rule: rule, cal: cal)
    }

    /// 到今天为止还没记的日子（按时间正序）
    static func dueDates(rule: RecurringRule, today: Date = Date(), cal: Calendar = .current) -> [Date] {
        guard !rule.isPaused else { return [] }
        // 全余额规则的 amount 是 0（金额要现算），不能按「金额必须大于 0」挡掉
        guard rule.isFullBalance || rule.amount > 0 else { return [] }
        let end = cal.startOfDay(for: today)

        var result: [Date] = []
        var last = rule.lastRun

        for _ in 0..<capPerRule {
            guard let hit = nextDate(after: last, rule: rule, cal: cal), hit <= end else { break }
            result.append(hit)
            last = hit
        }
        return result
    }

    // MARK: - 账户余额

    /// 某个账户在 `day` 当天 0 点时的余额。
    /// 全额归集的金额就是它——因为钱是凌晨全额转走的。
    static func balance(
        of accountID: UUID,
        on day: Date,
        initial: Double,
        txns: [Txn],
        cal: Calendar = .current
    ) -> Double {
        let start = cal.startOfDay(for: day)
        var value = initial
        for txn in txns where txn.countsInBalance && txn.date < start {
            switch txn.kind {
            case .income, .refund:
                if txn.accountID == accountID { value += txn.amount }
            case .expense:
                if txn.accountID == accountID { value -= txn.amount }
            case .transfer:
                if txn.accountID == accountID { value -= txn.amount }
                if txn.targetAccountID == accountID { value += txn.amount }
            }
        }
        return value
    }

    /// 规范到「分」，别留下 12.340000000000002 这种浮点尾巴
    private static func money(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    /// 落到几点几分：全额归集是凌晨的事，普通规则放早上 9 点
    private static func stamp(for rule: RecurringRule, on day: Date, cal: Calendar) -> Date {
        if rule.isFullBalance {
            return cal.date(bySettingHour: 0, minute: 5, second: 0, of: day) ?? day
        }
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    // MARK: - 补记

    /// 把所有到期的规则落成真实流水，返回新记了几笔
    @discardableResult
    static func run(context: ModelContext, today: Date = Date()) -> Int {
        let rules = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
        let cal = Calendar.current
        var made = 0

        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let validAccountIDs = Set(accounts.map(\.id))

        // 全额规则要算余额，先把账户和流水拉进来；算出来的钱还要能影响后一天，
        // 所以新增的流水要立刻塞回这个池子。
        let needsBalance = rules.contains { $0.isFullBalance }
        var pool: [Txn] = []
        var startBalances: [UUID: Double] = [:]
        if needsBalance {
            pool = ((try? context.fetch(FetchDescriptor<Txn>())) ?? []).filter { !$0.isDeleted }
            for account in accounts {
                startBalances[account.id] = account.initialBalance
            }
        }
        // 同一天同一账户可能挂着好几条「全额转出」，每条都要扣掉当天已经转走的钱，
        // 否则期初 100 元、两条规则各转 100，账户会变成 -100。
        var drainedOnDay: [String: Double] = [:]

        for rule in rules where !rule.isPaused {
            guard rule.isFullBalance || rule.amount > 0 else { continue }

            // 账户被删了就别再记账：转账的目标账户同样要在，否则钱会打进一个不存在的账户。
            // 这里不推进 lastRun —— 把规则改回来还能把落下的补上。
            guard let accountID = rule.accountID, validAccountIDs.contains(accountID) else { continue }
            if rule.kind == .transfer {
                guard let target = rule.targetAccountID, validAccountIDs.contains(target) else { continue }
            }

            let dates = dueDates(rule: rule, today: today, cal: cal)
            guard !dates.isEmpty else { continue }

            for day in dates {
                let dayKey = "\(accountID.uuidString)|\(cal.startOfDay(for: day).timeIntervalSince1970)"
                var value = rule.amount

                if rule.isFullBalance {
                    let left = balance(
                        of: accountID,
                        on: day,
                        initial: startBalances[accountID] ?? 0,
                        txns: pool,
                        cal: cal
                    ) - (drainedOnDay[dayKey] ?? 0)
                    value = money(left)
                }
                // 余额已经是 0 或负数就没什么可转的，跳过这笔
                guard value > 0 else { continue }

                let txn = Txn(
                    amount: value,
                    kind: rule.kind,
                    date: stamp(for: rule, on: day, cal: cal),
                    note: rule.note,
                    accountID: accountID,
                    targetAccountID: rule.targetAccountID,
                    categoryID: rule.categoryID
                )
                context.insert(txn)
                if needsBalance { pool.append(txn) }
                drainedOnDay[dayKey, default: 0] += value
                made += 1
            }
            // 即使某天余额为 0 被跳过，也要推进，否则下次还会反复尝试同一天
            rule.lastRun = dates.last
        }

        if made > 0 {
            do {
                try context.save()
            } catch {
                // 补记失败不能让 App 起不来：整批回滚，下次启动再补
                context.rollback()
                return 0
            }
        }
        return made
    }

    /// 按规则立刻记一笔（「立即执行一次」按钮），不推进 lastRun。
    /// 返回实际记下的金额，全额模式下现算，所以调用方得用它而不是 rule.amount。
    @discardableResult
    static func record(rule: RecurringRule, on date: Date = Date(), context: ModelContext) -> Double? {
        var value = rule.amount

        if rule.isFullBalance {
            guard let accountID = rule.accountID else { return nil }
            let txns = ((try? context.fetch(FetchDescriptor<Txn>())) ?? []).filter { !$0.isDeleted }
            let initial = ((try? context.fetch(FetchDescriptor<Account>())) ?? [])
                .first { $0.id == accountID }?.initialBalance ?? 0
            value = money(balance(of: accountID, on: date, initial: initial, txns: txns))
        }

        guard value > 0 else { return nil }

        let txn = Txn(
            amount: value,
            kind: rule.kind,
            date: date,
            note: rule.note,
            accountID: rule.accountID ?? UUID(),
            targetAccountID: rule.targetAccountID,
            categoryID: rule.categoryID
        )
        context.insert(txn)
        try? context.save()
        return value
    }
}
