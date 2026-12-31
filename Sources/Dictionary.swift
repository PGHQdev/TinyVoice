import Foundation

let supportFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("TinyVoice")

/// One entry per line: `Supabase` makes the recognizer prefer that word, `my email -> me@example.com` rewrites text.
struct PersonalDictionary {
    var vocabulary: [String] = []
    var replacements: [(String, String)] = []

    init() {}

    init(parsing text: String) {
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let arrow = line.range(of: "->") {
                let spoken = line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
                let written = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
                if !spoken.isEmpty { replacements.append((spoken, written)) }
            } else {
                vocabulary.append(line)
            }
        }
    }

    static let url = supportFolder.appendingPathComponent("dictionary.txt")

    /// The file's text, "" if there is no file. Throws if the file exists but cannot be read.
    static func read(_ url: URL = url) throws -> String {
        FileManager.default.fileExists(atPath: url.path) ? try String(contentsOf: url, encoding: .utf8) : ""
    }

    static func load() -> PersonalDictionary {
        .init(parsing: (try? String(contentsOf: url, encoding: .utf8)) ?? "")
    }

    static func createIfMissing() throws {
        if FileManager.default.fileExists(atPath: url.path) { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        # TinyVoice dictionary. Save the file, and the next dictation uses it.
        #
        # A name or term that TinyVoice gets wrong (at most 32 words have an effect):
        # Supabase
        #
        # Spoken text -> written text:
        # my email -> me@example.com

        """.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: Edits. They work on lines, so comments and order in the file stay.

    static func entries(in text: String) -> [String] {
        lines(text).filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// Adds an entry. A new rule for the same spoken text takes the place of the old one.
    static func adding(_ entry: String, to text: String) -> String {
        var kept = lines(text).filter { key($0) != key(entry) }
        while kept.last == "" { kept.removeLast() }
        return (kept + [entry, ""]).joined(separator: "\n")
    }

    static func removing(_ entry: String, from text: String) -> String {
        lines(text).filter { $0 != entry }.joined(separator: "\n")
    }

    private static func lines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func key(_ line: String) -> String {
        guard let arrow = line.range(of: "->"), !line.hasPrefix("#") else { return line }
        return line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces).lowercased() + " ->"
    }
}

/// Finds the replacement rules in a correction the user made by hand.
enum Correction {
    struct Rule: Hashable {
        let spoken, written: String
        var line: String { "\(spoken) -> \(written)" }
        /// Names are safe to replace everywhere. A change such as "a" to "the" is not.
        /// The capital letter that starts a sentence says nothing.
        let looksLikeName: Bool

        init(spoken: String, written: String, startsSentence: Bool) {
            self.spoken = spoken
            self.written = written
            looksLikeName = spoken.count > 2
                && written.dropFirst(startsSentence ? 1 : 0).contains { $0.isUppercase || $0.isNumber }
        }
    }

    static func rules(from old: String, to new: String) -> [Rule] {
        let a = words(old).map(\.text), marked = words(new), b = marked.map(\.text)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in b.difference(from: a) {
            switch change {
            case .remove(let i, _, _): removed.insert(i)
            case .insert(let i, _, _): inserted.insert(i)
            }
        }
        var rules: [Rule] = [], i = 0, j = 0
        while i < a.count || j < b.count {
            var spoken: [String] = [], written: [String] = []
            let startsSentence = j < marked.count && marked[j].startsSentence
            while removed.contains(i) { spoken.append(a[i]); i += 1 }
            while inserted.contains(j) { written.append(b[j]); j += 1 }
            // A longer change is a rewrite of the sentence.
            if (1...3).contains(spoken.count), (1...3).contains(written.count) {
                let rule = Rule(spoken: spoken.joined(separator: " "), written: written.joined(separator: " "), startsSentence: startsSentence)
                // The dictionary file cannot hold these.
                let valid = !rule.spoken.hasPrefix("#") && !(rule.spoken + rule.written).contains("->")
                if valid, !rules.contains(where: { $0.line == rule.line }) { rules.append(rule) }
            }
            i += 1; j += 1
        }
        return rules
    }

    private static func words(_ s: String) -> [(text: String, startsSentence: Bool)] {
        var words: [(text: String, startsSentence: Bool)] = [], start = true
        for raw in s.split(whereSeparator: \.isWhitespace) {
            var word = raw.drop { "\"“”(".contains($0) } // keep the dot of ".NET"
            while let last = word.last, ".,!?;:…\"“”)".contains(last) { word.removeLast() }
            if !word.isEmpty { words.append((String(word), start)) }
            start = raw.contains { "!?".contains($0) } || raw.hasSuffix(".") || raw.hasSuffix(".\"") || raw.hasSuffix("…")
        }
        return words
    }
}
