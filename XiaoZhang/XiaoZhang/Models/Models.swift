import Foundation
import SwiftData

// MARK: - 收支类型

enum TxnKind: String, Codable, CaseIterable, Identifiable {
    case expense
    case income
    case transfer
    /// 退款：原支出的钱回来了，余额加、支出抵减
    case refund

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expense: return "支出"
        case .income: return "收入"
        case .transfer: return "转账"
        case .refund: return "退款"
        }
    }

    /// 金额前缀：支出为负号，收入/退款为正号，转账不加符号
    var sign: String {
        switch self {
        case .expense: return "-"
        case .income, .refund: return "+"
        case .transfer: return ""
        }
    }
}

// MARK: - 账户类型

enum AccountKind: String, Codable, CaseIterable, Identifiable {
    case cash
    case debit
    case credit
    case virtual
    case invest
    case prepaid
    case points
    case loan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cash: return "现金"
        case .debit: return "储蓄卡"
        case .credit: return "信用账户"
        case .virtual: return "网络账户"
        case .invest: return "投资账户"
        case .prepaid: return "储值卡"
        case .points: return "虚拟账户"
        case .loan: return "借贷"
        }
    }

    /// 新建账户页里的一行说明
    var subtitle: String {
        switch self {
        case .cash: return "手里的现金、零钱"
        case .debit: return "银行储蓄卡、借记卡"
        case .credit: return "银行信用卡、花呗、美团月付等"
        case .virtual: return "支付宝、微信钱包、QQ钱包等"
        case .invest: return "理财、基金、股票等"
        case .prepaid: return "购物卡、餐卡、加油卡等"
        case .points: return "积分、游戏币等虚拟资产"
        case .loan: return "借款还款、债务债权、押金等"
        }
    }

    var defaultSymbol: String {
        switch self {
        case .cash: return "banknote.fill"
        case .debit: return "creditcard.fill"
        case .credit: return "creditcard"
        case .virtual: return "message.fill"
        case .invest: return "chart.line.uptrend.xyaxis"
        case .prepaid: return "giftcard.fill"
        case .points: return "star.circle.fill"
        case .loan: return "arrow.left.arrow.right"
        }
    }

    var defaultColor: String {
        switch self {
        case .cash: return "#4C8DFF"
        case .debit: return "#F26B5E"
        case .credit: return "#FFA940"
        case .virtual: return "#F368A2"
        case .invest: return "#5B8FF9"
        case .prepaid: return "#9B6BFF"
        case .points: return "#FF7A45"
        case .loan: return "#00A9A5"
        }
    }
}

// MARK: - 账户

@Model
final class Account {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = AccountKind.cash.rawValue
    var initialBalance: Double = 0
    var iconName: String = "banknote"
    var colorHex: String = "#4C8DFF"
    var sortIndex: Int = 0
    var isArchived: Bool = false

    // 新建账户表单里的设置项
    var includeInAssets: Bool = true
    var hideWhenZero: Bool = false
    var note: String = ""
    var cardNumber: String = ""
    var extraInfo: String = ""
    var currency: String = "人民币"

    init(
        name: String,
        kind: AccountKind = .cash,
        initialBalance: Double = 0,
        iconName: String = "banknote",
        colorHex: String = "#4C8DFF",
        sortIndex: Int = 0
    ) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.initialBalance = initialBalance
        self.iconName = iconName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isArchived = false
        self.includeInAssets = true
        self.hideWhenZero = false
        self.note = ""
        self.cardNumber = ""
        self.extraInfo = ""
        self.currency = "人民币"
    }

    var kind: AccountKind { AccountKind(rawValue: kindRaw) ?? .cash }
}

// MARK: - 分类

@Model
final class Category {
    var id: UUID = UUID()
    var name: String = ""
    var kindRaw: String = TxnKind.expense.rawValue
    var iconName: String = "circle"
    var colorHex: String = "#8A8F99"
    /// 14 组类别色对里的序号（1...14），0 表示未指定
    var pairIndex: Int = 0
    var sortIndex: Int = 0
    var isArchived: Bool = false
    /// 二级分类指向所属一级分类；一级分类为 nil
    var parentID: UUID?

    init(
        name: String,
        kind: TxnKind = .expense,
        iconName: String = "circle",
        colorHex: String = "#8A8F99",
        pairIndex: Int = 0,
        sortIndex: Int = 0,
        parentID: UUID? = nil
    ) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.iconName = iconName
        self.colorHex = colorHex
        self.pairIndex = pairIndex
        self.sortIndex = sortIndex
        self.isArchived = false
        self.parentID = parentID
    }

    var kind: TxnKind { TxnKind(rawValue: kindRaw) ?? .expense }

    /// 图标底色 + 前景色；没分配色对的老数据用 colorHex 兜底
    var pair: TypePair {
        pairIndex > 0 ? TypePair.at(pairIndex) : TypePair(fgHex: colorHex)
    }
}

