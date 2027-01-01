import Foundation
import UIKit

struct SuggestedRegexRule {
    let name: String
    let pattern: String
    let keywords: [String]
    let excludeKeywords: [String]
    let merchantPattern: String
    let notePattern: String
    let orderNoPattern: String
    let cardTailPattern: String
    let timePattern: String
    let sourceRaw: String
    let platform: String
    let defaultCategory: String
}

struct AIFallbackResult {
    let candidate: ParsedBillCandidate
    let suggestedRule: SuggestedRegexRule?
}

enum AIFallbackError: LocalizedError {
    case disabled
    case missingAPIKey
    case invalidURL
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .disabled: return "AI 自动识别已关闭"
        case .missingAPIKey: return "尚未配置 AI API Key"
        case .invalidURL: return "AI API 地址格式错误"
        case .badResponse(let msg): return "AI 返回解析失败：\(msg)"
        }
    }
}

enum AIFallbackService {
    private struct ChatRequest: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }
        let model: String
        let messages: [Message]
        let temperature: Double
        let stream: Bool
        let max_tokens: Int?
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable {
                let content: String
            }
            let message: Message
        }
        let choices: [Choice]
    }

    private struct AISuggestedRulePayload: Decodable {
        let name: String?
        let pattern: String?
        let keywords: [String]?
    }

    private struct AIParsedPayload: Decodable {
        let amount: Double
        let direction: String
        let category: String?
        let merchant: String?
        let cardTail: String?
        let platform: String?
        let orderNo: String?
        let balanceAfter: Double?
        let suggestedRule: AISuggestedRulePayload?
    }


    private static func makeSession(timeout: TimeInterval) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }

    struct ConnectionTestResult {
        let ok: Bool
        let latencyMs: Int
        let message: String
    }

    /// Tests the currently entered OpenAI-compatible Base URL, API Key, and Model with a lightweight ping.
    static func testConnection(baseURL: String, apiKey: String, model: String) async -> ConnectionTestResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        var base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\t"))

        guard !base.isEmpty else {
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "请先填写 API 地址（Base URL）")
        }
        guard !trimmedKey.isEmpty else {
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "请先填写 API Key")
        }
        guard !trimmedModel.isEmpty else {
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "请先填写模型名称")
        }
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        guard let url = URL(string: base) else {
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "API 地址格式无效：\(base)")
        }

        let body: [String: Any] = [
            "model": trimmedModel,
            "messages": [["role": "user", "content": "ping"]],
            "max_tokens": 16,
            "temperature": 0,
            "stream": false
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "构造测试请求失败")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = httpBody

        let session = makeSession(timeout: 30)
        defer { session.finishTasksAndInvalidate() }

        let start = Date()
        do {
            let (data, response) = try await session.data(for: req)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            guard let http = response as? HTTPURLResponse else {
                return ConnectionTestResult(ok: false, latencyMs: ms, message: "未收到有效的 HTTP 响应")
            }
            if (200...299).contains(http.statusCode) {
                return ConnectionTestResult(ok: true, latencyMs: ms, message: "连接成功 · HTTP \(http.statusCode) · 延迟 \(ms) ms")
            }
            let snippet = (String(data: data, encoding: .utf8) ?? "").prefix(140)
            let hint: String
            switch http.statusCode {
            case 401, 403: hint = "API Key 无效或无权限"
            case 404: hint = "接口路径不存在，请检查 Base URL（是否需包含 /v1）"
            case 429: hint = "请求过于频繁或额度不足"
            default: hint = snippet.isEmpty ? "服务端返回错误" : String(snippet)
            }
            return ConnectionTestResult(ok: false, latencyMs: ms, message: "连接失败（HTTP \(http.statusCode)）：\(hint)")
        } catch {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return ConnectionTestResult(ok: false, latencyMs: ms, message: "网络错误：\(error.localizedDescription)")
        }
    }

    private struct VisionChatRequest: Encodable {
        struct ContentPart: Encodable {
            struct ImageURL: Encodable {
                let url: String
            }
            let type: String
            let text: String?
            let image_url: ImageURL?
        }
        struct Message: Encodable {
            let role: String
            let content: [ContentPart]
        }
        let model: String
        let messages: [Message]
        let temperature: Double
        let stream: Bool
        let max_tokens: Int?
    }

    private static func makeFastBillPrompt(availableCategories: [String]) -> String {
        """
        你是中文账单解析器。只输出一个合法 JSON 对象（以 { 开头、} 结尾），不要任何解释或代码块，不要生成正则。
        字段：
        - amount: number（实付正数，取整单最终「实付/实付款/合计」总额）
        - direction: "expense" 或 "income"（退款/收款/红包/工资为 income）
        - category: string（严格且只能从以下当前可用二级分类列表中选一个，列表之外的分类严禁输出：\(availableCategories.joined(separator: "、"))）
        - merchant: string（真实店铺/品牌名，严禁填页面导航或按钮词：回首页/返回首页/首页/返回/客服/分享/购物车/更多/我的/优惠/总优惠/订单截图/价格明细/待收货/待使用）
        - note: string（简短口语化的一句消费备注，4~16字，提炼核心店名或商品动作，如「购买安佳稀奶油」「高德打车消费」「鸡柳大人外卖消费」「购买卤鸡脚筋」「好医保长期医疗缴费」「佰特宠物医院心超」；去掉长串规格/单号/-美团App-/待发货/共X件，严禁填回首页/返回/客服/分享/我的等按钮词；无明确内容填 ""）
        - cardTail: string（仅银行卡末4位，无则 ""，禁填手机号掩码）
        - platform: string（如 淘宝闪购/美团/微信支付/支付宝/招商银行）
        - orderNo: string（订单号，无则 ""）
        - voucherExpiry: string（若为团购券/代金券/次卡/核销券/兑换券且页面有到期日/有效期至/截止时间，填 YYYY-MM-DD；否则填 ""）
        - voucherCode: string（券码/核销码，无则 ""）
        """
    }

    static func parseBillTextFast(_ text: String, availableCategories: [String], preferredSource: BillSource?, timeout: TimeInterval = 18) async throws -> AIFallbackResult {
        guard AISettings.isEnabled else { throw AIFallbackError.disabled }
        let apiKey = AISettings.apiKey
        guard !apiKey.isEmpty else { throw AIFallbackError.missingAPIKey }

        var base = AISettings.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        guard let url = URL(string: base) else { throw AIFallbackError.invalidURL }

        let systemText = makeFastBillPrompt(availableCategories: availableCategories)
        let reqBody = ChatRequest(
            model: AISettings.model,
            messages: [
                .init(role: "system", content: systemText),
                .init(role: "user", content: text)
            ],
            temperature: 0,
            stream: false,
            max_tokens: 1024
        )

        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(reqBody)

        let session = makeSession(timeout: timeout)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw AIFallbackError.badResponse(errText)
        }
        return try decodeFallbackResult(from: data, rawText: text, preferredSource: preferredSource, isVision: false)
    }

    private static func makeSystemPrompt(availableCategories: [String]) -> String {
        """
        你是一个精准的中文账单解析器。必须直接以 { 开头、以 } 结尾输出单个合法 JSON 对象，严禁输出任何开场白、解释、思考过程、核对步骤或 Markdown 代码块。
        请完成两件事：
        1) 从账单提取本次记账字段；
        2) 为当前页面版式编写一条可长期复用的「全字段正则规则」suggestedRule，尽可能把整页所有固定结构（页面指纹 + 金额 + 商家 + 商品备注 + 订单号 + 卡尾号 + 时间）都写成通用正则表达式，供下次遇到同版式页面时本地直接秒匹配、不再调用 AI。

        JSON 字段说明：
        - amount: number（必填，实付正数，保留两位小数；若同时出现划线原价/总价/商品单价实付/打包费/配送费/优惠金额，必须取整单最终「实付」「实付款」「合计」后的实际支付总额）
        - direction: "expense" 或 "income"（退款、收款、工资、红包属于 income）
        - category: string（必须严格从以下当前可用二级分类列表中选择最合适的一个，列表之外的分类严禁使用：\(availableCategories.joined(separator: "、"))）
        - merchant: string（必填，真实店铺/商户/品牌名，如「塔斯汀·中国汉堡」「同庆楼」「星巴克」；严禁填入任何按钮/导航/状态/优惠词：回首页、返回首页、首页、返回、关闭、分享、客服、购物车、去结算、更多、我的、优惠、总优惠、已优惠、商品优惠、配送费优惠、订单截图、商品下架、已签收、待发货、待收货、待使用、交易成功、价格明细、订单已完成）
        - note: string（可选，用简短口语化的一句中文备注总结本次消费，4~16字，例如「购买安佳稀奶油」「高德打车消费」「购买帽子」「鸡柳大人外卖消费」「宠物医保缴费」「购买卤鸡脚筋」「川岛屋蛋糕模具」「维德医疗医用外科口罩购买」「好医保长期医疗缴费」「佰特宠物医院螺旋CT心超」；遇超长商品名或账单页「商品」字段时保留核心店名与商品，自动去掉规格参数、末尾「-美团App-」、长单号、待发货/实付款/共X件；严禁填回首页/返回/客服/分享/我的/优惠/价格明细等词；无明确商品或店铺信息时返回 ""）
        - cardTail: string（仅限银行卡/信用卡末 4 位数字，如「尾号1873」「信用卡8025」；没有明确支付卡号时必须返回空字符串 ""。严禁把手机号掩码后 4 位如 187****6981、订单号后 4 位、年份或门牌号当成 cardTail）
        - platform: string（如 淘宝闪购 / 淘宝 / 天猫 / 招商银行 / 微信支付 / 支付宝 / 美团 / 抖音）
        - orderNo: string（交易单号或订单编号，没有则空字符串）
        - voucherExpiry: string（若为团购券/代金券/次卡/兑换券/核销券且页面有有效期/到期日，填 YYYY-MM-DD；否则 ""）
        - voucherCode: string（券码/核销码，无则 ""）
        - balanceAfter: number 或 null（文本明确给出交易后余额时填写）
        - suggestedRule: 对象或 null（务必尽力生成完整多字段规则），包含：
          - name: string（简短清晰的规则名，如 "淘宝闪购订单页" 或 "招行消费短信"）
          - source: "sms" | "notice" | "bill" | "order"
          - keywords: string[]（2~4 个该版式独有的固定中文指纹词，如 ["闪购","订单已完成","价格明细"]，确保不同页面不会串扰）
          - excludeKeywords: string[]（可选，易混淆版式的排除词，如 ["已退款"]）
          - pattern: string（必填，主金额正则，必须含命名捕获组 (?<amount>[\\d,]+(?:\\.\\d{1,2})?)；兼容 dotAll 跨行匹配，绝不要写死本次具体金额/商家/订单号；当页面有「价格明细」「总优惠」「实付」汇总行时，必须锚定汇总行而不是单品实付！）
          - merchantPattern: string（推荐，专门匹配商家/店铺名的正则，用第 1 捕获组或 (?<merchant>...) 提取，兼容单行或换行 OCR；绝不能捕获「优惠/订单截图/价格明细」等词）
          - notePattern: string（可选，匹配核心商品名/摘要的正则，用第 1 捕获组或 (?<note>...)）
          - orderNoPattern: string（可选，匹配订单号/交易单号的正则，如 订单号[：:\\s]*([A-Za-z0-9]{10,32})）
          - cardTailPattern: string（可选，仅在页面确有银行卡尾号时填写，如 尾号(\\d{4})，严禁匹配手机号掩码）
          - timePattern: string（可选，匹配下单/支付时间的正则）
        """
    }

    private static func extractFlexibleDouble(_ value: Any?) -> Double? {
        if let n = value as? NSNumber {
            let d = n.doubleValue
            return d.isFinite ? d : nil
        }
        if let d = value as? Double { return d.isFinite ? d : nil }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String {
            let cleaned = s
                .replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: "￥", with: "")
                .replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "元", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let d = Double(cleaned), d.isFinite { return d }
            if let range = cleaned.range(of: #"-?\d+(?:\.\d+)?"#, options: .regularExpression),
               let d = Double(cleaned[range]), d.isFinite {
                return d
            }
        }
        return nil
    }

    private static func extractFlexibleString(_ value: Any?) -> String? {
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        if let n = value as? NSNumber {
            return n.stringValue
        }
        return nil
    }

    private static func extractJSONObjectString(from raw: String) -> String {
        var s = raw
        // Strip <think>...</think> reasoning blocks if returned by reasoning/flash models
        if let thinkRe = try? NSRegularExpression(pattern: #"<think>[\s\S]*?</think>"#, options: [.caseInsensitive]) {
            let ns = s as NSString
            s = thinkRe.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        s = s
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```JSON", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract outermost balanced JSON object { ... }
        if let firstBrace = s.firstIndex(of: "{"),
           let lastBrace = s.lastIndex(of: "}"),
           firstBrace <= lastBrace {
            return String(s[firstBrace...lastBrace])
        }
        return s
    }

    /// Recovers complete key-value pairs from a JSON object truncated mid-stream (e.g. cut off at `"platform":"`).
    private static func salvageTruncatedJSON(from raw: String) -> [String: Any]? {
        guard let start = raw.firstIndex(of: "{") else { return nil }
        let body = String(raw[raw.index(after: start)...])
        var result: [String: Any] = [:]

        // Match complete string fields: "key": "value"
        if let strRe = try? NSRegularExpression(pattern: #""([A-Za-z_][A-Za-z0-9_]*)"\s*:\s*"((?:\.|[^"\])*)""#) {
            let ns = body as NSString
            for m in strRe.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: m.range(at: 1))
                let rawVal = ns.substring(with: m.range(at: 2))
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\"#, with: "\\")
                result[key] = rawVal
            }
        }
        // Match complete numeric fields: "key": 33.66
        if let numRe = try? NSRegularExpression(pattern: #""([A-Za-z_][A-Za-z0-9_]*)"\s*:\s*(-?\d+(?:\.\d+)?)"#) {
            let ns = body as NSString
            for m in numRe.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: m.range(at: 1))
                if result[key] == nil, let num = Double(ns.substring(with: m.range(at: 2))) {
                    result[key] = num
                }
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func decodeFallbackResult(from data: Data, rawText: String, preferredSource: BillSource?, isVision: Bool) throws -> AIFallbackResult {
        guard let rootObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let snippet = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            throw AIFallbackError.badResponse("接口返回的不是合法 JSON：\(snippet)")
        }
        if let errObj = rootObj["error"] as? [String: Any],
           let errMsg = errObj["message"] as? String, !errMsg.isEmpty {
            throw AIFallbackError.badResponse(errMsg)
        }
        guard let choices = rootObj["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            let snippet = String((String(data: data, encoding: .utf8) ?? "").prefix(120))
            throw AIFallbackError.badResponse("模型响应缺少 choices/message：\(snippet)")
        }

        let rawContent: String
        if let str = message["content"] as? String {
            rawContent = str
        } else if let parts = message["content"] as? [[String: Any]] {
            rawContent = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        } else if let reasoning = message["reasoning_content"] as? String {
            rawContent = reasoning
        } else {
            throw AIFallbackError.badResponse("模型未返回文本内容")
        }

        let jsonStr = extractJSONObjectString(from: rawContent)
        let dict: [String: Any]
        if let jsonData = jsonStr.data(using: .utf8),
           let parsed = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] {
            dict = parsed
        } else if let salvaged = salvageTruncatedJSON(from: jsonStr),
                  let salvagedAmount = extractFlexibleDouble(salvaged["amount"]),
                  abs(salvagedAmount) > 0 {
            dict = salvaged
        } else {
            let snippet = String(rawContent.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            throw AIFallbackError.badResponse("未能提取账单 JSON：\(snippet)")
        }

        guard let amountVal = extractFlexibleDouble(dict["amount"]), abs(amountVal) > 0 else {
            throw AIFallbackError.badResponse("未识别到有效金额")
        }
        let amount = abs(amountVal)
        let dirStr = (extractFlexibleString(dict["direction"]) ?? "expense").lowercased()
        let dir: BillDirection = (dirStr == "income" || dirStr.contains("收入") || dirStr.contains("退款")) ? .income : .expense
        let fallbackCat = dir == .income ? "其他" : "未分类"
        let source = preferredSource ?? .ai
        let tag = isVision ? "AI 识图" : "AI 识别"

        let candidate = ParsedBillCandidate(
            amount: (amount * 100).rounded() / 100,
            direction: dir,
            category: extractFlexibleString(dict["category"]) ?? fallbackCat,
            merchant: extractFlexibleString(dict["merchant"]) ?? fallbackCat,
            cardTail: (extractFlexibleString(dict["cardTail"]) ?? "").filter { $0.isNumber },
            platform: extractFlexibleString(dict["platform"]) ?? tag,
            orderNo: extractFlexibleString(dict["orderNo"]) ?? "",
            timeRaw: "",
            balanceAfter: extractFlexibleDouble(dict["balanceAfter"]),
            source: .ai,
            matchedRuleName: "\(tag) (\(AISettings.model))",
            rawText: rawText,
            note: extractFlexibleString(dict["note"]) ?? "",
            voucherExpiry: extractFlexibleString(dict["voucherExpiry"]) ?? "",
            voucherCode: extractFlexibleString(dict["voucherCode"]) ?? ""
        )

        var suggested: SuggestedRegexRule? = nil
        if let sr = dict["suggestedRule"] as? [String: Any],
           let pat = extractFlexibleString(sr["pattern"]),
           !pat.isEmpty {
            let ruleName = extractFlexibleString(sr["name"]) ?? "\(candidate.platform)\(source.displayName)（AI生成）"
            func parseStringList(_ val: Any?) -> [String] {
                if let arr = val as? [Any] {
                    return arr.compactMap { extractFlexibleString($0) }
                } else if let str = extractFlexibleString(val) {
                    return str.components(separatedBy: CharacterSet(charactersIn: ",，、"))
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                }
                return []
            }
            let kws = parseStringList(sr["keywords"])
            let exKws = parseStringList(sr["excludeKeywords"])
            let srcRaw = extractFlexibleString(sr["source"]) ?? source.rawValue
            suggested = SuggestedRegexRule(
                name: ruleName,
                pattern: pat,
                keywords: kws,
                excludeKeywords: exKws,
                merchantPattern: extractFlexibleString(sr["merchantPattern"]) ?? "",
                notePattern: extractFlexibleString(sr["notePattern"]) ?? "",
                orderNoPattern: extractFlexibleString(sr["orderNoPattern"]) ?? "",
                cardTailPattern: extractFlexibleString(sr["cardTailPattern"]) ?? "",
                timePattern: extractFlexibleString(sr["timePattern"]) ?? "",
                sourceRaw: srcRaw,
                platform: candidate.platform,
                defaultCategory: candidate.category
            )
        }
        return AIFallbackResult(candidate: candidate, suggestedRule: suggested)
    }

    static func parseBillImage(
        base64: String,
        fallbackText: String,
        availableCategories: [String],
        preferredSource: BillSource?,
        timeout: TimeInterval = 35
    ) async throws -> AIFallbackResult {
        guard AISettings.isEnabled else { throw AIFallbackError.disabled }
        let apiKey = AISettings.apiKey
        guard !apiKey.isEmpty else { throw AIFallbackError.missingAPIKey }

        var base = AISettings.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        guard let url = URL(string: base) else { throw AIFallbackError.invalidURL }

        let rawPayload: String
        if let range = base64.range(of: "base64,", options: .caseInsensitive) {
            rawPayload = String(base64[range.upperBound...])
        } else {
            rawPayload = base64
        }
        let compactBase64 = rawPayload.filter { !$0.isWhitespace }
        guard let imgData = Data(base64Encoded: compactBase64, options: .ignoreUnknownCharacters), !imgData.isEmpty else {
            throw AIFallbackError.badResponse("截图 Base64 数据无效，请重试")
        }

        // Detect actual magic bytes; convert HEIC or unknown formats to clean JPEG
        let bytes = [UInt8](imgData.prefix(12))
        let mimeType: String
        let finalData: Data
        if bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
            mimeType = "image/jpeg"
            finalData = imgData
        } else if bytes.count >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
            mimeType = "image/png"
            finalData = imgData
        } else if bytes.count >= 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50 {
            mimeType = "image/webp"
            finalData = imgData
        } else if let uiImage = UIImage(data: imgData), let jpeg = uiImage.jpegData(compressionQuality: 0.72) {
            mimeType = "image/jpeg"
            finalData = jpeg
        } else {
            throw AIFallbackError.badResponse("无法转换截图为有效图片格式")
        }
        let dataURL = "data:\(mimeType);base64,\(finalData.base64EncodedString())"

        let systemText = makeSystemPrompt(availableCategories: availableCategories)
        let body = VisionChatRequest(
            model: AISettings.model,
            messages: [
                .init(role: "system", content: [.init(type: "text", text: systemText, image_url: nil)]),
                .init(role: "user", content: [
                    .init(type: "text", text: fallbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "请直接识别这张账单/订单/券截图并只返回以 { 开头的记账 JSON（注意区分实付金额与原价、购买日期与券到期日）。"
                        : "请结合下方截图与系统 OCR 文字一起解析，注意区分实付金额与原价、购买日期与券到期日。严禁输出任何解释文字，直接以 { 开头返回合法 JSON。\n\n【OCR 文字参考】\n\(fallbackText.prefix(2000))", image_url: nil),
                    .init(type: "image_url", text: nil, image_url: .init(url: dataURL))
                ])
            ],
            temperature: 0.1,
            stream: false,
            max_tokens: 1024
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(body)

        let session = makeSession(timeout: timeout)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw AIFallbackError.badResponse(errText)
        }
        return try decodeFallbackResult(from: data, rawText: fallbackText, preferredSource: preferredSource, isVision: true)
    }

    static func parseBillText(_ text: String, availableCategories: [String], preferredSource: BillSource?, timeout: TimeInterval = 45) async throws -> AIFallbackResult {
        guard AISettings.isEnabled else { throw AIFallbackError.disabled }
        let apiKey = AISettings.apiKey
        guard !apiKey.isEmpty else { throw AIFallbackError.missingAPIKey }

        var base = AISettings.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        guard let url = URL(string: base) else { throw AIFallbackError.invalidURL }

        let systemPrompt = makeSystemPrompt(availableCategories: availableCategories)

        let body = ChatRequest(
            model: AISettings.model,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: text)
            ],
            temperature: 0.1,
            stream: false,
            max_tokens: 1024
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(body)

        let session = makeSession(timeout: timeout)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw AIFallbackError.badResponse(errText)
        }

        return try decodeFallbackResult(from: data, rawText: text, preferredSource: preferredSource, isVision: false)
    }
}
