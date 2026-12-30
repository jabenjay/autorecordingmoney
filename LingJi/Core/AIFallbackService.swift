import Foundation

struct SuggestedRegexRule {
    let name: String
    let pattern: String
    let keywords: [String]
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

    static func parseBillText(_ text: String, availableCategories: [String], preferredSource: BillSource?) async throws -> AIFallbackResult {
        guard AISettings.isEnabled else { throw AIFallbackError.disabled }
        let apiKey = AISettings.apiKey
        guard !apiKey.isEmpty else { throw AIFallbackError.missingAPIKey }

        var base = AISettings.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        guard let url = URL(string: base) else { throw AIFallbackError.invalidURL }

        let systemPrompt = """
        你是一个精准的中文账单解析器。只返回合法 JSON，不要包含 Markdown 代码块或任何多余文字。
        请完成两件事：
        1) 从账单文本提取记账字段；
        2) 同时生成一条可复用的通用正则表达式 suggestedRule（供 App 下次本地直接匹配，免再调 AI）。

        JSON 字段说明：
        - amount: number（必填，正数，保留两位小数）
        - direction: "expense" 或 "income"（退款、收款、工资、红包属于 income）
        - category: string（从 \(availableCategories.joined(separator: "、")) 中选最合适的一个）
        - merchant: string（商户或对方名称）
        - cardTail: string（银行卡末4位数字，没有则空字符串）
        - platform: string（如 招商银行 / 微信支付 / 支付宝 / 美团）
        - orderNo: string（交易单号，没有则空字符串）
        - balanceAfter: number 或 null（文本明确给出交易后余额时填写）
        - suggestedRule: 对象或 null，包含：
          - name: string（简短规则名，如 "招行消费短信" 或 "拼多多订单页"）
          - pattern: string（必须使用标准命名捕获组：(?<amount>[\\d,]+\\.\\d{2})、(?<merchant>.+?)、(?<cardTail>\\d{4}) 等；必须兼容 dotAll 跨行匹配，不要把本次的具体金额或具体商户写死，使用非贪婪 .+?，确保能直接匹配当前输入文本）
          - keywords: string[]（1~2 个简短固定关键词，如 ["支付成功"] 或 ["招商银行","消费"]）
        """

        let body = ChatRequest(
            model: AISettings.model,
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: text)
            ],
            temperature: 0.1,
            stream: false
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(body)

        let session = makeSession(timeout: 45)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw AIFallbackError.badResponse(errText)
        }

        let chatResp = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let rawContent = chatResp.choices.first?.message.content else {
            throw AIFallbackError.badResponse("模型未返回内容")
        }

        let jsonStr = rawContent
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let jsonData = jsonStr.data(using: .utf8) else {
            throw AIFallbackError.badResponse("JSON 编码错误")
        }

        let payload = try JSONDecoder().decode(AIParsedPayload.self, from: jsonData)
        guard payload.amount > 0 else {
            throw AIFallbackError.badResponse("金额无效")
        }

        let dir: BillDirection = payload.direction.lowercased() == "income" ? .income : .expense
        let fallbackCat = dir == .income ? "其他" : "未分类"
        let source = preferredSource ?? .ai

        let candidate = ParsedBillCandidate(
            amount: (payload.amount * 100).rounded() / 100,
            direction: dir,
            category: payload.category ?? fallbackCat,
            merchant: payload.merchant ?? fallbackCat,
            cardTail: (payload.cardTail ?? "").filter { $0.isNumber },
            platform: payload.platform ?? "AI识别",
            orderNo: payload.orderNo ?? "",
            timeRaw: "",
            balanceAfter: payload.balanceAfter,
            source: .ai,
            matchedRuleName: "AI 识别 (\(AISettings.model))",
            rawText: text
        )

        var suggested: SuggestedRegexRule? = nil
        if let sr = payload.suggestedRule,
           let pat = sr.pattern?.trimmingCharacters(in: .whitespacesAndNewlines),
           !pat.isEmpty {
            let ruleName = (sr.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
                ?? "\(candidate.platform)\(source.displayName)（AI生成）"
            let kws = (sr.keywords ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            suggested = SuggestedRegexRule(name: ruleName, pattern: pat, keywords: kws)
        }

        return AIFallbackResult(candidate: candidate, suggestedRule: suggested)
    }
}
