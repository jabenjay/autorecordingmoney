import Foundation

enum TextNormalizer {
    static func normalize(_ input: String) -> String {
        var text = input
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        text = text.replacingOccurrences(of: "　", with: " ")
        text = text.replacingOccurrences(of: "￥", with: "¥")
        text = text.replacingOccurrences(of: "：", with: ":")
        text = text.replacingOccurrences(of: "，", with: ",")
        // Collapse repeated horizontal spaces while keeping line breaks for OCR rules
        text = text.replacingOccurrences(of: "[ \t]{2,}", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseAmount(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "元", with: "")
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value > 0 else { return nil }
        return (value * 100).rounded() / 100
    }
}
