import Foundation

struct AISettings {
    private static let enabledKey = "ai_fallback_enabled"
    private static let baseUrlKey = "ai_base_url"
    private static let modelKey = "ai_model_name"

    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var baseURL: String {
        get { UserDefaults.standard.string(forKey: baseUrlKey) ?? "https://api.openai.com/v1" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: baseUrlKey) }
    }

    static var model: String {
        get { UserDefaults.standard.string(forKey: modelKey) ?? "gemini-3.5-flash-lite" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: modelKey) }
    }

    static var apiKey: String {
        get { KeychainHelper.loadAPIKey() }
        set { KeychainHelper.saveAPIKey(newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}
