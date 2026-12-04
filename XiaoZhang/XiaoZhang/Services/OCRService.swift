import Foundation
import Vision
import CoreGraphics
import ImageIO

/// 用 Vision 做本地中文 OCR，输出带坐标的文字行。
/// 坐标与 `OCRLine` 一致：归一化 0...1，原点左下角。
enum OCRService {

    enum Failure: LocalizedError {
        case unreadableImage

        var errorDescription: String? {
            switch self {
            case .unreadableImage: return "这张图片读不出来"
            }
        }
    }

    static func lines(from data: Data) throws -> [OCRLine] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw Failure.unreadableImage
        }
        return try lines(from: image)
    }

    static func lines(from image: CGImage) throws -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return OCRLine(text: candidate.string,
                           x: Double(box.minX),
                           y: Double(box.minY),
                           w: Double(box.width),
                           h: Double(box.height),
                           confidence: Double(candidate.confidence))
        }
    }
}
