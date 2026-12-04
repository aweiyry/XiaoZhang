import Foundation

/// 判重结论
public enum DuplicateVerdict: Equatable {
    /// 确认是新的一笔，直接记账
    case fresh
    /// 同一订单号，确定为重复，不记
    case sameOrder(String)
    /// 弱相似，记账前给个提示让人决定
    case review(String)
}

/// 判重规则。
///
/// 设计依据（来自真实样本踩过的坑）：
/// 1. **金额绝不能作为判重的主键。** 同一商品、同一服务被两个买家各买一次，
///    金额完全相同是很常见的事（闲鱼 35 元的刷机服务同时成交两笔）。
/// 2. **手续费也不能作为依据。** 平台手续费按比例扣，同价订单的手续费必然一致
///    （35 元 → 0.56 元），两笔不同订单会给出完全相同的数字。
/// 3. **跨 App 无法自动判重。** 闲鱼的「订单编号」(3316601607083029284) 与支付宝
///    账单里的分账记录号 (512746214716…) 属于两套编号体系，永远对不上；
///    微信支付成功页则连订单号都没有。因此跨场景只能提示，不能自动丢弃。
///
/// 结论：
/// - 只有**同一场景内订单号完全相等**才判为重复（强判重）
/// - 同场景 + 同金额 + 时间接近 → 软提示，默认按新记录处理
/// - 不同场景 → 永不自动判重
public enum DuplicateGuard {

    /// 历史记录摘要（只需判重字段，不必传整个模型）
    public struct Existing {
        public var orderID: String?
        public var scene: PaymentScene
        public var amount: Decimal
        public var occurredAt: Date

        public init(orderID: String?, scene: PaymentScene, amount: Decimal, occurredAt: Date) {
            self.orderID = orderID
            self.scene = scene
            self.amount = amount
            self.occurredAt = occurredAt
        }
    }

    /// 软提示的时间窗口：同金额、同场景、3 分钟内
    public static let softWindow: TimeInterval = 180

    public static func check(_ payment: ParsedPayment,
                             against history: [Existing],
                             now: Date = Date()) -> DuplicateVerdict {

        let occurred = payment.occurredAt ?? now

        // 1. 强判重：同场景 + 订单号非空且完全相等
        if let id = payment.orderID, id.count >= 10 {
            for item in history {
                if let other = item.orderID, other == id, item.scene == payment.scene {
                    return .sameOrder(id)
                }
            }
        }

        // 2. 软提示：同场景 + 同金额 + 时间接近
        //    但如果两边都有订单号且不相等，说明确定是两笔，连提示都不该给
        for item in history {
            guard item.scene == payment.scene else { continue }   // 跨场景不提示，免误伤
            guard abs(item.amount - payment.amount) < Decimal(string: "0.005")! else { continue }

            if let mine = payment.orderID, mine.count >= 10,
               let theirs = item.orderID, theirs.count >= 10, mine != theirs {
                continue   // 订单号不同 → 确定是两笔独立交易
            }

            let delta = abs(item.occurredAt.timeIntervalSince(occurred))
            if delta <= softWindow {
                return .review("\(Int(delta / 60)) 分钟前记过一笔 \(payment.scene.rawValue) \(payment.amount) 元，确认不是同一笔？")
            }
        }

        return .fresh
    }
}
