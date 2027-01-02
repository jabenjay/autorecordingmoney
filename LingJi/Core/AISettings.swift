import Foundation

struct AISettings {
    private static let enabledKey = "ai_fallback_enabled"
    private static let baseUrlKey = "ai_base_url"
    private static let modelKey = "ai_model_name"

    static let defaultBaseURL = "https://musecdn.chilemei.top/v1"
    private static let retiredDefaultBaseURLs: Set<String> = [
        "https://muses.bycc.cc.cd/v1",
        "https://muses.bycc.cc.cd"
    ]
    static let defaultModel = "muse-ephemeral"

    // XOR-obfuscated built-in API key (decoded strictly in memory at request time; never exposed to UI or backups)
    private static let builtInCipher: [UInt8] = [
        0xFD, 0x67, 0xA8, 0x8A, 0x48, 0x77, 0x2F, 0x57, 0x89, 0x96, 0x74, 0x33, 0x69, 0xED, 0x5D, 0x75, 0xE8, 0xC7, 0x78, 0x79, 0x73, 0x8E, 0xD0, 0x52, 0xFD, 0xCD, 0x38, 0xC9, 0xBF, 0xBC, 0x88, 0x32, 0x8D, 0xBD, 0x0B, 0x9B, 0xB3, 0xDB, 0xE2, 0x85, 0x50, 0xAC, 0x8E, 0x7C, 0xC9, 0x4B, 0xE0, 0x04, 0x83, 0x21, 0xF1, 0x0C, 0x51, 0x51, 0x46, 0xE4
    ]
    private static let builtInPad: [UInt8] = [
        0x8E, 0x0C, 0x85, 0xE7, 0x3D, 0x04, 0x4A, 0x7A, 0xED, 0xA5, 0x12, 0x04, 0x0A, 0x8C, 0x3C, 0x4D, 0xD0, 0xF7, 0x1D, 0x1A, 0x42, 0xE8, 0xB4, 0x6A, 0xC9, 0xFC, 0x5C, 0xAF, 0x8C, 0x8F, 0xB0, 0x05, 0xBC, 0x8E, 0x3E, 0xFA, 0xD2, 0xE3, 0x84, 0xBC, 0x64, 0xC9, 0xB6, 0x1D, 0xF9, 0x79, 0xD5, 0x36, 0xE7, 0x17, 0xC5, 0x39, 0x30, 0x33, 0x22, 0xDD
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
            let normalized = saved.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            if saved.isEmpty || retiredDefaultBaseURLs.contains(normalized) {
                return defaultBaseURL
            }
            return saved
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
