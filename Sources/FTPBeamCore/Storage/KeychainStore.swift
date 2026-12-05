import Foundation
import Security

public protocol KeychainStoring: Sendable {
    func saveSecret(_ value: String, forKey key: String) throws
    func readSecret(forKey key: String) throws -> String?
    func deleteSecret(forKey key: String) throws
}

public extension KeychainStoring {
    func passwordKey(for bookmarkID: UUID) -> String {
        "\(bookmarkID.uuidString).password"
    }

    func passphraseKey(for bookmarkID: UUID) -> String {
        "\(bookmarkID.uuidString).passphrase"
    }

    func credentials(for bookmarkID: UUID) -> ConnectionCredentials {
        let password = try? readSecret(forKey: passwordKey(for: bookmarkID))
        let passphrase = try? readSecret(forKey: passphraseKey(for: bookmarkID))
        return ConnectionCredentials(password: password, passphrase: passphrase)
    }

    func saveCredentials(_ credentials: ConnectionCredentials, for bookmarkID: UUID) throws {
        let pKey = passwordKey(for: bookmarkID)
        if let password = credentials.password, !password.isEmpty {
            try saveSecret(password, forKey: pKey)
        } else {
            try deleteSecret(forKey: pKey)
        }

        let ppKey = passphraseKey(for: bookmarkID)
        if let passphrase = credentials.passphrase, !passphrase.isEmpty {
            try saveSecret(passphrase, forKey: ppKey)
        } else {
            try deleteSecret(forKey: ppKey)
        }
    }

    func deleteCredentials(for bookmarkID: UUID) throws {
        try deleteSecret(forKey: passwordKey(for: bookmarkID))
        try deleteSecret(forKey: passphraseKey(for: bookmarkID))
    }
}

public enum KeychainError: LocalizedError, Sendable, Equatable {
    case unexpectedStatus(OSStatus)
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return message
            }
            return "Keychain error (OSStatus \(status))."
        case .invalidData:
            return "Stored keychain item could not be decoded."
        }
    }
}

public struct KeychainStore: KeychainStoring {
    public let service: String

    public init(service: String = "com.ftpbeam.app") {
        self.service = service
    }

    public func saveSecret(_ value: String, forKey key: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainError.unexpectedStatus(updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.unexpectedStatus(addStatus)
        }
    }

    public func readSecret(forKey key: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        guard let data = item as? Data, let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.invalidData
        }
        return string
    }

    public func deleteSecret(forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

public final class InMemoryKeychainStore: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init() {}

    public func saveSecret(_ value: String, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = value
    }

    public func readSecret(forKey key: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func deleteSecret(forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }
}
