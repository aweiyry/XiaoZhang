import Foundation
import Photos
import UIKit

/// 读取相册里最新的一张图片，作为「识别最近一张截图」的数据来源。
///
/// 存在的意义：快捷指令里「截屏」动作的输出有时绑不到 App 的参数上
/// （不同 iOS 版本的变量类型过滤规则不一样）。备用做法是用户自己按
/// 截屏键，截图自动进相册，App 直接取最新一张，不依赖任何变量传递。
enum RecentPhoto {

    /// 读出来的图 + 它在相册里的 id（识别完按 id 删掉它，见 ScreenshotCleaner）
    struct Shot {
        var data: Data
        var assetID: String?
    }

    static func latest() async -> Shot? {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1

        guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
            return nil
        }
        guard let data = await bytes(of: asset) else { return nil }
        return Shot(data: data, assetID: asset.localIdentifier)
    }

    private static func bytes(of asset: PHAsset) async -> Data? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            let request = PHImageRequestOptions()
            request.isNetworkAccessAllowed = true
            request.version = .current
            request.deliveryMode = .highQualityFormat

            // 回调可能被多次触发（degraded 预览），只认第一次
            var resumed = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: request) { data, _, _, _ in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: data)
            }
        }
    }
}
