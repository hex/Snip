// ABOUTME: Tests for TokenScanner: where each token sits in a snippet body and what kind it is.
// ABOUTME: The editor highlights from these ranges, so they must agree with what the resolver expands.
import XCTest
@testable import SnipKit

final class TokenScannerTests: XCTestCase {
    private func found(_ body: String) -> [(String, TokenKind)] {
        TokenScanner.matches(in: body).map { (String(body[$0.range]), $0.kind) }
    }

    func testFindsValueAndKeyTokensInOrder() {
        let body = "Hi {date} at {time}{enter}bye{tab}"
        let matches = found(body)
        XCTAssertEqual(matches.map(\.0), ["{date}", "{time}", "{enter}", "{tab}"])
        XCTAssertEqual(matches.map(\.1), [.value, .value, .key, .key])
    }

    /// The resolver treats only the first $| as the caret, so a second one must not be highlighted
    /// as one either: the highlight would promise a caret move that never happens.
    func testOnlyTheFirstCaretMarkerIsACaret() {
        let matches = found("a$|b$|c")
        XCTAssertEqual(matches.map(\.1), [.caret])
    }

    /// Emoji are one grapheme but several UTF-16 units; the editor converts these ranges to NSRange
    /// with `NSRange(_:in:)`, which only works because the scanner returns String.Index ranges.
    func testRangeAfterEmojiConvertsToTheRightUTF16Span() {
        let body = "Go! \u{2705}{enter}"
        let range = NSRange(TokenScanner.matches(in: body)[0].range, in: body)
        XCTAssertEqual(range, NSRange(location: 5, length: 7))
    }
}
