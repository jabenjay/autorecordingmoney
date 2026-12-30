import Foundation
import Combine

@MainActor
final class ExchangeRateService: ObservableObject {
    static let shared = ExchangeRateService()

    private let ratesKey = "lingji_fx_rates_to_cny_v1"
    private let updatedAtKey = "lingji_fx_updated_at_v1"
    private let sourceKey = "lingji_fx_source_v1"
    private let autoConvertKey = "lingji_fx_auto_convert_v1"

    /// How many CNY equals 1 unit of each foreign currency (e.g. "USD": 7.25 means 1 USD = 7.25 CNY).
    @Published private(set) var ratesToCNY: [String: Double] = [:]
    @Published private(set) var lastUpdated: Date? = nil
    @Published private(set) var sourceName: String = "参考汇率"
    @Published private(set) var isRefreshing: Bool = false

    var autoConvertEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: autoConvertKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: autoConvertKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: autoConvertKey)
            objectWillChange.send()
        }
    }

    /// Built-in offline fallback rates (1 unit of currency → CNY) covering all 45 currencies in CurrencyCatalog.
    static let baselineRatesToCNY: [String: Double] = [
        "CNY": 1.0,
        "RMB": 1.0,
        "HKD": 0.93,
        "MOP": 0.90,
        "TWD": 0.225,
        "JPY": 0.048,
        "KRW": 0.0052,
        "USD": 7.25,
        "EUR": 7.85,
        "GBP": 9.15,
        "AUD": 4.65,
        "CAD": 5.15,
        "NZD": 4.25,
        "CHF": 8.15,
        "SEK": 0.67,
        "NOK": 0.66,
        "DKK": 1.05,
        "PLN": 1.80,
        "CZK": 0.31,
        "HUF": 0.019,
        "RUB": 0.075,
        "SGD": 5.38,
        "THB": 0.21,
        "MYR": 1.62,
        "VND": 0.000285,
        "PHP": 0.125,
        "IDR": 0.000455,
        "INR": 0.086,
        "LKR": 0.024,
        "NPR": 0.054,
        "KHR": 0.0018,
        "LAK": 0.00033,
        "MNT": 0.0021,
        "TRY": 0.21,
        "AED": 1.97,
        "SAR": 1.93,
        "ILS": 1.98,
        "EGP": 0.145,
        "KZT": 0.0145,
        "KGS": 0.084,
        "UZS": 0.000565,
        "BRL": 1.20,
        "MXN": 0.36,
        "CLP": 0.0074,
        "ARS": 0.0071,
        "ZAR": 0.39
    ]

    private init() {
        loadCache()
    }

    private func loadCache() {
        if let saved = UserDefaults.standard.dictionary(forKey: ratesKey) as? [String: Double], !saved.isEmpty {
            ratesToCNY = saved
        } else {
            ratesToCNY = Self.baselineRatesToCNY
        }
        lastUpdated = UserDefaults.standard.object(forKey: updatedAtKey) as? Date
        sourceName = UserDefaults.standard.string(forKey: sourceKey) ?? "参考汇率"
    }

    private func saveCache(rates: [String: Double], source: String) {
        let now = Date()
        ratesToCNY = rates
        lastUpdated = now
        sourceName = source
        UserDefaults.standard.set(rates, forKey: ratesKey)
        UserDefaults.standard.set(now, forKey: updatedAtKey)
        UserDefaults.standard.set(source, forKey: sourceKey)
    }

    var isLiveRate: Bool {
        lastUpdated != nil && sourceName == "实时汇率"
    }

    var lastUpdatedText: String {
        guard let lastUpdated else { return "内置参考汇率（联网后自动更新）" }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return "\(sourceName) · 更新于 \(df.string(from: lastUpdated))"
    }

    /// Returns how many CNY equals 1 unit of `code` (e.g. "USD" -> 7.25).
    func rateToCNY(for code: String) -> Double {
        let up = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if up.isEmpty || up == "CNY" || up == "RMB" { return 1.0 }
        if let live = ratesToCNY[up], live > 0 { return live }
        if let base = Self.baselineRatesToCNY[up], base > 0 { return base }
        return 1.0
    }

    /// Converts an amount in `currency` into rounded CNY (2 decimal places).
    func convertToCNY(amount: Double, from currency: String) -> Double {
        let rate = rateToCNY(for: currency)
        return ((amount * rate) * 100).rounded() / 100
    }

    func formattedRate(for code: String) -> String {
        let r = rateToCNY(for: code)
        if r >= 0.1 {
            return String(format: "%.4f", r)
        } else if r >= 0.001 {
            return String(format: "%.5f", r)
        } else {
            return String(format: "%.6f", r)
        }
    }

    /// Silently refreshes rates on launch if never fetched or older than 6 hours.
    func refreshIfNeeded() async {
        if let lastUpdated, Date().timeIntervalSince(lastUpdated) < 6 * 3600 {
            return
        }
        _ = await refreshNow()
    }

    /// Forces a real-time exchange rate refresh using open.er-api.com (primary) and frankfurter.dev (fallback).
    @discardableResult
    func refreshNow() async -> (ok: Bool, message: String) {
        if isRefreshing { return (false, "正在更新汇率…") }
        isRefreshing = true
        defer { isRefreshing = false }

        // 1. Primary: open.er-api.com (160+ currencies, no API key)
        if let fetched = await fetchERAPI(urlString: "https://open.er-api.com/v6/latest/CNY") {
            var merged = Self.baselineRatesToCNY
            for (k, v) in fetched { merged[k] = v }
            saveCache(rates: merged, source: "实时汇率")
            return (true, "已更新 \(fetched.count) 种货币实时汇率")
        }

        // 2. Fallback: frankfurter.dev (ECB rates, no API key)
        if let fetched = await fetchFrankfurter(urlString: "https://api.frankfurter.dev/v1/latest?base=CNY") {
            var merged = Self.baselineRatesToCNY
            for (k, v) in fetched { merged[k] = v }
            saveCache(rates: merged, source: "实时汇率")
            return (true, "已更新 \(fetched.count) 种货币实时汇率（备用源）")
        }

        return (false, "汇率获取失败，将继续使用\(sourceName)")
    }

    private func fetchERAPI(urlString: String) async -> [String: Double]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("LingJi-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawRates = json["rates"] as? [String: Double] else {
            return nil
        }
        return invertFromCNYBase(rawRates)
    }

    private func fetchFrankfurter(urlString: String) async -> [String: Double]? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("LingJi-iOS/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawRates = json["rates"] as? [String: Double] else {
            return nil
        }
        return invertFromCNYBase(rawRates)
    }

    /// API returns 1 CNY = X Foreign; we invert to 1 Foreign = (1 / X) CNY.
    private func invertFromCNYBase(_ cnyToForeign: [String: Double]) -> [String: Double] {
        var result: [String: Double] = ["CNY": 1.0, "RMB": 1.0]
        for (code, value) in cnyToForeign where value > 0 {
            result[code.uppercased()] = 1.0 / value
        }
        return result
    }

    /// Detects explicit foreign currency codes or unambiguous symbols inside OCR/SMS text.
    static func detectCurrency(in rawText: String) -> String {
        let upper = rawText.uppercased()

        // Explicit ISO codes near numbers or currency labels (e.g. "USD 12.50", "12.50 USD", "消费美元")
        let codePatterns: [(String, [String])] = [
            ("HKD", ["HKD", "HK$", "港币", "港元"]),
            ("MOP", ["MOP", "MOP$", "澳门元", "澳门币"]),
            ("TWD", ["TWD", "NT$", "新台币", "台币"]),
            ("JPY", ["JPY", "JP¥", "日元", "日币"]),
            ("KRW", ["KRW", "₩", "韩元", "韩币"]),
            ("USD", ["USD", "US$", "美元", "美金"]),
            ("EUR", ["EUR", "€", "欧元"]),
            ("GBP", ["GBP", "£", "英镑"]),
            ("AUD", ["AUD", "A$", "澳元", "澳大利亚元"]),
            ("CAD", ["CAD", "C$", "加元", "加拿大元"]),
            ("NZD", ["NZD", "NZ$", "新西兰元", "纽币"]),
            ("CHF", ["CHF", "瑞士法郎", "瑞郎"]),
            ("SGD", ["SGD", "S$", "新加坡元", "新币"]),
            ("THB", ["THB", "฿", "泰铢"]),
            ("MYR", ["MYR", "林吉特", "马币"]),
            ("VND", ["VND", "₫", "越南盾"]),
            ("PHP", ["PHP", "₱", "菲律宾比索"]),
            ("IDR", ["IDR", "印尼盾"]),
            ("INR", ["INR", "₹", "印度卢比"]),
            ("TRY", ["TRY", "₺", "土耳其里拉", "里拉"]),
            ("AED", ["AED", "迪拉姆"]),
            ("SAR", ["SAR", "里亚尔"]),
            ("RUB", ["RUB", "₽", "卢布"]),
            ("KGS", ["KGS", "索姆"]),
            ("KZT", ["KZT", "坚戈"]),
            ("UZS", ["UZS", "苏姆"])
        ]

        // If text clearly says 人民币/RMB/CNY alongside an amount settled, prefer CNY.
        let hasExplicitRMBSettlement = upper.contains("折合人民币") || upper.contains("入账人民币") || upper.contains("结算人民币")
        if hasExplicitRMBSettlement {
            return "CNY"
        }

        for (code, tokens) in codePatterns {
            for token in tokens {
                if token.count <= 2 && token.allSatisfy({ $0.isASCII }) {
                    // Tight boundary check for short ASCII tokens like "A$", "S$", "C$"
                    let esc = NSRegularExpression.escapedPattern(for: token)
                    let pattern = "(?:^|[\\s(（])\(esc)\\s*\\d"
                    if rawText.range(of: pattern, options: .regularExpression) != nil {
                        return code
                    }
                } else if token.allSatisfy({ $0.isASCII && $0.isLetter }) {
                    let pattern = "(?<![A-Z])\(token)(?![A-Z])"
                    if upper.range(of: pattern, options: .regularExpression) != nil {
                        return code
                    }
                } else {
                    if upper.contains(token) {
                        return code
                    }
                }
            }
        }

        // Domestic Alipay/WeChat receipt screenshots rarely print "¥" next to the hero amount,
        // and Vision OCR can misread tiny icons (e.g. a yellow coin badge or "S" glyph) as "$".
        // Never infer USD from a bare "$" on a domestic receipt screenshot.
        let isDomesticReceipt = rawText.contains("账单详情")
            || rawText.contains("账单管理")
            || rawText.contains("账单服务")
            || rawText.contains("收款方全称")
            || rawText.contains("收单机构")
            || rawText.contains("交易单号")
            || rawText.contains("商户单号")
            || rawText.contains("当前状态")
            || rawText.contains("支付方式")
            || rawText.contains("付款方式")

        // Bare "$" fallback: only outside domestic receipts, require a real price-like amount
        // (e.g. "$12.50" or "$25", not OCR noise like "$2026" or letters glued to "$").
        if !isDomesticReceipt,
           !rawText.contains("¥"), !rawText.contains("￥"), !upper.contains("CNY"), !rawText.contains("人民币"),
           let re = try? NSRegularExpression(pattern: #"(?:^|\s)\$\s*(\d+(?:\.\d{1,2})?)(?=\s|$)"#) {
            let ns = rawText as NSString
            let matches = re.matches(in: rawText, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let num = ns.substring(with: m.range(at: 1))
                // Skip calendar years misread with "$"
                if num.hasPrefix("202") || num.hasPrefix("203") || num.hasPrefix("199") { continue }
                return "USD"
            }
        }

        return "CNY"
    }
}
