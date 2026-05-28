# GlobalShortcut

A global keyboard shortcut manager for macOS. Responds to key combinations even when your app is not focused.

Uses `CGEventTap` — the same mechanism as Spotlight, Raycast, and Alfred.

---

## Drop-in usage

Copy `GlobalShortcut.swift` into your project.

```swift
// ⌘⇧V
let shortcut = GlobalShortcut(key: .v, modifiers: [.command, .shift])
shortcut.onTrigger = {
    // called on the main thread
    print("shortcut fired")
}
shortcut.start()

// Later
shortcut.stop()
```

---

## Accessibility permission

`CGEventTap` requires Accessibility access. Calling `start()` will automatically prompt the user if permission hasn't been granted.

```swift
// Check without prompting
if GlobalShortcut.hasAccessibilityPermission {
    shortcut.start()
} else {
    // Show your own explanation UI first, then call start() to prompt
}
```

Add this to your `Info.plist`:
```xml
<key>NSAccessibilityUsageDescription</key>
<string>MyApp needs Accessibility access to register a global keyboard shortcut.</string>
```

Direct the user here after prompting:
**System Settings → Privacy & Security → Accessibility**

---

## Available keys

```swift
// Letters
GlobalShortcutKey.a ... .z

// Numbers
GlobalShortcutKey.one ... .zero

// Special
GlobalShortcutKey.space
GlobalShortcutKey.return
GlobalShortcutKey.escape
GlobalShortcutKey.tab
GlobalShortcutKey.delete

// Arrows
GlobalShortcutKey.up / .down / .left / .right

// Function keys
GlobalShortcutKey.f1 ... .f12
```

## Available modifiers

```swift
GlobalShortcutModifiers.command   // ⌘
GlobalShortcutModifiers.shift     // ⇧
GlobalShortcutModifiers.option    // ⌥
GlobalShortcutModifiers.control   // ⌃
```

---

## How it works

`CGEventTap` intercepts system-wide keyboard events before they reach any application. When the target key+modifier combination matches, the event is **consumed** (returning `nil` from the callback) so it doesn't propagate further. All other events pass through unchanged.

The tap is inserted at `.cgSessionEventTap` with `.headInsertEventTap` placement — meaning it runs before other event taps and before the focused application receives the event.

---

## Why not `NSEvent.addGlobalMonitorForEvents`?

`NSEvent.addGlobalMonitorForEvents` can *observe* global key events but cannot *consume* them — the event still reaches the focused app. `CGEventTap` lets you intercept and suppress the event, which is what you want for a show/hide shortcut that shouldn't type a character into whatever the user was doing.

---

## Requirements

- macOS 12.0+
- Accessibility permission (prompted automatically on `start()`)
- App Sandbox must be **disabled** — sandboxed apps cannot create `CGEventTap`s that intercept other applications' events
