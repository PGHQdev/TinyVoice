import Foundation

/// Removes what people say but do not want to read, such as "um" and doubled small words, and follows spoken commands.
/// These rules are for English. In other languages, only the dictionary changes the text: "um" is a word in German.
enum TextCleaner {
    private static let filler = "(?:[Uu]m+|[Uu]h+m*|[Ee]rm+|[Hh]mm+)"
    private static let mark = "\u{1}"

    static func clean(_ raw: String, dictionary: PersonalDictionary = .init(), language: String = "en", commands: Bool = true) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if language == "en" {
            s = commands ? follow(s) : english(s)
        }
        // Languages without spaces have no word edges to look for.
        let edges = !Language.withoutSpaces.contains(language)
        for (spoken, written) in dictionary.replacements {
            let words = spoken.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
            s = s.replacing(edges ? "(?i)(?<!\\w)\(words)(?!\\w)" : "(?i)\(words)", NSRegularExpression.escapedTemplate(for: written))
        }
        return s
    }

    /// "new line", "new paragraph" and "scratch that" count only between punctuation marks, where the speaker made a pause.
    /// So "a new line of products" stays text. The fillers go after this, because their commas mark pauses too.
    private static func follow(_ raw: String) -> String {
        let command = try! NSRegularExpression(
            pattern: "(?i)(?:^|(?<=[.,!?;:…\\n]))\\s*(?:u[mh]+\\s+)*(new line|new paragraph|scratch that)(?:\\s+u[mh]+)*(?:[.,!?;:…]+|$)\\s*")
        var out = "", rest = raw, fresh = false
        func append(_ raw: String) {
            let part = english(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            guard !part.isEmpty else { return }
            // Words such as iPhone, macOS and e.g. keep their own case.
            let word = part.prefix { !$0.isWhitespace }
            let isSpecial = word.dropFirst().contains(where: \.isUppercase) || word.range(of: "\\.\\p{L}", options: .regularExpression) != nil
            out += fresh && !isSpecial ? part.prefix(1).uppercased() + part.dropFirst() : part
            fresh = false
        }
        while let match = command.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
            let whole = Range(match.range, in: rest)!, name = rest[Range(match.range(at: 1), in: rest)!].lowercased()
            append(String(rest[..<whole.lowerBound]))
            rest = String(rest[whole.upperBound...])
            if name == "scratch that" {
                out = scratched(out)
            } else {
                // The comma belongs to the pause.
                out = out.trimmingCharacters(in: .whitespaces).replacing("[,;:]$", "") + (name == "new line" ? "\n" : "\n\n")
            }
            // After an undone line break, the words can continue a sentence.
            fresh = out.trimmingCharacters(in: .whitespaces).last.map { !$0.isLetter && !$0.isNumber } ?? true
        }
        append(rest)
        return out.replacing("[ \\t]+$", "")
    }

    /// Without the last sentence. In doubt, it keeps text. Directly after a new line, only without that line break.
    private static func scratched(_ text: String) -> String {
        let kept = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.last == "\n" { return kept.isEmpty ? "" : kept + " " }
        // The period in "3.5", "Dr. Smith" or "e.g. this" is no end. "At 5 p.m. Bring food" has one.
        let end = "\\n+|(?<!\\b(?:Mr|Mrs|Ms|Dr|Prof|Mt|vs))(?:(?<!\\.\\p{L})|(?=\\.\\s+(?![\\s\\p{Ll}])))[.!?…]+[\"”’')]*\\s+"
        let matches = try! NSRegularExpression(pattern: end).matches(in: kept, range: NSRange(kept.startIndex..., in: kept))
        return matches.last.map { String(kept[..<Range($0.range, in: kept)!.upperBound]) } ?? ""
    }

    private static func english(_ raw: String) -> String {
        var s = raw
        s = s.replacing("(^|[.!?]\\s+|\\n)(?:\(filler)(?:[,.…]+|(?=\\s|$))\\s*)+", "$1\(mark)")
        s = s.replacing("(?<!\\d),?(?<!\\d)[ ]+\(filler)\\b,?(?=[\\s.!?]|$)", "")
        s = s.replacing("\\b(I|[Tt]he|a|to|and|of|[Ww]e|[Mm]y)(?: (?i:\\1)\\b(?![-'’.]))+", "$1")
        s = s.replacing("(?:\\.{3}|…)\\s*$", ".")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return capitalizeMarked(s)
    }

    /// The word after a removed sentence start becomes the new start.
    private static func capitalizeMarked(_ s: String) -> String {
        let parts = s.components(separatedBy: mark)
        return parts[0] + parts.dropFirst().map { part in
            // Names such as iPhone keep their own case.
            if part.dropFirst().first?.isUppercase == true { return part }
            return part.prefix(1).uppercased() + part.dropFirst()
        }.joined()
    }
}

private extension String {
    func replacing(_ pattern: String, _ template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
