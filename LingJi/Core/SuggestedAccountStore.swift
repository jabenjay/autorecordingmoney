import Foundation
import Combine

struct SuggestedAccount: Identifiable, Codable, Hashable {
    var id: String { dedupKey }
    let dedupKey: String
    let name: String
    let typeRaw: String
    let tail: String
    let bankKeyword: String
    let colorHex: String
    let detectedAt: Date

    var type: AccountType {
        AccountType(rawValue: typeRaw) ?? .bank
    }

    init(name: String, type: AccountType, tail: String, bankKeyword: String, colorHex: String, detectedAt: Date = Date()) {
        let normKw = bankKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normTail = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dedupKey = "\(normKw)|\(normTail)"
        self.name = name
        self.typeRaw = type.rawValue
        self.tail = normTail
        self.bankKeyword = bankKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        self.colorHex = colorHex
        self.detectedAt = detectedAt
    }

    var subtitle: String {
        if !tail.isEmpty {
            return "\(type.displayName) · 尾号 \(tail)"
        }
        return type.displayName
    }
}

final class SuggestedAccountStore: ObservableObject {
    static let shared = SuggestedAccountStore()

    private let itemsKey = "lingji_suggested_accounts_v1"
    private let dismissedKey = "lingji_dismissed_account_keys_v1"

    @Published private(set) var items: [SuggestedAccount] = []
    private var dismissedKeys: Set<String> = []

    private init() {
        load()
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: itemsKey),
           let decoded = try? JSONDecoder().decode([SuggestedAccount].self, from: data) {
            items = decoded
        } else {
            items = []
        }
        let arr = UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []
        dismissedKeys = Set(arr)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: itemsKey)
        }
        UserDefaults.standard.set(Array(dismissedKeys), forKey: dismissedKey)
    }

    func add(_ suggestion: SuggestedAccount) {
        guard RecordingMode.current != .expenseOnly else { return }
        if dismissedKeys.contains(suggestion.dedupKey) { return }
        if items.contains(where: { $0.dedupKey == suggestion.dedupKey }) { return }
        items.insert(suggestion, at: 0)
        if items.count > 10 {
            items = Array(items.prefix(10))
        }
        persist()
    }

    func dismiss(_ suggestion: SuggestedAccount) {
        dismissedKeys.insert(suggestion.dedupKey)
        items.removeAll { $0.dedupKey == suggestion.dedupKey }
        persist()
    }

    func clearAll() {
        items.removeAll()
        persist()
    }

    func removeMatching(name: String, tail: String, bankKeyword: String) {
        let lowerKw = bankKeyword.lowercased()
        let lowerName = name.lowercased()
        let tailSet = Set(Account.parseTails(from: tail))
        items.removeAll { item in
            if !tailSet.isEmpty && !item.tail.isEmpty && tailSet.contains(where: { item.tail == $0 }) {
                return true
            }
            let itemKw = item.bankKeyword.lowercased()
            if !itemKw.isEmpty && item.tail.isEmpty {
                return (!lowerKw.isEmpty && (lowerKw.contains(itemKw) || itemKw.contains(lowerKw)))
                    || (!lowerName.isEmpty && lowerName.contains(itemKw))
            }
            return false
        }
        persist()
    }

    func pruneExisting(accounts: [Account]) {
        guard !items.isEmpty, !accounts.isEmpty else { return }
        let before = items.count
        items.removeAll { item in
            if !item.tail.isEmpty {
                return accounts.contains(where: { $0.matchesTail(item.tail) })
            }
            let itemKw = item.bankKeyword.lowercased()
            guard !itemKw.isEmpty else { return false }
            return accounts.contains(where: {
                let akw = $0.bankKeyword.lowercased()
                let aname = $0.name.lowercased()
                return (!akw.isEmpty && (akw.contains(itemKw) || itemKw.contains(akw))) || aname.contains(itemKw)
            })
        }
        if items.count != before {
            persist()
        }
    }
}
