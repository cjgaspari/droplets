import AppKit
import SwiftUI

/// The typed-request field: the one panel that may become key. It has no
/// surface of its own and lies over the island, which seems to turn into a text
/// field.
@MainActor
final class RequestFieldController: NSObject, NSTextFieldDelegate {
    let panel: RequestFieldPanel
    let field: NSTextField
    private var previousFrontmost: NSRunningApplication?

    private(set) var isShown = false
    var isKey: Bool { isShown && panel.isKeyWindow }

    /// Return, with something typed.
    var submit: ((String) -> Void)?
    /// Esc.
    var cancel: (() -> Void)?
    /// The app in front is getting the keyboard back.
    var keyboardReturns: (() -> Void)?

    /// The field lies over the status line: an error is said in its place.
    func showError(_ message: String?) {
        guard message != shownError else { return }
        shownError = message
        field.placeholderAttributedString = NSAttributedString(
            string: message ?? placeholder,
            attributes: [
                .foregroundColor: message == nil ? NSColor.placeholderTextColor : .systemRed,
                .font: NSFont.preferredFont(forTextStyle: .callout),
            ]
        )
    }

    private let placeholder: String
    private var shownError: String?

    override init() {
        placeholder = String(localized: "Type a request…")
        field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.font = .preferredFont(forTextStyle: .callout)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.setAccessibilityLabel(String(localized: "Request"))
        panel = RequestFieldPanel(content: field)
        super.init()
        // Said outright, or the window server takes the clear pixels between
        // and beside the letters for holes and gives those clicks to the island.
        panel.ignoresMouseEvents = false
        field.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: panel
        )
    }

    /// Also by a click right on the field, which does not go through `focus`.
    @objc private func becameKey() {
        previousFrontmost = NSWorkspace.shared.frontmostApplication
    }

    /// Show the field on the laid-out island. It does not take the keyboard:
    /// after a request the person may be typing in the app by now.
    func show(over panels: PanelController, unfolding: Bool) {
        guard !isShown else { return }
        isShown = true
        place(over: panels)
        panel.alphaValue = unfolding ? 0 : 1
        panel.orderFrontRegardless()
        guard unfolding else { return }
        // Takes keys at once, and is seen when the island has room for it.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            self?.fadeIn()
        }
    }

    private func fadeIn() {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 1
        }
    }

    /// A non-activating panel can become key without activating the app: the
    /// field takes key status, Finder stays frontmost.
    func focus() {
        guard isShown else { return }
        if !panel.isKeyWindow { panel.makeKey() }
        // Key status alone leaves the panel as first responder, and typing
        // would go nowhere. An editor already there keeps its caret.
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
    }

    /// Hide the field and give the keyboard back, if it still has it.
    func hide() {
        guard isShown else { return }
        let hadKeyboard = panel.isKeyWindow
        isShown = false
        panel.orderOut(nil)
        if hadKeyboard {
            // Not when another app has come to the front meanwhile, as a
            // browser does with a page: this would put it back behind.
            if Self.takesKeyboardBack(previousFrontmost, front: NSWorkspace.shared.frontmostApplication) {
                previousFrontmost?.activate()
            }
            keyboardReturns?()
        }
        previousFrontmost = nil
    }

    static func takesKeyboardBack(_ previous: NSRunningApplication?, front: NSRunningApplication?) -> Bool {
        previous != nil && previous == front
    }

    /// Keep the field on the island while the HUD moves.
    func follow(_ panels: PanelController) {
        guard isShown else { return }
        place(over: panels)
    }

    private func place(over panels: PanelController) {
        let island = panels.typingIslandFrame
        let height = ceil(field.intrinsicContentSize.height)
        let textX = DropletMetrics.islandPadding + DropletMetrics.glyphWidth + DropletMetrics.islandSpacing
        // A text field draws its text two points in.
        panel.setFrame(NSRect(
            x: island.minX + textX - 2, y: (island.midY - height / 2).rounded(),
            width: DropletMetrics.typingFieldWidth + 2, height: height
        ), display: true)
    }

    /// Return and Esc as commands, not key codes: an input method gets them
    /// first, to finish or drop the character it is composing.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return true }
            field.stringValue = ""
            // Before the request: its keystrokes must reach the app.
            hide()
            submit?(text)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            field.stringValue = ""
            hide()
            cancel?()
            return true
        default:
            return false
        }
    }
}

