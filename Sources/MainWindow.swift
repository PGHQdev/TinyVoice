import SwiftUI

/// The dictionary file as the window shows it.
final class DictionaryModel: ObservableObject {
    @Published private(set) var entries: [String] = []

    init() { reload() }

    func reload() { entries = PersonalDictionary.entries(in: (try? PersonalDictionary.read()) ?? "") }

    func add(_ entry: String) throws { try write(PersonalDictionary.adding(entry, to: PersonalDictionary.read())) }
    func remove(_ entry: String) throws { try write(PersonalDictionary.removing(entry, from: PersonalDictionary.read())) }

    private func write(_ text: String) throws {
        try PersonalDictionary.createIfMissing()
        try text.write(to: PersonalDictionary.url, atomically: true, encoding: .utf8)
        reload()
    }
}

/// The selected tab, so the menu can open the window at the right one.
final class MainTab: ObservableObject {
    enum Tab: String, CaseIterable { case history = "History", dictionary = "Dictionary", settings = "Settings" }
    @Published var tab = Tab.history
    /// The dictation in the correction sheet.
    @Published var editing: History.Entry?
    /// Runs once after a correction that began with the shortcut.
    var onCorrected: (() -> Void)?
}

struct MainView: View {
    @ObservedObject var history: History
    @ObservedObject var dictionary: DictionaryModel
    let settings: SettingsModel
    @ObservedObject var selection: MainTab
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selection.tab) { ForEach(MainTab.Tab.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden().fixedSize().padding(10)
            Divider()
            switch selection.tab {
            case .history: HistoryView(history: history, dictionary: dictionary, selection: selection, attempt: attempt)
            case .dictionary: DictionaryView(dictionary: dictionary, attempt: attempt)
            case .settings: SettingsView(model: settings)
            }
            if let problem {
                Divider()
                Text(problem).foregroundStyle(.red).padding(8)
            }
        }
        .frame(minWidth: 460, minHeight: 360)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "Could not save: \(error.localizedDescription)" }
    }
}

private struct HistoryView: View {
    @ObservedObject var history: History
    let dictionary: DictionaryModel
    @ObservedObject var selection: MainTab
    let attempt: (() throws -> Void) -> Void
    @State private var search = ""
    @State private var confirmClear = false

    private var shown: [History.Entry] {
        search.isEmpty ? history.entries : history.entries.filter { $0.text.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search", text: $search).textFieldStyle(.roundedBorder)
                Button("Clear All…") { confirmClear = true }.disabled(history.entries.isEmpty)
            }
            .padding(10)
            if shown.isEmpty {
                Text(search.isEmpty ? "Your dictations appear here." : "No dictation contains “\(search)”.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(shown) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.text).lineLimit(4).textSelection(.enabled)
                        HStack(spacing: 12) {
                            Text([entry.date.formatted(date: .abbreviated, time: .shortened), entry.app]
                                .compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                            Spacer()
                            Button("Copy") { copyToClipboard(entry.text) }
                            Button("Correct…") {
                                selection.onCorrected = nil
                                selection.editing = entry
                            }
                            Button("Delete") { attempt { try history.delete(entry.id) } }
                        }
                        .font(.caption).buttonStyle(.link)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .sheet(item: $selection.editing) { entry in
            CorrectionView(entry: entry) { text, rules in
                attempt {
                    try history.update(entry.id, text: text)
                    for rule in rules { try dictionary.add(rule.line) }
                    selection.onCorrected?()
                }
                selection.onCorrected = nil
            }
        }
        .confirmationDialog("Delete all \(history.entries.count) dictations?", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { attempt { try history.clear() } }
        }
    }
}

struct CorrectionView: View {
    let entry: History.Entry
    let save: (String, [Correction.Rule]) -> Void
    @State var text: String
    /// Choices the user made; other rules follow `looksLikeName`.
    @State private var chosen: [Correction.Rule: Bool] = [:]
    @Environment(\.dismiss) private var dismiss

    init(entry: History.Entry, text: String? = nil, save: @escaping (String, [Correction.Rule]) -> Void) {
        self.entry = entry
        self.save = save
        _text = State(initialValue: text ?? entry.text)
    }

    private var rules: [Correction.Rule] { Correction.rules(from: entry.text, to: text) }
    private func isOn(_ rule: Correction.Rule) -> Bool { chosen[rule] ?? rule.looksLikeName }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Correct the text").font(.headline)
            TextEditor(text: $text).font(.body).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
            if !rules.isEmpty {
                Text("Replace in every future dictation:").foregroundStyle(.secondary)
                ForEach(rules, id: \.self) { rule in
                    Toggle("\(rule.spoken) → \(rule.written)", isOn: Binding(get: { isOn(rule) }, set: { chosen[rule] = $0 }))
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(text, rules.filter(isOn))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16).frame(width: 440)
    }
}

private struct DictionaryView: View {
    @ObservedObject var dictionary: DictionaryModel
    let attempt: (() throws -> Void) -> Void
    @State private var spoken = ""
    @State private var written = ""

    /// Only the right field: a word to listen for. Both: a replacement.
    private var entry: String? {
        let s = spoken.trimmingCharacters(in: .whitespaces), w = written.trimmingCharacters(in: .whitespaces)
        if w.isEmpty || w.hasPrefix("#") || s.hasPrefix("#") || (s + w).contains("->") { return nil }
        return s.isEmpty ? w : "\(s) -> \(w)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("TinyVoice hears (optional)", text: $spoken)
                Text("→").foregroundStyle(.secondary)
                TextField("Correct text", text: $written).onSubmit(add)
                Button("Add", action: add).disabled(entry == nil)
            }
            .textFieldStyle(.roundedBorder).padding(10)
            if dictionary.entries.isEmpty {
                Text("Add a name that TinyVoice gets wrong,\nor a phrase to replace: my email → me@example.com")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(dictionary.entries, id: \.self) { entry in
                    HStack {
                        Text(entry.replacingOccurrences(of: "->", with: "→"))
                        Spacer()
                        Button("Delete") { attempt { try dictionary.remove(entry) } }.font(.caption).buttonStyle(.link)
                    }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Open as Text File") {
                    attempt { try PersonalDictionary.createIfMissing() }
                    NSWorkspace.shared.open(PersonalDictionary.url)
                }
            }
            .padding(10)
        }
    }

    private func add() {
        guard let entry else { return }
        attempt { try dictionary.add(entry); spoken = ""; written = "" }
    }
}

func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
