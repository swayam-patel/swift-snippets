// KeychainHelper.swift
// A simple, type-safe Keychain wrapper for macOS and iOS.
//
// The Keychain API is notoriously verbose. This cuts it down to four
// methods: save, load, delete, exists. Supports String, Data, and
// Codable values out of the box.
//
// Access is scoped to the current app by default (kSecAttrAccessibleWhenUnlocked).
// Suitable for storing encryption keys, tokens, passwords, and secrets.
//
// Usage:
//   try KeychainHelper.save("my-token", forKey: "authToken")
//   let token: String? = try KeychainHelper.load(forKey: "authToken")
//   try KeychainHelper.delete(forKey: "authToken")
//
// No libraries. No dependencies. Drop this file into your project and use it.

import Foundation
import Security

// MARK: - Errors

enum KeychainError: Error, LocalizedError {
    case saveFailed(OSStatus)
    case loadFailed(OSStatus)
    case deleteFailed(OSStatus)
    case encodingFailed
    case decodingFailed
    case unexpectedData

    var errorDescription: String? {
        switch self {
        case .saveFailed(let s):   return "Keychain save failed: OSStatus \(s)"
        case .loadFailed(let s):   return "Keychain load failed: OSStatus \(s)"
        case .deleteFailed(let s): return "Keychain delete failed: OSStatus \(s)"
        case .encodingFailed:      return "Failed to encode value for Keychain"
        case .decodingFailed:      return "Failed to decode value from Keychain"
        case .unexpectedData:      return "Unexpected data format in Keychain"
        }
    }
}

// MARK: - KeychainHelper

enum KeychainHelper {

    // MARK: - Data

    /// Saves raw `Data` to the Keychain. Overwrites any existing value.
    static func save(_ data: Data, forKey key: String) throws {
        // Delete any existing item first to allow overwrite.
        // SecItemUpdate exists but delete+add is simpler and just as correct.
        try? delete(forKey: key)

        let query: [CFString: Any] = [
            kSecClass:            kSecClassGenericPassword,
            kSecAttrAccount:      key,
            kSecValueData:        data,
            kSecAttrAccessible:   kSecAttrAccessibleWhenUnlocked,
            // kSecAttrAccessibleWhenUnlockedThisDeviceOnly would be stricter
            // (no iCloud backup, no device transfer) — use that for crypto keys.
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.saveFailed(status) }
    }

    /// Loads raw `Data` from the Keychain. Returns nil if the key doesn't exist.
    static func load(forKey key: String) throws -> Data? {
        let query: [CFString: Any] = [
            kSecClass:            kSecClassGenericPassword,
            kSecAttrAccount:      key,
            kSecReturnData:       true,
            kSecMatchLimit:       kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw KeychainError.unexpectedData }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.loadFailed(status)
        }
    }

    /// Deletes a Keychain item. Silently succeeds if the key doesn't exist.
    static func delete(forKey key: String) throws {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }

    /// Returns true if a value exists for the given key.
    static func exists(forKey key: String) -> Bool {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecMatchLimit:  kSecMatchLimitOne,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    // MARK: - String

    /// Saves a UTF-8 string to the Keychain.
    static func save(_ string: String, forKey key: String) throws {
        guard let data = string.data(using: .utf8) else { throw KeychainError.encodingFailed }
        try save(data, forKey: key)
    }

    /// Loads a UTF-8 string from the Keychain.
    static func load(forKey key: String) throws -> String? {
        guard let data: Data = try load(forKey: key) else { return nil }
        guard let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.decodingFailed
        }
        return string
    }

    // MARK: - Codable

    /// Saves any `Encodable` value as JSON to the Keychain.
    static func save<T: Encodable>(_ value: T, forKey key: String) throws {
        let data = try JSONEncoder().encode(value)
        try save(data, forKey: key)
    }

    /// Loads and decodes a `Decodable` value from the Keychain.
    static func load<T: Decodable>(forKey key: String) throws -> T? {
        guard let data: Data = try load(forKey: key) else { return nil }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Convenience: Encryption Key Management

extension KeychainHelper {

    /// Generates a random 256-bit key, stores it in the Keychain, and returns it.
    /// If a key already exists for this identifier, returns the existing one.
    /// Suitable for use as an AES-GCM or ChaChaPoly encryption key.
    static func getOrCreateSymmetricKey(identifier: String) throws -> Data {
        if let existing: Data = try load(forKey: identifier) {
            return existing
        }
        var keyBytes = [UInt8](repeating: 0, count: 32)  // 256 bits
        let status = SecRandomCopyBytes(kSecRandomDefault, keyBytes.count, &keyBytes)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
        let keyData = Data(keyBytes)
        try save(keyData, forKey: identifier)
        return keyData
    }
}
