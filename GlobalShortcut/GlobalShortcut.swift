// GlobalShortcut.swift
// A global keyboard shortcut manager for macOS using CGEventTap.
//
// Lets your app respond to a keyboard shortcut even when it's not focused —
// the same mechanism used by Spotlight, Raycast, and Alfred.
//
// Requires Accessibility permission. The first call to start() will prompt
// the user if permission hasn't been granted yet.
//
// Usage:
//   let shortcut = GlobalShortcut(key: .v, modifiers: [.command, .shift])
//   shortcut.onTrigger = { print("triggered") }
//   shortcut.start()
//
// No libraries. No dependencies. Drop this file into your project and use it.

import AppKit
import Carbon

// MARK: - Key + Modifiers

/// Common key codes. Add more from the HIToolbox/Events.h header as needed.
enum GlobalShortcutKey: CGKeyCode {
    case a = 0, s = 1, d = 2, f = 3, h = 4, g = 5, z = 6, x = 7, c = 8, v = 9
    case b = 11, q = 12, w = 13, e = 14, r = 15, y = 16, t = 17
    case one = 18, two = 19, three = 20, four = 21, six = 22, five = 23
    case equal = 24, nine = 25, seven = 26, minus = 27, eight = 28, zero = 29
    case rightBracket = 30, o = 31, u = 32, leftBracket = 33, i = 34, p = 35
    case `return` = 36, l = 37, j = 38, quote = 39, k = 40, semicolon = 41
    case backslash = 42, comma = 43, slash = 44, n = 45, m = 46, period = 47
    case tab = 48, space = 49, backtick = 50, delete = 51, escape = 53
    case up = 126, down = 125, left = 123, right = 124
    case f1 = 122, f2 = 120, f3 = 99, f4 = 118, f5 = 96, f6 = 97
    case f7 = 98, f8 = 100, f9 = 101, f10 = 109, f11 = 103, f12 = 111
}

/// Modifier key flags for use with GlobalShortcut.
struct GlobalShortcutModifiers: OptionSet {
    let rawValue: CGEventFlags.RawValue

    static let command  = GlobalShortcutModifiers(rawValue: CGEventFlags.maskCommand.rawValue)
    static let shift    = GlobalShortcutModifiers(rawValue: CGEventFlags.maskShift.rawValue)
    static let option   = GlobalShortcutModifiers(rawValue: CGEventFlags.maskAlternate.rawValue)
    static let control  = GlobalShortcutModifiers(rawValue: CGEventFlags.maskControl.rawValue)

    var cgFlags: CGEventFlags { CGEventFlags(rawValue: rawValue) }
}

// MARK: - GlobalShortcut

final class GlobalShortcut {

    // MARK: - Config

    let key: GlobalShortcutKey
    let modifiers: GlobalShortcutModifiers

    /// Called on the main thread when the shortcut fires.
    var onTrigger: (() -> Void)?

    // MARK: - State

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isRunning = false

    // MARK: - Init

    /// - Parameters:
    ///   - key: The key to listen for.
    ///   - modifiers: Required modifier keys (e.g. `[.command, .shift]`).
    init(key: GlobalShortcutKey, modifiers: GlobalShortcutModifiers) {
        self.key       = key
        self.modifiers = modifiers
    }

    // MARK: - Lifecycle

    /// Checks Accessibility permission and starts listening.
    /// If permission is not granted, prompts the user and returns without starting.
    /// Call `start()` again after the user grants permission.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }

        let options: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString: true
        ]
        guard AXIsProcessTrustedWithOptions(options) else {
            print("[GlobalShortcut] Accessibility permission required. Prompting user.")
            return false
        }

        guard createEventTap() else { return false }
        isRunning = true
        return true
    }

    func stop() {
        guard isRunning else { return }
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let src = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        eventTap       = nil
        runLoopSource  = nil
        isRunning      = false
    }

    // MARK: - Accessibility Check (without prompting)

    /// Returns true if Accessibility permission is already granted.
    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    // MARK: - Event Tap

    private func createEventTap() -> Bool {
        // We pass `self` through an unmanaged pointer into the C callback.
        let selfPtr = Unmanaged.passRetained(self)

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passRetained(event) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(userInfo).takeUnretainedValue()
            return shortcut.handle(type: type, event: event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: callback,
            userInfo: selfPtr.toOpaque()
        ) else {
            print("[GlobalShortcut] Failed to create CGEventTap. Is Accessibility granted?")
            selfPtr.release()
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap      = tap
        runLoopSource = source
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard type == .keyDown else { return Unmanaged.passRetained(event) }

        let keyCode   = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let eventMods = event.flags.intersection([
            .maskCommand, .maskShift, .maskAlternate, .maskControl
        ])

        guard keyCode == key.rawValue, eventMods == modifiers.cgFlags else {
            return Unmanaged.passRetained(event)
        }

        // Fire on the main thread and consume the event (return nil)
        DispatchQueue.main.async { [weak self] in self?.onTrigger?() }
        return nil
    }
}
