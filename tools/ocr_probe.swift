import Foundation
import Vision
import AppKit

struct Line: Codable {
    let text: String
    let conf: Float
    let x: Double
    let y: Double
    let w: Double
    let h: Double
}

func ocr(_ path: String) -> [Line] {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        return []
    }
    let req = VNRecognizeTextRequest()
    req.recognitionLevel = .accurate
    req.recognitionLanguages = ["zh-Hans", "en-US"]
    req.usesLanguageCorrection = true

    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    try? handler.perform([req])

    var out: [Line] = []
    for obs in req.results ?? [] {
        guard let top = obs.topCandidates(1).first else { continue }
        let b = obs.boundingBox
        out.append(Line(text: top.string,
                        conf: top.confidence,
                        x: Double(b.origin.x),
                        y: Double(b.origin.y),
                        w: Double(b.size.width),
                        h: Double(b.size.height)))
    }
    // 从上到下、从左到右
    return out.sorted { a, b in
        if abs(a.y - b.y) > 0.012 { return a.y > b.y }
        return a.x < b.x
    }
}

let paths = Array(CommandLine.arguments.dropFirst())
var result: [String: [Line]] = [:]
for p in paths {
    result[(p as NSString).lastPathComponent] = ocr(p)
}
let enc = JSONEncoder()
enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
if let data = try? enc.encode(result), let s = String(data: data, encoding: .utf8) {
    print(s)
}