// MARK: - 流水

@Model
final class Txn {
    var id: UUID = UUID()
    var amount: Double = 0
    var kindRaw: String = TxnKind.expense.rawValue
    var date: Date = Date()
    var note: String = ""
    var accountID: UUID = UUID()
    var targetAccountID: UUID?
    var categoryID: UUID?
    var createdAt: Date = Date()
    /// 这笔退款对应哪条支出
    var refundOfID: UUID?
    /// 软删除：进回收站但还留在库里，可还原
    var isDeleted: Bool = false
    var deletedAt: Date?
    /// 标签 id 用逗号拼起来存，避免 SwiftData 的数组迁移问题
    var tagStorage: String?

    /// 是否计入账户余额。
    /// 关掉之后这笔账照常出现在流水列表、照常参与收支统计，
    /// 只是不会加减任何账户的余额——补录历史账单时用得上。
    var countsInBalance: Bool = true

    /// 优惠金额：一笔消费省下的钱，纯记录，不改余额也不改统计。
    /// 例如原价 100、优惠 20，金额还是记 100，这里存 20。
    var discount: Double = 0

    /// 付款状态：false 表示「未付款」（赊账、先消费后还）。
    /// 未付款的钱还没从账户出去，所以不动余额，但消费已发生、照常计入收支统计。
    var isPaid: Bool = true

    /// 是否计入收支统计。
    /// 关掉后这笔账照常影响账户余额，但不再进入统计页 / 首页本月收支 /
    /// 月视图收支这些口径——内部转账、冲抵等不具统计意义的账用得上。
    var countsInStats: Bool = true

    // 报销（见 Extras.swift 的 ReimburseState）
    var reimburseRaw: String = "none"
    /// 报给谁 / 哪个项目
    var reimburseNote: String = ""
    var reimbursedAt: Date?

    init(
        amount: Double,
        kind: TxnKind,
        date: Date = Date(),
        note: String = "",
        accountID: UUID,
        targetAccountID: UUID? = nil,
        categoryID: UUID? = nil,
        refundOfID: UUID? = nil
    ) {
        self.id = UUID()
        self.amount = amount
        self.kindRaw = kind.rawValue
        self.date = date
        self.note = note
        self.accountID = accountID
        self.targetAccountID = targetAccountID
        self.categoryID = categoryID
        self.createdAt = Date()
        self.refundOfID = refundOfID
        self.tagStorage = ""
        self.isDeleted = false
        self.deletedAt = nil
        self.countsInBalance = true
        self.discount = 0
        self.isPaid = true
        self.countsInStats = true
    }

    var kind: TxnKind { TxnKind(rawValue: kindRaw) ?? .expense }

    var tagIDs: [UUID] {
        (tagStorage ?? "")
            .split(separator: ",")
            .compactMap { UUID(uuidString: String($0)) }
    }

    func setTagIDs(_ ids: [UUID]) {
        tagStorage = ids.map(\.uuidString).joined(separator: ",")
    }

    /// 带符号的显示金额，例如 "-35.50"
    var signedAmountText: String {
        kind.sign + amount.money
    }

    /// 退款也算进收入口径（首页、月视图、统计必须一致）
    var countsAsIncome: Bool {
        kind == .income || kind == .refund
    }

    /// 统计时这条流水算不算某个口径
    func fallsIn(_ bucket: TxnKind) -> Bool {
        bucket == .income ? countsAsIncome : kind == bucket
    }

    /// 这条账会不会真的加减账户余额：
    /// 既要「计入余额」，又要「已付款」——未付款的赊账钱还没出去，不动余额。
    var affectsBalance: Bool {
        countsInBalance && isPaid
    }
}


// MARK: - 标签

@Model
final class TagGroup {
    var id: UUID = UUID()
    var name: String = ""
    var sortIndex: Int = 0
    var isArchived: Bool = false

    init(name: String, sortIndex: Int = 0) {
        self.id = UUID()
        self.name = name
        self.sortIndex = sortIndex
        self.isArchived = false
    }
}

@Model
final class Tag {
    var id: UUID = UUID()
    var name: String = ""
    var groupID: UUID = UUID()
    var colorHex: String = "#3F5C86"
    var sortIndex: Int = 0
    var isArchived: Bool = false

    init(name: String, groupID: UUID, colorHex: String = "#3F5C86", sortIndex: Int = 0) {
        self.id = UUID()
        self.name = name
        self.groupID = groupID
        self.colorHex = colorHex
        self.sortIndex = sortIndex
        self.isArchived = false
    }
}
