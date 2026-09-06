// ABOUTME: Finds every token in a snippet body: value tokens, key-sends, and the single $| caret.
// ABOUTME: One scan shared by the resolver (to expand) and the editor (to highlight), so they agree.
import Foundation

public enum TokenKind: Equatable {
    /// Replaced by text at fire time: {date}, {time}, {clipboard}.
    case value
    /// Becomes a synthesized keystroke: {enter}, {return}, {tab}.
    case key
    /// The $| caret marker; only the first one in a body counts.
    case caret
}

public struct TokenMatch: Equatable {
    public let range: Range<String.Index>
    public let kind: TokenKind
}

public enum TokenScanner {
    public static let valueTokens = ["{date}", "{time}", "{clipboard}"]
    public static let keyTokens = ["{enter}", "{return}", "{tab}"]
    public static let caretMarker = "$|"

    /// Every token in `body`, left to right, non-overlapping. Text is never re-scanned after a
    /// match, and only the first `$|` is a caret; any later one is literal text.
    public static func matches(in body: String) -> [TokenMatch] {
        var result: [TokenMatch] = []
        var caretFound = false
        var cursor = body.startIndex
        while cursor < body.endIndex {
            let rest = body[cursor...]
            if let token = valueTokens.first(where: { rest.hasPrefix($0) }) {
                cursor = append(token, kind: .value, at: cursor, in: body, to: &result)
            } else if let token = keyTokens.first(where: { rest.hasPrefix($0) }) {
                cursor = append(token, kind: .key, at: cursor, in: body, to: &result)
            } else if !caretFound && rest.hasPrefix(caretMarker) {
                caretFound = true
                cursor = append(caretMarker, kind: .caret, at: cursor, in: body, to: &result)
            } else {
                cursor = body.index(after: cursor)
            }
        }
        return result
    }

    private static func append(_ token: String, kind: TokenKind, at start: String.Index,
                               in body: String, to result: inout [TokenMatch]) -> String.Index {
        let end = body.index(start, offsetBy: token.count)
        result.append(TokenMatch(range: start..<end, kind: kind))
        return end
    }
}
