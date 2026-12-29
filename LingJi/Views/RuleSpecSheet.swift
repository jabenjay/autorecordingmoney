import SwiftUI

struct RuleSpecSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("1. 标准字段名（推荐命名捕获组）") {
                    specRow("amount", "必填 · 交易金额（纯数字+小数点）", "(?<amount>[\\d,]+\\.\\d{2})")
                    specRow("merchant", "推荐 · 商户/收款方名称", "(?<merchant>.+?)")
                    specRow("cardTail", "推荐 · 银行卡尾号 4 位", "(?<cardTail>\\d{4})")
                    specRow("time", "选填 · 交易时间原文", "(?<time>.+?)")
                    specRow("balance", "选填 · 交易后卡余额（用于校准）", "(?<balance>[\\d,]+\\.\\d{2})")
                    specRow("orderNo", "选填 · 交易单号（精确去重）", "(?<orderNo>\\d+)")
                }

                Section("2. 编写约定") {
                    Text("• 优先使用命名捕获组 (?<amount>...)；若习惯使用 (.+?) 编号组，可在新增表单填写组号映射。")
                    Text("• 引擎默认开启 dotMatchesLineSeparators，.*? 可直接跨行匹配 OCR 文本。")
                    Text("• 文本间优先使用非贪婪 .+?，避免吞掉后续字段。")
                    Text("• 特殊字符（括号、小数点等）需使用反斜杠转义。")
                }
                .font(.footnote)

                Section("3. 标准示例") {
                    Text("尾号(?<cardTail>\\d{4}).*?在(?<merchant>.+?)消费(?:人民币)?(?<amount>[\\d,]+\\.\\d{2})")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            .scrollContentBackground(.hidden)
            .background(LiquidAmbientBackground())
            .navigationTitle("正则编写规范")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("知道了") { dismiss() }
                }
            }
        }
    }

    private func specRow(_ field: String, _ desc: String, _ sample: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(field).font(.system(.subheadline, design: .monospaced)).bold()
                Spacer()
                Text(desc).font(.caption2).foregroundStyle(.secondary)
            }
            Text(sample).font(.system(.caption2, design: .monospaced)).foregroundStyle(Color.accentColor)
        }
    }
}
