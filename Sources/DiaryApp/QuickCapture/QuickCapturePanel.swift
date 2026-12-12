import AppKit
import SwiftUI
import DiaryCore

/// Multi-line field: Enter submits, Shift+Enter inserts a newline, Esc cancels.
private final class CaptureTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn && !event.modifierFlags.contains(.shift) && !hasMarkedText() {
            onSubmit?()
        } else if event.keyCode == 53 {
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class QuickCapturePanel {
    private let model: AppModel
    private var panel: NSPanel?
    private var textView: CaptureTextView?
    private var errorLabel: NSTextField?

    init(model: AppModel) { self.model = model }

    func toggle() {
        if panel?.isVisible == true { close() } else { show() }
    }

    /// Text left from a failed save is kept.
    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    func close() { panel?.orderOut(nil) }

    /// Esc: discards the text and closes.
    func cancel() {
        reset()
        close()
    }

    /// Saves a new Knowledge note; blank text is ignored. Never waits for extraction.
    /// If saving fails, the panel stays open with the text and a short error.
    func submit() {
        let text = (textView?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            cancel()
            return
        }
        let note = Note(space: .knowledge, kind: .note, body: text)
        guard model.save(note, base: note, showErrors: false) != nil else {
            errorLabel?.stringValue = "Not saved. Try again."
            errorLabel?.isHidden = false
            return
        }
        reset()
        close()
    }

    private func reset() {
        textView?.string = ""
        errorLabel?.isHidden = true
    }

    private func makePanel() -> NSPanel {
        let panel = CapturePanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 130),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let tv = CaptureTextView()
        tv.font = NSFont(descriptor: NSFont.systemFont(ofSize: 16).fontDescriptor.withDesign(.serif)
            ?? NSFont.systemFont(ofSize: 16).fontDescriptor, size: 16)
        tv.textColor = NSColor(Theme.ink)
        tv.insertionPointColor = NSColor(Theme.accent)
        tv.isRichText = false
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 6, height: 6)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.onSubmit = { [weak self] in self?.submit() }
        tv.onCancel = { [weak self] in self?.cancel() }
        textView = tv

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false

        // Paper card: cream fill, rounded corners, hairline border.
        let effect = NSView()
        effect.wantsLayer = true
        effect.layer?.backgroundColor = NSColor(Theme.background).cgColor
        effect.layer?.cornerRadius = 14
        effect.layer?.borderWidth = 1
        effect.layer?.borderColor = NSColor(Theme.border).cgColor
        scroll.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(scroll)

        let error = NSTextField(labelWithString: "")
        error.font = .systemFont(ofSize: 11)
        error.textColor = .systemRed
        error.isHidden = true
        error.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(error)
        errorLabel = error

        NSLayoutConstraint.activate([
            error.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -18),
            error.topAnchor.constraint(equalTo: effect.topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: effect.topAnchor, constant: 28),
            scroll.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -12)
        ])
        let title = NSTextField(labelWithString: "Quick note")
        title.font = .systemFont(ofSize: 11, weight: .medium)
        title.textColor = NSColor(Theme.accent)
        title.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(title)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18),
            title.topAnchor.constraint(equalTo: effect.topAnchor, constant: 10)
        ])
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = effect
        return panel
    }
}
