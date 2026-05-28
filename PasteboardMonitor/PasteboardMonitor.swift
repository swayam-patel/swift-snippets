// PasteboardMonitor.swift
// A lightweight NSPasteboard monitor for macOS.
//
// Polls NSPasteboard.changeCount on a timer — the only reliable way to detect
// clipboard changes on macOS (there is no push notification API for this).
// Includes a one-cycle debounce to skip the "clear" event most apps fire
// before writing content, so you only ever see the final written state.
//
// Usage:
//   let monitor = PasteboardMonitor()
//   monitor.onNewItem = { item in print(item) }
//   monitor.start()
//
// No libraries. No dependencies. Drop this file into your project and use it.

import AppKit
import Combine

// MARK: - Content Types

enum PasteboardItemType {
    case plainText(String)
    case richText(plain: String, rtf: Data)
    case url(URL)
    case image(NSImage)
    case fileURL(URL)
}

// MARK: - PasteboardMonitor

final class PasteboardMonitor {

    // MARK: - Configuration

    /// How often to poll the pasteboard. 0.75 s is imperceptible to users
    /// while using negligible CPU.
    var pollInterval: TimeInterval = 0.75

    /// Set to false to stop storing image copies (they can be large).
    var detectImages: Bool = true

    /// Set to false to stop detecting file URLs.
    var detectFiles: Bool = true

    // MARK: - Output

    /// Called on the main thread whenever new content is detected.
    var onNewItem: ((PasteboardItemType) -> Void)?

    /// Combine alternative to the callback.
    private(set) lazy var publisher = itemSubject.eraseToAnyPublisher()
    private let itemSubject = PassthroughSubject<PasteboardItemType, Never>()

    // MARK: - State

    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var pendingRead = false   // debounce flag
    private var isRunning   = false

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer       = nil
        isRunning   = false
        pendingRead = false
    }

    // MARK: - Core

    private func tick() {
        let pb      = NSPasteboard.general
        let current = pb.changeCount

        // Step 1: changeCount just changed — mark a pending read but don't
        // read yet. Most apps fire two changeCount increments per copy:
        // one for clearContents() and one for the actual write.
        // Waiting one cycle ensures we read the final written state.
        if current != lastChangeCount {
            lastChangeCount = current
            pendingRead     = true
            return
        }

        // Step 2: count is stable — safe to read now.
        if pendingRead {
            pendingRead = false
            read(pb)
        }
    }

    private func read(_ pb: NSPasteboard) {

        // Priority order matters: check more specific types before falling
        // back to generic ones. File URLs also appear as strings in some apps,
        // so they must be checked before plain text.

        // 1. File URL
        if detectFiles {
            let fileType = NSPasteboard.PasteboardType("public.file-url")
            if let item = pb.pasteboardItems?.first(where: { $0.types.contains(fileType) }),
               let str  = item.string(forType: fileType),
               let url  = URL(string: str), url.isFileURL {
                emit(.fileURL(url))
                return
            }
        }

        // 2. Explicit URL type (browsers, Safari)
        let urlType = NSPasteboard.PasteboardType("public.url")
        if let str = pb.string(forType: .URL) ?? pb.string(forType: urlType),
           let url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme != nil {
            emit(.url(url))
            return
        }

        // 3. Rich text
        if let rtf   = pb.data(forType: .rtf),
           let plain = pb.string(forType: .string) {
            let trimmed = plain.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            // If the plain text is a bare URL, treat it as a URL item
            if let url = URL(string: trimmed), url.scheme != nil, !trimmed.contains(" ") {
                emit(.url(url))
            } else {
                emit(.richText(plain: plain, rtf: rtf))
            }
            return
        }

        // 4. Plain text
        if let string = pb.string(forType: .string) {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if let url = URL(string: trimmed), url.scheme != nil, !trimmed.contains(" ") {
                emit(.url(url))
            } else {
                emit(.plainText(trimmed))
            }
            return
        }

        // 5. Image
        if detectImages,
           let image = NSImage(pasteboard: pb),
           image.isValid,
           image.size.width > 0, image.size.height > 0 {
            emit(.image(image))
        }
    }

    private func emit(_ item: PasteboardItemType) {
        DispatchQueue.main.async { [weak self] in
            self?.onNewItem?(item)
            self?.itemSubject.send(item)
        }
    }
}
