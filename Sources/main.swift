import AppKit
import AVFoundation

// `TinyVoice --transcribe a.wav b.wav` runs files through the dictation path and prints one line per file.
// `--language de` before the files uses that language, if its model is on this Mac.
if CommandLine.arguments.dropFirst().first == "--transcribe" {
    var files = Array(CommandLine.arguments.dropFirst(2)), language = Language.english
    if files.first == "--language", files.count > 1 {
        guard let named = Language.named(files[1]) else { fatalError("Unknown language \(files[1])") }
        language = named
        files.removeFirst(2)
    }
    guard let pack = LanguageStore.file(of: language) else { fatalError("Choose \(language.name) in Settings first.") }
    let recognizer = try Recognizer(resources: Bundle.main.resourceURL!, pack: pack, language: language.code)
    let dictionary = PersonalDictionary.load()
    for path in files {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let resampler = Resampler()
        recognizer.start(vocabulary: dictionary.vocabulary)
        let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.fileFormat.sampleRate / 10))!
        while file.framePosition < file.length {
            try file.read(into: chunk)
            recognizer.push(resampler.convert(chunk))
        }
        let released = Date()
        let text = TextCleaner.clean(recognizer.finish(), dictionary: dictionary, language: language.code)
        FileHandle.standardError.write(Data("\(Int(Date().timeIntervalSince(released) * 1000)) ms after the end\n".utf8))
        print(text.replacingOccurrences(of: "\n", with: "\\n"))
    }
    exit(0)
}

// `TinyVoice --update [folder URL]` installs the latest version without the menu bar app. It does not restart a running one.
if CommandLine.arguments.dropFirst().first == "--update" {
    let source = CommandLine.arguments.dropFirst(2).first.flatMap { URL(string: $0) } ?? Updater.releases
    Task.detached {
        do {
            if let version = try await Updater.check(source) {
                try Updater.install(await Updater.download(source))
                print("Updated from \(Updater.version) to \(version)")
            } else { print("\(Updater.version) is up to date") }
            exit(0)
        } catch {
            print("Update error: \(error.localizedDescription)")
            exit(1)
        }
    }
    dispatchMain()
}

let application = NSApplication.shared // must exist before App makes its menu bar item
let app = App()
application.delegate = app
application.setActivationPolicy(.accessory)
application.run()
