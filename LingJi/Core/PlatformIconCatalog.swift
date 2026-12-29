import SwiftUI

enum PlatformKind {
    case wallet
    case bank
    case consumer
}

struct PlatformIconSpec: Identifiable, Hashable {
    let id: String
    let name: String
    let shortText: String
    let keywords: [String]
    let colorHex: String
    let textColorHex: String
    let sfSymbol: String?
    let kind: PlatformKind
}

enum PlatformIconCatalog {
    static let all: [PlatformIconSpec] = [
        // 电子钱包 / 支付平台
        .init(id: "wechat", name: "微信支付", shortText: "微", keywords: ["微信", "wechat", "财付通"], colorHex: "#07C160", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .wallet),
        .init(id: "alipay", name: "支付宝", shortText: "支", keywords: ["支付宝", "alipay", "花呗", "余额宝"], colorHex: "#1677FF", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .wallet),
        .init(id: "unionpay", name: "云闪付", shortText: "云", keywords: ["云闪付", "unionpay", "银联"], colorHex: "#E60012", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .wallet),
        .init(id: "douyin_pay", name: "抖音支付", shortText: "抖", keywords: ["抖音", "douyin", "字节"], colorHex: "#111827", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .wallet),
        .init(id: "apple_pay", name: "Apple Pay", shortText: "", keywords: ["apple", "苹果"], colorHex: "#1F2937", textColorHex: "#FFFFFF", sfSymbol: "apple.logo", kind: .wallet),

        // 主流银行
        .init(id: "cmb", name: "招商银行", shortText: "招", keywords: ["招商银行", "招行", "cmb"], colorHex: "#E60012", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "icbc", name: "工商银行", shortText: "工", keywords: ["工商银行", "工行", "icbc"], colorHex: "#C7000B", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "ccb", name: "建设银行", shortText: "建", keywords: ["建设银行", "建行", "ccb"], colorHex: "#003B8F", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "abc", name: "农业银行", shortText: "农", keywords: ["农业银行", "农行", "abc"], colorHex: "#008B6B", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "boc", name: "中国银行", shortText: "中", keywords: ["中国银行", "中行", "boc"], colorHex: "#B81C22", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "bocom", name: "交通银行", shortText: "交", keywords: ["交通银行", "交行", "bocom"], colorHex: "#003A70", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "psbc", name: "邮储银行", shortText: "邮", keywords: ["邮储银行", "邮储", "psbc"], colorHex: "#007A33", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "cib", name: "兴业银行", shortText: "兴", keywords: ["兴业银行", "兴业", "cib"], colorHex: "#004098", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "citic", name: "中信银行", shortText: "信", keywords: ["中信银行", "中信", "citic"], colorHex: "#D7000F", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "ceb", name: "光大银行", shortText: "光", keywords: ["光大银行", "光大", "ceb"], colorHex: "#6B1F7C", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "pingan", name: "平安银行", shortText: "平", keywords: ["平安银行", "平安", "pingan"], colorHex: "#EA5504", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "spdb", name: "浦发银行", shortText: "浦", keywords: ["浦发银行", "浦发", "spdb"], colorHex: "#003B73", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "cmbc", name: "民生银行", shortText: "民", keywords: ["民生银行", "民生", "cmbc"], colorHex: "#0078B6", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "cgb", name: "广发银行", shortText: "广", keywords: ["广发银行", "广发", "cgb"], colorHex: "#D7000F", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "hxb", name: "华夏银行", shortText: "华", keywords: ["华夏银行", "华夏", "hxb"], colorHex: "#E60012", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "bob", name: "北京银行", shortText: "北", keywords: ["北京银行", "bob"], colorHex: "#C8102E", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "bos", name: "上海银行", shortText: "沪", keywords: ["上海银行", "bos"], colorHex: "#003D79", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "nbcb", name: "宁波银行", shortText: "宁", keywords: ["宁波银行", "nbcb"], colorHex: "#E65100", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),
        .init(id: "njcb", name: "南京银行", shortText: "南", keywords: ["南京银行", "njcb"], colorHex: "#C8102E", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .bank),

        // 消费 / 订单平台
        .init(id: "meituan", name: "美团", shortText: "美", keywords: ["美团", "大众点评"], colorHex: "#FFC300", textColorHex: "#111827", sfSymbol: nil, kind: .consumer),
        .init(id: "eleme", name: "饿了么", shortText: "饿", keywords: ["饿了么"], colorHex: "#0089FF", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "taobao", name: "淘宝/天猫", shortText: "淘", keywords: ["淘宝", "天猫"], colorHex: "#FF5000", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "jd", name: "京东", shortText: "京", keywords: ["京东", "jd"], colorHex: "#E1251B", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "pdd", name: "拼多多", shortText: "拼", keywords: ["拼多多", "pdd"], colorHex: "#E02E24", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "didi", name: "滴滴出行", shortText: "滴", keywords: ["滴滴", "高德", "打车"], colorHex: "#FF7F00", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "train12306", name: "12306", shortText: "铁", keywords: ["12306", "铁路", "火车"], colorHex: "#1D4ED8", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "luckin", name: "瑞幸咖啡", shortText: "瑞", keywords: ["瑞幸", "luckin"], colorHex: "#1E3A8A", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "starbucks", name: "星巴克", shortText: "星", keywords: ["星巴克", "starbucks"], colorHex: "#00704A", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "hema", name: "盒马", shortText: "盒", keywords: ["盒马"], colorHex: "#00A0E9", textColorHex: "#FFFFFF", sfSymbol: nil, kind: .consumer),
        .init(id: "subway", name: "地铁公交", shortText: "", keywords: ["地铁", "公交", "通卡"], colorHex: "#0284C7", textColorHex: "#FFFFFF", sfSymbol: "tram.fill", kind: .consumer)
    ]

    static var assetPresets: [PlatformIconSpec] {
        all.filter { $0.kind == .wallet || $0.kind == .bank }
    }

    static func match(in text: String) -> PlatformIconSpec? {
        let lower = text.lowercased()
        guard !lower.isEmpty else { return nil }
        // Prioritize consumer platform exact match first for bills/orders, then wallets & banks
        let ordered = all.filter { $0.kind == .consumer } + all.filter { $0.kind == .wallet } + all.filter { $0.kind == .bank }
        return ordered.first { spec in
            spec.keywords.contains { lower.contains($0.lowercased()) }
        }
    }
}

struct PlatformBadgeView: View {
    let spec: PlatformIconSpec
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Color(hex: spec.colorHex))
            if let symbol = spec.sfSymbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Color(hex: spec.textColorHex))
            } else {
                Text(spec.shortText)
                    .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: spec.textColorHex))
            }
        }
        .frame(width: size, height: size)
    }
}
