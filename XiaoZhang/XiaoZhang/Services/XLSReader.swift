import Foundation

/// 读老式 .xls（Excel 97-2003 / BIFF8）。
///
/// 两层结构都要自己解：
/// 1. 文件是 OLE2 复合文档，账单躺在里面的 "Workbook" 流里；
/// 2. 流里是一串 BIFF 记录（type + length + body），单元格靠 LABELSST / NUMBER / RK 这些记录表达。
///
/// 之所以不绕道「先转成 xlsx」，是因为 iOS 上不能调 Excel，
/// 而小星记账导出的本来就是这种格式。
enum XLSReader {

    static func isCompoundFile(_ bytes: [UInt8]) -> Bool {
        bytes.count >= 8
            && bytes[0] == 0xD0 && bytes[1] == 0xCF
            && bytes[2] == 0x11 && bytes[3] == 0xE0
            && bytes[4] == 0xA1 && bytes[5] == 0xB1
            && bytes[6] == 0x1A && bytes[7] == 0xE1
    }

    static func read(data: Data) throws -> [SpreadsheetSheet] {
        let bytes = [UInt8](data)
        guard isCompoundFile(bytes) else { throw SpreadsheetError.unsupportedFormat }
        let container = try Compound(bytes: bytes)
        guard let stream = container.stream(named: "Workbook") ?? container.stream(named: "Book") else {
            throw SpreadsheetError.damaged
        }
        let sheets = try biffSheets(stream)
        guard !sheets.isEmpty else { throw SpreadsheetError.empty }
        return sheets
    }

    // MARK: - OLE2 复合文档

    private struct Compound {
        struct Entry {
            var name = ""
            var type = 0
            var start = 0
            var size = 0
        }

        private(set) var bytes: [UInt8]
        private(set) var sectorSize = 512
        private(set) var miniSize = 64
        private var fat: [UInt32] = []
        private var miniFat: [UInt32] = []
        private var entries: [Entry] = []
        private var miniStream: [UInt8] = []
        private var miniCutoff = 4096

        init(bytes: [UInt8]) throws {
            guard bytes.count >= 512 else { throw SpreadsheetError.damaged }
            self.bytes = bytes

            let shift = Int(u16(bytes, 0x1E))
            sectorSize = 1 << ((shift > 6 && shift < 20) ? shift : 9)
            let miniShift = Int(u16(bytes, 0x20))
            miniSize = 1 << ((miniShift > 3 && miniShift < 20) ? miniShift : 6)
            miniCutoff = Int(u32(bytes, 0x38))
            if miniCutoff <= 0 { miniCutoff = 4096 }

            let dirStart = Int(u32(bytes, 0x30))
            let miniFatStart = Int(u32(bytes, 0x3C))
            let difatStart = Int(u32(bytes, 0x44))

            // 1. DIFAT：先取 header 里那 109 个，再顺着链补
            var fatSectors: [Int] = []
            for index in 0..<109 {
                let value = u32(bytes, 0x4C + index * 4)
                if value < 0xFFFF_FFFA { fatSectors.append(Int(value)) }
            }
            var cursor = UInt32(clamping: difatStart)
            var rounds = 0
            while cursor < 0xFFFF_FFFA, rounds < 4096 {
                let base = sectorOffset(Int(cursor))
                guard base + sectorSize <= bytes.count else { break }
                let per = sectorSize / 4 - 1
                for index in 0..<per {
                    let value = u32(bytes, base + index * 4)
                    if value < 0xFFFF_FFFA { fatSectors.append(Int(value)) }
                }
                cursor = UInt32(clamping: u32(bytes, base + per * 4))
                rounds += 1
            }

            // 2. FAT
            var table: [UInt32] = []
            for sector in fatSectors {
                let base = sectorOffset(sector)
                guard base < bytes.count else { continue }
                for index in 0..<(sectorSize / 4) {
                    let at = base + index * 4
                    if at + 4 > bytes.count { break }
                    table.append(u32(bytes, at))
                }
            }
            fat = table
            guard !fat.isEmpty else { throw SpreadsheetError.damaged }

            // 3. 目录项
            var parsed: [Entry] = []
            for sector in chain(from: dirStart, in: fat) {
                let base = sectorOffset(sector)
                var offset = 0
                while offset + 128 <= sectorSize, base + offset + 128 <= bytes.count {
                    let at = base + offset
                    let type = Int(bytes[at + 0x42])
                    if type != 0 {
                        var units: [UInt16] = []
                        for index in 0..<32 {
                            let unit = u16(bytes, at + index * 2)
                            if unit == 0 { break }
                            units.append(unit)
                        }
                        parsed.append(Entry(
                            name: String(decoding: units, as: UTF16.self),
                            type: type,
                            start: Int(u32(bytes, at + 0x74)),
                            size: Int(u32(bytes, at + 0x78))
                        ))
                    }
                    offset += 128
                }
            }
            entries = parsed

            // 4. miniFAT 与 mini stream（小于 4KB 的流存在这里）
            var miniTable: [UInt32] = []
            for sector in chain(from: miniFatStart, in: fat) {
                let base = sectorOffset(sector)
                for index in 0..<(sectorSize / 4) {
                    let at = base + index * 4
                    if at + 4 > bytes.count { break }
                    miniTable.append(u32(bytes, at))
                }
            }
            miniFat = miniTable

            if let root = parsed.first(where: { $0.type == 5 }) {
                var blob: [UInt8] = []
                for sector in chain(from: root.start, in: fat) {
                    let base = sectorOffset(sector)
                    guard base < bytes.count else { break }
                    let end = min(base + sectorSize, bytes.count)
                    blob.append(contentsOf: bytes[base..<end])
                }
                miniStream = Array(blob.prefix(max(root.size, 0)))
            }
        }

