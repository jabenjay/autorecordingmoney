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
    let imageName: String?
    let darkCard: Bool
    let kind: PlatformKind

    init(
        id: String,
        name: String,
        shortText: String = "",
        keywords: [String],
        colorHex: String,
        textColorHex: String = "#FFFFFF",
        sfSymbol: String? = nil,
        imageName: String? = nil,
        darkCard: Bool = false,
        kind: PlatformKind
    ) {
        self.id = id
        self.name = name
        self.shortText = shortText
        self.keywords = keywords
        self.colorHex = colorHex
        self.textColorHex = textColorHex
        self.sfSymbol = sfSymbol
        self.imageName = imageName
        self.darkCard = darkCard
        self.kind = kind
    }
}

enum PlatformIconCatalog {
    static let all: [PlatformIconSpec] = [
        // 通用兜底账户
        .init(id: "fund_account", name: "资金账户", keywords: ["资金账户", "现金", "备用金"], colorHex: "#F59E0B", sfSymbol: "yensign.circle.fill", kind: .wallet),

        // 电子钱包 / 支付平台（官方徽标）
        .init(id: "wechat", name: "微信支付", shortText: "微", keywords: ["微信", "wechat", "财付通", "零钱", "零钱通"], colorHex: "#07C160", imageName: "logo_wechat", kind: .wallet),
        .init(id: "alipay", name: "支付宝", shortText: "支", keywords: ["支付宝", "alipay", "余额宝"], colorHex: "#1677FF", imageName: "logo_alipay", kind: .wallet),
        .init(id: "huabei", name: "花呗", shortText: "花", keywords: ["花呗", "huabei", "信用购"], colorHex: "#1677FF", imageName: "logo_alipay", kind: .wallet),
        .init(id: "unionpay", name: "云闪付", shortText: "云", keywords: ["云闪付", "unionpay", "银联"], colorHex: "#E60012", imageName: "logo_unionpay", kind: .wallet),
        .init(id: "douyin_pay", name: "抖音支付", shortText: "抖", keywords: ["抖音支付", "抖音月付", "抖分期", "放心花"], colorHex: "#111827", imageName: "logo_douyin_pay", darkCard: true, kind: .wallet),
        .init(id: "apple_pay", name: "Apple Pay", keywords: ["apple", "苹果"], colorHex: "#1F2937", imageName: "logo_apple_pay", kind: .wallet),
        .init(id: "paypal", name: "PayPal", shortText: "P", keywords: ["paypal", "贝宝"], colorHex: "#003087", imageName: "logo_paypal", kind: .wallet),
        .init(id: "jd_finance", name: "京东金融/白条", shortText: "京", keywords: ["京东金融", "白条", "小金库", "baitiao"], colorHex: "#E1251B", imageName: "logo_jd", kind: .wallet),
        .init(id: "ecny", name: "数字人民币", shortText: "¥", keywords: ["数字人民币", "e-cny", "ecny"], colorHex: "#C7000B", sfSymbol: "yensign.circle.fill", kind: .wallet),

        // 国有大型银行（官方 SVG 徽标）
        .init(id: "icbc", name: "工商银行", shortText: "工", keywords: ["工商银行", "工行", "icbc", "gs"], colorHex: "#C7000B", imageName: "logo_icbc", kind: .bank),
        .init(id: "abc", name: "农业银行", shortText: "农", keywords: ["农业银行", "农行", "abc", "ny"], colorHex: "#008B6B", imageName: "logo_abc", kind: .bank),
        .init(id: "boc", name: "中国银行", shortText: "中", keywords: ["中国银行", "中行", "boc", "zg"], colorHex: "#B81C22", imageName: "logo_boc", kind: .bank),
        .init(id: "ccb", name: "建设银行", shortText: "建", keywords: ["建设银行", "建行", "ccb", "js"], colorHex: "#003B8F", imageName: "logo_ccb", kind: .bank),
        .init(id: "bocom", name: "交通银行", shortText: "交", keywords: ["交通银行", "交行", "bocom", "bankcomm", "jt"], colorHex: "#003A70", imageName: "logo_bocom", kind: .bank),
        .init(id: "psbc", name: "邮储银行", shortText: "邮", keywords: ["邮储银行", "邮储", "邮政", "psbc", "yc"], colorHex: "#007A33", imageName: "logo_psbc", kind: .bank),

        // 全国性股份制银行（官方 SVG 徽标）
        .init(id: "cmb", name: "招商银行", shortText: "招", keywords: ["招商银行", "招行", "cmb", "zs"], colorHex: "#E60012", imageName: "logo_cmb", kind: .bank),
        .init(id: "citic", name: "中信银行", shortText: "信", keywords: ["中信银行", "中信", "citic", "zx"], colorHex: "#D7000F", imageName: "logo_citic", kind: .bank),
        .init(id: "ceb", name: "光大银行", shortText: "光", keywords: ["光大银行", "光大", "ceb", "gd"], colorHex: "#6B1F7C", imageName: "logo_ceb", kind: .bank),
        .init(id: "hxb", name: "华夏银行", shortText: "华", keywords: ["华夏银行", "华夏", "hxb", "hx"], colorHex: "#E60012", imageName: "logo_hxb", kind: .bank),
        .init(id: "cmbc", name: "民生银行", shortText: "民", keywords: ["民生银行", "民生", "cmbc", "ms"], colorHex: "#0078B6", imageName: "logo_cmbc", kind: .bank),
        .init(id: "cgb", name: "广发银行", shortText: "广", keywords: ["广发银行", "广发", "cgb", "gf"], colorHex: "#D7000F", imageName: "logo_cgb", kind: .bank),
        .init(id: "pingan", name: "平安银行", shortText: "平", keywords: ["平安银行", "平安", "pingan", "pa"], colorHex: "#EA5504", imageName: "logo_pingan", kind: .bank),
        .init(id: "spdb", name: "浦发银行", shortText: "浦", keywords: ["浦发银行", "浦发", "spdb", "pf"], colorHex: "#003B73", imageName: "logo_spdb", kind: .bank),
        .init(id: "cib", name: "兴业银行", shortText: "兴", keywords: ["兴业银行", "兴业", "cib", "xy"], colorHex: "#004098", imageName: "logo_cib", kind: .bank),
        .init(id: "czbank", name: "浙商银行", shortText: "浙", keywords: ["浙商银行", "浙商", "czbank", "zs"], colorHex: "#D7000F", imageName: "logo_czbank", kind: .bank),
        .init(id: "cbhb", name: "渤海银行", shortText: "渤", keywords: ["渤海银行", "渤海", "cbhb", "bh"], colorHex: "#004B97", imageName: "logo_cbhb", kind: .bank),
        .init(id: "hfbank", name: "恒丰银行", shortText: "恒", keywords: ["恒丰银行", "恒丰", "hfbank", "hf"], colorHex: "#004C97", imageName: "logo_hfbank", kind: .bank),

        // 城商行 / 农商行 / 民营 / 外资银行（官方 SVG 徽标）
        .init(id: "jsb", name: "江苏银行", shortText: "苏", keywords: ["江苏银行", "jsb", "jsbchina", "js"], colorHex: "#005BAC", imageName: "logo_jsb", kind: .bank),
        .init(id: "njcb", name: "南京银行", shortText: "南", keywords: ["南京银行", "njcb", "nj"], colorHex: "#C8102E", imageName: "logo_njcb", kind: .bank),
        .init(id: "suzhou", name: "苏州银行", shortText: "苏", keywords: ["苏州银行", "suzhou", "sz"], colorHex: "#006837", imageName: "logo_suzhou", kind: .bank),
        .init(id: "bos", name: "上海银行", shortText: "沪", keywords: ["上海银行", "bos", "bosc", "sh"], colorHex: "#003D79", imageName: "logo_bos", kind: .bank),
        .init(id: "bob", name: "北京银行", shortText: "北", keywords: ["北京银行", "bob", "bj"], colorHex: "#C8102E", imageName: "logo_bob", kind: .bank),
        .init(id: "nbcb", name: "宁波银行", shortText: "宁", keywords: ["宁波银行", "nbcb", "nb"], colorHex: "#E65100", imageName: "logo_nbcb", kind: .bank),
        .init(id: "hzcb", name: "杭州银行", shortText: "杭", keywords: ["杭州银行", "hzcb", "hzbank", "hz"], colorHex: "#007AC2", imageName: "logo_hzcb", kind: .bank),
        .init(id: "hsbank", name: "徽商银行", shortText: "徽", keywords: ["徽商银行", "hsbank", "hs"], colorHex: "#C8102E", imageName: "logo_hsbank", kind: .bank),
        .init(id: "gzcb", name: "广州银行", shortText: "广", keywords: ["广州银行", "gzcb", "gz"], colorHex: "#C8102E", imageName: "logo_gzcb", kind: .bank),
        .init(id: "dgb", name: "东莞银行", shortText: "莞", keywords: ["东莞银行", "dgb", "dg"], colorHex: "#D7000F", imageName: "logo_dgb", kind: .bank),
        .init(id: "bocd", name: "成都银行", shortText: "成", keywords: ["成都银行", "bocd", "cd"], colorHex: "#C8102E", imageName: "logo_bocd", kind: .bank),
        .init(id: "cqcb", name: "重庆银行", shortText: "渝", keywords: ["重庆银行", "cqcb", "cq"], colorHex: "#004EA2", imageName: "logo_cqcb", kind: .bank),
        .init(id: "zzbank", name: "郑州银行", shortText: "郑", keywords: ["郑州银行", "zzbank", "zz"], colorHex: "#C8102E", imageName: "logo_zzbank", kind: .bank),
        .init(id: "cscb", name: "长沙银行", shortText: "长", keywords: ["长沙银行", "cscb", "cs"], colorHex: "#D7000F", imageName: "logo_cscb", kind: .bank),
        .init(id: "zybank", name: "中原银行", shortText: "原", keywords: ["中原银行", "zybank", "zy"], colorHex: "#003B8F", imageName: "logo_zybank", kind: .bank),
        .init(id: "qdccb", name: "青岛银行", shortText: "青", keywords: ["青岛银行", "qdccb", "qd"], colorHex: "#C8102E", imageName: "logo_qdccb", kind: .bank),
        .init(id: "xacbank", name: "西安银行", shortText: "西", keywords: ["西安银行", "xacbank", "xa"], colorHex: "#004EA2", imageName: "logo_xacbank", kind: .bank),
        .init(id: "lzbank", name: "兰州银行", shortText: "兰", keywords: ["兰州银行", "lzbank", "lz"], colorHex: "#0066B3", imageName: "logo_lzbank", kind: .bank),
        .init(id: "jxbank", name: "江西银行", shortText: "赣", keywords: ["江西银行", "jxbank", "jx"], colorHex: "#007A33", imageName: "logo_jxbank", kind: .bank),
        .init(id: "jjccb", name: "九江银行", shortText: "九", keywords: ["九江银行", "九江", "jjccb"], colorHex: "#C8102E", imageName: "logo_jjccb", kind: .bank),
        .init(id: "bankgy", name: "贵阳银行", shortText: "贵", keywords: ["贵阳银行", "bankgy", "gy"], colorHex: "#004EA2", imageName: "logo_bankgy", kind: .bank),
        .init(id: "bgz", name: "贵州银行", shortText: "黔", keywords: ["贵州银行", "bgz", "gz"], colorHex: "#C8102E", imageName: "logo_bgz", kind: .bank),
        .init(id: "bankofdl", name: "大连银行", shortText: "连", keywords: ["大连银行", "bankofdl", "dl"], colorHex: "#D7000F", imageName: "logo_bankofdl", kind: .bank),
        .init(id: "hrb", name: "哈尔滨银行", shortText: "哈", keywords: ["哈尔滨银行", "hrb"], colorHex: "#C8102E", imageName: "logo_hrb", kind: .bank),
        .init(id: "sjb", name: "盛京银行", shortText: "盛", keywords: ["盛京银行", "sjb", "sj"], colorHex: "#C8102E", imageName: "logo_sjb", kind: .bank),
        .init(id: "gl", name: "桂林银行", shortText: "桂", keywords: ["桂林银行", "glbank", "gl"], colorHex: "#0066B3", imageName: "logo_gl", kind: .bank),
        .init(id: "wzcb", name: "温州银行", shortText: "温", keywords: ["温州银行", "wzcb", "wz"], colorHex: "#E65100", imageName: "logo_wzcb", kind: .bank),
        .init(id: "bankoftianjin", name: "天津银行", shortText: "津", keywords: ["天津银行", "tj"], colorHex: "#004EA2", imageName: "logo_bankoftianjin", kind: .bank),
        .init(id: "xmbank", name: "厦门银行", shortText: "厦", keywords: ["厦门银行", "xmbank", "xm"], colorHex: "#005BAC", imageName: "logo_xmbank", kind: .bank),
        .init(id: "bankofnx", name: "宁夏银行", shortText: "宁", keywords: ["宁夏银行", "nx"], colorHex: "#C8102E", imageName: "logo_bankofnx", kind: .bank),
        .init(id: "bankqh", name: "青海银行", shortText: "青", keywords: ["青海银行", "qh"], colorHex: "#005BAC", imageName: "logo_bankqh", kind: .bank),
        .init(id: "jinzhoubank", name: "锦州银行", shortText: "锦", keywords: ["锦州银行", "jz"], colorHex: "#003B73", imageName: "logo_jinzhoubank", kind: .bank),
        .init(id: "czcb", name: "稠州银行", shortText: "稠", keywords: ["稠州银行", "czcb"], colorHex: "#C8102E", imageName: "logo_czcb", kind: .bank),
        .init(id: "mintaibank", name: "民泰银行", shortText: "民", keywords: ["民泰银行", "mintai"], colorHex: "#E65100", imageName: "logo_mintaibank", kind: .bank),
        .init(id: "klb", name: "昆仑银行", shortText: "昆", keywords: ["昆仑银行", "klb"], colorHex: "#C8102E", imageName: "logo_klb", kind: .bank),
        .init(id: "ncbank", name: "宁波通商", shortText: "通", keywords: ["宁波通商", "ncbank"], colorHex: "#003B73", imageName: "logo_ncbank", kind: .bank),
        .init(id: "ncbchina", name: "南洋商业", shortText: "南", keywords: ["南洋商业", "ncbchina"], colorHex: "#C8102E", imageName: "logo_ncbchina", kind: .bank),
        .init(id: "webank", name: "微众银行", shortText: "微", keywords: ["微众银行", "微众", "webank"], colorHex: "#007AFF", imageName: "logo_webank", kind: .bank),
        .init(id: "mybank", name: "网商银行", shortText: "网", keywords: ["网商银行", "网商", "mybank"], colorHex: "#1677FF", imageName: "logo_mybank", kind: .bank),
        .init(id: "zbank", name: "众邦银行", shortText: "众", keywords: ["众邦银行", "zbank"], colorHex: "#0066B3", imageName: "logo_zbank", kind: .bank),
        .init(id: "bjrcb", name: "北京农商", shortText: "农", keywords: ["北京农商", "bjrcb"], colorHex: "#C8102E", imageName: "logo_bjrcb", kind: .bank),
        .init(id: "shrcb", name: "上海农商", shortText: "农", keywords: ["上海农商", "shrcb", "srcb"], colorHex: "#005BAC", imageName: "logo_shrcb", kind: .bank),
        .init(id: "trcb", name: "天津农商", shortText: "农", keywords: ["天津农商", "trcb"], colorHex: "#005BAC", imageName: "logo_trcb", kind: .bank),
        .init(id: "cqrcb", name: "重庆农商", shortText: "农", keywords: ["重庆农商", "cqrcb"], colorHex: "#007A33", imageName: "logo_cqrcb", kind: .bank),
        .init(id: "whrcb", name: "武汉农商", shortText: "农", keywords: ["武汉农商", "whrcb"], colorHex: "#C8102E", imageName: "logo_whrcb", kind: .bank),
        .init(id: "wrcb", name: "无锡农商", shortText: "农", keywords: ["无锡农商", "wrcb"], colorHex: "#005BAC", imageName: "logo_wrcb", kind: .bank),
        .init(id: "csrcb", name: "常熟农商", shortText: "农", keywords: ["常熟农商", "csrcb"], colorHex: "#006837", imageName: "logo_csrcb", kind: .bank),
        .init(id: "ksrcb", name: "昆山农商", shortText: "农", keywords: ["昆山农商", "ksrcb"], colorHex: "#006837", imageName: "logo_ksrcb", kind: .bank),
        .init(id: "zhnsb", name: "珠海农商", shortText: "农", keywords: ["珠海农商", "zhnsb"], colorHex: "#C8102E", imageName: "logo_zhnsb", kind: .bank),
        .init(id: "hsbc", name: "汇丰银行", shortText: "汇", keywords: ["汇丰银行", "汇丰", "hsbc"], colorHex: "#DB0011", imageName: "logo_hsbc", kind: .bank),
        .init(id: "citi", name: "花旗银行", shortText: "花", keywords: ["花旗银行", "花旗", "citi"], colorHex: "#003B70", imageName: "logo_citi", kind: .bank),

        // 常见消费 / 订单平台（供辅助匹配）
        .init(id: "meituan", name: "美团", shortText: "美", keywords: ["美团", "大众点评"], colorHex: "#FFC300", textColorHex: "#111827", imageName: "logo_meituan", kind: .consumer),
        .init(id: "eleme", name: "饿了么", shortText: "饿", keywords: ["饿了么"], colorHex: "#0089FF", imageName: "logo_eleme", kind: .consumer),
        .init(id: "taobao", name: "淘宝/天猫", shortText: "淘", keywords: ["淘宝", "天猫"], colorHex: "#FF5000", imageName: "logo_taobao", kind: .consumer),
        .init(id: "jd", name: "京东", shortText: "京", keywords: ["京东", "jd"], colorHex: "#E1251B", imageName: "logo_jd", kind: .consumer),
        .init(id: "pdd", name: "拼多多", shortText: "拼", keywords: ["拼多多", "pdd"], colorHex: "#E02E24", imageName: "logo_pdd", kind: .consumer),
        .init(id: "didi", name: "滴滴出行", shortText: "滴", keywords: ["滴滴", "高德", "打车"], colorHex: "#FF7F00", kind: .consumer),
        .init(id: "train12306", name: "12306", shortText: "铁", keywords: ["12306", "铁路", "火车"], colorHex: "#1D4ED8", kind: .consumer),
        .init(id: "luckin", name: "瑞幸咖啡", shortText: "瑞", keywords: ["瑞幸", "luckin"], colorHex: "#1E3A8A", kind: .consumer),
        .init(id: "starbucks", name: "星巴克", shortText: "星", keywords: ["星巴克", "starbucks"], colorHex: "#00704A", kind: .consumer),
        .init(id: "hema", name: "盒马", shortText: "盒", keywords: ["盒马"], colorHex: "#00A0E9", kind: .consumer),
        .init(id: "subway", name: "地铁公交", keywords: ["地铁", "公交", "通卡"], colorHex: "#0284C7", sfSymbol: "tram.fill", kind: .consumer)
    ]

