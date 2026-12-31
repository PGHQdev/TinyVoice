import AppKit
import AVFoundation

// `TinyVoice --transcribe a.wav b.wav` runs files through the dictation path and prints one line per file.
if CommandLine.arguments.dropFirst().first == "--transcribe" {
    let recognizer = try Recognizer(resources: Bundle.main.resourceURL!)
    let dictionary = PersonalDictionary.load()
    for path in CommandLine.arguments.dropFirst(2) {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let resampler = Resampler()
        recognizer.start(vocabulary: dictionary.vocabulary)
        let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.fileFormat.sampleRate / 10))!
        while file.framePosition < file.length {
            try file.read(into: chunk)
            recognizer.push(resampler.convert(chunk))
        }
        let released = Date()
        let text = TextCleaner.clean(recognizer.finish(), dictionary: dictionary)
        FileHandle.standardError.write(Data("\(Int(Date().timeIntervalSince(released) * 1000)) ms after the end\n".utf8))
        print(text.replacingOccurrences(of: "\n", with: "\\n"))
    }
    exit(0)
}

let application = NSApplication.shared // must exist before App makes its menu bar item
let app = App()
application.delegate = app
application.setActivationPolicy(.accessory)
application.run()