        func stream(named name: String) -> [UInt8]? {
            guard let entry = entries.first(where: {
                $0.type == 2 && $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) else { return nil }

            var blob: [UInt8] = []
            if entry.size < miniCutoff {
                for sector in chain(from: entry.start, in: miniFat) {
                    let base = sector * miniSize
                    guard base < miniStream.count else { break }
                    let end = min(base + miniSize, miniStream.count)
                    blob.append(contentsOf: miniStream[base..<end])
                }
            } else {
                for sector in chain(from: entry.start, in: fat) {
                    let base = sectorOffset(sector)
                    guard base < bytes.count else { break }
                    let end = min(base + sectorSize, bytes.count)
                    blob.append(contentsOf: bytes[base..<end])
                }
            }
            guard !blob.isEmpty else { return nil }
            return Array(blob.prefix(entry.size > 0 ? entry.size : blob.count))
        }

        private func sectorOffset(_ index: Int) -> Int { (index + 1) * sectorSize }

        /// 顺着 FAT 链把扇区号串起来；0xFFFFFFFE 之类会自然越界退出
        private func chain(from start: Int, in table: [UInt32]) -> [Int] {
            var out: [Int] = []
            var cursor = start
            var steps = 0
            while cursor >= 0, cursor < table.count, steps < 1_000_000 {
                out.append(cursor)
                let next = Int(table[cursor])
                if next == cursor { break }
                cursor = next
                steps += 1
            }
            return out
        }
    }

    // MARK: - BIFF8 记录

    private static func biffSheets(_ bytes: [UInt8]) throws -> [SpreadsheetSheet] {
        var boundsheets: [(name: String, position: Int)] = []
        var shared: [String] = []

        // 1. 全局段：BOUNDSHEET 给出每个 sheet 的起点，SST 是共享字符串池
        var cursor = 0
        while cursor + 4 <= bytes.count {
            let type = u16(bytes, cursor)
            let length = Int(u16(bytes, cursor + 2))
            let body = cursor + 4
            guard body + length <= bytes.count else { break }

            switch type {
            case 0x0085: // BOUNDSHEET
                if length >= 8 {
                    let position = Int(u32(bytes, body))
                    let count = Int(bytes[body + 6])
                    let flags = bytes[body + 7]
                    let start = body + 8
                    let wide = flags & 0x01 != 0
                    var units: [UInt16] = []
                    for index in 0..<count {
                        if wide {
                            let at = start + index * 2
                            if at + 2 > body + length { break }
                            units.append(u16(bytes, at))
                        } else {
                            let at = start + index
                            if at >= body + length { break }
                            units.append(UInt16(bytes[at]))
                        }
                    }
                    boundsheets.append((String(decoding: units, as: UTF16.self), position))
                }
                cursor = body + length

            case 0x00FC: // SST，后面可能紧跟若干 CONTINUE
                var chunks: [ArraySlice<UInt8>] = [bytes[body..<(body + length)]]
                var next = body + length
                while next + 4 <= bytes.count, u16(bytes, next) == 0x003C {
                    let more = Int(u16(bytes, next + 2))
                    guard next + 4 + more <= bytes.count else { break }
                    chunks.append(bytes[(next + 4)..<(next + 4 + more)])
                    next = next + 4 + more
                }
                shared = parseSST(chunks)
                cursor = next

            case 0x000A: // 全局段收尾
                cursor = bytes.count

            default:
                cursor = body + length
            }
        }

        guard !boundsheets.isEmpty else { throw SpreadsheetError.damaged }

        // 2. 每个 sheet 单独走一遍
        var sheets: [SpreadsheetSheet] = []
        for info in boundsheets {
            guard info.position > 0, info.position < bytes.count else { continue }
            let cells = readCells(bytes, from: info.position, shared: shared)
            guard !cells.isEmpty else { continue }

            let maxRow = cells.keys.max() ?? 0
            var rows: [[String]] = []
            rows.reserveCapacity(maxRow + 1)
            for row in 0...maxRow {
                guard let line = cells[row] else {
                    rows.append([])
                    continue
                }
                let maxColumn = line.keys.max() ?? 0
                rows.append((0...maxColumn).map { line[$0] ?? "" })
            }
            sheets.append(SpreadsheetSheet(name: info.name, rows: rows))
        }
        return sheets
    }

