import Compression
import Foundation

/// Minimal zero-dependency pure-Swift reader for modern Excel (.xlsx) files.
/// Parses the ZIP central directory, decompresses Deflate entries via Apple Compression,
/// and reads `xl/sharedStrings.xml` + the first worksheet XML via `XMLParser`.
enum XLSXReader {
    static func readAllSheets(from data: Data) -> [(name: String, rows: [[String]])] {
        let entries = extractZipEntries(from: data)
        guard !entries.isEmpty else { return [] }

        let sharedStrings: [String]
        if let ssData = entries["xl/sharedStrings.xml"] {
            sharedStrings = parseSharedStrings(ssData)
        } else {
            sharedStrings = []
        }

        let sheetKeys = entries.keys
            .filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }
            .sorted()

        var out: [(name: String, rows: [[String]])] = []
        for key in sheetKeys {
            guard let sheetData = entries[key] else { continue }
            let rows = parseWorksheet(sheetData, sharedStrings: sharedStrings)
            if !rows.isEmpty {
                let sheetName = (key as NSString).lastPathComponent
                out.append((name: sheetName, rows: rows))
            }
        }
        return out
    }

    static func readFirstSheetRows(from data: Data) -> [[String]]? {
        let entries = extractZipEntries(from: data)
        guard !entries.isEmpty else { return nil }

        let sharedStrings: [String]
        if let ssData = entries["xl/sharedStrings.xml"] {
            sharedStrings = parseSharedStrings(ssData)
        } else {
            sharedStrings = []
        }

        // Prefer sheet1.xml, otherwise pick the first xl/worksheets/sheet*.xml entry
        let sheetKey = entries.keys.contains("xl/worksheets/sheet1.xml")
            ? "xl/worksheets/sheet1.xml"
            : entries.keys.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }.sorted().first

        guard let key = sheetKey, let sheetData = entries[key] else { return nil }
        let rows = parseWorksheet(sheetData, sharedStrings: sharedStrings)
        return rows.isEmpty ? nil : rows
    }

    // MARK: - Minimal ZIP Reader (Stored + Deflate)

    private static func extractZipEntries(from data: Data) -> [String: Data] {
        var result: [String: Data] = [:]
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 22 else { return result }

        // Locate End of Central Directory (0x06054b50)
        var eocdOffset: Int? = nil
        let searchStart = max(0, count - 65557)
        for i in stride(from: count - 22, through: searchStart, by: -1) {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4b && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
        }
        guard let eocd = eocdOffset else { return result }

        let totalEntries = Int(readUInt16(bytes, at: eocd + 10))
        var cdOffset = Int(readUInt32(bytes, at: eocd + 16))

        for _ in 0..<totalEntries {
            guard cdOffset + 46 <= count,
                  bytes[cdOffset] == 0x50, bytes[cdOffset + 1] == 0x4b,
                  bytes[cdOffset + 2] == 0x01, bytes[cdOffset + 3] == 0x02 else {
                break
            }
            let method = readUInt16(bytes, at: cdOffset + 10)
            let compSize = Int(readUInt32(bytes, at: cdOffset + 20))
            let uncompSize = Int(readUInt32(bytes, at: cdOffset + 24))
            let nameLen = Int(readUInt16(bytes, at: cdOffset + 28))
            let extraLen = Int(readUInt16(bytes, at: cdOffset + 30))
            let commentLen = Int(readUInt16(bytes, at: cdOffset + 32))
            let localHeaderOffset = Int(readUInt32(bytes, at: cdOffset + 42))

            guard cdOffset + 46 + nameLen <= count else { break }
            let nameData = Data(bytes[(cdOffset + 46)..<(cdOffset + 46 + nameLen)])
            let name = String(data: nameData, encoding: .utf8) ?? ""
            cdOffset += 46 + nameLen + extraLen + commentLen

            guard name == "xl/sharedStrings.xml" || (name.hasPrefix("xl/worksheets/sheet") && name.hasSuffix(".xml")) else {
                continue
            }

            guard localHeaderOffset + 30 <= count,
                  bytes[localHeaderOffset] == 0x50, bytes[localHeaderOffset + 1] == 0x4b,
                  bytes[localHeaderOffset + 2] == 0x03, bytes[localHeaderOffset + 3] == 0x04 else {
                continue
            }
            let lNameLen = Int(readUInt16(bytes, at: localHeaderOffset + 26))
            let lExtraLen = Int(readUInt16(bytes, at: localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + lNameLen + lExtraLen
            guard dataStart + compSize <= count else { continue }

            let payload = Data(bytes[dataStart..<(dataStart + compSize)])
            if method == 0 {
                result[name] = payload
            } else if method == 8 {
                if let inflated = inflateRaw(payload, expectedSize: max(uncompSize, 1024)) {
                    result[name] = inflated
                }
            }
        }
        return result
    }

    private static func inflateRaw(_ data: Data, expectedSize: Int) -> Data? {
        var dstCapacity = max(expectedSize + 1024, data.count * 4, 4096)
        for _ in 0..<6 {
            var dst = Data(count: dstCapacity)
            let decodedSize = data.withUnsafeBytes { srcBuf -> Int in
                guard let srcPtr = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return dst.withUnsafeMutableBytes { dstBuf -> Int in
                    guard let dstPtr = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                    return compression_decode_buffer(dstPtr, dstCapacity, srcPtr, data.count, nil, COMPRESSION_ZLIB)
                }
            }
            if decodedSize > 0 && decodedSize < dstCapacity {
                dst.count = decodedSize
                return dst
            }
            dstCapacity *= 4
        }
        return nil
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    // MARK: - XML Parsers

    private static func parseSharedStrings(_ data: Data) -> [String] {
        let delegate = SharedStringsXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.strings
    }

    private static func parseWorksheet(_ data: Data, sharedStrings: [String]) -> [[String]] {
        let delegate = WorksheetXMLDelegate(sharedStrings: sharedStrings)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.rows
    }

    private final class SharedStringsXMLDelegate: NSObject, XMLParserDelegate {
        var strings: [String] = []
        private var inSI = false
        private var inT = false
        private var current = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            if elementName == "si" {
                inSI = true
                current = ""
            } else if elementName == "t" && inSI {
                inT = true
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inT { current += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if elementName == "t" {
                inT = false
            } else if elementName == "si" {
                strings.append(current)
                inSI = false
            }
        }
    }

    private final class WorksheetXMLDelegate: NSObject, XMLParserDelegate {
        let sharedStrings: [String]
        var rows: [[String]] = []

        private var currentRow: [Int: String] = [:]
        private var currentColIndex: Int = 0
        private var currentCellType: String = ""
        private var inValue = false
        private var inInlineT = false
        private var buffer = ""
        private var maxColSeen = 0

        init(sharedStrings: [String]) {
            self.sharedStrings = sharedStrings
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            if elementName == "row" {
                currentRow = [:]
                maxColSeen = -1
            } else if elementName == "c" {
                currentCellType = attributeDict["t"] ?? ""
                if let ref = attributeDict["r"] {
                    currentColIndex = columnIndex(from: ref)
                } else {
                    currentColIndex = maxColSeen + 1
                }
                buffer = ""
            } else if elementName == "v" {
                inValue = true
                buffer = ""
            } else if elementName == "t" {
                inInlineT = true
                buffer = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inValue || inInlineT {
                buffer += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            if elementName == "v" {
                inValue = false
                let val: String
                if currentCellType == "s", let idx = Int(buffer.trimmingCharacters(in: .whitespacesAndNewlines)), idx < sharedStrings.count {
                    val = sharedStrings[idx]
                } else {
                    val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                currentRow[currentColIndex] = val
                if currentColIndex > maxColSeen { maxColSeen = currentColIndex }
            } else if elementName == "t" {
                inInlineT = false
                let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                currentRow[currentColIndex] = (currentRow[currentColIndex] ?? "") + val
                if currentColIndex > maxColSeen { maxColSeen = currentColIndex }
            } else if elementName == "row" {
                if maxColSeen >= 0 {
                    var rowArr = Array(repeating: "", count: maxColSeen + 1)
                    for (idx, val) in currentRow {
                        if idx >= 0 && idx < rowArr.count {
                            rowArr[idx] = val
                        }
                    }
                    if rowArr.contains(where: { !$0.isEmpty }) {
                        rows.append(rowArr)
                    }
                }
            }
        }

        private func columnIndex(from cellRef: String) -> Int {
            var col = 0
            for ch in cellRef.uppercased() {
                guard let ascii = ch.asciiValue, ascii >= 65, ascii <= 90 else { break }
                col = col * 26 + Int(ascii - 64)
            }
            return max(0, col - 1)
        }
    }
}
