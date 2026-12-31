import Foundation

/// TinyASR, fed while the user speaks: finished sentences decode during the dictation,
/// so only the last one is left when the key goes up. Use from one queue.
final class Recognizer {
    struct Failure: Error, CustomStringConvertible { let description: String }

    private struct Word: Decodable { let text: String; let join: Bool? }

    private let models: OpaquePointer
    private var file: OpaquePointer?
    private var text = ""

    init(resources: URL) throws {
        var err = [CChar](repeating: 0, count: 512)
        let path = { resources.appendingPathComponent($0).path }
        guard let m = tinyasr_load_file(path("en-ru-uk.tzf"), path("silero_vad.onnx"), &err, err.count),
              tinyasr_set_para_file(m, path("tinypar.tpar"), &err, err.count) == 1
        else { throw Failure(description: String(cString: err)) }
        models = m
        var cores: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
        tinyasr_set_threads(m, UInt32(min(max(cores, 1), 4)))
    }

    func start(vocabulary: [String]) {
        cancel()
        file = tinyasr_file_new(models, "en", 0, nil, 0)
        if !vocabulary.isEmpty {
            tinyasr_file_set_context(file, vocabulary.joined(separator: "\n"), nil, nil, 0)
        }
    }

    func push(_ pcm: [Float]) {
        tinyasr_file_push(file, pcm, pcm.count)
        drain()
    }

    func finish() -> String {
        tinyasr_file_finish(file)
        drain()
        defer { cancel() }
        return text
    }

    func cancel() {
        tinyasr_file_free(file)
        file = nil
        text = ""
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
