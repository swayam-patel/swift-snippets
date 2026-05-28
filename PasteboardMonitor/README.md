# PasteboardMonitor

A lightweight, dependency-free `NSPasteboard` monitor for macOS.

Detects clipboard changes in real time and calls back with typed content — plain text, rich text, URLs, images, and file URLs.

---

## Why not a library?

`NSPasteboard` has no push notification API. Every clipboard manager on macOS — Paste, Maccy, Raycast — polls `changeCount` on a timer. This is the correct approach, not a workaround. There's no need to pull in a dependency for ~100 lines of straightforward code.

---

## Drop-in usage

Copy `PasteboardMonitor.swift` into your project. No setup, no package manager.

```swift
let monitor = PasteboardMonitor()

// Callback style
monitor.onNewItem = { item in
    switch item {
    case .plainText(let string):
        print("Text: \(string)")
    case .url(let url):
        print("URL: \(url)")
    case .image(let image):
        print("Image: \(image.size)")
    case .fileURL(let url):
        print("File: \(url.path)")
    case .richText(let plain, _):
        print("Rich text: \(plain)")
    }
}

// Or Combine
monitor.publisher
    .sink { print($0) }
    .store(in: &cancellables)

monitor.start()

// Later
monitor.stop()
```

---

## The debounce problem

Most apps fire **two** `changeCount` increments per copy operation:
1. `clearContents()` — increments the count with an empty pasteboard
2. The actual write — increments again with real content

Without debouncing, you'd capture the empty intermediate state. This implementation waits one poll cycle after detecting a change before reading, guaranteeing you always see the final written content.

```
Copy pressed
    │
    ├─ tick 1: changeCount changed → set pendingRead, don't read yet
    │
    ├─ tick 2: changeCount stable + pendingRead → read now ✓
```

---

## Configuration

```swift
monitor.pollInterval = 0.75   // seconds (default)
monitor.detectImages = true   // set false to skip image copies
monitor.detectFiles  = true   // set false to skip file copies
```

---

## Detection priority

| Priority | Type | How detected |
|---|---|---|
| 1 | File URL | `public.file-url` pasteboard type |
| 2 | URL | `public.url` / `.URL` pasteboard types |
| 3 | Rich text | `.rtf` data present |
| 4 | Plain text | `.string` type |
| 5 | Image | `NSImage(pasteboard:)` |

Files are checked before text because Finder sets both a file URL *and* a string representation when you copy a file — without this ordering you'd get the path string instead of the file URL.

---

## Requirements

- macOS 12.0+
- No entitlements required for basic use
- `NSAppleEventsUsageDescription` in Info.plist if submitting to the App Store