    static var assetPresets: [PlatformIconSpec] {
        all.filter { $0.kind == .wallet || $0.kind == .bank }
    }

    static var walletPresets: [PlatformIconSpec] {
        all.filter { $0.kind == .wallet }
    }

    static var bankPresets: [PlatformIconSpec] {
        all.filter { $0.kind == .bank }
    }

    static func match(in text: String) -> PlatformIconSpec? {
        let lower = text.lowercased()
        guard !lower.isEmpty else { return nil }
        // Always prioritize concrete .bank over payment channels (.wallet) and .consumer merchants,
        // and ignore 2-letter ASCII tokens (like "gs", "pa", "js", "sh", "zs") during free-text matching
        // to prevent false collisions with URLs, order IDs, or English words.
        let ordered = all.filter { $0.kind == .bank } + all.filter { $0.kind == .wallet } + all.filter { $0.kind == .consumer }
        return ordered.first { spec in
            spec.keywords.contains { kw in
                let k = kw.lowercased()
                if k.allSatisfy({ $0.isASCII }) && k.count <= 2 {
                    return false
                }
                return lower.contains(k)
            }
        }
    }
}

struct PlatformBadgeView: View {
    let spec: PlatformIconSpec
    var size: CGFloat = 38

    var body: some View {
        let corner = size * 0.25
        let isMarkOnly = (spec.id == "douyin_pay" || spec.id == "apple_pay" || spec.id == "paypal" || spec.id == "hzcb" || spec.id == "jinzhoubank" || spec.id == "zhnsb")
        ZStack {
            if let imageName = spec.imageName {
                if isMarkOnly {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(spec.darkCard ? Color(hex: spec.colorHex) : Color.white)
                    Image(imageName)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.12)
                } else {
                    Image(imageName)
                        .resizable()
                        .scaledToFill()
                }
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(Color(hex: spec.colorHex))
                if let symbol = spec.sfSymbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(Color(hex: spec.textColorHex))
                } else {
                    Text(spec.shortText)
                        .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: spec.textColorHex))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}
