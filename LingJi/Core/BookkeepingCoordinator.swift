import CoreGraphics
import Foundation
import UIKit
import SwiftData

struct RecordingResult {
    let bill: BillRecord
    let deduplicated: Bool
    let usedAI: Bool
    let learnedRuleName: String?
    var suggestedAccount: SuggestedAccount? = nil
}

@MainActor
enum BookkeepingCoordinator {
    nonisolated static func isCNY(_ code: String) -> Bool {
        let up = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return up.isEmpty || up == "CNY" || up == "RMB"
    }

    private static func makeCompactJPEGBASE64(from cgImage: CGImage, maxWidth: CGFloat = 768, quality: CGFloat = 0.60) -> String? {
        let uiImage = UIImage(cgImage: cgImage)
        let size = uiImage.size
        guard size.width > 0, size.height > 0 else { return nil }
        let targetSize: CGSize
        if size.width > maxWidth {
            let scale = maxWidth / size.width
            targetSize = CGSize(width: maxWidth, height: size.height * scale)
        } else {
            targetSize = size
        }
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)?.base64EncodedString()
    }

    private static func makeCompactJPEGBASE64(fromBase64 raw: String, maxWidth: CGFloat = 768, quality: CGFloat = 0.60) -> String? {
        let stripped: String
        if let range = raw.range(of: "base64,", options: .caseInsensitive) {
            stripped = String(raw[range.upperBound...])
        } else {
            stripped = raw
        }
        guard let data = Data(base64Encoded: stripped, options: .ignoreUnknownCharacters),
              let uiImage = UIImage(data: data),
              let cgImage = uiImage.cgImage else {
            return nil
        }
        return makeCompactJPEGBASE64(from: cgImage, maxWidth: maxWidth, quality: quality)
    }

    static func processCGImage(_ cgImage: CGImage, context: ModelContext) async throws -> RecordingResult {
        LiveActivityManager.start(stage: "识别中", sourceLabel: "账单", merchant: "正在识别账单…")
        let ocrText = try await OCRService.recognizeText(from: cgImage)
        let fallbackImg = makeCompactJPEGBASE64(from: cgImage)
        return try await processText(ocrText, preferredSource: .bill, imageBase64: fallbackImg, context: context)
    }

    /// All bills recorded in the most recent `processText` / `processBase64Image` call (supports multi-order pages).
    static var lastBatchBills: [BillRecord] = []

    static func processBase64Image(_ base64: String, context: ModelContext, preferFastTextAI: Bool = false, suppressResultCard: Bool = false, startLiveActivity: Bool = true) async throws -> RecordingResult {
        if startLiveActivity {
            LiveActivityManager.start(stage: "识别中", sourceLabel: "账单", merchant: "正在识别账单…")
        }
        let ocrText = try await OCRService.recognizeText(fromBase64: base64)
        let compactImg = makeCompactJPEGBASE64(fromBase64: base64)
        return try await processText(ocrText, preferredSource: .bill, imageBase64: compactImg, preferFastTextAI: preferFastTextAI, suppressResultCard: suppressResultCard, context: context)
    }

    static func processText(_ rawText: String, preferredSource: BillSource?, imageBase64: String? = nil, preferFastTextAI: Bool = false, suppressResultCard: Bool = false, context: ModelContext) async throws -> RecordingResult {
        lastBatchBills = []
        let rules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
        let candidate: ParsedBillCandidate
        var usedAI = false
        var learnedRuleName: String? = nil

        let junkMerchants: Set<String> = ["", "优惠", "总优惠", "已优惠", "共优惠", "商品优惠", "配送费优惠", "订单截图", "订单已完成", "价格明细", "未分类", "其他", "购物", "餐饮", "外卖"]
        func localRuleFallback() -> ParsedBillCandidate? {
            guard var regexHit = RuleEngine.match(text: rawText, rules: rules, preferredSource: preferredSource) else {
                return nil
            }
            // If an order page contains both per-item "实付" and a final order total "实付款/实付总额/合计",
            // always prefer the explicit order total (supporting 1- or 2-decimal totals like ¥42.2).
            if let totalAmount = BillDetailEnricher.bestOrderTotal(rawText: rawText, currentAmount: regexHit.amount) {
                regexHit = ParsedBillCandidate(
                    amount: totalAmount,
                    direction: regexHit.direction,
                    category: regexHit.category,
                    merchant: regexHit.merchant,
                    cardTail: regexHit.cardTail,
                    platform: regexHit.platform,
                    orderNo: regexHit.orderNo,
                    timeRaw: regexHit.timeRaw,
                    balanceAfter: regexHit.balanceAfter,
                    source: regexHit.source,
                    matchedRuleName: regexHit.matchedRuleName,
                    rawText: regexHit.rawText,
                    note: regexHit.note
                )
            }
            // Quality gate: reject junk/empty merchant results so bad local rules are never silently committed
            let trimmedMerchant = regexHit.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            if regexHit.amount <= 0 || junkMerchants.contains(trimmedMerchant) || BillDetailEnricher.isGarbage(trimmedMerchant) {
                return nil
            }
            return regexHit
        }

        func isNetworkOrTimeoutError(_ error: Error) -> Bool {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain {
                let netCodes: Set<Int> = [
                    NSURLErrorTimedOut,
                    NSURLErrorNotConnectedToInternet,
                    NSURLErrorNetworkConnectionLost,
                    NSURLErrorCannotFindHost,
                    NSURLErrorCannotConnectToHost,
                    NSURLErrorDNSLookupFailed,
                    NSURLErrorDataNotAllowed,
                    NSURLErrorInternationalRoamingOff
                ]
                if netCodes.contains(ns.code) { return true }
            }
            let lower = error.localizedDescription.lowercased()
            return lower.contains("timeout") || lower.contains("timed out") || lower.contains("超时")
                || lower.contains("offline") || lower.contains("not connected") || lower.contains("无网络")
                || lower.contains("网络") || lower.contains("connection")
        }

        // AI-first strategy: whenever network & AI are reachable, always prefer AI for higher accuracy
        // and richer 2-level categorization / colloquial notes.
        // Fall back to locally saved AI-learned rules only when offline, poor network, or AI times out / fails.
        let allCategories = CategoryMeta.allSubcategoryNames(for: .expense) + CategoryMeta.allSubcategoryNames(for: .income)
        var aiResultOpt: AIFallbackResult? = nil
        var aiErrorOpt: Error? = nil

        do {
            let hasGoodOCR = rawText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12
            if preferFastTextAI && hasGoodOCR {
                // Background fast path: send compact OCR text (~1-2 KB) only, with no regex generation.
                // Do NOT fall back to heavy Vision inside iOS's ~25s background window; on timeout/offline,
                // fall back to local learned rules first (or keep staged image if no rule matches).
                let aiRes = try await AIFallbackService.parseBillTextFast(
                    String(rawText.prefix(2000)),
                    availableCategories: allCategories,
                    preferredSource: preferredSource,
                    timeout: 20
                )
                aiResultOpt = aiRes
                PendingRuleLearnStore.enqueue(
                    rawText: String(rawText.prefix(2200)),
                    sourceRaw: (preferredSource ?? .bill).rawValue,
                    amount: aiRes.candidate.amount,
                    directionRaw: aiRes.candidate.direction.rawValue,
                    platform: aiRes.candidate.platform,
                    category: aiRes.candidate.category,
                    merchant: aiRes.candidate.merchant
                )
            } else if hasGoodOCR {
                // Foreground AI-first path: try fast OCR text JSON first, then enqueue full-field regex learning.
                // On network/timeout failure, skip slow Vision retry and fall back directly to local learned rules.
                do {
                    let aiRes = try await AIFallbackService.parseBillTextFast(
                        String(rawText.prefix(2000)),
                        availableCategories: allCategories,
                        preferredSource: preferredSource,
                        timeout: 30
                    )
                    aiResultOpt = aiRes
                    PendingRuleLearnStore.enqueue(
                        rawText: String(rawText.prefix(2200)),
                        sourceRaw: (preferredSource ?? .bill).rawValue,
                        amount: aiRes.candidate.amount,
                        directionRaw: aiRes.candidate.direction.rawValue,
                        platform: aiRes.candidate.platform,
                        category: aiRes.candidate.category,
                        merchant: aiRes.candidate.merchant
                    )
                } catch {
                    if isNetworkOrTimeoutError(error) {
                        throw error
                    }
                    if let imageBase64, !imageBase64.isEmpty {
                        aiResultOpt = try await AIFallbackService.parseBillImage(
                            base64: imageBase64,
                            fallbackText: String(rawText.prefix(2000)),
                            availableCategories: allCategories,
                            preferredSource: preferredSource,
                            timeout: 45
                        )
                    } else {
                        aiResultOpt = try await AIFallbackService.parseBillText(
                            String(rawText.prefix(2200)),
                            availableCategories: allCategories,
                            preferredSource: preferredSource,
                            timeout: 45
                        )
                    }
                }
            } else if let imageBase64, !imageBase64.isEmpty {
                aiResultOpt = try await AIFallbackService.parseBillImage(
                    base64: imageBase64,
                    fallbackText: String(rawText.prefix(2000)),
                    availableCategories: allCategories,
                    preferredSource: preferredSource,
                    timeout: 50
                )
            } else {
                aiResultOpt = try await AIFallbackService.parseBillText(
                    rawText,
                    availableCategories: allCategories,
                    preferredSource: preferredSource,
                    timeout: 50
                )
            }
        } catch {
            aiErrorOpt = error
        }

        if let aiResult = aiResultOpt {
            candidate = aiResult.candidate
            usedAI = true

            // Automatically validate & save the AI-generated regex rule to SwiftData (iCloud synced)
            // so future offline / timeout scenarios have up-to-date local fallback rules.
            if let suggested = aiResult.suggestedRule {
                learnedRuleName = validateAndSaveSuggestedRule(
                    suggested,
                    for: candidate,
                    rawText: rawText,
                    source: preferredSource ?? .bill,
                    existingRules: rules,
                    context: context
                )
            }
        } else if let fallbackHit = localRuleFallback() {
            // AI failed (no network / poor connection / timeout / error) -> fall back to local AI-learned rule
            candidate = fallbackHit
            usedAI = false
        } else {
            let err = aiErrorOpt ?? NSError(domain: "LingJi", code: -1, userInfo: [NSLocalizedDescriptionKey: "识别超时或未匹配到本地规则"])
            if suppressResultCard {
                LiveActivityManager.endImmediately()
            } else {
                await LiveActivityManager.fail(message: err.localizedDescription)
            }
            throw err
        }

        let preDetectedCurrency = ExchangeRateService.detectCurrency(in: candidate.rawText)
        if !isCNY(preDetectedCurrency) {
            _ = await ExchangeRateService.shared.refreshNow()
        }
        let isMultiOrder = !(aiResultOpt?.extraCandidates.isEmpty ?? true)
        let primaryResult = try commitCandidate(candidate, usedAI: usedAI, learnedRuleName: learnedRuleName, skipWholePageVoucherFallback: isMultiOrder || usedAI, suppressLiveActivity: isMultiOrder || suppressResultCard, context: context)
        var allRecorded: [BillRecord] = [primaryResult.bill]
        if let extras = aiResultOpt?.extraCandidates, !extras.isEmpty {
            for extra in extras {
                if extra.direction == .income && RecordingMode.current == .expenseOnly { continue }
                if let extraRes = try? commitCandidate(extra, usedAI: usedAI, learnedRuleName: nil, skipWholePageVoucherFallback: true, suppressLiveActivity: true, context: context) {
                    allRecorded.append(extraRes.bill)
                }
            }
            if suppressResultCard {
                LiveActivityManager.endImmediately()
            } else {
                let handled = LiveActivityManager.finishMultiple(bills: allRecorded, learnedRuleName: learnedRuleName)
                if !handled {
                    let sum = allRecorded.reduce(0.0) { $0 + ($1.direction == .income ? $1.amount : -$1.amount) }
                    let summaryText = allRecorded.prefix(3).map { $0.merchant }.joined(separator: "、")
                    NotificationManager.sendStatus(
                        id: "lingji_multi_recorded",
                        title: "已自动记账 \(allRecorded.count) 笔 · \(sum > 0 ? "+" : "-")¥\(String(format: "%.2f", abs(sum)))",
                        body: summaryText,
                        silent: false
                    )
                }
            }
        } else if suppressResultCard {
            LiveActivityManager.endImmediately()
        }
        lastBatchBills = allRecorded
        return primaryResult
    }

    /// Validates an AI-generated regex against the exact rawText before persisting it,
    /// guaranteeing it compiles cleanly, extracts the matching amount, and doesn't duplicate an existing rule.
    @discardableResult
    static func validateAndSaveSuggestedRule(
        _ suggested: SuggestedRegexRule,
        for candidate: ParsedBillCandidate,
        rawText: String,
        source: BillSource,
        existingRules: [RegexRule],
        context: ModelContext
    ) -> String? {
        // 1. Must compile cleanly
        guard RuleEngine.validatePattern(suggested.pattern) == nil else {
            return nil
        }

        // 2. Validate optional field sub-patterns independently so one bad optional regex doesn't block the whole rule
        func sanitizedSubPattern(_ pat: String) -> String {
            let trimmed = pat.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, RuleEngine.validatePattern(trimmed) == nil else { return "" }
            return trimmed
        }
        let validMerchantPat = sanitizedSubPattern(suggested.merchantPattern)
        let validNotePat = sanitizedSubPattern(suggested.notePattern)
        let validOrderNoPat = sanitizedSubPattern(suggested.orderNoPattern)
        let validCardTailPat = sanitizedSubPattern(suggested.cardTailPattern)
        let validTimePat = sanitizedSubPattern(suggested.timePattern)

        // 3. Skip if exact same fingerprint + pattern already exists
        let newKeywordsCSV = suggested.keywords.joined(separator: ",")
        guard !existingRules.contains(where: {
            $0.pattern == suggested.pattern &&
            $0.keywordsCSV == newKeywordsCSV &&
            $0.merchantPattern == validMerchantPat
        }) else {
            return nil
        }

        // 4. Dry-run verify against rawText: must hit and extract the same amount (±0.01)
        let resolvedSource = BillSource(rawValue: suggested.sourceRaw) ?? source
        let safeSource: BillSource = (resolvedSource == .ai || resolvedSource == .ocr || resolvedSource == .manual) ? .bill : resolvedSource
        let tempRule = RegexRule(
            ruleKey: "ai_auto_\(Int(Date().timeIntervalSince1970))_\(Int.random(in: 100...999))",
            name: suggested.name,
            source: safeSource,
            direction: candidate.direction,
            platform: suggested.platform.isEmpty ? candidate.platform : suggested.platform,
            enabled: true,
            priority: 90,
            keywords: suggested.keywords,
            excludeKeywords: suggested.excludeKeywords,
            pattern: suggested.pattern,
            merchantPattern: validMerchantPat,
            notePattern: validNotePat,
            orderNoPattern: validOrderNoPat,
            cardTailPattern: validCardTailPat,
            timePattern: validTimePat,
            defaultCategory: suggested.defaultCategory.isEmpty ? candidate.category : suggested.defaultCategory
        )

        guard let dryHit = RuleEngine.match(text: rawText, rules: [tempRule], preferredSource: tempRule.source),
              abs(dryHit.amount - candidate.amount) < 0.01 else {
            return nil
        }

        // Drop merchantPattern if dry-run captured a known junk word
        let badMerchants: Set<String> = ["优惠", "总优惠", "已优惠", "共优惠", "商品优惠", "配送费优惠", "订单截图", "订单已完成", "价格明细", "商品下架", "已签收"]
        let dryMerchant = dryHit.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tempRule.merchantPattern.isEmpty && (badMerchants.contains(dryMerchant) || BillDetailEnricher.isGarbage(dryMerchant)) {
            tempRule.merchantPattern = ""
        }

        context.insert(tempRule)
        try? context.save()
        return tempRule.name
    }

    static func commitCandidate(_ candidate: ParsedBillCandidate, usedAI: Bool, learnedRuleName: String? = nil, skipWholePageVoucherFallback: Bool = false, suppressLiveActivity: Bool = false, context: ModelContext) throws -> RecordingResult {
        let mode = RecordingMode.current
        if !mode.allows(candidate.direction) {
            let reason = "当前为「\(mode.title)」，已跳过\(candidate.direction.shortName)记录"
            LiveActivityManager.fail(message: reason)
            NotificationManager.sendStatus(id: "lingji_mode_skip", title: "已按记账模式跳过", body: "\(reason)：\(candidate.merchant) ¥\(String(format: "%.2f", candidate.amount))", silent: true)
            throw NSError(domain: "LingJi", code: 1001, userInfo: [NSLocalizedDescriptionKey: reason])
        }
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let merchantRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []

        // Apply user-learned merchant -> category memory before falling back to rule/AI category
        var resolvedCategory = candidate.category
        if let learned = merchantRules.first(where: {
            $0.direction == candidate.direction &&
            !$0.merchantKeyword.isEmpty &&
            candidate.merchant.localizedCaseInsensitiveContains($0.merchantKeyword)
        }) {
            resolvedCategory = learned.category
            learned.hitCount += 1
            learned.updatedAt = Date()
        }
        let usedLearnedRule = merchantRules.contains(where: {
            $0.direction == candidate.direction &&
            !$0.merchantKeyword.isEmpty &&
            candidate.merchant.localizedCaseInsensitiveContains($0.merchantKeyword)
        })
        if !usedLearnedRule {
            let previewMerchant = (candidate.source == .ai && !BillDetailEnricher.isGarbage(candidate.merchant)) ? BillDetailEnricher.cleanLine(candidate.merchant) : BillDetailEnricher.bestMerchant(rawText: candidate.rawText, candidateMerchant: candidate.merchant, fallback: resolvedCategory)
            resolvedCategory = BillDetailEnricher.inferCategory(
                merchant: previewMerchant,
                rawText: candidate.rawText,
                currentCategory: resolvedCategory,
                direction: candidate.direction
            )
        }
        // Strictly guarantee final category is inside the user's CURRENT active secondary categories
        resolvedCategory = CategoryMeta.coerceToActiveCategory(resolvedCategory, direction: candidate.direction)
        let matchedAccount = AccountMatcher.matchAccount(for: candidate, in: accounts)

        // Dedup check: 1) exact orderNo, 2) 5-minute same amount + direction + account
        let allBills = (try? context.fetch(FetchDescriptor<BillRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        if !candidate.orderNo.isEmpty,
           let dup = allBills.first(where: { $0.orderNo == candidate.orderNo && $0.direction == candidate.direction }) {
            if dup.merchant.isEmpty || dup.merchant == "未分类" { dup.merchant = candidate.merchant }
            if dup.cardTail.isEmpty { dup.cardTail = candidate.cardTail }
            try context.save()
        WidgetSnapshotUpdater.sync(context: context)
            NotificationManager.removeStatus(id: "lingji_live_status")
            let dupHandled = suppressLiveActivity ? true : LiveActivityManager.finish(bill: dup, learnedRuleName: learnedRuleName)
            PendingBGImageStore.clear()
            if !dupHandled && !suppressLiveActivity && Date().timeIntervalSince(dup.createdAt) > 60 {
                NotificationManager.sendStatus(
                    id: "lingji_dup_\(dup.id.uuidString)",
                    title: "已记录过该笔账单（已去重）",
                    body: "\(dup.merchant) · ¥\(String(format: "%.2f", dup.amount)) 已在账单列表中"
                )
            }
            return RecordingResult(bill: dup, deduplicated: true, usedAI: usedAI, learnedRuleName: learnedRuleName)
        }

        let fiveMinsAgo = Date().addingTimeInterval(-300)
        if let fuzzyDup = allBills.first(where: {
            $0.createdAt >= fiveMinsAgo &&
            abs($0.amount - candidate.amount) < 0.001 &&
            $0.direction == candidate.direction &&
            $0.accountId == matchedAccount?.id &&
            ($0.cardTail == candidate.cardTail || $0.merchant == candidate.merchant)
        }) {
            if fuzzyDup.orderNo.isEmpty && !candidate.orderNo.isEmpty { fuzzyDup.orderNo = candidate.orderNo }
            if fuzzyDup.category == "未分类" && candidate.category != "未分类" { fuzzyDup.category = candidate.category }
            try context.save()
            NotificationManager.removeStatus(id: "lingji_live_status")
            let dupHandled = suppressLiveActivity ? true : LiveActivityManager.finish(bill: fuzzyDup, learnedRuleName: learnedRuleName)
            PendingBGImageStore.clear()
            if !dupHandled && !suppressLiveActivity && Date().timeIntervalSince(fuzzyDup.createdAt) > 60 {
                NotificationManager.sendStatus(
                    id: "lingji_dup_\(fuzzyDup.id.uuidString)",
                    title: "已记录过该笔账单（已去重）",
                    body: "\(fuzzyDup.merchant) · ¥\(String(format: "%.2f", fuzzyDup.amount)) 已在账单列表中"
                )
            }
            return RecordingResult(bill: fuzzyDup, deduplicated: true, usedAI: usedAI, learnedRuleName: learnedRuleName)
        }

        let aiCleanMerchant = BillDetailEnricher.cleanLine(candidate.merchant)
        let enrichedMerchant: String = {
            if candidate.source == .ai && !aiCleanMerchant.isEmpty && !BillDetailEnricher.isGarbage(aiCleanMerchant) {
                return aiCleanMerchant
            }
            return BillDetailEnricher.bestMerchant(rawText: candidate.rawText, candidateMerchant: candidate.merchant, fallback: resolvedCategory)
        }()
        let aiCleanNote = BillDetailEnricher.cleanLine(candidate.note)
        let enrichedNote: String = {
            if candidate.source == .ai && !aiCleanNote.isEmpty && !BillDetailEnricher.isGarbage(aiCleanNote) {
                return aiCleanNote
            }
            return BillDetailEnricher.bestOrderNote(rawText: candidate.rawText, merchant: enrichedMerchant, preferredNote: candidate.note, learnedRuleName: learnedRuleName)
        }()
        let rawParsedDate = BillDetailEnricher.bestPaymentDate(rawText: candidate.rawText, timeRaw: candidate.timeRaw)
        let parsedDate: Date = {
            if let d = rawParsedDate, d <= Date().addingTimeInterval(3600) {
                return d
            }
            return Date()
        }()
        let orderMeta = BillDetailEnricher.extractOrderMetadata(from: candidate.rawText)
        let enrichedOrderNo = !candidate.orderNo.isEmpty
            ? candidate.orderNo
            : (!orderMeta.orderNo.isEmpty
                ? orderMeta.orderNo
                : (!orderMeta.merchantOrderNo.isEmpty ? orderMeta.merchantOrderNo : orderMeta.tradeNo))
        let voucherInfo: (date: Date?, validityDays: Int?) = {
            guard candidate.direction == .expense else { return (nil, nil) }
            // Prefer per-order AI-extracted YYYY-MM-DD expiry first so multi-order screenshots never leak expiry dates across orders.
            let aiExp = candidate.voucherExpiry.trimmingCharacters(in: .whitespacesAndNewlines)
            if !aiExp.isEmpty {
                let norm = aiExp.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".", with: "-")
                let parts = norm.prefix(10).split(separator: "-").compactMap { Int($0) }
                if parts.count == 3, (2020...2045).contains(parts[0]), (1...12).contains(parts[1]), (1...31).contains(parts[2]) {
                    var c = DateComponents()
                    c.year = parts[0]; c.month = parts[1]; c.day = parts[2]
                    c.hour = 23; c.minute = 59; c.second = 59
                    if let d = Calendar.current.date(from: c) {
                        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: parsedDate), to: Calendar.current.startOfDay(for: d)).day
                        return (d, days.flatMap { $0 > 0 ? $0 : nil })
                    }
                }
            }
            if skipWholePageVoucherFallback || candidate.source == .ai {
                return (nil, nil)
            }
            return BillDetailEnricher.bestVoucherExpiry(from: candidate.rawText, purchaseDate: parsedDate)
        }()
        let finalVoucherCode = (skipWholePageVoucherFallback || candidate.source == .ai)
            ? candidate.voucherCode.trimmingCharacters(in: .whitespacesAndNewlines)
            : (!orderMeta.voucherCode.isEmpty ? orderMeta.voucherCode : candidate.voucherCode.trimmingCharacters(in: .whitespacesAndNewlines))
        let isDetectedVoucher = (voucherInfo.date != nil) || (!finalVoucherCode.isEmpty && candidate.direction == .expense)

        let detectedCurrency = ExchangeRateService.detectCurrency(in: candidate.rawText)
        let resolvedRate = ExchangeRateService.shared.rateToCNY(for: detectedCurrency)
        let resolvedSettlement = isCNY(detectedCurrency)
            ? candidate.amount
            : ((candidate.amount * resolvedRate) * 100).rounded() / 100

        let bill = BillRecord(
            date: parsedDate,
            direction: candidate.direction,
            amount: candidate.amount,
            category: resolvedCategory,
            merchant: enrichedMerchant,
            accountId: matchedAccount?.id,
            accountNameSnapshot: matchedAccount?.name ?? "待选账户",
            cardTail: candidate.cardTail.isEmpty ? AccountMatcher.extractCardTail(from: candidate.rawText) : candidate.cardTail,
            source: candidate.source,
            platform: candidate.platform,
            orderNo: enrichedOrderNo,
            note: enrichedNote,
            rawText: candidate.rawText,
            currency: detectedCurrency,
            settlementAmount: resolvedSettlement,
            settlementCurrency: "CNY",
            exchangeRate: resolvedRate,
            isSettlementManual: false,
            voucherExpiryDate: voucherInfo.date,
            voucherValidityDays: voucherInfo.validityDays,
            voucherStatusRaw: isDetectedVoucher ? "unused" : "",
            tradeNo: orderMeta.tradeNo,
            merchantOrderNo: orderMeta.merchantOrderNo,
            voucherCode: finalVoucherCode,
            goodsName: orderMeta.goodsName,
            fullMerchantName: orderMeta.fullMerchantName
        )

        context.insert(bill)
        if let acc = matchedAccount {
            if let explicitBalance = candidate.balanceAfter {
                acc.balance = (explicitBalance * 100).rounded() / 100
            } else {
                acc.balance = ((acc.balance + bill.signedCNYAmount) * 100).rounded() / 100
            }
        }

        if bill.isRefundEntry {
            _ = reconcileRefund(bill, allBills: allBills, accounts: accounts, context: context)
        }

        try context.save()
        if (bill.voucherExpiryDate != nil && bill.direction == .expense) || bill.isRefundEntry {
            syncVoucherReminders(context: context)
        }
        let skipAccountPrompts = (mode == .expenseOnly)
        let suggestedAccount: SuggestedAccount? = skipAccountPrompts
            ? nil
            : AccountMatcher.detectMissingAccount(for: candidate, in: accounts)
        if let suggestedAccount {
            SuggestedAccountStore.shared.add(suggestedAccount)
        }
        PendingBGImageStore.clear()
        let handledByLiveActivity = suppressLiveActivity ? true : LiveActivityManager.finish(bill: bill, learnedRuleName: learnedRuleName)
        if !handledByLiveActivity && !suppressLiveActivity {
            NotificationManager.sendBillRecorded(
                bill: bill,
                sourceLabel: candidate.source.displayName,
                learnedRuleName: learnedRuleName,
                suggestedAccountName: suggestedAccount?.name,
                needsAccountSelection: skipAccountPrompts ? false : (matchedAccount == nil)
            )
        }
        return RecordingResult(bill: bill, deduplicated: false, usedAI: usedAI, learnedRuleName: learnedRuleName, suggestedAccount: suggestedAccount)
    }

    static func addManualBill(
        direction: BillDirection,
        amount: Double,
        category: String,
        merchant: String,
        account: Account?,
        note: String,
        date: Date,
        currency: String = "CNY",
        settlementAmount: Double? = nil,
        exchangeRate: Double? = nil,
        isSettlementManual: Bool = false,
        tagsCSV: String = "",
        context: ModelContext
    ) {
        let roundedAmount = (amount * 100).rounded() / 100
        let finalRate: Double
        let finalSettlement: Double
        if isCNY(currency) {
            finalRate = 1.0
            finalSettlement = roundedAmount
        } else {
            let rate = exchangeRate ?? ExchangeRateService.shared.rateToCNY(for: currency)
            finalRate = rate > 0 ? rate : ExchangeRateService.shared.rateToCNY(for: currency)
            if let settlementAmount, settlementAmount > 0 {
                finalSettlement = (settlementAmount * 100).rounded() / 100
            } else {
                finalSettlement = ((roundedAmount * finalRate) * 100).rounded() / 100
            }
        }

        let bill = BillRecord(
            date: date,
            direction: direction,
            amount: roundedAmount,
            category: category,
            merchant: merchant.isEmpty ? category : merchant,
            accountId: account?.id,
            accountNameSnapshot: account?.name ?? "未指定账户",
            cardTail: account?.tail ?? "",
            source: .manual,
            platform: "手动",
            note: note,
            currency: currency,
            settlementAmount: finalSettlement,
            settlementCurrency: "CNY",
            exchangeRate: finalRate,
            isSettlementManual: isCNY(currency) ? false : isSettlementManual,
            tagsCSV: tagsCSV
        )
        context.insert(bill)
        if let account {
            account.balance = ((account.balance + bill.signedCNYAmount) * 100).rounded() / 100
        }
        try? context.save()
        WidgetSnapshotUpdater.sync(context: context)
    }

    static func updateBill(
        _ bill: BillRecord,
        newDirection: BillDirection,
        newAmount: Double,
        newCategory: String,
        newMerchant: String,
        newAccount: Account?,
        newNote: String,
        newDate: Date,
        newCurrency: String? = nil,
        newSettlementAmount: Double? = nil,
        newExchangeRate: Double? = nil,
        newIsSettlementManual: Bool? = nil,
        newTagsCSV: String? = nil,
        context: ModelContext
    ) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        // Rollback BEFORE mutating any currency/settlement/amount fields
        if let oldId = bill.accountId, let oldAcc = accounts.first(where: { $0.id == oldId }) {
            oldAcc.balance = ((oldAcc.balance - bill.signedCNYAmount) * 100).rounded() / 100
        }

        let resolvedCurrency = newCurrency ?? bill.currency
        let roundedAmount = (newAmount * 100).rounded() / 100

        bill.direction = newDirection
        bill.amount = roundedAmount
        bill.currency = resolvedCurrency
        if isCNY(resolvedCurrency) {
            bill.exchangeRate = 1.0
            bill.settlementAmount = roundedAmount
            bill.settlementCurrency = "CNY"
            bill.isSettlementManual = false
        } else {
            let rate = newExchangeRate ?? ExchangeRateService.shared.rateToCNY(for: resolvedCurrency)
            bill.exchangeRate = rate > 0 ? rate : ExchangeRateService.shared.rateToCNY(for: resolvedCurrency)
            if let newSettlementAmount, newSettlementAmount > 0 {
                bill.settlementAmount = (newSettlementAmount * 100).rounded() / 100
            } else {
                bill.settlementAmount = ((roundedAmount * bill.exchangeRate) * 100).rounded() / 100
            }
            bill.settlementCurrency = "CNY"
            bill.isSettlementManual = newIsSettlementManual ?? bill.isSettlementManual
        }
        if let newTagsCSV {
            bill.tagsCSV = newTagsCSV
        }

        bill.category = newCategory
        bill.merchant = newMerchant.isEmpty ? newCategory : newMerchant
        bill.accountId = newAccount?.id
        bill.accountNameSnapshot = newAccount?.name ?? "未指定账户"
        bill.cardTail = newAccount?.tail ?? ""
        bill.note = newNote
        bill.date = newDate

        if let newAccount {
            newAccount.balance = ((newAccount.balance + bill.signedCNYAmount) * 100).rounded() / 100
        }

        // Learn merchant -> category preference for future auto-bookkeeping
        let kw = bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kw.isEmpty && kw != "未分类" && kw != "其他" && bill.category != "未分类" {
            let mRules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
            if let existing = mRules.first(where: { $0.merchantKeyword == kw && $0.direction == bill.direction }) {
                existing.category = bill.category
                existing.hitCount += 1
                existing.updatedAt = Date()
            } else {
                context.insert(MerchantRule(merchantKeyword: kw, category: bill.category, direction: bill.direction))
            }
        }
        try? context.save()
        WidgetSnapshotUpdater.sync(context: context)
    }

    static func syncVoucherReminders(context: ModelContext) {
        let descriptor = FetchDescriptor<BillRecord>()
        if let bills = try? context.fetch(descriptor) {
            NotificationManager.rescheduleAllVoucherReminders(for: bills)
        }
    }

    static func deleteBill(_ bill: BillRecord, context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let allBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        if let oldId = bill.accountId, let oldAcc = accounts.first(where: { $0.id == oldId }) {
            oldAcc.balance = ((oldAcc.balance - bill.signedCNYAmount) * 100).rounded() / 100
        }
        if let origIdStr = bill.refundsBillId,
           let orig = allBills.first(where: { $0.id.uuidString == origIdStr }) {
            orig.refundedByBillId = nil
            orig.voucherStatusRaw = orig.voucherExpiryDate != nil ? "unused" : ""
        }
        if let refIdStr = bill.refundedByBillId,
           let ref = allBills.first(where: { $0.id.uuidString == refIdStr }) {
            ref.refundsBillId = nil
        }

        context.delete(bill)
        try? context.save()
        WidgetSnapshotUpdater.sync(context: context)
        syncVoucherReminders(context: context)
    }

    /// 3-tier automatic reconciliation for refund bills:
    /// 1) Exact / contained orderNo match
    /// 2) Voucher + same amount + merchant similarity
    /// 3) Same amount + merchant similarity
    @discardableResult
    static func reconcileRefund(
        _ refund: BillRecord,
        allBills: [BillRecord],
        accounts: [Account],
        context: ModelContext
    ) -> BillRecord? {
        guard refund.isRefundEntry, refund.refundsBillId == nil else { return nil }
        let candidates = allBills.filter {
            $0.id != refund.id &&
            $0.direction == .expense &&
            $0.refundedByBillId == nil
        }
        guard !candidates.isEmpty else { return nil }

        let refundIDs = refund.allOrderIdentifiers
        var matched: BillRecord? = nil

        // Tier 1: Cross-match ALL order identifiers (orderNo / merchantOrderNo / tradeNo / voucherCode)
        // Auto-match ONLY when unique.
        if !refundIDs.isEmpty {
            let orderMatches = candidates.filter { orig in
                let origIDs = orig.allOrderIdentifiers
                for rid in refundIDs {
                    for oid in origIDs {
                        if oid == rid || oid.contains(rid) || rid.contains(oid) {
                            return true
                        }
                    }
                }
                return false
            }
            if orderMatches.count == 1 {
                matched = orderMatches.first
            } else if orderMatches.count > 1 {
                NotificationManager.sendRefundNeedsManualSelection(refund: refund, candidateCount: orderMatches.count)
                return nil
            }
        }

        // Helper for merchant similarity
        func merchantMatches(_ a: String, _ b: String) -> Bool {
            let cleanA = a.lowercased().replacingOccurrences(of: "退款", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanB = b.lowercased().replacingOccurrences(of: "退款", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanA.isEmpty, !cleanB.isEmpty else { return false }
            if cleanA == cleanB || cleanA.contains(cleanB) || cleanB.contains(cleanA) {
                return true
            }
            let charsA = Array(cleanA)
            if charsA.count >= 2 {
                for i in 0..<(charsA.count - 1) {
                    let gram = String(charsA[i...(i + 1)])
                    if gram.trimmingCharacters(in: .whitespaces).count == 2 && cleanB.contains(gram) {
                        return true
                    }
                }
            }
            return false
        }

        let sameAmount = candidates
            .filter { abs($0.amount - refund.amount) < 0.015 }
            .sorted { $0.date > $1.date }

        // Tier 2: Pending voucher (including early manual refund before expiry!) + same amount
        // Auto-match ONLY if a unique match is found; if multiple match, ask user to pick manually.
        if matched == nil {
            let unusedVouchers = sameAmount.filter { $0.voucherStatusRaw == "unused" }
            let voucherMerchantMatches = unusedVouchers.filter { (merchantMatches($0.merchant, refund.merchant) || merchantMatches($0.goodsName, refund.goodsName) || merchantMatches($0.fullMerchantName, refund.fullMerchantName) || merchantMatches($0.goodsName, refund.merchant) || merchantMatches($0.merchant, refund.goodsName)) }
            if voucherMerchantMatches.count == 1 {
                matched = voucherMerchantMatches.first
            } else if voucherMerchantMatches.count > 1 {
                NotificationManager.sendRefundNeedsManualSelection(refund: refund, candidateCount: voucherMerchantMatches.count)
                return nil
            } else if unusedVouchers.count == 1 {
                matched = unusedVouchers.first
            } else if unusedVouchers.count > 1 {
                NotificationManager.sendRefundNeedsManualSelection(refund: refund, candidateCount: unusedVouchers.count)
                return nil
            }
        }

        // Tier 3: Any unrefunded expense with same amount + merchant similarity (unique match only)
        if matched == nil {
            let merchantSameAmount = sameAmount.filter { (merchantMatches($0.merchant, refund.merchant) || merchantMatches($0.goodsName, refund.goodsName) || merchantMatches($0.fullMerchantName, refund.fullMerchantName) || merchantMatches($0.goodsName, refund.merchant) || merchantMatches($0.merchant, refund.goodsName)) }
            if merchantSameAmount.count == 1 {
                matched = merchantSameAmount.first
            } else if merchantSameAmount.count > 1 {
                NotificationManager.sendRefundNeedsManualSelection(refund: refund, candidateCount: merchantSameAmount.count)
                return nil
            }
        }

        // Tier 4: Ambiguous or unmatched same-amount orders exist -> notify user to pick manually
        if matched == nil && !sameAmount.isEmpty {
            NotificationManager.sendRefundNeedsManualSelection(refund: refund, candidateCount: sameAmount.count)
            return nil
        }

        guard let original = matched else { return nil }

        // Apply link & inherit account if refund didn't match one
        original.voucherStatusRaw = "refunded"
        original.refundedByBillId = refund.id.uuidString
        refund.refundsBillId = original.id.uuidString
        syncVoucherReminders(context: context)

        if refund.accountId == nil, let origAccId = original.accountId,
           let origAcc = accounts.first(where: { $0.id == origAccId }) {
            refund.accountId = origAcc.id
            refund.accountNameSnapshot = origAcc.name
            if refund.cardTail.isEmpty { refund.cardTail = original.cardTail }
            origAcc.balance = ((origAcc.balance + refund.signedCNYAmount) * 100).rounded() / 100
        }

        NotificationManager.sendRefundMatched(refund: refund, original: original)
        return original
    }

    static func linkRefund(refund: BillRecord, to original: BillRecord, context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let allBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []

        // Unlink previous original if any
        if let prevId = refund.refundsBillId, prevId != original.id.uuidString,
           let prev = allBills.first(where: { $0.id.uuidString == prevId }) {
            prev.refundedByBillId = nil
            prev.voucherStatusRaw = prev.voucherExpiryDate != nil ? "unused" : ""
            if prev.voucherExpiryDate != nil {
                syncVoucherReminders(context: context)
            }
        }

        original.voucherStatusRaw = "refunded"
        original.refundedByBillId = refund.id.uuidString
        refund.refundsBillId = original.id.uuidString
        syncVoucherReminders(context: context)

        if refund.accountId == nil, let origAccId = original.accountId,
           let origAcc = accounts.first(where: { $0.id == origAccId }) {
            refund.accountId = origAcc.id
            refund.accountNameSnapshot = origAcc.name
            if refund.cardTail.isEmpty { refund.cardTail = original.cardTail }
            origAcc.balance = ((origAcc.balance + refund.signedCNYAmount) * 100).rounded() / 100
        }

        try? context.save()
        WidgetSnapshotUpdater.sync(context: context)
    }

    static func unlinkRefund(refund: BillRecord, context: ModelContext) {
        let allBills = (try? context.fetch(FetchDescriptor<BillRecord>())) ?? []
        if let origId = refund.refundsBillId,
           let orig = allBills.first(where: { $0.id.uuidString == origId }) {
            orig.refundedByBillId = nil
            orig.voucherStatusRaw = orig.voucherExpiryDate != nil ? "unused" : ""
            if orig.voucherExpiryDate != nil {
                syncVoucherReminders(context: context)
            }
        }
        refund.refundsBillId = nil
        try? context.save()
    }
}

enum BillDetailEnricher {
    private static let garbageLabels: Set<String> = [
        "全称", "商户全称", "收款方全称", "收款方", "对方", "对方账户", "商品", "商品说明",
        "账单详情", "交易详情", "交易成功", "支付成功", "账单管理", "付款方式", "订单金额",
        "支付时间", "交易时间", "账单分类", "标签", "更多", "已使用", "未分类", "未知",
        "支付奖励", "收单机构", "清算机构", "订单金额", "碰一下"
    ]

    static func cleanLine(_ s: String) -> String {
        s.replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: "＞", with: "")
            .replacingOccurrences(of: "›", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isGarbage(_ s: String) -> Bool {
        let t = cleanLine(s)
        if t.isEmpty || t.count > 40 { return true }
        let compact = t
            .replacingOccurrences(of: "￥", with: "¥")
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "＋", with: "+")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
        if compact.range(of: #"^[+-]?¥?\d+(?:[.,]\d+)?元?$"#, options: .regularExpression) != nil { return true }
        if compact.range(of: #"^[x×]\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if compact.hasPrefix("共减") || compact.hasPrefix("已减") || compact.hasPrefix("立减") || compact.hasPrefix("优惠¥") { return true }
        if !compact.contains(where: { $0.isLetter }) { return true }
        // Reject iPhone status bar / signal / battery OCR artifacts (e.g. "：!!! 5G (49 •", "20:42 5G 49%")
        if compact.range(of: #"(?:^|[^A-Za-z])(?:5G|4G|3G|LTE|Wi-?Fi)(?:[^A-Za-z]|$)"#, options: [.regularExpression, .caseInsensitive]) != nil,
           !compact.contains(where: { ("\u{4E00}"..."\u{9FFF}").contains($0) }) {
            return true
        }
        if t.contains("!!!") || t.contains("••") || compact.range(of: #"^[:：!|•·()\d\s54GLTE%]+$"#, options: .regularExpression) != nil {
            return true
        }
        if garbageLabels.contains(t) { return true }
        if t.hasPrefix("共") && t.hasSuffix("件") { return true }
        if t.hasPrefix("立即领取") || t.hasPrefix("已领取") { return true }
        if t.hasPrefix("20") && t.contains("年度总结") { return true }
        let statusJunk: Set<String> = [
            "下架", "商品下架", "已下架", "售罄", "已售罄", "已签收", "待签收",
            "待发货", "待收货", "待评价", "已发货", "已完成", "直播中", "退货宝",
            "极速退款", "申请售后", "闲鱼转卖", "为你推荐更多同款", "去看看", "价格明细",
            "订单信息", "订单保障", "复制", "明细", "确认收货", "再次购买",
            "费用", "商品费用", "专属权益", "打包费", "配送费", "免配送费", "不支持7天无理由退货",
            "订单完成", "包装费", "商品总额", "总额", "小计", "商品优惠", "优惠券", "配送信息", "收货地址", "预计送达", "再来一单", "联系客服", "赠送", "商家赠送", "打赏骑士", "开发票", "号码保护", "安心权益", "售后无忧", "订单截图", "订单页", "账单页", "电商订单", "出行打车", "通用订单", "系统通知", "银行消费", "银行入账", "银行退款", "OCR", "AI 识图", "AI 识别", "优惠", "总优惠", "已优惠", "共优惠", "配送费优惠", "商品优惠", "总价", "原价", "折", "红包", "抵用券", "红包/抵用券", "淘金币抵扣", "立减", "满减", "共减", "回首页", "返回首页", "回到首页", "首页", "返回", "关闭", "分享", "客服", "消息", "搜索", "购物车", "去结算", "更多", "设置", "菜单", "主页", "我的", "全部订单", "订单详情", "交易快照", "申请退款", "再买一单", "删除订单", "去评价", "查看物流", "查看全部", "立即使用", "去使用", "去下单", "进店逛逛", "关注店铺", "私信商家", "商家电话", "电话", "导航", "到店路线", "打开App", "打开APP", "回到顶部"
        ]
        if statusJunk.contains(t) { return true }
        if t.count <= 6 && (t.hasSuffix("优惠") || t.hasSuffix("抵扣") || t.hasSuffix("减免") || t.hasSuffix("费用")) { return true }
        return false
    }

    /// Extracts an explicit order-level total ("实付款 / 实付总额 / 实付总价 / 实付金额 / 合计")
    /// when a local regex accidentally grabbed a smaller per-item "实付" line above it (e.g. ¥14.75 vs ¥42.2).
    static func bestOrderTotal(rawText: String, currentAmount: Double) -> Double? {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let labels = ["实付款", "实付总额", "实付总价", "订单实付", "实付金额", "应付总额", "合计"]
        let amountRegex = try? NSRegularExpression(pattern: #"[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)"#)
        guard let amountRegex else { return nil }

        var candidates: [Double] = []

        // 0) Explicit summary line "总优惠 ¥9.5 实付¥16.6" (Taobao Flash-Buy / Ele.me / Meituan)
        if let discPaidRe = try? NSRegularExpression(pattern: #"总优惠[\s\S]{0,24}实付(?:款|金额)?\s*[:：]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)"#) {
            let fullNS = rawText as NSString
            if let m = discPaidRe.firstMatch(in: rawText, range: NSRange(location: 0, length: fullNS.length)),
               m.numberOfRanges > 1 {
                let rawNum = fullNS.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")
                if let val = Double(rawNum), val > 0, val < 1_000_000 {
                    candidates.append((val * 100).rounded() / 100)
                }
            }
        }

        // 0b) When a page lists multiple "实付" values (per-item 实付¥15.5, delivery 实付¥0.1, total 实付¥16.6),
        // the true order total is always the largest "实付" value on the page.
        if let allPaidRe = try? NSRegularExpression(pattern: #"实付(?:款|金额)?\s*[:：]?\s*[¥￥]?\s*([\d,]+(?:\.\d{1,2})?)"#) {
            let fullNS = rawText as NSString
            let matches = allPaidRe.matches(in: rawText, range: NSRange(location: 0, length: fullNS.length))
            if matches.count >= 2 {
                for m in matches where m.numberOfRanges > 1 {
                    let rawNum = fullNS.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")
                    if let val = Double(rawNum), val > 0, val < 1_000_000 {
                        candidates.append((val * 100).rounded() / 100)
                    }
                }
            }
        }

        for idx in 0..<lines.count {
            let line = lines[idx]
            guard let matchedLabel = labels.first(where: { line.contains($0) }) else { continue }
            // Check text after label on same line first, then next line (for OCR column wrapping)
            let searchChunks: [String]
            if let r = line.range(of: matchedLabel) {
                let tail = String(line[r.upperBound...])
                searchChunks = idx + 1 < lines.count ? [tail, lines[idx + 1]] : [tail]
            } else {
                searchChunks = idx + 1 < lines.count ? [line, lines[idx + 1]] : [line]
            }
            for chunk in searchChunks {
                let ns = chunk as NSString
                if let m = amountRegex.firstMatch(in: chunk, range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges > 1 {
                    let rawNum = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")
                    if let val = Double(rawNum), val > 0, val < 1_000_000 {
                        candidates.append((val * 100).rounded() / 100)
                        break
                    }
                }
            }
        }
        // Return the largest explicit order-total label amount if strictly larger than the matched per-item amount
        if let maxTotal = candidates.max(), maxTotal > currentAmount + 0.01 {
            return maxTotal
        }
        return nil
    }

    /// Comprehensive category guard: corrects generic or mismatched shopping/daily-goods guesses
    /// (e.g. "生活用品" for "今禧小火锅") across ALL active categories and everyday domains.
    /// Priority:
    /// 1) Dynamic direct match against the user's CURRENT active subcategory names in merchant name;
    /// 2) Multi-domain semantic rules (dining, transport, medical, pets, entertainment, utilities, personal care) on merchant name;
    /// 3) Full rawText fallback when category is still strictly generic.
    static func inferCategory(merchant: String, rawText: String, currentCategory: String, direction: BillDirection) -> String {
        guard direction == .expense else { return currentCategory }
        let mLower = merchant.lowercased()
        let hay = "\(merchant) \(rawText)".lowercased()

        let overridable: Set<String> = [
            "", "未分类", "购物", "其他", "其他支出",
            "生活用品", "日用", "日用百货", "百货", "网购", "电商"
        ]
        guard overridable.contains(currentCategory) else { return currentCategory }

        // 1. Data-driven dynamic match: if merchant name literally contains any active subcategory name (len >= 2)
        //    (excluding generic shopping/daily buckets), prefer the longest exact match (supports custom categories too!).
        let excludedDynamic: Set<String> = ["购物", "其他", "未分类", "生活用品", "日用", "百货", "网购", "电商", "餐饮", "交通", "住房"]
        let activeSubs = CategoryMeta.groups(for: direction)
            .flatMap { $0.children.map { $0.name } }
            .filter { $0.count >= 2 && !excludedDynamic.contains($0) }
            .sorted { $0.count > $1.count }
        if let directHit = activeSubs.first(where: { mLower.contains($0.lowercased()) }) {
            return directHit
        }

        // 2. Comprehensive multi-domain semantic rules on merchant name
        let merchantRules: [(keywords: [String], target: String)] = [
            // 餐饮细分
            (["火锅", "串串", "冒菜", "麻辣香锅", "海底捞", "呷哺", "巴奴", "小龙坎", "大龙燚", "捞王", "珮姐", "朱光玉", "楠火锅", "涮肉", "寿喜烧"], "火锅"),
            (["烧烤", "烤肉", "烤串", "烤鱼", "铁板烧", "木屋烧烤", "西塔老太太", "撸串"], "烧烤"),
            (["奶茶", "霸王茶姬", "喜茶", "奈雪", "爷爷不泡茶", "茉莉奶白", "蜜雪冰城", "茶百道", "古茗", "沪上阿姨", "一点点", "coco", "茶颜悦色", "书亦烧仙草", "柠季", "益禾堂", "茶话弄"], "奶茶"),
            (["咖啡", "瑞幸", "星巴克", "库迪", "manner", "luckin", "starbucks", "tims", "挪瓦", "皮爷", "arabica", "m stand"], "咖啡"),
            (["甜品", "蛋糕", "烘焙", "面包", "好利来", "鲍师傅", "哈根达斯", "冰淇淋", "糖水", "满记", "鲜芋仙", "许留山", "喜饼", "泡芙"], "甜品"),
            (["水果", "百果园", "鲜丰水果", "果切", "果业"], "水果"),
            (["零食", "来伊份", "良品铺子", "三只松鼠", "零食很忙", "好想来", "赵一鸣", "鸭脖", "绝味", "周黑鸭", "煌上煌", "炒货", "干果"], "零食"),
            (["麦当劳", "肯德基", "汉堡王", "塔斯汀", "华莱士", "必胜客", "萨莉亚", "赛百味", "沙县", "黄焖鸡", "老乡鸡", "乡村基", "大米先生", "真功夫", "吉野家", "牛肉汤", "拉面", "拌面", "米粉", "螺蛳粉", "炒饭", "盖浇饭", "饺子", "馄饨", "包子", "米线", "麻辣烫", "炸鸡", "快餐", "便当", "面馆", "粉店", "粥铺", "食堂", "肠粉", "酸辣粉", "肉夹馍", "煎饼"], "快餐"),
            (["餐厅", "饭店", "小炒", "酒楼", "私房菜", "大排档", "居酒屋", "日料", "韩餐", "湘菜", "川菜", "粤菜", "本帮菜", "菜馆", "食府", "餐饮", "酒馆", "精酿", "茶餐厅", "茶楼", "早茶", "自助餐", "西餐", "牛排", "披萨", "寿司", "料理"], "餐饮"),
            (["盒马", "叮咚买菜", "山姆", "小象超市", "朴朴", "买菜", "菜市场", "生鲜", "肉铺", "水产", "海鲜"], "做饭食材"),
            // 交通出行
            (["滴滴", "高德打车", "曹操出行", "t3出行", "花小猪", "享道出行", "首汽约车", "出租车", "网约车"], "打车"),
            (["12306", "火车票", "高铁", "铁路", "动车"], "火车高铁"),
            (["地铁", "公交", "通卡", "一卡通", "乘车码"], "公共交通"),
            (["停车", "泊车", "车库", "etc", "高速"], "停车"),
            (["加油", "中石化", "中石油", "壳牌", "充电桩", "特来电", "星星充电", "蔚来能源"], "加油"),
            (["哈啰", "青桔", "美团单车", "共享单车"], "交通"),
            // 医疗健康
            (["大药房", "药店", "药房", "医药", "益丰", "老百姓", "大参林", "一心堂", "海王星辰"], "药品"),
            (["医院", "诊所", "门诊", "卫生院", "口腔", "牙科", "眼科", "体检", "美年大健康", "爱康国宾"], "医疗"),
            // 宠物
            (["宠物", "猫粮", "狗粮", "猫砂", "宠医", "瑞鹏", "芭比堂", "萌宠"], "宠物"),
            // 娱乐运动
            (["影城", "电影", "万达影", "淘票票", "猫眼电影"], "电影"),
            (["健身", "乐刻", "超级猩猩", "瑜伽", "游泳", "球馆", "羽毛球", "网球", "台球"], "运动"),
            (["ktv", "密室", "剧本杀", "网吧", "网咖", "电玩", "游乐场", "景区", "门票", "博物馆", "足浴", "按摩", "推拿", "洗浴", "汤泉"], "娱乐"),
            // 通讯水电住房
            (["中国移动", "中国联通", "中国电信", "广电", "话费", "宽带", "流量"], "话费通讯"),
            (["国家电网", "南方电网", "电费", "水费", "燃气", "煤气", "供暖", "热力"], "水电燃气"),
            (["物业", "房租", "自如", "链家", "贝壳"], "住房"),
            // 美容理发
            (["理发", "美发", "造型", "发艺", "沙龙", "美甲", "美睫", "美容", "护肤"], "美容美发")
        ]

        for rule in merchantRules {
            if rule.keywords.contains(where: { mLower.contains($0) }) {
                return rule.target
            }
        }

        // 3. Fallback to full rawText cues only for strictly generic categories
        let strictlyGeneric: Set<String> = ["", "未分类", "购物", "其他", "其他支出"]
        guard strictlyGeneric.contains(currentCategory) else { return currentCategory }

        let isExpressParcel = ["菜鸟驿站", "快递单号", "物流信息", "顺丰速运", "中通", "圆通", "韵达", "申通", "极兔", "驿站"].contains(where: { hay.contains($0) })
        let takeawayCues = [
            "打赏骑士", "联系骑士", "骑手", "蜂鸟准时达", "超20分钟免单",
            "淘宝闪购", "外卖", "美团外卖", "饿了么", "闪购",
            "配送地址", "配送信息", "配送费", "免配送费", "立即配送",
            "预计送达", "准时送达", "分钟送达", "已送达", "送至",
            "放门口", "挂门把手", "不用敲门", "打包费", "包装费", "餐盒费"
        ]
        if !isExpressParcel && takeawayCues.contains(where: { hay.contains($0) }) {
            return "外卖"
        }
        for rule in merchantRules {
            if rule.keywords.contains(where: { hay.contains($0) }) {
                return rule.target
            }
        }
        return currentCategory
    }

    private static func badgeIsStrong(_ badge: String) -> Bool {
        ["淘宝闪购", "闪购", "天猫超市", "美团外卖", "饿了么", "京东秒送", "京东外卖", "抖音商城"].contains(badge)
    }

    static func bestMerchant(rawText: String, candidateMerchant: String, fallback: String) -> String {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { cleanLine($0) }
            .filter { !$0.isEmpty }

        // 1. On Alipay/WeChat bill detail pages, the concise brand name sits immediately above `-9.40` / `+10.00`
        if let amtIdx = lines.firstIndex(where: { $0.range(of: #"^[+-]\s*[¥￥]?[\d,]+\.\d{2}$"#, options: .regularExpression) != nil }),
           amtIdx > 0 {
            let above = lines[amtIdx - 1]
            if !isGarbage(above) && !above.contains("银行") && above.count >= 2 && above.count <= 20 {
                return above
            }
        }

        // 2a. On Flash-Buy / takeaway order pages ("闪购 塔斯汀·中国汉堡(...) >" — same line OR split across 2 lines by Vision OCR),
        // ALWAYS prefer the explicit store header line over generic regex guesses.
        let shopBadges = ["淘宝闪购", "闪购", "天猫超市", "淘宝", "天猫", "拼多多", "京东秒送", "京东外卖", "京东", "抖音商城", "抖音", "美团外卖", "美团", "饿了么", "闲鱼"]
        func isValidShopHeader(_ name: String) -> Bool {
            guard !isGarbage(name), name.count >= 2, name.count <= 32 else { return false }
            let headerBanned = ["订单", "客服", "推荐", "售后", "物流", "签收", "退款", "优惠", "明细", "发票", "保障", "转卖", "付款"]
            return !headerBanned.contains(where: { name.contains($0) })
        }
        for (idx, line) in lines.enumerated() {
            if let badge = shopBadges.first(where: { line == $0 || line.hasPrefix($0 + " ") || line.hasPrefix($0 + ":") || line.hasPrefix($0 + "：") || (badgeIsStrong($0) && line.hasPrefix($0)) }) {
                let sameLine = line
                    .dropFirst(badge.count)
                    .replacingOccurrences(of: #"^[:：\s]+"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\s*>\s*$"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if isValidShopHeader(sameLine) {
                    return sameLine
                }
                if line == badge && idx + 1 < lines.count {
                    let next = lines[idx + 1]
                        .replacingOccurrences(of: #"\s*>\s*$"#, with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if isValidShopHeader(next) {
                        return next
                    }
                }
            }
        }

        // 2b. Keep candidate merchant if clean
        let cleanedCandidate = cleanLine(candidateMerchant)
        if !isGarbage(cleanedCandidate) {
            return cleanedCandidate
        }

        // 3. Extract explicit 收款方全称 / 商户全称 / 商品说明 value
        for label in ["收款方全称", "商户全称", "商品说明", "收款方"] {
            if let idx = lines.firstIndex(where: { $0.hasPrefix(label) }) {
                let line = lines[idx]
                let rest = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                if !isGarbage(rest) {
                    return rest
                }
                if idx + 1 < lines.count && !isGarbage(lines[idx + 1]) {
                    return lines[idx + 1]
                }
            }
        }

        return fallback
    }

    static func bestOrderNote(rawText: String, merchant: String, preferredNote: String = "", learnedRuleName: String?) -> String {
        func isValidItemNote(_ raw: String) -> Bool {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t != merchant, t.count >= 2, t.count <= 48 else { return false }
            if isGarbage(t) { return false }
            let banned = ["AI已学习", "共", "优惠", "总优惠", "支付优惠", "配送费", "打包费", "包装费", "餐盒费", "价格明细", "订单已完成", "订单信息", "联系商家", "开发票", "未添加开票信息", "安心权益", "号码保护", "实付", "总价", "红包", "抵用券", "店铺活动", "收款方", "商户全称", "交易单号", "订单号", "复制", "回首页", "返回首页", "回到首页", "首页", "返回", "关闭", "分享", "客服", "购物车", "去结算", "更多", "我的", "去使用", "立即使用", "查看全部", "进店逛逛", "关注店铺", "商家电话", "申请退款", "再买一单", "删除订单", "查看物流"]
            if t.range(of: #"^共\s*\d+\s*件$"#, options: .regularExpression) != nil { return false }
            if t.range(of: #"^[x×]\s*\d+$"#, options: .regularExpression) != nil { return false }
            if t.range(of: #"^[+-]?¥?\s*\d+(?:\.\d{1,2})?$"#, options: .regularExpression) != nil { return false }
            if banned.contains(where: { t == $0 || (t.count <= 10 && t.contains($0)) }) { return false }
            return true
        }

        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // Helper: extract full clean `商品` / `商品说明` / `商品名称` field (handling multi-line OCR wraps on WeChat/Alipay detail pages)
        func extractFullGoodsNote() -> String {
            let stopPrefixes = [
                "收单机构", "清算机构", "支付方式", "付款方式", "交易单号", "商户单号", "订单号", "订单编号",
                "当前状态", "支付时间", "交易时间", "创建时间", "账单详情", "交易详情", "账单分类", "账单管理",
                "收款方", "商户全称", "商品总价", "商品优惠", "商品金额", "商品费用", "原价", "优惠", "实付", "总价",
                "备注", "标签", "更多", "商家小程序", "联系商家", "申请售后", "查看", "开发票"
            ]
            let excludedGoodsPrefixes = ["商品总价", "商品优惠", "商品金额", "商品费用", "商品下架", "商品详情", "商品活动", "商品总额"]
            for (idx, line) in lines.enumerated() {
                if excludedGoodsPrefixes.contains(where: { line.hasPrefix($0) }) { continue }
                let label: String?
                if line.hasPrefix("商品说明") || line.hasPrefix("商品名称") {
                    label = String(line.prefix(4))
                } else if line == "商品" || line.hasPrefix("商品 ") || line.hasPrefix("商品:") || line.hasPrefix("商品：") {
                    label = "商品"
                } else {
                    label = nil
                }
                guard let label else { continue }
                var parts: [String] = []
                let tail = line.dropFirst(label.count).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
                if !tail.isEmpty { parts.append(tail) }
                var j = idx + 1
                while j < lines.count && parts.count < 5 {
                    let next = lines[j]
                    if stopPrefixes.contains(where: { next.hasPrefix($0) }) { break }
                    // Stop if we've hit a standalone long numeric order tail after already collecting text
                    if !parts.isEmpty && next.range(of: #"^[0-9]{10,}$"#, options: .regularExpression) != nil { break }
                    parts.append(next)
                    if parts.joined().count > 64 { break }
                    j += 1
                }
                var combined = parts.joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                // Strip trailing platform/order suffix like "-美团App-261230..." or "-支付宝-..."
                if let r = combined.range(of: #"[-－—–]\s*(?:美团|支付宝|抖音|饿了么|微信|淘宝|天猫|京东|拼多多)(?:App|APP|小程序|支付)?\b.*$"#, options: [.regularExpression, .caseInsensitive]) {
                    combined = String(combined[..<r.lowerBound])
                }
                // Strip trailing standalone long order digits (10+ digits)
                if let r = combined.range(of: #"[-－—–_\s]*\d{10,}[A-Za-z0-9]*$"#, options: .regularExpression) {
                    combined = String(combined[..<r.lowerBound])
                }
                combined = combined.trimmingCharacters(in: CharacterSet(charactersIn: "-－—–_ \t"))
                if !combined.isEmpty && isValidItemNote(combined) {
                    return combined
                }
            }
            return ""
        }

        let fullGoods = extractFullGoodsNote()

        // 0. Trust explicit product name from AI / notePattern, BUT if the page has a fuller `商品` line
        // that contains the truncated AI note (e.g. "螺旋CT多普勒心超" inside "佰特宠物医院螺旋CT多普勒心超（燕子矶新城店）"),
        // keep the fuller clean name so leading store context isn't lost.
        let pref = preferredNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !fullGoods.isEmpty {
            let cleanAI = pref.count >= 4 && pref.count <= 22 && !BillDetailEnricher.isGarbage(pref)
            if pref.isEmpty {
                return fullGoods
            } else if !cleanAI && fullGoods.contains(pref) && fullGoods.count > pref.count {
                return fullGoods
            }
        }
        if isValidItemNote(pref) {
            return pref
        }

        // 1. Grab real product/item line like `【幸运咖啡】星空松子拿铁18元券`
        if let itemLine = lines.first(where: { ($0.contains("【") && $0.contains("】")) && $0.count >= 4 && $0.count <= 48 }) {
            var merged = itemLine
            if let idx = lines.firstIndex(of: itemLine), idx + 1 < lines.count {
                let next = lines[idx + 1]
                if next.count <= 6 && !next.contains("共") && (next.contains("券") || next.contains("杯") || next.contains("份") || next.contains("元")) {
                    merged += next
                }
            }
            if isValidItemNote(merged) { return merged }
        }

        // 2. Explicit 商品说明 / 商品名称 label
        if let idx = lines.firstIndex(where: { $0.hasPrefix("商品说明") || $0.hasPrefix("商品名称") }) {
            let line = lines[idx]
            let rest = String(line.dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: ":： \t"))
            if isValidItemNote(rest) {
                return rest
            } else if idx + 1 < lines.count && isValidItemNote(lines[idx + 1]) {
                return lines[idx + 1]
            }
        }

        // 3. No explicit product name found (e.g. collapsed order summary showing only shop name + 共1件) -> return empty
        return ""
    }

    static func bestPaymentDate(rawText: String, timeRaw: String) -> Date? {
        let cal = Calendar.current
        let currentYear = cal.component(.year, from: Date())
        let minYear = 2015
        let maxYear = currentYear + 1

        func normalizeTimeText(_ input: String) -> String {
            var s = input
                .replacingOccurrences(of: "：", with: ":")
                .replacingOccurrences(of: "／", with: "/")
                .replacingOccurrences(of: "－", with: "-")
                .replacingOccurrences(of: "T", with: " ")
                .replacingOccurrences(of: "\r\n", with: "\n")
            // Collapse spaces around Chinese date/time units
            for (pat, rep) in [
                (#"\s*年\s*"#, "年"),
                (#"\s*月\s*"#, "月"),
                (#"\s*日\s*"#, "日"),
                (#"\s*:\s*"#, ":"),
                (#"\s*时\s*"#, ":"),
                (#"\s*分\s*"#, ":"),
                (#"\s*秒"#, "")
            ] {
                if let re = try? NSRegularExpression(pattern: pat) {
                    s = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: rep)
                }
            }
            // Strip trailing colon created by "XX时XX分" without seconds
            s = s.replacingOccurrences(of: #":(?=\s|$|\D)"#, with: "", options: .regularExpression)
            return s
        }

        func isPlausible(_ date: Date) -> Bool {
            let y = cal.component(.year, from: date)
            return y >= minYear && y <= maxYear
        }

        func parseFullDate(from text: String) -> Date? {
            let norm = normalizeTimeText(text)
            let ns = norm as NSString

            // 1) Full year + month + day + hour:min(:sec) — supports 年/月/日, -, /, .
            let fullPattern = #"(20\d{2})(?:年|[-/.])(\d{1,2})(?:月|[-/.])(\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#
            if let re = try? NSRegularExpression(pattern: fullPattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                var c = DateComponents()
                c.year = Int(ns.substring(with: m.range(at: 1)))
                c.month = Int(ns.substring(with: m.range(at: 2)))
                c.day = Int(ns.substring(with: m.range(at: 3)))
                c.hour = Int(ns.substring(with: m.range(at: 4)))
                c.minute = Int(ns.substring(with: m.range(at: 5)))
                c.second = m.range(at: 6).location != NSNotFound ? Int(ns.substring(with: m.range(at: 6))) : 0
                if let y = c.year, y >= minYear, y <= maxYear,
                   let mo = c.month, (1...12).contains(mo),
                   let da = c.day, (1...31).contains(da),
                   let hr = c.hour, (0...23).contains(hr),
                   let mi = c.minute, (0...59).contains(mi),
                   let d = cal.date(from: c), isPlausible(d) {
                    return d
                }
            }

            // 2) Month + day + hour:min(:sec) without year (common in bank SMS)
            let mdTimePattern = #"(?<!\d)(\d{1,2})(?:月|[-/])(\d{1,2})日?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?"#
            if let re = try? NSRegularExpression(pattern: mdTimePattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                let mo = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let da = Int(ns.substring(with: m.range(at: 2))) ?? 0
                let hr = Int(ns.substring(with: m.range(at: 3))) ?? -1
                let mi = Int(ns.substring(with: m.range(at: 4))) ?? -1
                let sec = m.range(at: 5).location != NSNotFound ? (Int(ns.substring(with: m.range(at: 5))) ?? 0) : 0
                if (1...12).contains(mo), (1...31).contains(da), (0...23).contains(hr), (0...59).contains(mi) {
                    var c = DateComponents()
                    c.year = currentYear
                    c.month = mo
                    c.day = da
                    c.hour = hr
                    c.minute = mi
                    c.second = sec
                    if var d = cal.date(from: c) {
                        // If more than 2 days in the future, it's likely from last year
                        if d.timeIntervalSinceNow > 2 * 86400 {
                            c.year = currentYear - 1
                            if let prev = cal.date(from: c) { d = prev }
                        }
                        if isPlausible(d) { return d }
                    }
                }
            }

            // 3) Full date only (fallback when screenshot hides clock time)
            let dateOnlyPattern = #"(20\d{2})(?:年|[-/.])(\d{1,2})(?:月|[-/.])(\d{1,2})日?(?!\d)"#
            if let re = try? NSRegularExpression(pattern: dateOnlyPattern),
               let m = re.firstMatch(in: norm, range: NSRange(location: 0, length: ns.length)) {
                var c = DateComponents()
                c.year = Int(ns.substring(with: m.range(at: 1)))
                c.month = Int(ns.substring(with: m.range(at: 2)))
                c.day = Int(ns.substring(with: m.range(at: 3)))
                c.hour = 12
                c.minute = 0
                c.second = 0
                if let y = c.year, y >= minYear, y <= maxYear,
                   let mo = c.month, (1...12).contains(mo),
                   let da = c.day, (1...31).contains(da),
                   let d = cal.date(from: c), isPlausible(d) {
                    return d
                }
            }

            return nil
        }

        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let nonPaymentDateKeywords = [
            "到期", "有效期", "有效至", "有效到", "可用至", "过期", "截止",
            "最晚使用", "失效", "保级", "前有效", "前使用", "前核销", "前兑换", "前消费"
        ]

        func isExpiryLine(_ line: String) -> Bool {
            nonPaymentDateKeywords.contains(where: { line.contains($0) })
        }

        let maxAllowedPaymentDate = Date().addingTimeInterval(3600) // Allow 1h clock skew; reject future voucher expiry dates.
        func isValidPaymentDate(_ d: Date) -> Bool {
            d <= maxAllowedPaymentDate
        }

        // Tier 1: explicit captured timeRaw (ignore if it actually came from an expiry/membership line or is in the future)
        let trimmedRaw = timeRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRaw.isEmpty, !isExpiryLine(trimmedRaw), let d = parseFullDate(from: trimmedRaw), isValidPaymentDate(d) {
            let matchingExpiryLine = lines.contains { line in
                isExpiryLine(line) && line.contains(trimmedRaw)
            }
            if !matchingExpiryLine {
                return d
            }
        }

        // Tier 2: labeled payment-time lines across all major platforms (same line or next line for split-column OCR)
        let timeLabels = [
            "支付时间", "付款时间", "交易时间", "成交时间", "入账时间", "扣款时间",
            "退款时间", "到账时间", "消费时间", "转账时间", "收款时间", "下单时间",
            "创建时间", "订单时间"
        ]
        for (idx, line) in lines.enumerated() {
            if let label = timeLabels.first(where: { line.contains($0) }) {
                let after = line.components(separatedBy: label).dropFirst().joined(separator: " ")
                if !isExpiryLine(after), let d = parseFullDate(from: after), isValidPaymentDate(d) { return d }
                if idx + 1 < lines.count, !isExpiryLine(lines[idx + 1]), let d = parseFullDate(from: lines[idx + 1]), isValidPaymentDate(d) { return d }
            }
        }

        // Do NOT blindly scan unlabeled bare dates (which often pick split-line voucher expiry dates and default to 12:00).
        // When no explicit payment time is found, return nil so commitCandidate uses Date() (recognition time).
        return nil
    }

    static func bestOrderNumber(from rawText: String) -> String {
        let lines = rawText.components(separatedBy: .newlines).map { cleanLine($0) }.filter { !$0.isEmpty }
        let labels = ["订单编号", "订单号", "交易单号", "商户单号", "流水号", "券码", "核销码", "券号"]
        let codePattern = #"[A-Za-z0-9\-]{8,40}"#
        guard let re = try? NSRegularExpression(pattern: codePattern) else { return "" }

        for (idx, line) in lines.enumerated() {
            for label in labels where line.contains(label) {
                let tail = line.replacingOccurrences(of: label, with: "")
                    .replacingOccurrences(of: ":", with: "")
                    .replacingOccurrences(of: "：", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let nsTail = tail as NSString
                if let m = re.firstMatch(in: tail, range: NSRange(location: 0, length: nsTail.length)) {
                    let hit = nsTail.substring(with: m.range)
                    if hit.rangeOfCharacter(from: .decimalDigits) != nil {
                        return hit
                    }
                }
                if idx + 1 < lines.count {
                    let next = lines[idx + 1]
                    let nsNext = next as NSString
                    if let m = re.firstMatch(in: next, range: NSRange(location: 0, length: nsNext.length)) {
                        let hit = nsNext.substring(with: m.range)
                        if hit.rangeOfCharacter(from: .decimalDigits) != nil {
                            return hit
                        }
                    }
                }
            }
        }
        return ""
    }

    static func bestVoucherExpiry(from rawText: String, purchaseDate: Date) -> (date: Date?, validityDays: Int?) {
        let cal = Calendar.current
        let norm = rawText
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "／", with: "/")
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")

        let lines = norm.components(separatedBy: .newlines).map { cleanLine($0) }.filter { !$0.isEmpty }
        // Ignore membership/tier deadline lines (e.g. "保级截止时间: 2026年12月31日")
        let ignoreKeywords = ["保级", "成长值", "会员到期", "等级"]
        let expiryKeywords = [
            "有效期至", "到期时间", "到期日期", "使用截止", "截止日期", "最晚使用",
            "过期时间", "过期日期", "有效期到", "有效至", "可用至", "有效期",
            "到期", "过期", "失效", "截止", "前有效", "前使用", "前核销", "前兑换", "前消费", "可用时间", "使用时间", "有效日期", "券有效期", "待使用"
        ]

        let fullDatePat = #"(20\d{2})(?:年|[-/.])(\d{1,2})(?:月|[-/.])(\d{1,2})日?"#
        let mdDatePat = #"(?<!\d)(\d{1,2})月(\d{1,2})日"#
        let fullRe = try? NSRegularExpression(pattern: fullDatePat)
        let mdRe = try? NSRegularExpression(pattern: mdDatePat)

        func makeDate(year: Int, month: Int, day: Int) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            var c = DateComponents()
            c.year = year
            c.month = month
            c.day = day
            c.hour = 23
            c.minute = 59
            c.second = 59
            return cal.date(from: c)
        }

        func extractDate(from text: String) -> (date: Date?, validityDays: Int?)? {
            let ns = text as NSString
            if let fullRe, let m = fullRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let y = Int(ns.substring(with: m.range(at: 1))),
                   let mo = Int(ns.substring(with: m.range(at: 2))),
                   let da = Int(ns.substring(with: m.range(at: 3))),
                   let d = makeDate(year: y, month: mo, day: da) {
                    let days = cal.dateComponents([.day], from: cal.startOfDay(for: purchaseDate), to: cal.startOfDay(for: d)).day
                    return (d, days.flatMap { $0 > 0 ? $0 : nil })
                }
            }
            if let mdRe, let m = mdRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let mo = Int(ns.substring(with: m.range(at: 1))),
                   let da = Int(ns.substring(with: m.range(at: 2))) {
                    let y = cal.component(.year, from: purchaseDate)
                    if var d = makeDate(year: y, month: mo, day: da) {
                        if d < purchaseDate {
                            d = makeDate(year: y + 1, month: mo, day: da) ?? d
                        }
                        let days = cal.dateComponents([.day], from: cal.startOfDay(for: purchaseDate), to: cal.startOfDay(for: d)).day
                        return (d, days.flatMap { $0 > 0 ? $0 : nil })
                    }
                }
            }
            return nil
        }

        // 1) Explicit expiry date on same line FIRST (handles "待使用 2027-03-30 23:59:59 到期" where date precedes keyword),
        //    then fall back to checking the next line for split-column OCR.
        for (idx, line) in lines.enumerated() {
            if ignoreKeywords.contains(where: { line.contains($0) }) { continue }
            guard expiryKeywords.contains(where: { line.contains($0) }) else { continue }
            if let hit = extractDate(from: line) { return hit }
            if idx + 1 < lines.count, !ignoreKeywords.contains(where: { lines[idx + 1].contains($0) }) {
                if let hit = extractDate(from: lines[idx + 1]) { return hit }
            }
        }

        // 2) Relative validity period e.g. "购买后30天内有效" / "有效期30天" / "7天内有效" / "有效期3个月"
        let filteredText = lines.filter { line in
            !ignoreKeywords.contains(where: { line.contains($0) })
        }.joined(separator: "\n")
        let relPatterns: [(pattern: String, isMonths: Bool)] = [
            (#"(?:购买后|下单后|领取后|激活后|自购买(?:之?日)?起|自下单(?:之?日)?起|有效期(?:限|为|是)?|有效)[^\d\n]{0,8}(\d{1,2})\s*(?:个?月)(?:内)?(?:有效)?"#, true),
            (#"(?:购买后|下单后|领取后|激活后|自购买(?:之?日)?起|自下单(?:之?日)?起|有效期(?:限|为|是)?|有效)[^\d\n]{0,8}(\d{1,3})\s*(?:天|日)(?:内)?(?:有效)?"#, false),
            (#"(\d{1,3})\s*(?:天|日)(?:内)?有效"#, false)
        ]
        for entry in relPatterns {
            if let relRe = try? NSRegularExpression(pattern: entry.pattern) {
                let ns = filteredText as NSString
                if let m = relRe.firstMatch(in: filteredText, range: NSRange(location: 0, length: ns.length)),
                   let val = Int(ns.substring(with: m.range(at: 1))), val > 0 {
                    if entry.isMonths, (1...36).contains(val),
                       let rawExp = cal.date(byAdding: .month, value: val, to: cal.startOfDay(for: purchaseDate)) {
                        let exp = cal.date(bySettingHour: 23, minute: 59, second: 59, of: rawExp) ?? rawExp
                        let days = cal.dateComponents([.day], from: cal.startOfDay(for: purchaseDate), to: cal.startOfDay(for: exp)).day
                        return (exp, days)
                    } else if !entry.isMonths, (1...730).contains(val),
                              let rawExp = cal.date(byAdding: .day, value: val, to: cal.startOfDay(for: purchaseDate)) {
                        let exp = cal.date(bySettingHour: 23, minute: 59, second: 59, of: rawExp) ?? rawExp
                        return (exp, val)
                    }
                }
            }
        }

        return (nil, nil)
    }

    struct OrderMetadata {
        var orderNo: String = ""
        var tradeNo: String = ""
        var merchantOrderNo: String = ""
        var voucherCode: String = ""
        var goodsName: String = ""
        var fullMerchantName: String = ""
    }

    static func extractOrderMetadata(from rawText: String) -> OrderMetadata {
        let lines = rawText.components(separatedBy: .newlines).map { cleanLine($0) }.filter { !$0.isEmpty }
        var meta = OrderMetadata()
        let codeRe = try? NSRegularExpression(pattern: #"[A-Za-z0-9\-]{6,48}"#)

        func valueAfterLabel(_ labels: [String], in line: String, nextLine: String?) -> String {
            for label in labels where line.contains(label) {
                let tail = line.replacingOccurrences(of: label, with: "")
                    .replacingOccurrences(of: ":", with: "")
                    .replacingOccurrences(of: "：", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tail.isEmpty { return tail }
                if let nextLine, !nextLine.isEmpty { return nextLine }
            }
            return ""
        }

        func extractCode(from text: String) -> String {
            guard !text.isEmpty, let codeRe else { return "" }
            let ns = text as NSString
            if let m = codeRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
                let hit = ns.substring(with: m.range)
                if hit.rangeOfCharacter(from: .decimalDigits) != nil {
                    return hit
                }
            }
            return ""
        }

        for (idx, line) in lines.enumerated() {
            let nextLine = idx + 1 < lines.count ? lines[idx + 1] : nil
            if meta.merchantOrderNo.isEmpty {
                let v = extractCode(from: valueAfterLabel(["商户单号", "商家单号", "商户订单号"], in: line, nextLine: nextLine))
                if !v.isEmpty { meta.merchantOrderNo = v }
            }
            if meta.tradeNo.isEmpty {
                let v = extractCode(from: valueAfterLabel(["交易单号", "交易号", "支付单号", "流水号", "参考号"], in: line, nextLine: nextLine))
                if !v.isEmpty { meta.tradeNo = v }
            }
            if meta.orderNo.isEmpty {
                let v = extractCode(from: valueAfterLabel(["订单编号", "订单号"], in: line, nextLine: nextLine))
                if !v.isEmpty { meta.orderNo = v }
            }
            if meta.voucherCode.isEmpty {
                let v = extractCode(from: valueAfterLabel(["券码", "核销码", "券号", "团购券码"], in: line, nextLine: nextLine))
                if !v.isEmpty { meta.voucherCode = v }
            }
            if meta.goodsName.isEmpty {
                let v = valueAfterLabel(["商品说明", "商品名称", "商品详情", "购买商品", "商品"], in: line, nextLine: nextLine)
                if !v.isEmpty && !isGarbage(v) && v.count <= 80 {
                    meta.goodsName = v
                }
            }
            if meta.fullMerchantName.isEmpty {
                let v = valueAfterLabel(["商户全称", "收款方全称", "商家全称"], in: line, nextLine: nextLine)
                if !v.isEmpty && !isGarbage(v) && v.count <= 80 {
                    meta.fullMerchantName = v
                }
            }
        }
        // Two-column Vision OCR fallback: when "订单号" appears in a different column from its value
        // (e.g. "订单号" followed by "订单信息", while "8081240390196430167 复制" sits elsewhere),
        // grab the standalone 15-32 digit order ID.
        if meta.orderNo.isEmpty && (rawText.contains("订单号") || rawText.contains("订单编号")) {
            if let longNumRe = try? NSRegularExpression(pattern: #"(?<!\d)(\d{15,32})(?!\d)"#) {
                let ns = rawText as NSString
                if let m = longNumRe.firstMatch(in: rawText, range: NSRange(location: 0, length: ns.length)) {
                    meta.orderNo = ns.substring(with: m.range(at: 1))
                }
            }
        }
        return meta
    }
}


struct PendingRuleLearnItem: Codable {
    let rawText: String
    let sourceRaw: String
    let amount: Double
    let directionRaw: String
    let platform: String
    let category: String
    let merchant: String
    var attempts: Int = 0
}

enum PendingRuleLearnStore {
    private static var isProcessing = false
    private static let maxAttempts = 3

    private static var fileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("lingji_pending_rule_learn.json")
    }

    static func loadAll() -> [PendingRuleLearnItem] {
        guard let data = try? Data(contentsOf: fileURL),
              let items = try? JSONDecoder().decode([PendingRuleLearnItem].self, from: data) else {
            return []
        }
        return items
    }

    private static func saveAll(_ items: [PendingRuleLearnItem]) {
        if items.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func pendingCount() -> Int {
        loadAll().count
    }

    static func enqueue(rawText: String, sourceRaw: String, amount: Double, directionRaw: String, platform: String, category: String, merchant: String) {
        var items = loadAll()
        let snippet = String(rawText.prefix(120))
        if items.contains(where: { String($0.rawText.prefix(120)) == snippet }) { return }
        items.append(PendingRuleLearnItem(
            rawText: rawText,
            sourceRaw: sourceRaw,
            amount: amount,
            directionRaw: directionRaw,
            platform: platform,
            category: category,
            merchant: merchant,
            attempts: 0
        ))
        if items.count > 12 { items = Array(items.suffix(12)) }
        saveAll(items)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Processes queued bills in the foreground with a generous 60s timeout.
    /// Only removes an item AFTER a full-field rule is saved & verified, an existing rule already matches,
    /// or maxAttempts (3) is reached — so transient network drops never lose a rule to learn.
    @MainActor
    static func processPendingIfNeeded(context: ModelContext) async {
        guard !isProcessing else { return }
        let items = loadAll()
        guard !items.isEmpty, AISettings.isEnabled else { return }
        isProcessing = true
        defer { isProcessing = false }

        var remaining: [PendingRuleLearnItem] = []
        let allCategories = CategoryMeta.allSubcategoryNames(for: .expense) + CategoryMeta.allSubcategoryNames(for: .income)

        for var item in items {
            let existingRules = (try? context.fetch(FetchDescriptor<RegexRule>())) ?? []
            let src = BillSource(rawValue: item.sourceRaw) ?? .bill
            if RuleEngine.match(text: item.rawText, rules: existingRules, preferredSource: src) != nil {
                continue
            }

            item.attempts += 1
            do {
                let res = try await AIFallbackService.parseBillText(
                    item.rawText,
                    availableCategories: allCategories,
                    preferredSource: src,
                    timeout: 60
                )
                let targetDir = BillDirection(rawValue: item.directionRaw) ?? res.candidate.direction
                let targetCandidate = ParsedBillCandidate(
                    amount: item.amount > 0 ? item.amount : res.candidate.amount,
                    direction: targetDir,
                    category: item.category.isEmpty ? res.candidate.category : item.category,
                    merchant: item.merchant.isEmpty ? res.candidate.merchant : item.merchant,
                    cardTail: res.candidate.cardTail,
                    platform: item.platform.isEmpty ? res.candidate.platform : item.platform,
                    orderNo: res.candidate.orderNo,
                    timeRaw: res.candidate.timeRaw,
                    balanceAfter: res.candidate.balanceAfter,
                    source: res.candidate.source,
                    matchedRuleName: res.candidate.matchedRuleName,
                    rawText: item.rawText,
                    note: res.candidate.note
                )
                if let suggested = res.suggestedRule,
                   BookkeepingCoordinator.validateAndSaveSuggestedRule(
                       suggested,
                       for: targetCandidate,
                       rawText: item.rawText,
                       source: src,
                       existingRules: existingRules,
                       context: context
                   ) != nil {
                    // Successfully learned & verified full-field rule — drop from queue
                    continue
                }
                if item.attempts < maxAttempts {
                    remaining.append(item)
                }
            } catch {
                if item.attempts < maxAttempts {
                    remaining.append(item)
                }
            }
        }

        saveAll(remaining)
    }
}
