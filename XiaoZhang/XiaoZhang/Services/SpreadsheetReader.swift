import Foundation
import Compression
import CoreFoundation

/// 一份表格：sheet 名 + 每行单元格文本
struct SpreadsheetSheet {
    let name: String
    let rows: [[String]]

    var isEmpty: Bool { rows.isEmpty }
}

enum SpreadsheetError: LocalizedError {
    case unsupportedFormat
    case empty
    case damaged

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "只认 .xlsx / .xls / .csv 三种表格"
        case .empty: return "这个文件里没有内容"
        case .damaged: return "表格结构损坏，读不出来"
        }
    }
}

/// 读表格文件。
/// xlsx 本质是个 zip，包里是 XML；这里自己解 zip（raw deflate 用 Compression 框架），
/// 不引第三方库，也不走 PDFKit / QuickLook 那些需要 UI 的路子。
enum SpreadsheetReader {

    static func read(url: URL) throws -> [SpreadsheetSheet] {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        return try read(data: data, fileName: url.lastPathComponent)
    }

    static func read(data: Data, fileName: String) throws -> [SpreadsheetSheet] {
        let head = [UInt8](data.prefix(8))
        if head.count >= 2, head[0] == 0x50, head[1] == 0x4B {
            return try readXLSX(data: data)
        }
        // 老式 .xls：OLE2 复合文档（小星记账导出的就是这个）
        if XLSReader.isCompoundFile(head) {
            return try XLSReader.read(data: data)
        }
        guard let text = decodeText(data) else { throw SpreadsheetError.unsupportedFormat }
        let rows = CSVReader.rows(from: text)
        guard rows.contains(where: { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }) else {
            throw SpreadsheetError.empty
        }
        return [SpreadsheetSheet(name: fileName, rows: rows)]
    }

    // MARK: - 文本解码

    /// 先按 UTF-8（含 BOM）读，失败再退 GB18030（老版 Excel 导出的中文 CSV 常见）
    private static func decodeText(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        let gb = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        if let text = String(data: data, encoding: String.Encoding(rawValue: gb)) {
            return text
        }
        return nil
    }

    // MARK: - xlsx

    private struct ZipEntry {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let size: Int
        let offset: Int
    }

    private static func readXLSX(data: Data) throws -> [SpreadsheetSheet] {
        let bytes = [UInt8](data)
        let entries = try centralDirectory(bytes)
        var files: [String: Data] = [:]

        for entry in entries {
            let lower = entry.name.lowercased()
            // 只解自己要用的几类文件，省时间也省内存
            let wanted = lower == "xl/sharedstrings.xml"
                || lower == "xl/workbook.xml"
                || lower.hasPrefix("xl/worksheets/")
                || lower.hasSuffix("workbook.xml.rels")
            guard wanted else { continue }
            if let payload = try? payload(of: entry, in: bytes) {
                files[entry.name] = payload
            }
        }

        let shared = sharedStrings(files["xl/sharedStrings.xml"])
        let plan = sheetPlan(files: files)

        var sheets: [SpreadsheetSheet] = []
        for item in plan {
            guard let blob = files[item.path] else { continue }
            let rows = sheetRows(blob, shared: shared)
            if rows.isEmpty { continue }
            sheets.append(SpreadsheetSheet(name: item.name, rows: rows))
        }

        if sheets.isEmpty {
            // workbook 关系表缺失时，按文件名顺序硬试一遍
            let fallback = files.keys
                .filter { $0.lowercased().hasPrefix("xl/worksheets/") }
                .sorted()
            for path in fallback {
                let rows = sheetRows(files[path] ?? Data(), shared: shared)
                if !rows.isEmpty {
                    sheets.append(SpreadsheetSheet(name: path, rows: rows))
                }
            }
        }
        guard !sheets.isEmpty else { throw SpreadsheetError.empty }
        return sheets
    }

