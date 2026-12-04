import Foundation
import Photos
import UIKit

/// 识别完把那张支付截图从相册删掉。
///
/// 两个来源分开处理：
/// 1. 走「识别最近一张截图」时拿得到 `PHAsset` 的 localIdentifier，删的就是这一张，最准；
/// 2. 走「截屏 → 小账」时传进来的只是一份临时图，相册里可能还有一份（快捷指令里
///    存过相册的话），于是按「3 分钟内、同为截图、像素尺寸一致」去对，对上了才删。
///
/// 删除动作会触发系统自己的确认弹窗（iOS 的规矩，第三方 App 不能静默删照片），
/// 所以延后 0.8 秒执行，先让确认面板浮起来，别让系统弹窗抢在它前面。
enum ScreenshotCleaner {

    /// 默认开：用户要的是「识别完别把截图堆在相册里」
    static let enabledKey = "xiaozhang.deleteShotAfterOCR"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// 匹配窗口：只有「刚刚」截的图才会被删。
    /// 取 30 秒是因为快捷指令「存储到相册」发生在这之前几秒；窗口开太大
    /// 有可能误删用户前一张无关截图。
    private static let window: TimeInterval = 30

    static func clean(sourceAssetID: String?, imageData: Data?) async {
        guard isEnabled else { return }

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return }

        let targets = assets(sourceAssetID: sourceAssetID, imageData: imageData)
        guard !targets.isEmpty else { return }

        try? await Task.sleep(nanoseconds: 800_000_000)

        _ = try? await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(targets as NSArray)
        }
    }

    // MARK: - 找目标

    private static func assets(sourceAssetID: String?, imageData: Data?) -> [PHAsset] {
        if let id = sourceAssetID {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
            if let asset = fetched.firstObject { return [asset] }
        }
        guard let data = imageData, let size = pixelSize(of: data) else { return [] }
        return recentScreenshots(matching: size)
    }

    private static func recentScreenshots(matching size: CGSize) -> [PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "(mediaSubtype & %d) != 0",
            PHAssetMediaSubtype.photoScreenshot.rawValue
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 5

        let cutoff = Date().addingTimeInterval(-window)
        var result: [PHAsset] = []

        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, stop in
            guard let created = asset.creationDate, created >= cutoff else {
                stop.pointee = true
                return
            }
            let sameSize = CGFloat(asset.pixelWidth) == size.width
                && CGFloat(asset.pixelHeight) == size.height
            if sameSize {
                result.append(asset)
                stop.pointee = true
            }
        }
        return result
    }

    private static func pixelSize(of data: Data) -> CGSize? {
        guard let image = UIImage(data: data) else { return nil }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }
}
