import Foundation

/// Removes what people say but do not want to read: "um", "uh", and doubled small words.
enum TextCleaner {
    private static let filler = "(?:[Uu]m+|[Uu]h+m*|[Ee]rm+|[Hh]mm+)"
    private static let mark = "\u{1}"

    static func clean(_ raw: String, dictionary: PersonalDictionary = .init()) -> String {
        var s = raw
        s = s.replacing("(^|[.!?]\\s+|\\n)(?:\(filler)(?:[,.…]+|(?=\\s|$))\\s*)+", "$1\(mark)")
        s = s.replacing("(?<!\\d),?(?<!\\d)[ ]+\(filler)\\b,?(?=[\\s.!?]|$)", "")
        s = s.replacing("\\b(I|[Tt]he|a|to|and|of|[Ww]e|[Mm]y)(?: (?i:\\1)\\b(?![-'’.]))+", "$1")
        s = s.replacing("(?:\\.{3}|…)\\s*$", ".")
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        s = capitalizeMarked(s)
        for (spoken, written) in dictionary.replacements {
            let words = spoken.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
            s = s.replacing("(?i)(?<!\\w)\(words.joined(separator: "\\s+"))(?!\\w)",
                            NSRegularExpression.escapedTemplate(for: written))
        }
        return s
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