    /// 读 zip 的中央目录（EOCD 里给出目录偏移，条目里给出真实压缩后大小，
    /// 所以不必依赖 local header 的 size——流式写入时那里面可能是 0）
    private static func centralDirectory(_ bytes: [UInt8]) throws -> [ZipEntry] {
        let count = bytes.count
        guard count > 22 else { throw SpreadsheetError.damaged }

        var eocd = -1
        let lowest = max(0, count - 66_000)
        var i = count - 22
        while i >= lowest {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 {
                eocd = i
                break
            }
            i -= 1
        }
        guard eocd >= 0 else { throw SpreadsheetError.damaged }

        let total = Int(u16(bytes, eocd + 10))
        let dirOffset = Int(u32(bytes, eocd + 16))
        guard dirOffset > 0, dirOffset < count else { throw SpreadsheetError.damaged }

        var entries: [ZipEntry] = []
        var cursor = dirOffset
        for _ in 0..<max(total, 0) {
            guard cursor + 46 <= count else { break }
            guard bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4B,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02 else { break }

            let method = u16(bytes, cursor + 10)
            let compressed = Int(u32(bytes, cursor + 20))
            let size = Int(u32(bytes, cursor + 24))
            let nameLen = Int(u16(bytes, cursor + 28))
            let extraLen = Int(u16(bytes, cursor + 30))
            let commentLen = Int(u16(bytes, cursor + 32))
            let localOffset = Int(u32(bytes, cursor + 42))

            let nameStart = cursor + 46
            guard nameStart + nameLen <= count else { break }
            let name = String(decoding: bytes[nameStart..<(nameStart + nameLen)], as: UTF8.self)

            entries.append(ZipEntry(name: name, method: method,
                                    compressedSize: compressed, size: size, offset: localOffset))
            cursor = nameStart + nameLen + extraLen + commentLen
        }
        guard !entries.isEmpty else { throw SpreadsheetError.damaged }
        return entries
    }

    private static func payload(of entry: ZipEntry, in bytes: [UInt8]) throws -> Data {
        let local = entry.offset
        guard local + 30 <= bytes.count,
              bytes[local] == 0x50, bytes[local + 1] == 0x4B,
              bytes[local + 2] == 0x03, bytes[local + 3] == 0x04 else {
            throw SpreadsheetError.damaged
        }
        let nameLen = Int(u16(bytes, local + 26))
        let extraLen = Int(u16(bytes, local + 28))
        let start = local + 30 + nameLen + extraLen

        // 有些工具写 local header 的 size 为 0（data descriptor），以中央目录为准
        var length = entry.compressedSize
        if length <= 0 {
            length = max(0, bytes.count - start)
        }
        guard start + length <= bytes.count else { throw SpreadsheetError.damaged }
        let raw = Array(bytes[start..<(start + length)])

        switch entry.method {
        case 0:
            return Data(raw)
        case 8:
            var out = [UInt8](repeating: 0, count: max(entry.size, 1))
            let written = compression_decode_buffer(&out, out.count, raw, raw.count, nil, COMPRESSION_ZLIB)
            guard written > 0 else { throw SpreadsheetError.damaged }
            return Data(out[0..<written])
        default:
            throw SpreadsheetError.damaged
        }
    }

    private static func u16(_ bytes: [UInt8], _ at: Int) -> UInt16 {
        guard at + 1 < bytes.count else { return 0 }
        return UInt16(bytes[at]) | (UInt16(bytes[at + 1]) << 8)
    }

    private static func u32(_ bytes: [UInt8], _ at: Int) -> UInt32 {
        guard at + 3 < bytes.count else { return 0 }
        return UInt32(bytes[at])
            | (UInt32(bytes[at + 1]) << 8)
            | (UInt32(bytes[at + 2]) << 16)
            | (UInt32(bytes[at + 3]) << 24)
    }

    // MARK: - sheet 名与路径

    private static func sheetPlan(files: [String: Data]) -> [(name: String, path: String)] {
        guard let wb = files["xl/workbook.xml"],
              let rels = files["xl/_rels/workbook.xml.rels"] else { return [] }

        var targets: [String: String] = [:]
        let relParser = RelsParser()
        let rp = XMLParser(data: rels)
        rp.delegate = relParser
        rp.parse()

        for (id, target) in relParser.targets {
            var path = target
            if path.hasPrefix("/") { path.removeFirst() }
            if !path.lowercased().hasPrefix("xl/") { path = "xl/" + path }
            targets[id] = path
        }

        let wbParser = WorkbookParser()
        let wp = XMLParser(data: wb)
        wp.delegate = wbParser
        wp.parse()

        return wbParser.sheets.compactMap { item in
            guard let path = targets[item.rid], files[path] != nil else { return nil }
            return (item.name, path)
        }
    }

