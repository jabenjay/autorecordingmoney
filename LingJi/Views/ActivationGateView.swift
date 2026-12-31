import SwiftUI
import CryptoKit
import UIKit
import Security

enum ActivationManager {
    private static let storageKey = "lingji_app_activated_permanently"
    private static let keychainService = "com.lingji.app.activation"
    private static let keychainAccount = "activated_flag"
    private static let expectedHash = "4336958a396c02f5f0a36180b6e32dde2f9cf8e9215fbe3b801d219c906e66c1"

    static var isActivated: Bool {
        if UserDefaults.standard.bool(forKey: storageKey) {
            return true
        }
        if loadKeychainActivated() {
            UserDefaults.standard.set(true, forKey: storageKey)
            return true
        }
        return false
    }

    static func sha256Hex(_ input: String) -> String {
        let data = Data(input.utf8)
        let hashed = SHA256.hash(data: data)
        return hashed.map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func verifyAndActivate(_ rawInput: String) -> Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, sha256Hex(trimmed) == expectedHash else {
            return false
        }
        UserDefaults.standard.set(true, forKey: storageKey)
        saveKeychainActivated()
        return true
    }

    private static func saveKeychainActivated() {
        let data = Data("1".utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    private static func loadKeychainActivated() -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return false }
        return String(data: data, encoding: .utf8) == "1"
    }
}

struct ActivationGateView: View {
    let onActivated: () -> Void

    @State private var codeInput: String = ""
    @State private var errorMessage: String = ""

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            VStack(spacing: 20) {
                Spacer()

                VStack(spacing: 16) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 72, height: 72)
                        .liquidGlassInteractive(in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(spacing: 8) {
                        Text("个人测试版激活")
                            .font(.title3.bold())
                            .foregroundStyle(.primary)

                        Text("本 App 仅为个人学习与测试使用，不向他人提供任何服务。仅限持有激活码的用户使用。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .padding(.horizontal, 6)
                    }

                    HStack(spacing: 8) {
                        SecureField("请输入激活码", text: $codeInput)
                            .font(.system(.subheadline, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit(submitCode)

                        Button("粘贴") {
                            if let pasted = UIPasteboard.general.string {
                                codeInput = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                errorMessage = ""
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .liquidGlassInteractive(in: Capsule())
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .liquidGlassCard(cornerRadius: 16)

                    if !errorMessage.isEmpty {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    Button(action: submitCode) {
                        Text("激活并进入")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .liquidGlassActionButton(in: RoundedRectangle(cornerRadius: 18, style: .continuous), tint: Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                .padding(22)
                .liquidGlassCard(cornerRadius: 28)
                .padding(.horizontal, 20)

                Spacer()
            }
        }
        .interactiveDismissDisabled(true)
    }

    private func submitCode() {
        if ActivationManager.verifyAndActivate(codeInput) {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.success)
            errorMessage = ""
            onActivated()
        } else {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.error)
            errorMessage = "激活码无效，请核对后重试"
        }
    }
}