    private static func readCells(
        _ bytes: [UInt8],
        from start: Int,
        shared: [String]
    ) -> [Int: [Int: String]] {
        var cells: [Int: [Int: String]] = [:]
        var depth = 0
        var pendingString: (row: Int, column: Int)?
        var cursor = start

        func put(_ row: Int, _ column: Int, _ text: String) {
            guard row >= 0, column >= 0, !text.isEmpty else { return }
            cells[row, default: [:]][column] = text
        }

        while cursor + 4 <= bytes.count {
            let type = u16(bytes, cursor)
            let length = Int(u16(bytes, cursor + 2))
            let body = cursor + 4
            guard body + length <= bytes.count else { break }

            switch type {
            case 0x0809: // BOF
                depth += 1

            case 0x000A: // EOF
                depth -= 1
                if depth <= 0 { return cells }

            case 0x00FD: // LABELSST
                if length >= 10 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    let index = Int(u32(bytes, body + 6))
                    if index >= 0, index < shared.count {
                        put(row, column, shared[index])
                    }
                }

            case 0x0203: // NUMBER
                if length >= 14 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    put(row, column, numberText(double(bytes, body + 6)))
                }

            case 0x027E: // RK（压缩过的数字，很常见）
                if length >= 10 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    put(row, column, numberText(rkValue(u32(bytes, body + 6))))
                }

            case 0x00BD: // MULRK：一行里连续若干个 RK
                if length >= 6 {
                    let row = Int(u16(bytes, body))
                    let first = Int(u16(bytes, body + 2))
                    let count = (length - 6) / 6
                    for index in 0..<count {
                        let at = body + 4 + index * 6
                        if at + 6 > body + length { break }
                        put(row, first + index, numberText(rkValue(u32(bytes, at + 2))))
                    }
                }

            case 0x0204, 0x00D6: // LABEL / RSTRING（内联字符串）
                if length >= 9 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    put(row, column, inlineString(bytes, at: body + 6, limit: body + length))
                }

