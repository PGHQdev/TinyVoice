import Foundation

/// The last dictations, newest first, in a file that only this user can read.
final class History: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        var date = Date()
        var text: String
        var app: String?
        /// Made while Save History was off: stays in memory only.
        var unsaved: Bool?
    }

    static let limit = 1000

    @Published private(set) var entries: [Entry] = []
    private let url: URL
    /// Set when the file exists but cannot be read. Writes then fail, so they cannot destroy it.
    private var unreadable: Error?

    init(url: URL = supportFolder.appendingPathComponent("history.json")) {
        self.url = url
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { unreadable = error; return }
        do { entries = try JSONDecoder().decode([Entry].self, from: data) } catch {
            // Keep a damaged file for the user; the next save must not destroy it.
            let aside = url.appendingPathExtension("damaged")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
        }
    }

    func add(_ text: String, app: String?, save: Bool) throws {
        entries.insert(Entry(text: text, app: app, unsaved: save ? nil : true), at: 0)
        // Unsaved entries must not push saved ones out of the file.
        let same = entries.indices.filter { entries[$0].unsaved == entries[0].unsaved }
        if same.count > Self.limit { entries.remove(at: same.last!) }
        if save { try write() }
    }

    func update(_ id: UUID, text: String) throws {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].text = text
        try write()
    }

    func delete(_ id: UUID) throws {
        entries.removeAll { $0.id == id }
        try write()
    }

    func clear() throws {
        entries = []
        try write()
    }

    private func write() throws {
        if let unreadable { throw unreadable }
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries.filter { $0.unsaved != true }).write(to: url, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
