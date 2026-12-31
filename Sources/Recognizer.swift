import Foundation

/// TinyASR, fed while the user speaks: finished sentences decode during the dictation,
/// so only the last one is left when the key goes up. Use from one queue.
final class Recognizer {
    struct Failure: Error, CustomStringConvertible { let description: String }

    private struct Word: Decodable { let text: String; let join: Bool? }

    private let models: OpaquePointer
    let language: String
    /// The sound of this dictation, for a second try. Longer ones are never completely empty.
    private var heard: [Float] = []
    private static let retryLimit = 20 * 16000
    private var file: OpaquePointer?
    private var text = ""

    /// `pack`: the model file of the language.
    init(resources: URL, pack: URL, language: String) throws {
        self.language = language
        var err = [CChar](repeating: 0, count: 512)
        let path = { resources.appendingPathComponent($0).path }
        guard let m = tinyasr_load_file(pack.path, path("silero_vad.onnx"), &err, err.count),
              tinyasr_set_para_file(m, path("tinypar.tpar"), &err, err.count) == 1
        else { throw Failure(description: String(cString: err)) }
        models = m
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
        tinyasr_set_threads(m, UInt32(min(max(cores, 1), 4)))
    }

    deinit {
        tinyasr_file_free(file)
        tinyasr_free(models)
    }

    private var vocabulary: [String] = []

    func start(vocabulary: [String]) {
        cancel()
        self.vocabulary = vocabulary
        open()
    }

    private func open() {
        file = tinyasr_file_new(models, language, 0, nil, 0)
        if !vocabulary.isEmpty {
            tinyasr_file_set_context(file, vocabulary.joined(separator: "\n"), nil, nil, 0)
        }
    }

    func push(_ pcm: [Float]) {
        if heard.count <= Self.retryLimit { heard += pcm }
        tinyasr_file_push(file, pcm, pcm.count)
        drain()
    }

    func finish() -> String {
        defer { cancel() }
        tinyasr_file_finish(file)
        drain()
        // The model sometimes returns nothing for a short, clear phrase such as "Yes." The same sound, a little later
        // in the recording, usually works. Sound without speech stays empty.
        for quiet in [1600, 3200, 6400] where text.isEmpty && heard.count <= Self.retryLimit {
            tinyasr_file_free(file)
            open()
            let pcm = [Float](repeating: 0, count: quiet) + heard
            tinyasr_file_push(file, pcm, pcm.count)
            tinyasr_file_finish(file)
            drain()
        }
        return text
    }

    func cancel() {
        tinyasr_file_free(file)
        file = nil
        text = ""
        heard = []
    }

    private func drain() {
        while let json = tinyasr_file_next(file) {
            let words = (try? JSONDecoder().decode([Word].self, from: Data(String(cString: json).utf8))) ?? []
            for w in words {
                if w.join != true, let last = text.last, !last.isNewline { text += " " }
                text += w.text
            }
        }
    }
}
