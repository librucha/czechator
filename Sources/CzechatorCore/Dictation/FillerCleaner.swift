import Foundation

/// Removes configured filler words ("ehm", "hm", ...) from dictated text.
///
/// Deterministic, no LLM. Rules:
/// 1. A filler is one or more words; it matches a run of whole words whose
///    `fold(...).lowercased()` equals the filler's, word for word, separated by
///    spaces/tabs. A word is a maximal run of letters/digits.
/// 2. Removing a filler also removes the comma right after it. The comma right
///    before it goes only when what follows is `.` `?` `!` `,` or end of text.
/// 3. Spaces/tabs collapse to one, no space before `, . ? ! ; :`, text trimmed.
///    Newlines are kept.
/// 4. If the filler began a sentence (start of text or after `. ? !`) and the
///    first removed filler was capitalised, the next word is capitalised. Case
///    is only ever raised: a lowercase filler never lowercases the next word
///    ("ehm Praha" stays "Praha").
/// 5. Nothing else changes. If nothing but punctuation is left, the result is empty.
public struct FillerCleaner: Sendable {

    private enum Token {
        case word(String)
        case blank  // run of spaces/tabs (any non-newline whitespace)
        case newline(String)
        case other(Character)
    }

    /// Fillers as folded lowercase word lists, longest first so "jako že" wins over "jako".
    private let fillers: [[String]]

    public init(fillers: [String]) {
        self.fillers =
            fillers
            .map { Self.tokenize($0).compactMap { Self.key($0) } }
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
    }

    public func clean(_ text: String) -> String {
        let tokens = Self.tokenize(text)
        var out: [Token] = []
        var removedAny = false
        var pendingUpper: Bool?  // capital owed to the next word after a sentence-initial filler
        var i = 0

        while i < tokens.count {
            guard case .word(let w) = tokens[i] else {
                if case .blank = tokens[i] {
                    // Removing a filler leaves two blanks side by side; keep one.
                    if case .blank? = out.last {} else { out.append(.blank) }
                } else {
                    pendingUpper = nil
                    out.append(tokens[i])
                }
                i += 1
                continue
            }
            guard var end = matchEnd(tokens, at: i) else {
                var word = w
                if pendingUpper == true, let first = word.first {
                    word = String(first).uppercased() + word.dropFirst()
                }
                pendingUpper = nil
                out.append(.word(word))
                i += 1
                continue
            }
            removedAny = true

            // Comma right after the filler goes with it.
            var k = end
            while k < tokens.count, case .blank = tokens[k] { k += 1 }
            if k < tokens.count, case .other(",") = tokens[k] { end = k + 1 }

            // What follows the removal.
            var m = end
            while m < tokens.count, case .blank = tokens[m] { m += 1 }
            var followedByStop = m >= tokens.count
            if m < tokens.count, case .other(let c) = tokens[m], ".?!,".contains(c) {
                followedByStop = true
            }

            // Comma right before the filler goes only when a stop follows.
            if followedByStop {
                var n = out.count
                while n > 0, case .blank = out[n - 1] { n -= 1 }
                if n > 0, case .other(",") = out[n - 1] { out.removeSubrange((n - 1)...) }
            }

            // Sentence start: start of text or after . ? !
            var atStart = false
            do {
                var n = out.count
                while n > 0, case .blank = out[n - 1] { n -= 1 }
                atStart = n == 0
                if n > 0, case .other(let c) = out[n - 1], ".?!".contains(c) { atStart = true }
            }
            if atStart {
                if pendingUpper == nil, let first = w.first { pendingUpper = first.isUppercase }
                // The filler was a whole sentence: its stop goes with it.
                if m < tokens.count, case .other(let c) = tokens[m], ".?!".contains(c) {
                    end = m + 1
                }
            }
            i = end
        }

        // Nothing removed: the text is returned exactly as it came in.
        guard removedAny else { return text }
        var result = render(out)
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if !result.contains(where: { $0.isLetter || $0.isNumber }) { return "" }
        return result
    }

    // MARK: - Matching

    /// Index just past the last word of the first filler matching at `start`, if any.
    private func matchEnd(_ tokens: [Token], at start: Int) -> Int? {
        for filler in fillers {
            var idx = start
            var matched = true
            for (n, expected) in filler.enumerated() {
                if n > 0 {
                    guard idx < tokens.count, case .blank = tokens[idx] else {
                        matched = false
                        break
                    }
                    idx += 1
                }
                guard idx < tokens.count, case .word(let w) = tokens[idx], Self.fold(w) == expected
                else {
                    matched = false
                    break
                }
                idx += 1
            }
            if matched { return idx }
        }
        return nil
    }

    // MARK: - Tokenizing and rendering

    private static func fold(_ s: String) -> String { DiacriticFolding.fold(s).lowercased() }

    private static func key(_ token: Token) -> String? {
        if case .word(let w) = token { return fold(w) }
        return nil
    }

    private static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var word = ""
        func flush() {
            if !word.isEmpty {
                tokens.append(.word(word))
                word = ""
            }
        }
        for c in text {
            if c.isLetter || c.isNumber {
                word.append(c)
                continue
            }
            flush()
            if c.isNewline {
                tokens.append(.newline(String(c)))
            } else if c.isWhitespace {
                if case .blank? = tokens.last {} else { tokens.append(.blank) }
            } else {
                tokens.append(.other(c))
            }
        }
        flush()
        return tokens
    }

    /// Joins tokens, collapsing blanks to one space and dropping those that sit
    /// before a newline, the end, or `, . ? ! ; :`.
    private func render(_ tokens: [Token]) -> String {
        var s = ""
        for (n, token) in tokens.enumerated() {
            switch token {
            case .word(let w): s += w
            case .newline(let nl): s += nl
            case .other(let c): s.append(c)
            case .blank:
                guard n + 1 < tokens.count else { continue }
                switch tokens[n + 1] {
                case .newline: continue
                case .other(let c) where ",.?!;:".contains(c): continue
                default: s += " "
                }
            }
        }
        return s
    }
}
