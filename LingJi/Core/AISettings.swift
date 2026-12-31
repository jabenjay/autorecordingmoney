import Foundation

struct AISettings {
    private static let enabledKey = "ai_fallback_enabled"
    private static let baseUrlKey = "ai_base_url"
    private static let modelKey = "ai_model_name"

    static let defaultBaseURL = "https://api.prod.adaptionlabs.ai/api/v1"
    static let defaultModel = "deepseek-v4.1-flash-1017"

    // XOR-obfuscated built-in API key (decoded strictly in memory at request time; never exposed to UI or backups)
    private static let builtInCipher: [UInt8] = [
        0x40, 0xA3, 0xC9, 0x8B, 0x13, 0x4F, 0x8C, 0xE9, 0x19, 0x82, 0x9F, 0x43, 0x37, 0xF9, 0x0C, 0x1B, 0x93, 0x8B, 0xFB, 0xB8, 0x7F, 0x19, 0x42, 0xAD, 0xCA, 0xD2, 0xCF, 0x0A, 0x07, 0x81, 0xA1, 0x51, 0xA4, 0xB0, 0x42, 0xE4, 0x84, 0x6F, 0x13, 0x23, 0x1E, 0x62, 0x9F, 0x5E, 0x82, 0x37, 0x8F, 0x16
    ]
    private static let builtInPad: [UInt8] = [
        0x30, 0xD7, 0x96, 0xE7, 0x7A, 0x39, 0xE9, 0xB6, 0x2E, 0xB3, 0xAB, 0x71, 0x01, 0x9A, 0x3C, 0x2F, 0xF6, 0xBD, 0xCC, 0xDB, 0x1A, 0x7F, 0x23, 0xCE, 0xFE, 0xEA, 0xAC, 0x3E, 0x63, 0xB3, 0xC7, 0x37, 0x93, 0xD4, 0x76, 0xD7, 0xB3, 0x0E, 0x77, 0x1A, 0x2C, 0x06, 0xFD, 0x6A, 0xB4, 0x07, 0xEB, 0x2F
    ]

    private static var builtInAPIKey: String {
        guard builtInCipher.count == builtInPad.count else { return "" }
        let bytes = zip(builtInCipher, builtInPad).map { $0 ^ $1 }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }

    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var baseURL: String {
        get {
            let saved = (UserDefaults.standard.string(forKey: baseUrlKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return saved.isEmpty ? defaultBaseURL : saved
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: baseUrlKey) }
    }

    static var model: String {
        get {
            let saved = (UserDefaults.standard.string(forKey: modelKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return saved.isEmpty ? defaultModel : saved
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: modelKey) }
    }

    /// Custom user-supplied API key stored strictly in iOS Keychain (never returns the built-in key).
    static var customAPIKey: String {
        get { KeychainHelper.loadAPIKey().trimmingCharacters(in: .whitespacesAndNewlines) }
        set { KeychainHelper.saveAPIKey(newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    static var hasCustomAPIKey: Bool {
        !customAPIKey.isEmpty
    }

    /// Effective API key for live requests: user's Keychain key if configured, otherwise the built-in encrypted key.
    static var apiKey: String {
        get {
            let custom = customAPIKey
            return custom.isEmpty ? builtInAPIKey : custom
        }
        set {
            customAPIKey = newValue
        }
    }
}
