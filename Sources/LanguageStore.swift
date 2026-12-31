import CryptoKit
import SwiftUI

/// The dictation language, and the download of its model. English, Russian and Ukrainian come with the app.
final class LanguageStore: ObservableObject {
    @Published private(set) var current: Language
    /// 0 to 1 while a model downloads.
    @Published private(set) var progress: Double?
    @Published private(set) var wanted: Language?
    @Published private(set) var problem: String?

    /// Loads the model. App connects it.
    var onChange: (Language) -> Void = { _ in }

    private var task: URLSessionDownloadTask?
    private var observer: NSKeyValueObservation?
    private static let folder = supportFolder.appendingPathComponent("Languages")
    private static let source = URL(string: "https://huggingface.co/TelegramMessenger/TinyASR/resolve/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models/")!

    init() {
        // An app that quits while it unpacks leaves its part.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? [] where name.hasSuffix(".part") {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
        }
        let saved = Language.named(UserDefaults.standard.string(forKey: "language") ?? "en")
        current = saved.flatMap { Self.file(of: $0) == nil ? nil : $0 } ?? .english
    }

    /// The languages the user chose before, for a quick change in the menu.
    var recent: [Language] {
        (UserDefaults.standard.stringArray(forKey: "languages") ?? []).compactMap(Language.named).filter { Self.file(of: $0) != nil }
    }

    /// The model file, or nil if it is not on this Mac.
    static func file(of language: Language) -> URL? {
        let name = language.pack + ".tzf"
        let bundled = Bundle.main.resourceURL!.appendingPathComponent(name), saved = folder.appendingPathComponent(name)
        return [bundled, saved].first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func choose(_ language: Language) {
        cancel()
        problem = nil
        guard language != current else { return }
        if Self.file(of: language) != nil { use(language) } else { download(language) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        observer = nil
        progress = nil
        wanted = nil
    }

    /// The model file does not load: remove it, so the next choice downloads it again.
    func failed(_ language: Language, _ message: String) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(language.pack + ".tzf"))
        problem = "\(language.name) did not load: \(message)"
        if language != .english { use(.english) }
    }

    private func use(_ language: Language) {
        var languages = UserDefaults.standard.stringArray(forKey: "languages") ?? [current.code]
        languages.removeAll { $0 == language.code }
        UserDefaults.standard.set(Array(([language.code] + languages).prefix(5)), forKey: "languages")
        UserDefaults.standard.set(language.code, forKey: "language")
        current = language
        onChange(language)
    }

    private func download(_ language: Language) {
        wanted = language
        progress = 0
        let name = language.pack + ".tzf"
        let request = URLRequest(url: Self.source.appendingPathComponent(name + ".gz"))
        let session = URLSession(configuration: .ephemeral)
        let new = session.downloadTask(with: request) { [weak self] file, response, error in
            // The system deletes the file after this block, so the work happens here.
            let result = Result { () throws -> Void in
                if let error { throw error }
                guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else { throw Updater.Failure("The server did not send the file.") }
                try Self.install(file, name: name, sha256: Language.checksums[language.pack]!)
            }
            DispatchQueue.main.async {
                // The user chose another language in the meantime.
                guard let self, self.wanted == language else { return }
                self.cancel()
                switch result {
                case .success: self.use(language)
                case .failure(let error): self.problem = "\(language.name) did not download: \(error.localizedDescription)"
                }
            }
        }
        observer = new.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let done = progress.fractionCompleted
            DispatchQueue.main.async { if self?.wanted == language { self?.progress = done } }
        }
        task = new
        new.resume()
        session.finishTasksAndInvalidate()
    }

    static func install(_ file: URL, name: String, sha256: String) throws {
        let hash = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { throw Updater.Failure("The download is damaged.") }
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = folder.appendingPathComponent("\(name).\(UUID().uuidString).part")
        defer { try? files.removeItem(at: part) }
        files.createFile(atPath: part.path, contents: nil)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        unzip.arguments = ["-c"]
        unzip.standardInput = try FileHandle(forReadingFrom: file)
        unzip.standardOutput = try FileHandle(forWritingTo: part)
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        unzip.waitUntilExit()
        // A full disk also ends here.
        guard unzip.terminationStatus == 0 else { throw Updater.Failure("The file could not be saved. Is the disk full?") }
        // rename() replaces an older file in one step.
        guard rename(part.path, folder.appendingPathComponent(name).path) == 0 else { throw Updater.Failure("The file could not be saved.") }
    }
}

struct LanguagePicker: View {
    let title: String
    @ObservedObject var store: LanguageStore

    var body: some View {
        Picker(title, selection: Binding(get: { store.wanted ?? store.current }, set: store.choose)) {
            ForEach(Language.all) { Text($0.name).tag($0) }
        }
        if let progress = store.progress {
            HStack {
                ProgressView(value: progress)
                Text("\(Int(progress * 100)) % of about 36 MB").foregroundStyle(.secondary).monospacedDigit()
                Button("Cancel", action: store.cancel)
            }
        }
        if let problem = store.problem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
    }
}