            case 0x0006: // FORMULA：结果直接存在记录里
                if length >= 20 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    let result = body + 6
                    if bytes[result + 6] == 0xFF, bytes[result + 7] == 0xFF {
                        // 特殊值，字符串结果在后面跟一条 STRING 记录
                        if bytes[result] == 0 { pendingString = (row, column) }
                    } else {
                        put(row, column, numberText(double(bytes, result)))
                    }
                }

            case 0x0207: // STRING
                if let target = pendingString {
                    put(target.row, target.column, inlineString(bytes, at: body, limit: body + length))
                    pendingString = nil
                }

            case 0x0205: // BOOLERR
                if length >= 8 {
                    let row = Int(u16(bytes, body))
                    let column = Int(u16(bytes, body + 2))
                    let value = bytes[body + 6]
                    let isError = bytes[body + 7] == 1
                    if !isError { put(row, column, value == 1 ? "TRUE" : "FALSE") }
                }

            default:
                break
            }

            cursor = body + length
        }
        return cells
    }

    /// XLUnicodeString：cch(2) + flags(1) + 字符，可能还带格式段和扩展段
    private static func inlineString(_ bytes: [UInt8], at offset: Int, limit: Int) -> String {
        guard offset + 3 <= limit else { return "" }
        let count = Int(u16(bytes, offset))
        let flags = bytes[offset + 2]
        var cursor = offset + 3

        var runs = 0
        if flags & 0x08 != 0 {
            runs = Int(u16(bytes, cursor))
            cursor += 2
        }
        if flags & 0x04 != 0 {
            cursor += 4
        }

        var units: [UInt16] = []
        units.reserveCapacity(count)
        if flags & 0x01 != 0 {
            for index in 0..<count {
                let at = cursor + index * 2
                if at + 2 > limit { break }
                units.append(u16(bytes, at))
            }
        } else {
            for index in 0..<count {
                let at = cursor + index
                if at >= limit { break }
                units.append(UInt16(bytes[at]))
            }
        }
        _ = runs
        return String(decoding: units, as: UTF16.self)
    }

    // MARK: - 共享字符串

    private static func parseSST(_ chunks: [ArraySlice<UInt8>]) -> [String] {
        guard !chunks.isEmpty else { return [] }
        var reader = ChunkReader(chunks: chunks)
        guard let total = reader.readU32() else { return [] }
        _ = reader.readU32() // 引用总数，用不上
        let count = min(Int(total), 200_000)
        var items: [String] = []
        items.reserveCapacity(count)
        for _ in 0..<count {
            guard let text = reader.readRichString() else { break }
            items.append(text)
        }
        return items
    }

    /// SST 可能被 CONTINUE 切成好几段，而且**跨段时新段开头会多一个字节**
    /// 用来重新声明后续字符是单字节还是双字节（BIFF8 的著名坑）。
    private struct ChunkReader {
        let chunks: [ArraySlice<UInt8>]
        var index = 0
        var position = 0

        init(chunks: [ArraySlice<UInt8>]) {
            self.chunks = chunks
            position = chunks.first?.startIndex ?? 0
        }

        mutating func readByte() -> UInt8? {
            while index < chunks.count {
                if position < chunks[index].endIndex {
                    let value = chunks[index][position]
                    position += 1
                    return value
                }
                index += 1
                if index < chunks.count { position = chunks[index].startIndex }
            }
            return nil
        }

        mutating func readU16() -> UInt16? {
            guard let low = readByte(), let high = readByte() else { return nil }
            return UInt16(low) | (UInt16(high) << 8)
        }

        mutating func readU32() -> UInt32? {
            guard let low = readU16(), let high = readU16() else { return nil }
            return UInt32(low) | (UInt32(high) << 16)
        }

        mutating func skip(_ count: Int) {
            var left = count
            while left > 0, index < chunks.count {
                let room = chunks[index].endIndex - position
                if room <= 0 {
                    index += 1
                    if index < chunks.count { position = chunks[index].startIndex }
                    continue
                }
                let take = min(room, left)
                position += take
                left -= take
            }
        }

        mutating func readRichString() -> String? {
            guard let raw = readU16() else { return nil }
            let count = Int(raw)
            guard let flags = readByte() else { return nil }
            var wide = flags & 0x01 != 0
            var runs = 0
            var extensionSize = 0
            if flags & 0x08 != 0 {
                guard let value = readU16() else { return nil }
                runs = Int(value)
            }
            if flags & 0x04 != 0 {
                guard let value = readU32() else { return nil }
                extensionSize = Int(value)
            }

            // 单字节和双字节可能在同一串里切换，统一收成 UTF16 码元
            var units: [UInt16] = []
            units.reserveCapacity(count)
            var produced = 0
            while produced < count {
                guard index < chunks.count else { break }
                if position >= chunks[index].endIndex {
                    index += 1
                    guard index < chunks.count else { break }
                    position = chunks[index].startIndex
                    guard position < chunks[index].endIndex else { continue }
                    wide = (chunks[index][position] & 0x01) != 0
                    position += 1
                    continue
                }
                let room = chunks[index].endIndex - position
                let step = wide ? 2 : 1
                if room < step {
                    position = chunks[index].endIndex
                    continue
                }
                if wide {
                    units.append(UInt16(chunks[index][position])
                                 | (UInt16(chunks[index][position + 1]) << 8))
                } else {
                    units.append(UInt16(chunks[index][position]))
                }
                position += step
                produced += 1
            }

            skip(runs * 4)
            skip(extensionSize)
            return String(decoding: units, as: UTF16.self)
        }
    }

    // MARK: - 小工具

    /// RK：最高位 0 表示浮点（取高 30 位当 double 的高位），最低两位是「÷100」和「整数」标记
    private static func rkValue(_ raw: UInt32) -> Double {
        let divided = (raw & 0x01) != 0
        let value: Double
        if (raw & 0x02) != 0 {
            value = Double(Int32(bitPattern: raw) >> 2)
        } else {
            value = Double(bitPattern: UInt64(raw & 0xFFFF_FFFC) << 32)
        }
        return divided ? value / 100 : value
    }

    private static func double(_ bytes: [UInt8], _ at: Int) -> Double {
        guard at + 8 <= bytes.count else { return 0 }
        var bits: UInt64 = 0
        for index in (0..<8).reversed() {
            bits = (bits << 8) | UInt64(bytes[at + index])
        }
        return Double(bitPattern: bits)
    }

    /// 数字转成给人看的文本，别把 199.08 变成 199.08000000000001
    private static func numberText(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), abs(value) < 1e15 {
            return String(format: "%.0f", value)
        }
        var text = String(format: "%.10f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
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
}
