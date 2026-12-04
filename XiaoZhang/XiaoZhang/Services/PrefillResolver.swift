import Foundation

/// 把解析结果翻译成记账页能直接用的预填值。
/// 只产出“名字”，具体对应哪个账户/分类由界面按用户自己的数据匹配。
enum PrefillResolver {

    struct Draft {
        var kind: TxnKind
        var amountText: String
        var note: String
        var categoryName: String
        var accountName: String
        /// 顶部提示条文字
        var banner: String
    }

    static func draft(from payment: ParsedPayment) -> Draft {
        let kind: TxnKind = payment.direction == .income ? .income : .expense
        let amountText = format(payment.amount)
        let note = payment.title.isEmpty ? payment.counterparty : payment.title

        var banner = "已识别 \(payment.scene.rawValue) \(payment.direction.rawValue) \(amountText) 元"
        if let fee = payment.fee, fee > 0 {
            banner += "（含手续费 \(format(fee))）"
        }

        return Draft(kind: kind,
                     amountText: amountText,
                     note: note,
                     categoryName: guessCategory(payment, kind: kind),
                     accountName: guessAccount(payment),
                     banner: banner)
    }

    /// 金额 -> 键盘输入框能接受的文本
    static func format(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        return formatter.string(from: value as NSDecimalNumber) ?? "\(value)"
    }

    // MARK: - 分类猜测

    private static let expenseRules: [(String, [String])] = [
        ("餐饮", ["美团", "饿了么", "肯德基", "麦当劳", "星巴克", "瑞幸", "咖啡", "餐", "饭", "外卖", "食堂", "奶茶",
                  "烧烤", "火锅", "炸鸡", "麻辣烫", "汉堡", "披萨", "寿司", "快餐", "小吃", "米线", "面条", "盖饭", "炒饭"]),
        ("交通", ["滴滴", "打车", "地铁", "公交", "加油", "停车", "12306", "高铁", "机票", "车费"]),
        // 医疗放购物前：「京东大药房」里的「药」要比「京东」先命中，买药归医疗不归购物
        ("医疗", ["医院", "药房", "买药", "药店", "诊所", "体检", "挂号", "药"]),
        ("购物", ["淘宝", "天猫", "京东", "拼多多", "超市", "便利店", "商场", "百货"]),
        ("通讯", ["话费", "流量", "宽带", "中国移动", "中国联通", "中国电信"]),
        ("娱乐", ["电影", "游戏", "网易云", "腾讯视频", "爱奇艺", "KTV", "演出"]),
        ("住房", ["房租", "物业", "水费", "电费", "燃气", "家政"]),
        ("数码", ["数码", "电脑", "手机", "耳机", "充电", "配件"]),
        ("服饰", ["服饰", "衣", "鞋", "帽", "优衣库"]),
        ("教育", ["书", "课程", "培训", "学费", "文具"])
    ]

    /// 顺序即优先级：先认「二手」「生意」这类强特征词，再退回工资 / 红包这类泛词。
    /// 名字必须与 `SeedData.incomeTree` 的一级分类同名，否则回填会落空。
    private static let incomeRules: [(String, [String])] = [
        ("二手", ["闲鱼", "二手", "转卖", "回收", "闲置"]),
        ("生意", ["营业收入", "货款", "服务费", "佣金", "营业额"]),
        ("工资", ["工资", "薪资", "代发", "月薪"]),
        ("奖金", ["奖金", "绩效", "年终奖", "提成"]),
        ("兼职", ["兼职", "稿费", "外快"]),
        ("理财", ["利息", "收益", "基金", "理财", "分红"]),
        ("报销", ["报销"]),
        ("退款", ["退款", "退回", "返现"]),
        ("红包", ["红包", "转账", "礼金"]),
        ("福利", ["补贴", "公积金", "津贴"])
    ]

    private static func guessCategory(_ payment: ParsedPayment, kind: TxnKind) -> String {
        // 先走关键词：商品名里的「药」「烧烤」比平台更准（京东买药该归医疗，不该归购物）
        let haystack = payment.title + " " + payment.counterparty
        let rules = kind == .income ? incomeRules : expenseRules
        for (name, keywords) in rules {
            for keyword in keywords where haystack.contains(keyword) {
                return name
            }
        }
        // 关键词没命中时按平台兜底
        if kind == .expense {
            switch payment.scene {
            case .meituan: return "餐饮"
            case .taobao, .jingdong, .douyin: return "购物"
            default: break
            }
        }
        // 支出的一级叫「其它支出」（对齐截图里的叫法），收入的叫「其他」
        return kind == .income ? "其他" : "其它支出"
    }

    // MARK: - 账户猜测

    private static func guessAccount(_ payment: ParsedPayment) -> String {
        switch payment.scene {
        case .wechat: return "微信钱包"
        case .alipay, .xianyu: return "支付宝"
        case .meituan: return "支付宝"         // 外卖常用支付宝
        case .taobao: return "支付宝"           // 淘宝系
        case .jingdong: return "京东白条"       // 京东默认信用账户
        case .douyin: return "网商银行储蓄卡"    // 抖音支付绑网商银行
        case .unknown: return "现金"
        }
    }
}
