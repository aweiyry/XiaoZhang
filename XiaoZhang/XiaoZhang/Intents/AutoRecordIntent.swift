import AppIntents
import UniformTypeIdentifiers
import Foundation

/// 快捷指令调用的入口：把一张支付截图丢进来 → 识别 → **弹出确认面板**。
///
/// 为什么传图片而不是传文本：解析器依赖文字在屏幕上的位置（标签在左、金额在右、
/// 营销区在底部），快捷指令自带的「提取文本」会把坐标丢掉，规则就失效了。
///
/// 为什么 `openAppWhenRun = true`：iOS 没有 Android 那种悬浮窗权限，面板只能由
/// App 自己画。所以识别完把人带进小账，面板从底部浮起，改完点保存才落库。
struct AutoRecordIntent: AppIntent {

    static var title: LocalizedStringResource = "识别支付截图"
    static var description: IntentDescription? {
        IntentDescription("从支付截图里读出金额、商户和分类，弹出面板确认后再记一笔")
    }
    static var openAppWhenRun: Bool = true

    /// 必须声明 supportedContentTypes 为图片，否则快捷指令的变量列表里
    /// 看不到「截屏」的输出（它是图像类型，和「任意文件」不被视为同一类）。
    @Parameter(title: "截图", supportedContentTypes: [UTType.image])
    var screenshot: IntentFile

    init() {}

    init(screenshot: IntentFile) {
        self.screenshot = screenshot
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let brief = await AutoRecordRunner.stage(data: screenshot.data)
        return .result(dialog: IntentDialog(stringLiteral: brief))
    }
}

/// 备用入口：不接收任何参数，直接读相册里最新的一张图。
/// 用于快捷指令的变量传不进去时，走「截屏 → 存储到相册 → 识别最近一张」这条路。
struct AutoRecordLatestIntent: AppIntent {

    static var title: LocalizedStringResource = "识别最近一张截图"
    static var description: IntentDescription? {
        IntentDescription("读取相册里最新的一张图，弹出面板确认后再记一笔")
    }
    static var openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let brief = await AutoRecordRunner.stageLatestPhoto()
        return .result(dialog: IntentDialog(stringLiteral: brief))
    }
}

// MARK: - 共用逻辑

/// 识别阶段只做「解析 + 生成待确认单据」，一个字都不写库。
/// 落库发生在面板上点「保存」的那一刻（见 `QuickConfirmSheet`）。
enum AutoRecordRunner {

    /// - Parameter sourceAssetID: 走相册路径时那张图在相册里的 id，
    ///   用来在识别成功后精确删掉它（见 `ScreenshotCleaner`）
    static func stage(data: Data, sourceAssetID: String? = nil) async -> String {
        DraftStore.shared.beginRecognizing()
        defer { DraftStore.shared.endRecognizing() }

        guard let lines = try? OCRService.lines(from: data) else {
            return fail("这张图读不出文字\n换一张截图，或直接手动记一笔")
        }
        guard let payment = PaymentParser.parse(OCRPage(lines)) else {
            return fail("没认出这是哪种支付页面\n请截「付款成功」或「账单详情」那一屏")
        }

        let draft = PendingDraft.make(from: payment)
        let fresh = DraftStore.shared.put(draft)

        // 删截图放后台：既不挡面板，也让系统的删除确认弹窗晚一点出现
        Task.detached {
            await ScreenshotCleaner.clean(sourceAssetID: sourceAssetID, imageData: data)
        }

        if !fresh {
            return "这张截图刚刚识别过\n面板里那笔等你确认"
        }
        return "已识别 \(payment.scene.rawValue) \(draft.kind.title) \(draft.amountText)\n确认后保存"
    }

    static func stageLatestPhoto() async -> String {
        guard let shot = await RecentPhoto.latest() else {
            return fail("没读到相册里的图片\n请确认已允许小账访问「所有照片」")
        }
        return await stage(data: shot.data, sourceAssetID: shot.assetID)
    }

    /// 失败也把人带进 App（因为 openAppWhenRun 已经为 true），所以给一句解释
    private static func fail(_ message: String) -> String {
        DraftStore.shared.fail(message)
        return message.replacingOccurrences(of: "\n", with: "，")
    }
}
