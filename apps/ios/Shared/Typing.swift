import Foundation

/// What has to be known about the text around the cursor.
enum Typing {
    /// `text` with a space in front where one is needed after `before`.
    static func joined(_ text: String, after before: String?) -> String {
        guard let last = before?.last, let first = text.first else { return text }
        if last.isWhitespace || first.isWhitespace || "([{“‘\"'/@#-—".contains(last) || ",.;:!?)]}”’%।".contains(first) { return text }
        if writtenWithoutSpaces(last) || writtenWithoutSpaces(first) { return text }
        return " " + text
    }

    /// Chinese, Japanese, Thai, Lao, Khmer and Burmese.
    private static func writtenWithoutSpaces(_ c: Character) -> Bool {
        guard let v = c.unicodeScalars.first?.value else { return false }
        return (0x3000...0x30FF).contains(v) || (0x3400...0x9FFF).contains(v) || (0xFF00...0xFFEF).contains(v)
            || (0x0E00...0x0EFF).contains(v) || (0x1780...0x17FF).contains(v) || (0x1000...0x109F).contains(v)
    }

    /// Whether the next letter begins a sentence.
    static func startsSentence(after before: String?) -> Bool {
        guard let before, let last = before.last else { return true }
        if last.isNewline { return true }
        guard last.isWhitespace else { return false }
        guard let end = before.last(where: { !$0.isWhitespace }) else { return true }
        return ".!?".contains(end)
    }

    /// Whether a second space right after `before` should become a full stop.
    static func endsWord(_ before: String?) -> Bool {
        guard let before, before.last == " ", let c = before.dropLast().last else { return false }
        return c.isLetter || c.isNumber || ")\"'”’".contains(c)
    }
}
