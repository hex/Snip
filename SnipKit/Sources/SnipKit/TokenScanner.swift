// ABOUTME: Finds every token in a snippet body: value tokens, key-sends, and the single $| caret.
// ABOUTME: One scan shared by the resolver (to expand) and the editor (to highlight), so they agree.
import Foundation

/// Every token a snippet body can contain. The scanner finds them; the resolver switches on them
/// exhaustively, so adding a token here is a compile error everywhere it must be handled.
public enum Token: CaseIterable, Equatable {
    case date, time, clipboard
    case enter, `return`, tab
    case caret

    public var literal: String {
        switch self {
        case .date: return "{date}"
        case .time: return "{time}"
        case .clipboard: return "{clipboard}"
        case .enter: return "{enter}"
        case .return: return "{return}"
        case .tab: return "{tab}"
        case .caret: return "$|"
        }
    }

    public var kind: TokenKind {
        switch self {
        case .date, .time, .clipboard: return .value
        case .enter, .return, .tab: return .key
        case .caret: return .caret
        }
    }

    /// The tokens the editor's shelf offers. {return} is an alias of {enter} and stays off it.
    public static let shelf: [Token] = [.date, .time, .clipboard, .enter, .tab, .caret]
}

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
    public let token: Token
    public var kind: TokenKind { token.kind }
}

public enum TokenScanner {
    /// Every token in `body`, left to right, non-overlapping. Text is never re-scanned after a
    /// match, and only the first `$|` is a caret; any later one is literal text.
    public static func matches(in body: String) -> [TokenMatch] {
        var result: [TokenMatch] = []
        var caretFound = false
        var cursor = body.startIndex
        while cursor < body.endIndex {
            let rest = body[cursor...]
            if let token = Token.allCases.first(where: { rest.hasPrefix($0.literal) }),
               token != .caret || !caretFound {
                if token == .caret { caretFound = true }
                let end = body.index(cursor, offsetBy: token.literal.count)
                result.append(TokenMatch(range: cursor..<end, token: token))
                cursor = end
            } else {
                cursor = body.index(after: cursor)
            }
        }
        return result
    }
}
