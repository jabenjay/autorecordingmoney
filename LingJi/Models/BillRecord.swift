import Foundation
import SwiftData

@Model
final class BillRecord {
    var id: UUID = UUID()
    var date: Date = Date()
    var directionRaw: String = BillDirection.expense.rawValue
    var amount: Double = 0.0
    var category: String = "未分类"
    var merchant: String = ""
    var accountId: UUID? = nil
    var accountNameSnapshot: String = ""
    var cardTail: String = ""
    var sourceRaw: String = BillSource.manual.rawValue
    var platform: String = ""
    var orderNo: String = ""
    var note: String = ""
    var rawText: String = ""
    var currency: String = "CNY"
    var settlementAmount: Double = 0.0
    var settlementCurrency: String = "CNY"
    var exchangeRate: Double = 1.0
    var isSettlementManual: Bool = false
    var tagsCSV: String = ""
    var voucherExpiryDate: Date? = nil
    var voucherValidityDays: Int? = nil
    /// "" = ordinary bill, "unused" = pending voucher, "used" = redeemed/kept, "refunded" = offset by refund
    var voucherStatusRaw: String = ""
    /// Expense bill points to the refund bill that offset it
    var refundedByBillId: String? = nil
    /// Refund bill points to the original expense bill it offset
    var refundsBillId: String? = nil
    // Rich order fingerprint fields for high-precision refund reconciliation
    var tradeNo: String = ""
    var merchantOrderNo: String = ""
    var voucherCode: String = ""
    var goodsName: String = ""
    var fullMerchantName: String = ""
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        direction: BillDirection = .expense,
        amount: Double,
        category: String = "未分类",
        merchant: String = "",
        accountId: UUID? = nil,
        accountNameSnapshot: String = "",
        cardTail: String = "",
        source: BillSource = .manual,
        platform: String = "",
        orderNo: String = "",
        note: String = "",
        rawText: String = "",
        currency: String = "CNY",
        settlementAmount: Double = 0.0,
        settlementCurrency: String = "CNY",
        exchangeRate: Double = 1.0,
        isSettlementManual: Bool = false,
        tagsCSV: String = "",
        voucherExpiryDate: Date? = nil,
        voucherValidityDays: Int? = nil,
        voucherStatusRaw: String = "",
        refundedByBillId: String? = nil,
        refundsBillId: String? = nil,
        tradeNo: String = "",
        merchantOrderNo: String = "",
        voucherCode: String = "",
        goodsName: String = "",
        fullMerchantName: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.date = date
        self.directionRaw = direction.rawValue
        self.amount = amount
        self.category = category
        self.merchant = merchant
        self.accountId = accountId
        self.accountNameSnapshot = accountNameSnapshot
        self.cardTail = cardTail
        self.sourceRaw = source.rawValue
        self.platform = platform
        self.orderNo = orderNo
        self.note = note
        self.rawText = rawText
        self.currency = currency
        self.settlementAmount = settlementAmount
        self.settlementCurrency = settlementCurrency
        self.exchangeRate = exchangeRate
        self.isSettlementManual = isSettlementManual
        self.tagsCSV = tagsCSV
        self.voucherExpiryDate = voucherExpiryDate
        self.voucherValidityDays = voucherValidityDays
        self.voucherStatusRaw = voucherStatusRaw
        self.refundedByBillId = refundedByBillId
        self.refundsBillId = refundsBillId
        self.tradeNo = tradeNo
        self.merchantOrderNo = merchantOrderNo
        self.voucherCode = voucherCode
        self.goodsName = goodsName
        self.fullMerchantName = fullMerchantName
        self.createdAt = createdAt
    }

    var direction: BillDirection {
        get { BillDirection(rawValue: directionRaw) ?? .expense }
        set { directionRaw = newValue.rawValue }
    }

    var source: BillSource {
        get { BillSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var isForeignCurrency: Bool {
        !BookkeepingCoordinator.isCNY(currency)
    }

    /// Original currency signed amount.
    var signedAmount: Double {
        direction == .income ? amount : -amount
    }

    /// Final CNY settlement amount used for account balances, monthly totals, and statistics.
    @MainActor
    var effectiveCNYAmount: Double {
        if !isForeignCurrency {
            return amount
        }
        if settlementAmount > 0 {
            return settlementAmount
        }
        if exchangeRate > 0 && exchangeRate != 1.0 {
            return ((amount * exchangeRate) * 100).rounded() / 100
        }
        return ExchangeRateService.shared.convertToCNY(amount: amount, from: currency)
    }

    /// Signed CNY settlement amount for credit-card/account balance updates.
    @MainActor
    var signedCNYAmount: Double {
        direction == .income ? effectiveCNYAmount : -effectiveCNYAmount
    }

    var tags: [String] {
        tagsCSV
            .split(whereSeparator: { $0 == "," || $0 == "，" || $0 == ";" || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var currencySymbol: String {
        CurrencyCatalog.symbol(for: currency)
    }

    var isVoucher: Bool {
        voucherExpiryDate != nil || voucherStatusRaw == "unused" || voucherStatusRaw == "used"
    }

    var isRefunded: Bool {
        voucherStatusRaw == "refunded" || refundedByBillId != nil
    }

    var isRefundEntry: Bool {
        direction == .income && (category == "退款" || merchant.contains("退款") || rawText.contains("退款"))
    }

    var voucherDaysRemaining: Int? {
        guard let expiry = voucherExpiryDate else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let target = cal.startOfDay(for: expiry)
        return cal.dateComponents([.day], from: today, to: target).day
    }

    /// All distinct order/trade/merchant/voucher identifiers (length >= 6) for cross-matching refunds.
    var allOrderIdentifiers: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in [orderNo, merchantOrderNo, tradeNo, voucherCode] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 6 && !seen.contains(trimmed) {
                seen.insert(trimmed)
                result.append(trimmed)
            }
        }
        return result
    }
}
