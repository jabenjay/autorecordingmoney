# 灵记 (LingJi) · iOS 自动记账 v1 源码

基于 **SwiftUI + SwiftData (CloudKit iCloud 同步) + Vision OCR + App Intents** 的原生 iOS 自动记账工程骨架。

## 已实现的核心能力
- **消费 / 收入 / 退款全链路**：支持手动增删改与自动识别入账，编辑或删除时自动原子回滚并重算关联资产账户余额。
- **资产自动关联**：按「`银行卡尾号 4 位 + 银行关键字` → `精确尾号` → `平台关键字（微信/支付宝）` → `默认账户`」优先级自动匹配；短信包含交易后余额时自动校准。
- **双通道自动触发**：
  1. **按 AI 键（操作按钮）**：快捷指令配置 `截屏 → Base64 编码 → 灵记 · 用编码截图记账`，App 内存还原图片跑 Vision OCR，不污染相册与剪贴板。
  2. **银行短信/通知静默入账**：快捷指令「信息」自动化（选“立即运行”）调用 `灵记 · 解析账单文本记账`。
- **正则优先 + AI 自动兜底**：内置短信、通知、账单页、订单页四类规则；兼容 `(?<amount>...)` 命名捕获组和 `(.+?)` 编号组映射。未命中本地正则时自动调用配置的 OpenAI 兼容模型（API Key 存入系统 **Keychain**）。
- **去重机制**：同单号+同方向精确去重合并，无单号时 5 分钟内同金额+同方向+同账户保守合并。

## 构建说明（macOS / Xcode）
1. 安装 XcodeGen：`brew install xcodegen`
2. 在仓库根目录执行：`xcodegen generate`
3. 用 Xcode 打开生成的 `LingJi.xcodeproj`，在 **Signing & Capabilities** 中配置你的 Apple Developer Team 和 iCloud Container（`iCloud.com.lingji.app`）即可真机运行。
