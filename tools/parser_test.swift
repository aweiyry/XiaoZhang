import Foundation

// 回归测试：拿真实截图跑出来的 OCR 结果喂给解析器，逐条断言。
// 用法: ./parser_test out.json out2.json ...

func loadPages(_ path: String) -> [String: [OCRLine]] {
    guard let data = FileManager.default.contents(atPath: path),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        print("无法读取 \(path)")
        return [:]
    }
    var result: [String: [OCRLine]] = [:]
    for (name, raw) in root {
        guard let items = raw as? [[String: Any]] else { continue }
        result[name] = items.map { item in
            OCRLine(text: item["text"] as? String ?? "",
                    x: item["x"] as? Double ?? 0,
                    y: item["y"] as? Double ?? 0,
                    w: item["w"] as? Double ?? 0,
                    h: item["h"] as? Double ?? 0.02,
                    confidence: item["conf"] as? Double ?? 0)
        }
    }
    return result
}

func money(_ value: Decimal) -> String {
    let f = NumberFormatter()
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    f.locale = Locale(identifier: "en_US_POSIX")
    return f.string(from: value as NSDecimalNumber) ?? "\(value)"
}

struct Expectation {
    let key: String
    let scene: PaymentScene
    let direction: MoneyDirection
    let amount: String
    let titleContains: String
    let orderID: String?
    let noteContains: String?
}

let expectations: [Expectation] = [
    // 旧样本：闲鱼成交页（卖家）
    Expectation(key: "IMG_0345.JPG", scene: .xianyu, direction: .income,
                amount: "34.44", titleContains: "y700",
                orderID: "3316601607083029284", noteContains: nil),
    // 旧样本：微信支付成功（无明细，只有商户 + 金额）
    Expectation(key: "IMG_0346.JPG", scene: .wechat, direction: .expense,
                amount: "12.35", titleContains: "美团",
                orderID: nil, noteContains: nil),
    // 旧样本：支付宝账单详情（有分账手续费）
    Expectation(key: "IMG_0347.JPG", scene: .alipay, direction: .income,
                amount: "34.44", titleContains: "Y700",
                orderID: nil, noteContains: "手续费"),
    // 微信零钱明细：付款，-10.00，干扰项是零钱余额 392.08
    Expectation(key: "w1.png", scene: .wechat, direction: .expense,
                amount: "10.00", titleContains: "鑫隆餐馆",
                orderID: "4500000540202611309435252398", noteContains: nil),
    // 微信零钱明细：转账收入，单号被折成两行
    Expectation(key: "w2.png", scene: .wechat, direction: .income,
                amount: "35.00", titleContains: "转账",
                orderID: "10000500012026120204206916852" + "20", noteContains: nil),
    // 微信零钱明细：闲鱼二手交易款，干扰项是备注里的 30.00 / 0.48
    Expectation(key: "w3.png", scene: .wechat, direction: .income,
                amount: "29.52", titleContains: "二手交易款",
                orderID: "1212000231927202612038050933809" + "9", noteContains: nil),
    // 微信支付账单列表：一屏两笔，取中间那笔并提示确认
    Expectation(key: "w4.png", scene: .wechat, direction: .expense,
                amount: "12.35", titleContains: "美团",
                orderID: nil, noteContains: "请确认"),
]

var pages: [String: [OCRLine]] = [:]
for path in CommandLine.arguments.dropFirst() {
    pages.merge(loadPages(path)) { a, _ in a }
}

var passed = 0
var failed = 0

for exp in expectations {
    print(String(repeating: "=", count: 66))
    guard let lines = pages[exp.key] else {
        print("✗ \(exp.key)  样本缺失")
        failed += 1
        continue
    }

    let page = OCRPage(lines)
    guard let p = PaymentParser.parse(page) else {
        print("✗ \(exp.key)  解析失败")
        failed += 1
        continue
    }

    var problems: [String] = []
    if p.scene != exp.scene { problems.append("场景 \(p.scene.rawValue) ≠ \(exp.scene.rawValue)") }
    if p.direction != exp.direction { problems.append("方向 \(p.direction.rawValue) ≠ \(exp.direction.rawValue)") }
    if money(p.amount) != exp.amount { problems.append("金额 \(money(p.amount)) ≠ \(exp.amount)") }
    if !p.title.contains(exp.titleContains) { problems.append("标题「\(p.title)」不含「\(exp.titleContains)」") }
    if let want = exp.orderID, p.orderID != want { problems.append("订单号 \(p.orderID ?? "无") ≠ \(want)") }
    if let want = exp.noteContains, !p.notes.contains(where: { $0.contains(want) }) {
        problems.append("提示里没有「\(want)」")
    }

    if problems.isEmpty {
        print("✓ \(exp.key)  \(p.scene.rawValue) \(p.direction.rawValue) \(money(p.amount))  \(p.title)")
        passed += 1
    } else {
        print("✗ \(exp.key)")
        for problem in problems { print("    - \(problem)") }
        print("    实际：\(p.scene.rawValue) \(p.direction.rawValue) \(money(p.amount)) "
              + "标题「\(p.title)」 单号 \(p.orderID ?? "无")")
        for n in p.notes { print("    · \(n)") }
        failed += 1
    }
}

// 判重规则自检：两笔同为 35 元、不同订单号 → 必须都是 fresh
print(String(repeating: "=", count: 66))
print("判重自检")
let now = Date()
let a = ParsedPayment(scene: .xianyu, direction: .income, amount: 34.44,
                      orderID: "3316601607083029284", occurredAt: now)
let b = ParsedPayment(scene: .xianyu, direction: .income, amount: 34.44,
                      orderID: "3316601607083099999", occurredAt: now)
let history = [DuplicateGuard.Existing(orderID: a.orderID, scene: .xianyu,
                                       amount: a.amount, occurredAt: now)]

switch DuplicateGuard.check(b, against: history, now: now) {
case .fresh: print("  ✓ 不同订单号，判为新记录"); passed += 1
case .sameOrder(let id): print("  ✗ 误判为重复: \(id)"); failed += 1
case .review(let msg): print("  ! 软提示: \(msg)"); failed += 1
}
switch DuplicateGuard.check(a, against: history, now: now) {
case .sameOrder: print("  ✓ 同订单号，判为重复"); passed += 1
case .fresh: print("  ✗ 漏判：同一订单号没识别出来"); failed += 1
case .review(let msg): print("  ! 只给了软提示: \(msg)"); failed += 1
}
let c = ParsedPayment(scene: .alipay, direction: .income, amount: 34.44, occurredAt: now)
switch DuplicateGuard.check(c, against: history, now: now) {
case .fresh: print("  ✓ 跨场景同金额，不作判重"); passed += 1
case .sameOrder(let id): print("  ✗ 跨场景误判重复: \(id)"); failed += 1
case .review(let msg): print("  ! 跨场景给了提示: \(msg)"); failed += 1
}

print(String(repeating: "=", count: 66))
print("结果：通过 \(passed)   失败 \(failed)")
exit(failed == 0 ? 0 : 1)
