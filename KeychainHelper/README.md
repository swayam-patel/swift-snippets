# KeychainHelper

A minimal Keychain wrapper for macOS and iOS. Cuts the Security framework API down to four methods.

---

## Drop-in usage

Copy `KeychainHelper.swift` into your project.

```swift
// String
try KeychainHelper.save("my-secret-token", forKey: "authToken")
let token: String? = try KeychainHelper.load(forKey: "authToken")

// Data (e.g. encryption keys)
try KeychainHelper.save(keyData, forKey: "encryptionKey")
let key: Data? = try KeychainHelper.load(forKey: "encryptionKey")

// Codable
struct Credentials: Codable { let username: String; let password: String }
try KeychainHelper.save(Credentials(username: "alice", password: "secret"), forKey: "credentials")
let creds: Credentials? = try KeychainHelper.load(forKey: "credentials")

// Check existence
if KeychainHelper.exists(forKey: "authToken") { ... }

// Delete
try KeychainHelper.delete(forKey: "authToken")
```

---

## Encryption key management

A common pattern is to generate a random key on first launch, store it in the Keychain, and reuse it on every subsequent launch. `getOrCreateSymmetricKey` does exactly that:

```swift
// Returns existing key or generates + stores a new 256-bit key
let keyData = try KeychainHelper.getOrCreateSymmetricKey(identifier: "com.myapp.vault-key")

// Use with CryptoKit
import CryptoKit
let symmetricKey = SymmetricKey(data: keyData)
let sealed = try AES.GCM.seal(plaintext, using: symmetricKey)
let opened = try AES.GCM.open(sealed, using: symmetricKey)
```

---

## Access control

The default accessibility is `kSecAttrAccessibleWhenUnlocked` — the item is readable whenever the device is unlocked. For stricter control, swap in one of these in the `save` query:

| Constant | When readable | Backed up |
|---|---|---|
| `kSecAttrAccessibleWhenUnlocked` | Device unlocked | ✅ iCloud |
| `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` | Device unlocked | ❌ No backup |
| `kSecAttrAccessibleAfterFirstUnlock` | After first unlock since boot | ✅ iCloud |
| `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` | After first unlock | ❌ No backup |

For encryption keys and secrets, prefer `ThisDeviceOnly` variants — they can't be transferred to another device or restored from backup.

---

## Error handling

```swift
do {
    try KeychainHelper.save("token", forKey: "auth")
} catch KeychainError.saveFailed(let status) {
    print("Save failed with OSStatus: \(status)")
}
```

All methods throw `KeychainError` with a human-readable `localizedDescription`.

---

## Why not a library?

The Keychain API is four Security framework functions — `SecItemAdd`, `SecItemCopyMatching`, `SecItemDelete`, `SecItemUpdate`. The verbosity comes from building the `CFDictionary` query. Wrapping those four calls is ~100 lines and doesn't benefit from a library abstraction once you understand the pattern.

---

## Requirements

- macOS 12+ / iOS 15+
- No entitlements required for basic use
- Add `Keychain Sharing` capability if you need to share items across multiple apps with the same team ID
