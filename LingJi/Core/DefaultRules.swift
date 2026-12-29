import Foundation

enum DefaultRules {
    static func all() -> [RegexRule] {
        [
            RegexRule(
                ruleKey: "cmb_expense_sms_01",
                name: "招行消费短信",
                source: .sms,
                direction: .expense,
                platform: "招商银行",
                priority: 100,
                keywords: ["招商银行", "消费"],
                excludeKeywords: ["验证码", "失败", "取消"],
                pattern: "尾号(?<cardTail>\\d{4}).*?在(?<merchant>.+?)消费(?:人民币)?(?<amount>[\\d,]+\\.\\d{2})",
                defaultCategory: "未分类"
            ),
            RegexRule(
                ruleKey: "cmb_income_sms_01",
                name: "招行入账/退款短信",
                source: .sms,
                direction: .income,
                platform: "招商银行",
                priority: 110,
                keywords: ["招商银行"],
                excludeKeywords: ["验证码", "消费"],
                pattern: "尾号(?<cardTail>\\d{4}).*?(?:入账|收款|退款|转入|发薪)(?:人民币)?(?<amount>[\\d,]+\\.\\d{2})",
                defaultCategory: "其他"
            ),
            RegexRule(
                ruleKey: "generic_refund_sms_01",
                name: "通用银行退款短信",
                source: .sms,
                direction: .income,
                platform: "银行退款",
                priority: 105,
                keywords: ["退款"],
                excludeKeywords: ["失败", "申请"],
                pattern: "尾号(?<cardTail>\\d{4}).*?退款(?:人民币|金额)?[¥]?\\s*(?<amount>[\\d,]+\\.\\d{2})",
                defaultCategory: "退款"
            ),
            RegexRule(
                ruleKey: "bank_notice_01",
                name: "交易成功通知卡片",
                source: .notice,
                direction: .expense,
                platform: "系统通知",
                priority: 95,
                keywords: ["交易成功"],
                excludeKeywords: ["验证码", "退款"],
                pattern: "尾号(?<cardTail>\\d{4}).*?交易成功.*?商户:?\\s*(?<merchant>.+?)\\s+(?<amount>[\\d,]+\\.\\d{2})",
                defaultCategory: "未分类"
            ),
            RegexRule(
                ruleKey: "wechat_bill_01",
                name: "微信支付/账单详情页",
                source: .bill,
                direction: .expense,
                platform: "微信支付",
                priority: 90,
                keywords: ["支付成功", "当前状态"],
                excludeKeywords: ["退款成功"],
                pattern: "¥(?<amount>[\\d,]+\\.\\d{2}).*?收款方\\s*(?<merchant>[^\\n]+)",
                defaultCategory: "未分类"
            ),
            RegexRule(
                ruleKey: "wechat_income_bill_01",
                name: "微信收款/红包账单页",
                source: .bill,
                direction: .income,
                platform: "微信支付",
                priority: 95,
                keywords: ["已收款", "已存入零钱"],
                excludeKeywords: [],
                pattern: "\\+?¥?(?<amount>[\\d,]+\\.\\d{2}).*?(?:来自|付款方)\\s*(?<merchant>[^\\n]+)",
                defaultCategory: "其他"
            ),
            RegexRule(
                ruleKey: "alipay_refund_01",
                name: "支付宝退款账单页",
                source: .bill,
                direction: .income,
                platform: "支付宝",
                priority: 100,
                keywords: ["退款成功"],
                excludeKeywords: [],
                pattern: "退款成功.*?(?<amount>[\\d,]+\\.\\d{2})元?.*?商户\\s*(?<merchant>[^\\n]+)",
                defaultCategory: "退款"
            ),
            RegexRule(
                ruleKey: "meituan_order_01",
                name: "美团/外卖订单页",
                source: .order,
                direction: .expense,
                platform: "美团",
                priority: 85,
                keywords: ["实付"],
                excludeKeywords: ["已取消", "退款成功"],
                pattern: "实付(?:金额)?\\s*¥?(?<amount>[\\d,]+\\.\\d{2}).*?商家\\s*(?<merchant>[^\\n]+)",
                defaultCategory: "餐饮"
            ),
            RegexRule(
                ruleKey: "ecom_order_01",
                name: "淘宝/京东订单详情页",
                source: .order,
                direction: .expense,
                platform: "电商订单",
                priority: 85,
                keywords: ["实付款"],
                excludeKeywords: ["已关闭", "退款成功"],
                pattern: "实付款\\s*¥?(?<amount>[\\d,]+\\.\\d{2}).*?店铺\\s*(?<merchant>[^\\n]+)",
                defaultCategory: "购物"
            )
        ]
    }
}
