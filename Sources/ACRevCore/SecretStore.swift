import Foundation
import Security

public enum SecretStoreError: Error, LocalizedError, Sendable {
    case keychainLocked
    case osStatus(OSStatus, String)
    case encodingError

    public var errorDescription: String? {
        switch self {
        case .keychainLocked:
            "macOS Keychain is locked or requires user interaction (errSecInteractionNotAllowed). Unlock the login keychain to resume."
        case .osStatus(let code, let context):
            "Secret store error (\(code)) during \(context)."
        case .encodingError:
            "Failed to encode or decode secret data."
        }
    }
}

public protocol SecretStore: Sendable {
    func setSecret(_ value: String, for account: String) throws
    func getSecret(for account: String) throws -> String?
    func deleteSecret(for account: String) throws
    func listAccounts() throws -> [String]
}

/// File-based macOS login Keychain store. Engine is the sole owner so stable Developer ID
/// signing prevents re-prompts across updates without requiring provisioning profiles.
public final class KeychainSecretStore: SecretStore, @unchecked Sendable {
    public let service: String

    public init(service: String = "com.reviewops.engine") {
        self.service = service
    }

    public func setSecret(_ value: String, for account: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw SecretStoreError.encodingError
        }
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status == errSecInteractionNotAllowed {
            throw SecretStoreError.keychainLocked
        }
        guard status == errSecSuccess else {
            throw SecretStoreError.osStatus(status, "SecItemAdd(\(account))")
        }
    }

    public func getSecret(for account: String) throws -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        if status == errSecInteractionNotAllowed { throw SecretStoreError.keychainLocked }
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw SecretStoreError.osStatus(status, "SecItemCopyMatching(\(account))")
        }
        return value
    }

    public func deleteSecret(for account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecItemNotFound { return }
        if status == errSecInteractionNotAllowed { throw SecretStoreError.keychainLocked }
        guard status == errSecSuccess else {
            throw SecretStoreError.osStatus(status, "SecItemDelete(\(account))")
        }
    }

    public func listAccounts() throws -> [String] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        if status == errSecInteractionNotAllowed { throw SecretStoreError.keychainLocked }
        guard status == errSecSuccess, let items = result as? [[CFString: Any]] else {
            throw SecretStoreError.osStatus(status, "listAccounts")
        }
        return items.compactMap { $0[kSecAttrAccount] as? String }.sorted()
    }
}

/// Isolated `0600` file-backed secret store used strictly for `--dev`, `--demo`, and unit tests
/// so unsigned ad-hoc contributor builds never trigger Keychain prompt loops.
public final class DevFileSecretStore: SecretStore, @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func setSecret(_ value: String, for account: String) throws {
        try lock.withLock {
            var dict = readMap()
            dict[account] = value
            try writeMap(dict)
        }
    }

    public func getSecret(for account: String) throws -> String? {
        lock.withLock { readMap()[account] }
    }

    public func deleteSecret(for account: String) throws {
        try lock.withLock {
            var dict = readMap()
            dict.removeValue(forKey: account)
            try writeMap(dict)
        }
    }

    public func listAccounts() throws -> [String] {
        lock.withLock { Array(readMap().keys).sorted() }
    }

    private func readMap() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
            let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map
    }

    private func writeMap(_ dict: [String: String]) throws {
        let dir = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let data = try JSONEncoder().encode(dict)
        try data.write(to: fileURL, options: [.atomic])
        _ = chmod(fileURL.path, 0o600)
    }
}
