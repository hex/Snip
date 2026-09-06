// ABOUTME: The snippet body editor: an NSTextView that colors {date}/{enter}/$| tokens as you type.
// ABOUTME: Highlights are text-storage attributes, so the bound String stays plain and undo still works.
import AppKit
import SnipKit
import SwiftUI

struct TokenTextView: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true

        let textView = scroll.documentView as! NSTextView
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.allowsUndo = true   // off by default on a programmatic NSTextView; TextEditor had it
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = Self.font
        textView.textColor = Self.bodyColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.string = text
        Self.highlight(textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        // The same NSTextView serves every snippet the editor shows in turn, so the coordinator must
        // always write into the binding of the snippet on screen now, never the one it was made for.
        context.coordinator.parent = self
        let textView = scroll.documentView as! NSTextView
        // Writing the string back on every SwiftUI tick would reset the caret; only do it when the
        // model changed elsewhere (the token shelf appending, or a different snippet selected).
        guard textView.string != text else { return }
        textView.string = text
        Self.highlight(textView)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TokenTextView
        init(_ parent: TokenTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            TokenTextView.highlight(textView)
        }
    }

    // MARK: - Highlighting

    private static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let bodyColor = NSColor(HUD.textPrimary)
    private static let tokenColor = NSColor.controlAccentColor
    private static let tokenBackground = NSColor.controlAccentColor.withAlphaComponent(0.14)
    private static let caretColor = NSColor.systemOrange
    private static let caretBackground = NSColor.systemOrange.withAlphaComponent(0.14)

    private static let plainAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: bodyColor]

    /// Recolors the whole body: reset to plain, then tint each scanner match. The body is short
    /// (a snippet), so a full pass per keystroke is cheap and never leaves stale color behind.
    static func highlight(_ textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let body = textView.string
        storage.beginEditing()
        storage.setAttributes(plainAttributes, range: NSRange(location: 0, length: storage.length))
        for match in TokenScanner.matches(in: body) {
            let isCaret = match.kind == .caret
            storage.addAttributes([
                .foregroundColor: isCaret ? caretColor : tokenColor,
                .backgroundColor: isCaret ? caretBackground : tokenBackground,
            ], range: NSRange(match.range, in: body))
        }
        storage.endEditing()
        // Typing right after a token would otherwise inherit its tint.
        textView.typingAttributes = plainAttributes
    }
}
