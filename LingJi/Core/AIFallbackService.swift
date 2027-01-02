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
    var extraCandidates: [ParsedBillCandidate] = []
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
        var diagnosticLog: String? = nil
    }

    private static func formatErrorChain(_ error: Error, maxDepth: Int = 4) -> [String] {
        var lines: [String] = []
        var current: NSError? = error as NSError
        var depth = 0
        while let err = current, depth < maxDepth {
            let prefix = depth == 0 ? "error" : "underlying[\(depth)]"
            lines.append("\(prefix).domain: \(err.domain)")
            lines.append("\(prefix).code: \(err.code)")
            lines.append("\(prefix).desc: \(err.localizedDescription)")
            if let reason = err.localizedFailureReason, !reason.isEmpty {
                lines.append("\(prefix).reason: \(reason)")
            }
            let interestingKeys = [
                "_kCFStreamErrorDomainKey",
                "_kCFStreamErrorCodeKey",
                "NSURLErrorFailingURLStringErrorKey",
                "NSErrorFailingURLStringKey",
                "_NSURLErrorRelatedURLSessionTaskErrorKey"
            ]
            for key in interestingKeys {
                if let val = err.userInfo[key] {
                    lines.append("\(prefix).\(key): \(String(describing: val))")
                }
            }
            if err.userInfo["NSURLErrorFailingURLPeerTrustErrorKey"] != nil {
                lines.append("\(prefix).hasPeerTrust: true")
            }
            current = err.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return lines
    }

    private static func networkErrorHint(for err: NSError) -> String {
        guard err.domain == NSURLErrorDomain else { return err.localizedDescription }
        switch err.code {
        case NSURLErrorSecureConnectionFailed: return "TLS 握手失败（-1200）"
        case NSURLErrorServerCertificateHasBadDate: return "证书日期无效或手机时间有偏差（-1201）"
        case NSURLErrorServerCertificateUntrusted: return "服务器证书不受信任（-1202）"
        case NSURLErrorServerCertificateHasUnknownRoot: return "未知的根证书颁发机构（-1203）"
        case NSURLErrorServerCertificateNotYetValid: return "证书尚未生效或手机时间有偏差（-1204）"
        case NSURLErrorClientCertificateRejected: return "客户端证书被拒绝（-1205）"
        case NSURLErrorClientCertificateRequired: return "需要客户端证书（-1206）"
        case NSURLErrorTimedOut: return "连接超时（-1001）"
        case NSURLErrorCannotFindHost: return "DNS 无法解析域名（-1003）"
        case NSURLErrorCannotConnectToHost: return "无法连接到服务器（-1004）"
        case NSURLErrorNetworkConnectionLost: return "网络连接中断（-1005）"
        case NSURLErrorNotConnectedToInternet: return "当前无网络连接（-1009）"
        default: return "\(err.localizedDescription)（\(err.code)）"
        }
    }

    private static func buildDiagnosticLog(
        rawBaseURL: String,
        resolvedURL: String,
        model: String,
        latencyMs: Int,
        http: HTTPURLResponse? = nil,
        bodySnippet: String? = nil,
        error: Error? = nil
    ) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
        let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "?"
        let osVersion = "\(ProcessInfo.processInfo.operatingSystemVersionString)"
        let keySource = AISettings.hasCustomAPIKey ? "custom" : "built-in"

        var lines: [String] = [
            "=== 记账吧 连接诊断 ===",
            "time: \(iso.string(from: Date()))",
            "app: \(version) (\(build))",
            "os: iOS \(osVersion)",
            "rawBaseURL: \(rawBaseURL)",
            "resolvedURL: \(resolvedURL)",
            "model: \(model)",
            "keySource: \(keySource)",
            "latencyMs: \(latencyMs)",
            "sessionPolicy: ephemeral + reloadIgnoringLocalCacheData"
        ]
        if let http {
            lines.append("http.status: \(http.statusCode)")
            let headerKeys = ["server", "cf-ray", "cf-cache-status", "content-type", "date", "alt-svc"]
            for hk in headerKeys {
                if let hv = http.value(forHTTPHeaderField: hk) {
                    lines.append("header.\(hk): \(hv)")
                }
            }
        }
        if let bodySnippet, !bodySnippet.isEmpty {
            lines.append("bodySnippet: \(bodySnippet)")
        }
        if let error {
            lines.append(contentsOf: formatErrorChain(error))
        }
        return lines.joined(separator: "\n")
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
            let log = buildDiagnosticLog(rawBaseURL: baseURL, resolvedURL: base, model: trimmedModel, latencyMs: 0)
            return ConnectionTestResult(ok: false, latencyMs: 0, message: "API 地址格式无效：\(base)", diagnosticLog: log)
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
                let log = buildDiagnosticLog(rawBaseURL: baseURL, resolvedURL: base, model: trimmedModel, latencyMs: ms)
                return ConnectionTestResult(ok: false, latencyMs: ms, message: "未收到有效的 HTTP 响应", diagnosticLog: log)
            }
            if (200...299).contains(http.statusCode) {
                let log = buildDiagnosticLog(rawBaseURL: baseURL, resolvedURL: base, model: trimmedModel, latencyMs: ms, http: http)
                return ConnectionTestResult(ok: true, latencyMs: ms, message: "连接成功 · HTTP \(http.statusCode) · 延迟 \(ms) ms", diagnosticLog: log)
            }
            let snippet = String((String(data: data, encoding: .utf8) ?? "").prefix(300))
            let hint: String
            switch http.statusCode {
            case 401, 403: hint = "API Key 无效或无权限"
            case 404: hint = "接口路径不存在，请检查 Base URL（是否需包含 /v1）"
            case 429: hint = "请求过于频繁或额度不足"
            default: hint = snippet.isEmpty ? "服务端返回错误" : String(snippet.prefix(140))
            }
            let log = buildDiagnosticLog(rawBaseURL: baseURL, resolvedURL: base, model: trimmedModel, latencyMs: ms, http: http, bodySnippet: snippet)
            return ConnectionTestResult(ok: false, latencyMs: ms, message: "连接失败（HTTP \(http.statusCode)）：\(hint)", diagnosticLog: log)
        } catch {
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let nsErr = error as NSError
            let hint = networkErrorHint(for: nsErr)
            let log = buildDiagnosticLog(rawBaseURL: baseURL, resolvedURL: base, model: trimmedModel, latencyMs: ms, error: error)
            return ConnectionTestResult(ok: false, latencyMs: ms, message: "网络错误：\(hint)", diagnosticLog: log)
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

    private static func currentDateContext() -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd HH:mm (EEEE)"
        return df.string(from: Date())
    }

    private static func makeFastBillPrompt(availableCategories: [String]) -> String {
        let nowText = currentDateContext()
        let cats = availableCategories.joined(separator: "、")
        return """
        你是高精度通用中文账单解析器。每次请求都是独立单轮任务，请严格按下方规则从任意 App 的账单、订单、短信、银行通知或团购券截图中提取结构化记账信息。
        当前时间：\(nowText)（用于换算「今天/昨天/X天后过期」等相对日期）。
        输出要求：必须直接以 { 开头、以 } 结尾输出单个合法 JSON 对象，严禁输出任何解释、思考过程、核对步骤或 Markdown 代码块。

        【核心判别规则（适用于所有 App）】
        0. 多笔订单列表与无效订单过滤（极其重要）：
           - **自动跳过无效/未成交订单**：只要订单卡片或账单状态为 **「交易已取消 / 已取消 / 交易关闭 / 已关闭 / 已退款 / 退款成功 / 退货退款成功 / 已退货 / 待付款 / 待支付 / 未支付 / 拼单失败 / 支付失败 / 订单已失效 / 已撤销」**，**必须直接跳过，绝不要提取、也不要放进 `orders` 列表**（例如订单列表第 1 单写「交易已取消」、第 2 单写「交易成功」，只提取第 2 单）。
           - 若同一截图/文本包含**多笔有效成交的独立订单卡片**（如拼多多/抖音/淘宝/美团「全部订单」列表），**把所有完整可见且有效成交的订单全部提取出来**，输出为 `{"orders":[{...},{...}]}`（每笔独立一条，严禁合并金额）。若只剩 1 笔有效订单，可直接输出单个 JSON 对象；若页面里**全部**都是已取消/已退款/待付款订单，输出 `{"orders":[]}`。
           - 每个订单卡片内的 `voucherExpiry` / `voucherCode` **只属于该卡片本身**，绝不可把页面中其他订单（尤其是已取消/已退款的团购券）的有效期串到实物快递/商城商品订单（如「运输中」「待收货」「交易完成」「7天无理由退货」）上！实物订单必须填 `""`。
        1. 金额（amount，必填正数，最多两位小数）：
           - 永远取整笔交易最终实际支付/扣款/入账总额：优先「实付 / 实付款 / 合计 / 交易金额 / 扣款 / 支付金额 / 到账」（注意：状态为已取消/待付款、仅标「应付」的订单属于未成交订单，必须按规则 0 直接跳过）。
           - 严禁误取：商品标题右侧的标价/原价（如订单卡片右上角 `¥79.00` 而右下角写 `实付 ¥43.40` 时**必须取 43.40**；标价 `¥32.00` 而右下角写 `合计 ¥18.09` 时**必须取 18.09**；标价 `¥67.90` 而右下角写 `合计 ¥55.80` 时**必须取 55.80**）、划线原价、打包/配送费分项、优惠/立减/红包抵扣额、代金券面值（如「100元代金券」实付62.30必须取62.30）、「累计省XX元」「还差XX元免配」、推荐/广告栏价格。
        2. 方向（direction）：
           - "income"：退款/已退款/原路退回/退货/冲正、收款、工资、奖金、返现、红包收入、他人转入、带「+」号的入账。
           - "expense"：付款/消费/扣款/购买/买券/缴费/充值/转账转出、带「-」号的支出（默认）。
        3. 商户/摘要（merchant，必填，简短自然、最贴合本次真实消费）：
           - **严格区分「本次已购订单」与「页面推荐/广告位」**：在订单详情页中，**顶部与「实付 / 实付款 / x1 / 已使用 / 交易完成」紧邻的商品**才是用户真实购买的商品，品牌/门店名常位于订单顶部或「适用门店」栏（如「赛百味」「织遇潮袜」「盒马鲜生」）。页面中部或底部的「适用门店下方推荐套餐 / 商家推荐 / 热销推荐 / 猜你喜欢 / 更多优惠 / 横排多个带省略号 `...` 的商品卡片（如 `【现磨咖啡早...`、`【超值】(小...`、`人气三明治`）」全都是**广告推荐位**，**严禁**从中提取商户、备注、分类或金额！
           - **结合品牌常识反推商家**：如果订单顶部只有商品名称、没有直接写明店铺名（或品牌名在下方「适用门店」里），请结合你对常见品牌与招牌商品的常识知识，直接识别出对应的真实品牌填入 `merchant`，再把本次购买的具体商品填入 `note`（例如「超值加料香溢蛋料（一勺）」对应品牌是「赛百味」，则 `merchant` 填「赛百味」、`note` 填「超值加料香溢蛋料」；同理如「生椰拿铁」→ 瑞幸咖啡、「伯牙绝弦」→ 霸王茶姬、「嫩牛五方」→ 肯德基、「板烧鸡腿堡」→ 麦当劳等）。
           - 根据本次真实已购订单提炼最合理、真实、易读的商户或消费摘要（优先清晰的品牌/店铺名；若确实无法确定品牌，可适当润色为自然简短描述）。严禁填入状态栏、导航按钮、提示语、广告推荐商品或残缺截断文字。
        4. 备注（note，4~16字，简短自然）：
           - 必须严格描述**本次真实购买的商品/服务**（即顶部与实付金额对应的商品，如「超值加料香溢蛋料（一勺）」「购买三双高筒运动袜」「购买20元代金券」「盒马蒜香烤鱼」），允许适度整理润色为自然中文，去掉长串营销标签（如「【达播大场】」）、SKU 规格、数量（「共X件」）或界面提示语。
           - **严禁**抄录推荐/广告栏里的商品文字，**严禁**输出带未闭合括号或截断省略号的残缺碎片（如 `【超值】(小.`）。
        5. 分类（category，必填）：
           - 必须严格且只能从以下当前可用分类列表中选一个最贴切的值，严禁自造或输出列表之外的分类：\(cats)
           - 【分类判别原则】必须优先根据**真实商家名称和商品/服务内容本身**归类，严禁仅因支付或下单平台是支付宝/微信/美团/抖音/淘宝就草率归入「生活用品 / 日用 / 购物 / 其他」。
           - 若商家名或商品本身直接包含或明确属于某个细分场景（例如「XX火锅/串串/冒菜」→ 火锅、「XX烧烤/烤肉」→ 烧烤、「瑞幸/星巴克/咖啡」→ 咖啡、「XX奶茶」→ 奶茶、「XX大药房/医院/诊所」→ 医疗/药品、「宠物医院/猫粮/狗粮」→ 宠物、「滴滴/地铁/加油/停车」→ 交通、「理发/美发/美甲」→ 美容美发、「电影/门票/健身」→ 娱乐/运动），必须精准归入对应细分分类；只有确实购买纸巾、洗护、清洁剂等居家日用品时才归入「生活用品」。
        6. 银行卡尾号（cardTail）：
           - 仅限明确的银行卡/信用卡/储蓄卡末 4 位数字（如「建设银行信用卡(7627)」→ "7627"）。无明确银行卡时填 ""；严禁把手机号掩码（187****6981）、订单号、券码、年份或门牌号当卡尾号。
        7. 平台（platform）与订单号（orderNo）：
           - platform 填来源平台（如 淘宝闪购/美团/饿了么/盒马/支付宝/微信支付/京东/拼多多/抖音/招商银行/建设银行），无法判断填 ""。
           - orderNo 必须严格原样提取页面上的交易单号/订单编号（一字不差，仅去空格，严禁修改或编造），无则 ""。
        8. 团购券/代金券/次卡（voucherExpiry 与 voucherCode）：
           - 页面明确为代金券/团购券/兑换券/次卡/核销券时：将「有效期至 / 请在 YYYY.MM.DD 前到店消费 / 到期 / 过期」转为 YYYY-MM-DD 填入 voucherExpiry（注意区分「到期日」与「下单/支付日期」，绝不可混淆）。若页面写「X天后过期」，按当前时间推算准确日期。无则 ""。
           - voucherCode 填券码/核销码（去掉空格），无则 ""。

        【JSON 输出字段】
        {"amount":0.00,"direction":"expense","category":"","merchant":"","note":"","cardTail":"","platform":"","orderNo":"","voucherExpiry":"","voucherCode":""}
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
            max_tokens: 2048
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
        let nowText = currentDateContext()
        let cats = availableCategories.joined(separator: "、")
        return """
        你是高精度通用中文账单与视觉截图解析器。每次请求都是独立单轮任务，请同时查看图片（如有）与 OCR 文字，精准提取本次账单并生成可复用的通用规则。
        当前时间：\(nowText)（用于换算「今天/昨天/X天后过期」等相对日期）。
        输出要求：必须直接以 { 开头、以 } 结尾输出单个合法 JSON 对象，严禁输出任何开场白、解释、思考过程、核对步骤或 Markdown 代码块。

        【核心判别规则（适用于所有 App 版式）】
        0. 多笔订单列表与无效订单过滤（极其重要）：
           - **自动跳过无效/未成交订单**：只要订单卡片或账单状态为 **「交易已取消 / 已取消 / 交易关闭 / 已关闭 / 已退款 / 退款成功 / 退货退款成功 / 已退货 / 待付款 / 待支付 / 未支付 / 拼单失败 / 支付失败 / 订单已失效 / 已撤销」**，**必须直接跳过，绝不要提取、也不要放进 `orders` 列表**（例如拼多多/淘宝/抖音订单列表第 1 单写「交易已取消」、第 2 单写「交易成功」，只提取第 2 单）。
           - 若同一截图/文本包含**多笔有效成交的独立订单卡片**（如拼多多/抖音/淘宝/美团「全部订单」列表），**把所有完整可见且有效成交的订单全部提取出来**，输出为 `{"orders":[{...},{...}]}`（每笔独立一条，严禁合并金额）。若只剩 1 笔有效订单，可直接输出单个 JSON 对象；若页面里**全部**都是已取消/已退款/待付款订单，输出 `{"orders":[]}`。
           - 每个订单卡片内的 `voucherExpiry` / `voucherCode` **只属于该卡片本身**，绝不可把页面中其他订单（尤其是已取消/已退款的团购券）的有效期串到实物快递/商城商品订单（如「运输中」「待收货」「交易完成」「7天无理由退货」）上！实物订单必须填 `""`。
        1. 金额（amount，必填正数，保留两位小数）：
           - 永远取整笔交易最终实际支付/扣款/入账总额：优先「实付 / 实付款 / 合计 / 交易金额 / 扣款 / 支付金额 / 到账」（注意：状态为已取消/待付款、仅标「应付」的订单属于未成交订单，必须按规则 0 直接跳过）。
           - 严禁误取：商品标题右侧的标价/原价（如订单卡片右上角 `¥79.00` 而右下角写 `实付 ¥43.40` 时**必须取 43.40**；标价 `¥32.00` 而右下角写 `合计 ¥18.09` 时**必须取 18.09**；标价 `¥67.90` 而右下角写 `合计 ¥55.80` 时**必须取 55.80**）、划线原价、打包/配送费分项、优惠/立减/红包抵扣额、代金券面值（如「100元代金券」实付62.30必须取62.30）、「累计省XX元」「还差XX元免配」、推荐/广告栏价格。
        2. 方向（direction）：
           - "income"：退款/已退款/原路退回/退货/冲正、收款、工资、奖金、返现、红包收入、他人转入、带「+」号的入账。
           - "expense"：付款/消费/扣款/购买/买券/缴费/充值/转账转出、带「-」号的支出。
        3. 商户/摘要（merchant，必填，简短自然、最贴合本次真实消费）：
           - **严格区分「本次已购订单」与「页面推荐/广告位」**：在订单详情页中，**顶部与「实付 / 实付款 / x1 / 已使用 / 交易完成」紧邻的商品**才是用户真实购买的商品，品牌/门店名常位于订单顶部或「适用门店」栏（如「赛百味」「织遇潮袜」「塔斯汀·中国汉堡」「盒马鲜生」）。页面中部或底部的「适用门店下方推荐套餐 / 商家推荐 / 热销推荐 / 猜你喜欢 / 更多优惠 / 横排多个带省略号 `...` 的商品卡片（如 `【现磨咖啡早...`、`【超值】(小...`、`人气三明治`）」全都是**广告推荐位**，**严禁**从中提取商户、备注、分类或金额！
           - **结合品牌常识反推商家**：如果订单顶部只有商品名称、没有直接写明店铺名（或品牌名在下方「适用门店」里），请结合你对常见品牌与招牌商品的常识知识，直接识别出对应的真实品牌填入 `merchant`，再把本次购买的具体商品填入 `note`（例如「超值加料香溢蛋料（一勺）」对应品牌是「赛百味」，则 `merchant` 填「赛百味」、`note` 填「超值加料香溢蛋料」；同理如「生椰拿铁」→ 瑞幸咖啡、「伯牙绝弦」→ 霸王茶姬、「嫩牛五方」→ 肯德基、「板烧鸡腿堡」→ 麦当劳等）。
           - 根据本次真实已购订单提炼最合理、真实、易读的商户或消费摘要（优先清晰的品牌/店铺名；若确实无法确定品牌，可适当润色为自然简短描述）。严禁填入状态栏、导航按钮、提示语、广告推荐商品或残缺截断文字。
        4. 备注（note，4~16字，简短自然）：
           - 必须严格描述**本次真实购买的商品/服务**（即顶部与实付金额对应的商品，如「超值加料香溢蛋料（一勺）」「购买三双高筒运动袜」「购买20元代金券」「盒马蒜香烤鱼」），可适度润色归纳，去掉长串营销标签（如「【达播大场】」）、SKU 规格、末尾「-美团App-」、长单号及界面提示语。
           - **严禁**抄录推荐/广告栏里的商品文字，**严禁**输出带未闭合括号或截断省略号的残缺碎片（如 `【超值】(小.`）。
        5. 分类（category，必填）：
           - 必须严格且只能从以下当前可用二级分类列表中选择最贴切的一个，严禁自造或输出列表之外的分类：\(cats)
           - 【分类判别原则】必须优先根据**真实商家名称和商品/服务内容本身**归类，严禁仅因支付或下单平台是支付宝/微信/美团/抖音/淘宝就草率归入「生活用品 / 日用 / 购物 / 其他」。若商家名或商品本身明确属于餐饮（火锅/烧烤/奶茶/咖啡/甜品/快餐等）、交通、医疗药品、宠物、娱乐运动、水电通讯、美容美发等细分场景，必须优先匹配对应精准分类。
        6. 银行卡尾号（cardTail）：
           - 仅限明确的银行卡/信用卡/储蓄卡末 4 位数字（如「尾号1873」「建设银行信用卡(7627)」）；无明确支付卡号时填 ""。严禁把手机号掩码（187****6981）、订单号后 4 位、券码、年份或门牌号当成 cardTail。
        7. platform / orderNo / balanceAfter：
           - platform：如 淘宝闪购 / 淘宝 / 天猫 / 招商银行 / 建设银行 / 微信支付 / 支付宝 / 美团 / 饿了么 / 盒马 / 京东 / 拼多多 / 抖音。
           - orderNo：必须严格原样提取页面上的交易单号或订单编号（一字不差，仅去空格，严禁修改或编造），没有则 ""。
           - balanceAfter：文本明确给出交易后余额时填 number，否则 null。
        8. 团购券/代金券/次卡（voucherExpiry 与 voucherCode）：
           - 明确为团购券/代金券/次卡/兑换券/核销券时，将「有效期至 / 请在 YYYY.MM.DD 前到店消费 / 到期 / 过期」转为 YYYY-MM-DD 填入 voucherExpiry（切勿把到期日当作消费/支付日期）；若写「X天后过期」则按当前时间推算。无则 ""。
           - voucherCode：券码/核销码（去掉空格），无则 ""。
        9. suggestedRule（对象或 null，尽力生成可长期复用的通用规则）：
           - name: 规则名（如 "淘宝闪购订单页" 或 "招行消费短信"）
           - source: "sms" | "notice" | "bill" | "order"
           - keywords: 2~4 个该版式独有的固定中文指纹词
           - excludeKeywords: 可选，易混淆版式的排除词（如 ["已退款"]）
           - pattern: 必填，主金额正则，含命名捕获组 (?<amount>[\\d,]+(?:\\.\\d{1,2})?)，兼容跨行匹配，绝不写死本次具体金额/商家/订单号；有汇总行时必须锚定汇总行而非单品价
           - merchantPattern / notePattern / orderNoPattern / cardTailPattern / timePattern: 可选通用提取正则（严禁捕获提示语/按钮词/手机号掩码）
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
                  (extractFlexibleDouble(salvaged["amount"]).map { abs($0) > 0 } == true || salvaged["orders"] != nil) {
            dict = salvaged
        } else {
            let snippet = String(rawContent.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            throw AIFallbackError.badResponse("未能提取账单 JSON：\(snippet)")
        }

        let source = preferredSource ?? .ai
        let tag = isVision ? "AI 识图" : "AI 识别"
        func makeCandidate(from item: [String: Any]) -> ParsedBillCandidate? {
            guard let amountVal = extractFlexibleDouble(item["amount"]), abs(amountVal) > 0 else {
                return nil
            }
            let amount = abs(amountVal)
            let dirStr = (extractFlexibleString(item["direction"]) ?? "expense").lowercased()
            let dir: BillDirection = (dirStr == "income" || dirStr.contains("收入") || dirStr.contains("退款")) ? .income : .expense
            let fallbackCat = dir == .income ? "其他" : "未分类"
            return ParsedBillCandidate(
                amount: (amount * 100).rounded() / 100,
                direction: dir,
                category: extractFlexibleString(item["category"]) ?? fallbackCat,
                merchant: extractFlexibleString(item["merchant"]) ?? fallbackCat,
                cardTail: (extractFlexibleString(item["cardTail"]) ?? "").filter { $0.isNumber },
                platform: extractFlexibleString(item["platform"]) ?? tag,
                orderNo: extractFlexibleString(item["orderNo"]) ?? "",
                timeRaw: "",
                balanceAfter: extractFlexibleDouble(item["balanceAfter"]),
                source: .ai,
                matchedRuleName: "\(tag) (\(AISettings.model))",
                rawText: rawText,
                note: extractFlexibleString(item["note"]) ?? "",
                voucherExpiry: extractFlexibleString(item["voucherExpiry"]) ?? "",
                voucherCode: extractFlexibleString(item["voucherCode"]) ?? ""
            )
        }

        let allCandidates: [ParsedBillCandidate]
        if let ordersArr = dict["orders"] as? [[String: Any]] {
            if ordersArr.isEmpty {
                throw AIFallbackError.badResponse("页面订单均为已取消、已退款或未付款，已自动跳过")
            }
            allCandidates = ordersArr.compactMap { makeCandidate(from: $0) }
        } else if let single = makeCandidate(from: dict) {
            allCandidates = [single]
        } else {
            allCandidates = []
        }

        guard let candidate = allCandidates.first else {
            throw AIFallbackError.badResponse("未识别到有效消费账单")
        }
        let extraCandidates = Array(allCandidates.dropFirst())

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
        return AIFallbackResult(candidate: candidate, suggestedRule: suggested, extraCandidates: extraCandidates)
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
            max_tokens: 2048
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
            max_tokens: 2048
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
