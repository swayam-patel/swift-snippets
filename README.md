# swift-snippets

Self-contained Swift implementations you can drop into any project. No package manager, no dependencies, no version conflicts — just copy the file and use it.

Each snippet is a single `.swift` file with a `README.md` explaining what it does, how it works, and why it's implemented the way it is.

---

## Snippets

### [PasteboardMonitor](PasteboardMonitor/)
Monitors `NSPasteboard` for clipboard changes in real time. Detects plain text, rich text, URLs, images, and file URLs. Includes a debounce to handle the double-increment pattern most apps produce on copy.

**Useful for:** clipboard managers, productivity tools, any app that reacts to what the user copies.

---

### [LightweightSQLite](LightweightSQLite/)
A minimal, type-safe wrapper over the system SQLite3 C API. Thread-safe serial queue, prepared statements, typed parameter binding, schema migrations, and transactions.

**Useful for:** any app that needs local persistence without pulling in GRDB or SQLite.swift.

---

### [GlobalShortcut](GlobalShortcut/)
Registers a global keyboard shortcut using `CGEventTap`. Fires even when your app is not focused — the same mechanism used by Spotlight, Raycast, and Alfred.

**Useful for:** show/hide shortcuts, quick-launch tools, any app that needs system-wide hotkeys.

---

### [AsyncTitleFetcher](AsyncTitleFetcher/)
Fetches the `<title>` of a web page asynchronously using `URLSession`. No HTML parser needed. Handles encoding detection, HTML entity decoding, and partial downloads.

**Useful for:** link previews, bookmark managers, browser history tools.

---

### [KeychainHelper](KeychainHelper/)
Cuts the Security framework Keychain API down to four methods: save, load, delete, exists. Supports `String`, `Data`, and `Codable`. Includes a convenience method for generating and persisting symmetric encryption keys.

**Useful for:** storing tokens, passwords, API keys, and encryption keys securely.

---

## Philosophy

These snippets exist because:

1. **Not everything needs a library.** Many common tasks are 50–200 lines of straightforward code. Understanding that code is worth more than adding a dependency.

2. **Copy-paste is underrated.** A file you own is easier to debug, modify, and understand than a dependency you don't control.

3. **The explanation matters.** Each README explains the *why* behind the implementation, not just the *how*. That's the part that's hard to Google.

---

## Usage

1. Browse to the snippet you need
2. Copy the `.swift` file into your Xcode project
3. Read the README for any setup required

No `Package.swift`, no `.podspec`, no Carthage. Just files.

---

## Requirements

| Snippet | Platform | Special requirements |
|---|---|---|
| PasteboardMonitor | macOS 12+ | `NSAppleEventsUsageDescription` in Info.plist |
| LightweightSQLite | macOS 12+ / iOS 15+ | Link `libsqlite3` |
| GlobalShortcut | macOS 12+ | Accessibility permission, sandbox disabled |
| AsyncTitleFetcher | macOS 12+ / iOS 15+ | None |
| KeychainHelper | macOS 12+ / iOS 15+ | None |

---

## Contributing

If you find a bug or have a cleaner implementation, open a PR. Keep it to one file per snippet and explain the tradeoffs in the README.
