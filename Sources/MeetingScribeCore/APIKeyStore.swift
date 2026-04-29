import Combine
import Foundation
import Security

@MainActor
public final class APIKeyStore: ObservableObject {
    @Published public private(set) var profiles: [APIKeyProfile] = []
    @Published public var selectedProfileID: UUID? {
        didSet { defaults.set(selectedProfileID?.uuidString, forKey: selectedIDKey) }
    }

    private let defaults: UserDefaults
    private let profilesKey = "apiKeyProfiles"
    private let selectedIDKey = "selectedAPIKeyProfileID"
    private let keychainService = "com.meetingscribe.openai-api-keys"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    public func addProfile(name: String, apiKey: String) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedKey.isEmpty else { return }

        let profile = APIKeyProfile(name: trimmedName)
        try saveKey(trimmedKey, for: profile.id)
        profiles.append(profile)
        selectedProfileID = profile.id
        persistProfiles()
    }

    public func deleteProfile(id: UUID) throws {
        try deleteKey(for: id)
        profiles.removeAll { $0.id == id }
        if selectedProfileID == id {
            selectedProfileID = profiles.first?.id
        }
        persistProfiles()
    }

    public func apiKeyForSelectedProfile() throws -> String? {
        guard let selectedProfileID else { return nil }
        return try apiKey(for: selectedProfileID)
    }

    public func apiKey(for id: UUID) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func load() {
        if let data = defaults.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([APIKeyProfile].self, from: data) {
            profiles = decoded.sorted { $0.createdAt < $1.createdAt }
        }
        if let selected = defaults.string(forKey: selectedIDKey), let uuid = UUID(uuidString: selected), profiles.contains(where: { $0.id == uuid }) {
            selectedProfileID = uuid
        } else {
            selectedProfileID = profiles.first?.id
        }
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: profilesKey)
        }
    }

    private func saveKey(_ key: String, for id: UUID) throws {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id.uuidString
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus != errSecItemNotFound { throw KeychainError(status: updateStatus) }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
    }

    private func deleteKey(for id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: id.uuidString
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}

public struct KeychainError: LocalizedError {
    public let status: OSStatus
    public init(status: OSStatus) { self.status = status }
    public var errorDescription: String? { "Keychain operation failed with OSStatus \(status)." }
}
