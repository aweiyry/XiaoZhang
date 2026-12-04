import Foundation

/// Vision 识别出的一行文字。坐标归一化到 0...1，原点在左下角（与 Vision 一致）。
public struct OCRLine {
    public var text: String
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double
    public var confidence: Double

    public init(text: String, x: Double, y: Double, w: Double, h: Double, confidence: Double = 1) {
        self.text = text
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.confidence = confidence
    }

    public var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { trimmed.isEmpty }

    public var centerX: Double { x + w / 2 }
    public var centerY: Double { y + h / 2 }
    public var maxX: Double { x + w }

    public func contains(_ s: String) -> Bool { text.contains(s) }
}

/// 一整页的识别结果，附带行对齐工具。
public struct OCRPage {
    public let lines: [OCRLine]

    public init(_ lines: [OCRLine]) {
        self.lines = lines
    }

    // MARK: - 文本查找

    public func has(_ s: String) -> Bool {
        lines.contains { $0.text.contains(s) }
    }

    public func first(containing s: String) -> OCRLine? {
        lines.first { $0.text.contains(s) }
    }

    public func lines(containing s: String) -> [OCRLine] {
        lines.filter { $0.text.contains(s) }
    }

    /// 按纵向位置从高到低排序（y 大在上）
    public var topDown: [OCRLine] {
        lines.sorted { $0.centerY > $1.centerY }
    }

    // MARK: - 行对齐

    /// 与给定行处于同一视觉行的所有片段（从左到右）
    public func row(of line: OCRLine, tolerance: Double = 0.016) -> [OCRLine] {
        lines
            .filter { abs($0.centerY - line.centerY) <= tolerance }
            .sorted { $0.x < $1.x }
    }

    /// 标签同行、位于标签右侧的第一个片段
    public func value(beside label: OCRLine, tolerance: Double = 0.016) -> OCRLine? {
        row(of: label, tolerance: tolerance)
            .filter { $0.x > label.x + 0.015 && $0.text != label.text }
            .min { $0.x < $1.x }
    }

    /// 落在纵向区间内的行（y 为归一化底部坐标）
    public func lines(between lower: Double, and upper: Double) -> [OCRLine] {
        lines.filter { $0.centerY >= lower && $0.centerY <= upper }
    }
}
