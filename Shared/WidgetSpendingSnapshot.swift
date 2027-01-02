import Foundation
import Security

struct WidgetRecentExpenseItem: Codable, Identifiable, Hashable {
    let id: String
    let merchant: String
    let amount: Double
    let symbol: String
    let colorHex: String
}

struct WidgetSpendingSnapshot: Codable, Equatable {
    let todayExpense: Double
    let todayCount: Int
    let monthExpense: Double
    let monthCount: Int
    let periodLabel: String
    let dayKey: String
    let monthKey: String
    let recentItems: [WidgetRecentExpenseItem]
    let updatedAt: Date

    static let placeholder = WidgetSpendingSnapshot(
        todayExpense: 0,
        todayCount: 0,
        monthExpense: 0,
        monthCount: 0,
        periodLabel: "本月",
        dayKey: "",
        monthKey: "",
        recentItems: [],
        updatedAt: Date.distantPast
    )
}

/// Multi-channel shared snapshot store designed to work reliably on BOTH
/// standard Xcode/App Store builds AND sideloaded (全能签) re-signed IPAs
/// where Bundle IDs or App Groups may be rewritten or omitted by the signing cert.
enum WidgetSpendingSnapshotStore {
    static let defaultAppGroupID = "group.com.lingji.app"
    static let storageKey = "lingji_widget_spending_snapshot_v1"
    static let fileName = "lingji_widget_spending_snapshot_v1.json"
    static let widgetKind = "SpendingSummaryWidget"
    private static let keychainService = "com.lingji.widget.snapshot.v1"
    private static let keychainAccount = "latest"

    private struct ProvisionInfo {
        let appGroups: [String]
        let keychainAccessGroups: [String]
    }

    private static let provisionInfo: ProvisionInfo = loadProvisionInfo()

    private static func loadProvisionInfo() -> ProvisionInfo {
        var groups: [String] = []
        var kcGroups: [String] = []

        func appendUnique(_ value: String, to list: inout [String]) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !list.contains(trimmed) else { return }
            list.append(trimmed)
        }

        // 1. Parse embedded.mobileprovision to discover the ACTUAL runtime App Groups & TeamID Keychain group
        //    injected by 全能签 / Xcode signing certificate.
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let raw = try? Data(contentsOf: url),
           let startRange = raw.range(of: Data("<plist".utf8)),
           let endRange = raw.range(of: Data("</plist>".utf8), in: startRange.lowerBound..<raw.endIndex) {
            let plistData = raw[startRange.lowerBound..<endRange.upperBound]
            if let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] {
                let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]

                if let rawGroups = entitlements["com.apple.security.application-groups"] as? [String] {
                    for g in rawGroups where !g.contains("*") {
                        appendUnique(g, to: &groups)
                    }
                }

                if let rawKC = entitlements["keychain-access-groups"] as? [String] {
                    for kg in rawKC {
                        if kg.hasSuffix(".*") {
                            let prefix = String(kg.dropLast(1))
                            appendUnique("\(prefix)com.lingji.shared", to: &kcGroups)
                        } else if !kg.contains("*") {
                            appendUnique(kg, to: &kcGroups)
                        }
                    }
                }

                if let teamID = entitlements["com.apple.developer.team-identifier"] as? String, !teamID.isEmpty {
                    appendUnique("\(teamID).com.lingji.shared", to: &kcGroups)
                } else if let teams = plist["TeamIdentifier"] as? [String], let firstTeam = teams.first, !firstTeam.isEmpty {
                    appendUnique("\(firstTeam).com.lingji.shared", to: &kcGroups)
                }
            }
        }

        // 2. Also derive candidate App Group from current main Bundle ID (strip ".widget" / ".share" suffix if running in extension)
        if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
            var baseID = bundleID
            for suffix in [".widget", ".WidgetExtension", ".share", ".ShareExtension"] {
                if baseID.hasSuffix(suffix) {
                    baseID = String(baseID.dropLast(suffix.count))
                    break
                }
            }
            appendUnique("group.\(baseID)", to: &groups)
        }
        appendUnique(defaultAppGroupID, to: &groups)

        return ProvisionInfo(appGroups: groups, keychainAccessGroups: kcGroups)
    }

    // MARK: - Save (writes across all available shared channels)

    static func save(_ snapshot: WidgetSpendingSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }

        // Channel A: Shared App Group file + UserDefaults(suiteName:)
        for groupID in provisionInfo.appGroups {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(fileName)
                try? data.write(to: fileURL, options: [.atomic])
            }
            if let ud = UserDefaults(suiteName: groupID) {
                ud.set(data, forKey: storageKey)
                ud.synchronize()
            }
        }

        // Channel B: Shared Keychain Access Group (works on 全能签 even if cert has NO App Groups!)
        for accessGroup in provisionInfo.keychainAccessGroups {
            saveToKeychain(data: data, accessGroup: accessGroup)
        }
        // Also write default Keychain item as local fallback
        saveToKeychain(data: data, accessGroup: nil)

        // Channel C: Local UserDefaults fallback
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    // MARK: - Load (picks freshest valid snapshot across all shared channels)

    static func load() -> WidgetSpendingSnapshot {
        var candidates: [WidgetSpendingSnapshot] = []
        let decoder = JSONDecoder()

        // Channel A: Shared App Group file + UserDefaults
        for groupID in provisionInfo.appGroups {
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) {
                let fileURL = containerURL.appendingPathComponent(fileName)
                if let data = try? Data(contentsOf: fileURL),
                   let snap = try? decoder.decode(WidgetSpendingSnapshot.self, from: data) {
                    candidates.append(snap)
                }
            }
            if let ud = UserDefaults(suiteName: groupID),
               let data = ud.data(forKey: storageKey),
               let snap = try? decoder.decode(WidgetSpendingSnapshot.self, from: data) {
                candidates.append(snap)
            }
        }

        // Channel B: Shared Keychain Access Group
        for accessGroup in provisionInfo.keychainAccessGroups {
            if let data = loadFromKeychain(accessGroup: accessGroup),
               let snap = try? decoder.decode(WidgetSpendingSnapshot.self, from: data) {
                candidates.append(snap)
            }
        }
        if let data = loadFromKeychain(accessGroup: nil),
           let snap = try? decoder.decode(WidgetSpendingSnapshot.self, from: data) {
            candidates.append(snap)
        }

        // Channel C: Local UserDefaults
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let snap = try? decoder.decode(WidgetSpendingSnapshot.self, from: data) {
            candidates.append(snap)
        }

        return candidates.max(by: { $0.updatedAt < $1.updatedAt }) ?? .placeholder
    }

    // MARK: - Keychain Helpers

    private static func saveToKeychain(data: Data, accessGroup: String?) {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            _ = SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private static func loadFromKeychain(accessGroup: String?) -> Data? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    static func currentDayKey(date: Date = Date()) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}