    private final class RelsParser: NSObject, XMLParserDelegate {
        var targets: [String: String] = [:]

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            guard elementName == "Relationship" else { return }
            if let id = attributes["Id"], let target = attributes["Target"] {
                targets[id] = target
            }
        }
    }

    private final class WorkbookParser: NSObject, XMLParserDelegate {
        var sheets: [(name: String, rid: String)] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            guard elementName == "sheet" else { return }
            let name = attributes["name"] ?? ""
            let rid = attributes["r:id"] ?? attributes["id"] ?? ""
            if !rid.isEmpty { sheets.append((name, rid)) }
        }
    }

    // MARK: - sharedStrings

    private static func sharedStrings(_ data: Data?) -> [String] {
        guard let data, !data.isEmpty else { return [] }
        let parser = SharedStringsParser()
        let xp = XMLParser(data: data)
        xp.delegate = parser
        xp.parse()
        return parser.items
    }

    private final class SharedStringsParser: NSObject, XMLParserDelegate {
        var items: [String] = []
        private var buffer = ""
        private var collecting = false

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            if elementName == "si" { buffer = "" }
            if elementName == "t" { collecting = true }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if collecting { buffer += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?) {
            if elementName == "t" { collecting = false }
            if elementName == "si" { items.append(buffer) }
        }
    }

    // MARK: - 单元格

    private static func sheetRows(_ data: Data, shared: [String]) -> [[String]] {
        guard !data.isEmpty else { return [] }
        let parser = SheetParser(shared: shared)
        let xp = XMLParser(data: data)
        xp.delegate = parser
        xp.parse()
        return parser.rows
    }

    private final class SheetParser: NSObject, XMLParserDelegate {
        private let shared: [String]
        private(set) var rows: [[String]] = []

        private var row: [String] = []
        private var column = 0
        private var cellType = ""
        private var vBuffer = ""
        private var tBuffer = ""
        private var inValue = false
        private var inInlineText = false
        private var inFormula = false

        init(shared: [String]) {
            self.shared = shared
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            switch elementName {
            case "row":
                row = []
            case "c":
                column = Self.columnIndex(attributes["r"])
                cellType = attributes["t"] ?? ""
                vBuffer = ""
                tBuffer = ""
            case "v":
                inValue = true
            case "t":
                inInlineText = true
            case "f":
                inFormula = true
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inValue { vBuffer += string }
            else if inInlineText { tBuffer += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?) {
            switch elementName {
            case "v": inValue = false
            case "t": inInlineText = false
            case "f": inFormula = false
            case "c":
                let value: String
                if cellType == "s" {
                    let index = Int(vBuffer.trimmingCharacters(in: .whitespaces)) ?? -1
                    value = (index >= 0 && index < shared.count) ? shared[index] : ""
                } else if cellType == "inlineStr" {
                    value = tBuffer
                } else {
                    value = vBuffer
                }
                while row.count <= column { row.append("") }
                row[column] = value
            case "row":
                if !row.isEmpty { rows.append(row) }
                row = []
            default:
                break
            }
        }

        /// "AB12" → 27
        private static func columnIndex(_ ref: String?) -> Int {
            guard let ref else { return 0 }
            var value = 0
            var seen = false
            for ch in ref.uppercased() {
                guard let ascii = ch.asciiValue, ascii >= 65, ascii <= 90 else { break }
                value = value * 26 + Int(ascii - 64)
                seen = true
            }
            return seen ? max(0, value - 1) : 0
        }
    }
}

// MARK: - CSV

enum CSVReader {

    /// 处理引号、字段内换行、\r\n 与 BOM；分隔符按首行自动判断（, ; \t）
    static func rows(from text: String) -> [[String]] {
        let separator = guessSeparator(text)
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let iterator = Array(text)
        var i = 0

        while i < iterator.count {
            let ch = iterator[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < iterator.count, iterator[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(ch)
                }
            } else {
                // 注意：Swift 里 "\r\n" 是一个字符，不能用 ch == "\n" 判行尾
                if ch == "\"" {
                    inQuotes = true
                } else if ch.isNewline {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                } else if ch == separator {
                    row.append(field)
                    field = ""
                } else {
                    field.append(ch)
                }
            }
            i += 1
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { $0.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    private static func guessSeparator(_ text: String) -> Character {
        guard let firstLine = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).first else {
            return ","
        }
        let head = String(firstLine.prefix(600))
        let candidates: [Character] = [",", ";", "\t"]
        var best: Character = ","
        var bestCount = -1
        for item in candidates {
            let count = head.filter { $0 == item }.count
            if count > bestCount {
                bestCount = count
                best = item
            }
        }
        return bestCount <= 0 ? "," : best
    }
}
