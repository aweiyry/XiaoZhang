import Foundation
import SwiftData

/// 首次启动时写入默认账户、一二级分类与标签分组。
enum SeedData {

    // MARK: - 分类树

    private struct MajorSeed {
        let name: String
        let symbol: String
        /// 14 组类别色对的序号
        let pair: Int
        let children: [(String, String)]
    }

    /// 一级分类与它下面的二级分类（顺序即记账页/分类面板里的顺序）
    private static let expenseTree: [MajorSeed] = [
        MajorSeed(name: "餐饮", symbol: "fork.knife", pair: 1, children: [
            ("早餐", "sunrise.fill"), ("午餐", "fork.knife"), ("晚餐", "takeoutbag.and.cup.and.straw.fill"),
            ("夜宵", "moon.stars.fill"), ("买菜原料", "carrot.fill"), ("饮料", "cup.and.saucer.fill"),
            ("水果", "leaf.fill"), ("下午茶", "birthday.cake.fill"), ("零食", "bag.fill"),
            ("油盐酱醋", "drop.fill"), ("餐卡充值", "creditcard.fill"), ("伙食费", "person.2.fill"),
            ("外卖会员", "crown.fill"), ("小吃", "flame.fill"), ("酒水", "wineglass.fill"),
            ("餐饮其它", "ellipsis.circle.fill"), ("快餐", "takeoutbag.and.cup.and.straw.fill"),
            ("甜品", "birthday.cake.fill")
        ]),
        MajorSeed(name: "交通", symbol: "car.fill", pair: 2, children: [
            ("公交", "bus.fill"), ("打车", "car.fill"), ("加油", "fuelpump.fill"), ("充电", "bolt.car.fill"),
            ("停车费", "parkingsign.circle.fill"), ("地铁", "tram.fill"), ("火车", "train.side.front.car"),
            ("长途汽车", "bus.doubledecker.fill"), ("飞机", "airplane"), ("自行车", "bicycle"),
            ("船舶", "ferry.fill"), ("保养维修", "wrench.and.screwdriver.fill"), ("过路过桥", "road.lanes"),
            ("罚款赔偿", "exclamationmark.triangle.fill"), ("车款车贷", "car.2.fill"), ("车险", "shield.lefthalf.filled"),
            ("洗车", "drop.triangle.fill"), ("公交卡充值", "creditcard.fill"), ("交通其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "购物", symbol: "bag.fill", pair: 3, children: [
            ("日用", "cart.fill"), ("服饰", "tshirt.fill"), ("电子数码", "desktopcomputer"),
            ("家居百货", "sofa.fill"), ("美妆", "sparkles"), ("母婴", "figure.and.child.holdinghands"),
            ("书籍", "book.fill"), ("购物其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "娱乐", symbol: "gamecontroller.fill", pair: 5, children: [
            ("电影", "film.fill"), ("游戏", "gamecontroller.fill"), ("唱歌", "music.mic"),
            ("健身", "figure.run"), ("娱乐其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "居家", symbol: "house.fill", pair: 4, children: [
            ("水电燃气", "bolt.fill"), ("物业", "building.2.fill"), ("宽带", "wifi"),
            ("家居用品", "lamp.table.fill"), ("日用", "shippingbox.fill"), ("居家其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "医疗", symbol: "cross.case.fill", pair: 6, children: [
            ("看病买药", "pills.fill"), ("体检", "stethoscope"), ("住院", "bed.double.fill"),
            ("医保", "cross.case.fill"), ("医疗其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "教育", symbol: "book.fill", pair: 7, children: [
            ("学习办公", "book.closed.fill"), ("培训", "graduationcap.fill"),
            ("学费", "building.columns.fill"), ("教育其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "投资", symbol: "chart.line.uptrend.xyaxis", pair: 14, children: [
            ("理财", "chart.line.uptrend.xyaxis"), ("基金", "chart.bar.fill"),
            ("股票", "chart.xyaxis.line"), ("投资其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "人情", symbol: "gift.fill", pair: 9, children: [
            ("红包", "gift.fill"), ("送礼", "giftcard.fill"), ("请客", "person.2.fill"),
            ("人情其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "生意", symbol: "briefcase.fill", pair: 10, children: [
            ("进货", "shippingbox.fill"), ("运费", "truck.box.fill"), ("推广", "megaphone.fill"),
            ("生意其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "微信", symbol: "message.fill", pair: 8, children: [
            ("微信红包", "message.fill"), ("微信转账", "arrow.left.arrow.right"), ("微信其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "支付宝", symbol: "a.circle.fill", pair: 9, children: [
            ("支付宝转账", "a.circle.fill"), ("支付宝其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "其它支出", symbol: "ellipsis.circle.fill", pair: 10, children: [
            ("杂项", "ellipsis.circle.fill"), ("捐赠", "heart.fill")
        ]),
        MajorSeed(name: "住房", symbol: "building.2.fill", pair: 4, children: [
            ("房租房贷", "house.fill"), ("房贷", "building.columns.fill"), ("房租", "house.fill")
        ]),
        MajorSeed(name: "休闲娱乐", symbol: "theatermasks.fill", pair: 5, children: [
            ("旅游", "airplane.departure"), ("演出", "theatermasks.fill")
        ]),
        MajorSeed(name: "医疗健康", symbol: "pills.fill", pair: 6, children: [
            ("药品", "pills.fill"), ("门诊", "cross.case.fill")
        ]),
        MajorSeed(name: "资金往来", symbol: "arrow.left.arrow.right", pair: 13, children: [
            ("借出", "arrow.up.right.circle.fill"), ("借入", "arrow.down.left.circle.fill")
        ]),
        MajorSeed(name: "学习办公", symbol: "book.closed.fill", pair: 7, children: [
            ("网课", "play.rectangle.fill"), ("文具", "pencil.and.ruler.fill")
        ]),
        MajorSeed(name: "通讯", symbol: "phone.fill", pair: 8, children: [
            ("话费网费", "phone.fill"), ("流量", "antenna.radiowaves.left.and.right"), ("通讯其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "宠物", symbol: "pawprint.fill", pair: 5, children: [
            ("宠物食品", "pawprint.fill"), ("宠物用品", "shippingbox.fill"), ("宠物医疗", "cross.case.fill")
        ]),
        MajorSeed(name: "旅行", symbol: "airplane", pair: 9, children: [
            ("机票", "airplane"), ("酒店", "bed.double.fill"), ("门票", "ticket.fill"), ("旅行其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "数码", symbol: "desktopcomputer", pair: 10, children: [
            ("数码配件", "cable.connector"), ("软件", "app.badge.fill"), ("数码其它", "ellipsis.circle.fill")
        ]),
        MajorSeed(name: "服饰", symbol: "tshirt.fill", pair: 11, children: [
            ("衣服", "tshirt.fill"), ("鞋子", "shoe.fill"), ("配饰", "watch")
        ]),
        MajorSeed(name: "运动", symbol: "figure.run", pair: 6, children: [
            ("健身", "figure.run"), ("球类", "soccerball"), ("装备", "dumbbell.fill")
        ])
    ]

    /// 收入 13 个一级，覆盖工资 / 生意 / 二手 / 红包 / 报销 / 退款这些常见来源。
    /// 名字改动会破坏 `PrefillResolver` 的猜测规则，加一级可以，改名要同步改规则。
    private static let incomeTree: [MajorSeed] = [
        MajorSeed(name: "工资", symbol: "creditcard.fill", pair: 12, children: [
            ("月薪", "creditcard.fill"), ("加班费", "clock.fill"), ("年终奖", "star.fill"), ("绩效", "chart.bar.fill")
        ]),
        MajorSeed(name: "奖金", symbol: "star.fill", pair: 12, children: [
            ("项目奖金", "star.fill"), ("全勤奖", "checkmark.seal.fill"), ("提成", "percent")
        ]),
        MajorSeed(name: "兼职", symbol: "briefcase.fill", pair: 12, children: [
            ("外快", "briefcase.fill"), ("稿费", "pencil.and.scribble"), ("家教", "book.fill"), ("跑腿", "figure.walk")
        ]),
        MajorSeed(name: "生意", symbol: "storefront.fill", pair: 6, children: [
            ("营业收入", "storefront.fill"), ("货款", "shippingbox.fill"), ("服务费", "wrench.and.screwdriver.fill"), ("佣金", "hand.raised.fill")
        ]),
        MajorSeed(name: "二手", symbol: "arrow.triangle.2.circlepath", pair: 8, children: [
            ("闲鱼卖出", "tag.fill"), ("转卖", "shippingbox.fill"), ("回收", "arrow.2.squarepath")
        ]),
        MajorSeed(name: "理财", symbol: "chart.line.uptrend.xyaxis", pair: 14, children: [
            ("利息", "percent"), ("分红", "chart.pie.fill"), ("基金", "chart.bar.fill"), ("房租", "house.fill")
        ]),
        MajorSeed(name: "红包", symbol: "gift.fill", pair: 1, children: [
            ("收红包", "gift.fill"), ("礼金", "envelope.fill"), ("压岁钱", "gift.fill"), ("转账红包", "arrow.left.arrow.right")
        ]),
        MajorSeed(name: "报销", symbol: "doc.text.fill", pair: 9, children: [
            ("差旅报销", "airplane"), ("费用报销", "doc.text.fill"), ("医保返还", "cross.case.fill")
        ]),
        MajorSeed(name: "退款", symbol: "arrow.uturn.left", pair: 2, children: [
            ("退货退款", "shippingbox.fill"), ("平台返现", "giftcard.fill"), ("押金退回", "lock.open.fill")
        ]),
        MajorSeed(name: "福利", symbol: "heart.text.square.fill", pair: 5, children: [
            ("补贴", "hand.raised.fill"), ("公积金", "building.columns.fill"), ("生育津贴", "figure.and.child.holdinghands"), ("社保返还", "cross.case.fill")
        ]),
        MajorSeed(name: "中奖", symbol: "trophy.fill", pair: 5, children: [
            ("彩票", "ticket.fill"), ("抽奖", "sparkles"), ("游戏", "gamecontroller.fill")
        ]),
        MajorSeed(name: "生活费", symbol: "house.fill", pair: 13, children: [
            ("家里给的", "house.fill"), ("零花钱", "wallet.pass.fill"), ("配偶转入", "person.2.fill")
        ]),
        MajorSeed(name: "其他", symbol: "ellipsis.circle.fill", pair: 10, children: [
            ("其他收入", "ellipsis.circle.fill"), ("意外收入", "sparkles"), ("借入", "arrow.down.left")
        ])
    ]

    // MARK: - 入口

    static func seedIfNeeded(context: ModelContext) {
        let accountCount = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        let categoryCount = (try? context.fetchCount(FetchDescriptor<Category>())) ?? 0

        if accountCount == 0 {
            insertAccounts(context)
        } else {
            migrateCreditAccounts(context)
        }
        if categoryCount == 0 {
            insertCategories(context)
        } else {
            migrateCategoryTree(context)
        }
        seedTagGroups(context)
        try? context.save()
    }

    private static func insertAccounts(_ context: ModelContext) {
        // 顺序按账户页的分组排：信用账户 → 现金 → 储蓄卡 → 网络账户
        let items: [(String, AccountKind, String, String)] = [
            ("花呗", .credit, "creditcard.fill", "#1677FF"),
            ("京东白条", .credit, "creditcard", "#E33A3A"),
            ("现金", .cash, "banknote.fill", "#FF9F45"),
            ("招商银行储蓄卡", .debit, "building.columns.fill", "#E33A3A"),
            ("网商银行储蓄卡", .debit, "building.columns.fill", "#1677FF"),
            ("微信钱包", .virtual, "message.fill", "#00B578"),
            ("支付宝", .virtual, "a.circle.fill", "#1677FF")
        ]
        for (index, item) in items.enumerated() {
            let account = Account(
                name: item.0,
                kind: item.1,
                iconName: item.2,
                colorHex: item.3,
                sortIndex: index
            )
            context.insert(account)
        }
    }

    /// 老版本装过的用户只有现金/储蓄卡，补两个信用账户，让账户页的「信用账户」分组有内容
    private static func migrateCreditAccounts(_ context: ModelContext) {
        let key = "xiaozhang.seed.credit.v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        let existing = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        guard !existing.isEmpty, !existing.contains(where: { $0.kind == .credit }) else { return }

        context.insert(Account(
            name: "花呗",
            kind: .credit,
            iconName: "creditcard.fill",
            colorHex: "#1677FF",
            sortIndex: 90
        ))
        context.insert(Account(
            name: "京东白条",
            kind: .credit,
            iconName: "creditcard",
            colorHex: "#E33A3A",
            sortIndex: 91
        ))
    }

    // MARK: - 分类

    private static func insertCategories(_ context: ModelContext) {
        insert(tree: expenseTree, kind: .expense, context: context)
        insert(tree: incomeTree, kind: .income, context: context)
    }

    private static func insert(tree: [MajorSeed], kind: TxnKind, context: ModelContext) {
        for (majorIndex, major) in tree.enumerated() {
            let parent = Category(
                name: major.name,
                kind: kind,
                iconName: major.symbol,
                colorHex: TypePair.at(major.pair).hexFallback,
                pairIndex: major.pair,
                sortIndex: majorIndex
            )
            context.insert(parent)

            for (childIndex, child) in major.children.enumerated() {
                context.insert(Category(
                    name: child.0,
                    kind: kind,
                    iconName: child.1,
                    colorHex: TypePair.at(major.pair).hexFallback,
                    pairIndex: major.pair,
                    sortIndex: childIndex,
                    parentID: parent.id
                ))
            }
        }
    }

    /// 老数据升级：补齐一级/二级分类，尽量不破坏已有流水对分类 id 的引用
    private static func migrateCategoryTree(_ context: ModelContext) {
        var all = (try? context.fetch(FetchDescriptor<Category>())) ?? []

        // 旧版里的一级分类改成截图里的叫法（改名不动 id，流水不受影响）
        let renames = [("日用", "居家"), ("居住", "住房"), ("其他", "其它支出")]
        for (from, to) in renames {
            guard !all.contains(where: { $0.kind == .expense && $0.name == to }),
                  let target = all.first(where: { $0.kind == .expense && $0.name == from })
            else { continue }
            target.name = to
        }

        applyPairIndex(tree: expenseTree, kind: .expense, all: all)
        applyPairIndex(tree: incomeTree, kind: .income, all: all)

        ensure(tree: expenseTree, kind: .expense, all: &all, context: context)
        ensure(tree: incomeTree, kind: .income, all: &all, context: context)
    }

    /// 老分类没有色对序号，按名字对回 14 组色对
    private static func applyPairIndex(tree: [MajorSeed], kind: TxnKind, all: [Category]) {
        for major in tree {
            let majorIDs = all
                .filter { $0.kind == kind && $0.parentID == nil && $0.name == major.name }
                .map(\.id)
            for category in all where category.pairIndex == 0 {
                if category.kind != kind { continue }
                if category.name == major.name {
                    category.pairIndex = major.pair
                } else if let parentID = category.parentID, majorIDs.contains(parentID) {
                    category.pairIndex = major.pair
                }
            }
        }
    }

    private static func ensure(
        tree: [MajorSeed],
        kind: TxnKind,
        all: inout [Category],
        context: ModelContext
    ) {
        for (index, major) in tree.enumerated() {
            let parent: Category
            if let existing = all.first(where: { $0.kind == kind && $0.parentID == nil && $0.name == major.name }) {
                parent = existing
                parent.sortIndex = index
            } else {
                let created = Category(
                    name: major.name,
                    kind: kind,
                    iconName: major.symbol,
                    colorHex: TypePair.at(major.pair).hexFallback,
                    pairIndex: major.pair,
                    sortIndex: index
                )
                context.insert(created)
                all.append(created)
                parent = created
            }

            // 二级按名字逐个补：同名的不动（用户改过的名字、自己加的分类都保留），
            // 只补种子里新增的那些，这样老用户升级后也能拿到补充的收入分类
            for child in major.children {
                if all.contains(where: { $0.parentID == parent.id && $0.name == child.0 }) { continue }

                // 追加到该一级的末尾，别和用户原有的二级抢同一个 sortIndex
                let nextIndex = (all.filter { $0.parentID == parent.id }.map(\.sortIndex).max() ?? -1) + 1
                let newChild = Category(
                    name: child.0,
                    kind: kind,
                    iconName: child.1,
                    colorHex: TypePair.at(major.pair).hexFallback,
                    pairIndex: major.pair,
                    sortIndex: nextIndex,
                    parentID: parent.id
                )
                context.insert(newChild)
                all.append(newChild)
            }
        }
    }

    // MARK: - 标签

    private static func seedTagGroups(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<TagGroup>())) ?? 0
        guard count == 0 else { return }

        context.insert(TagGroup(name: "默认分组", sortIndex: 0))
        context.insert(TagGroup(name: "交易渠道", sortIndex: 1))
    }
}
