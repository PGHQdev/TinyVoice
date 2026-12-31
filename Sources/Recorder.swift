import AppKit
import AVFoundation

/// Captures the microphone as 16 kHz mono float samples.
/// The session is built in advance but runs only during a dictation, so the microphone is off at all other times.
final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label: "tinyvoice.audio", qos: .userInteractive)
    private let delivery = DispatchQueue(label: "tinyvoice.audio.samples", qos: .userInteractive)
    // Used on `queue` only
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var observers: [NSObjectProtocol] = []
    private var failed: ((String) -> Void)? // set during a dictation
    // Used on `delivery` only
    private var sink: (([Float]) -> Void)?

    override init() {
        super.init()
        // A session from before sleep can be dead.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.reopen() }
        }
    }

    /// Builds the session, so the next dictation starts faster. Call it when the permission exists.
    func prepare() {
        queue.async { [self] in if failed == nil { idle() } }
    }

    func start(began: @escaping () -> Void, samples: @escaping ([Float]) -> Void, failed: @escaping (String) -> Void) {
        queue.async { [self] in
            self.failed = failed
            began()
            delivery.sync { sink = samples }
            run()
        }
    }

    /// `tail`: seconds to keep recording, because people release the key on the last syllable.
    func stop(tail: TimeInterval, done: @escaping () -> Void) {
        queue.async { [self] in
            if tail > 0 { Thread.sleep(forTimeInterval: tail) }
            failed = nil
            idle()
            done()
        }
    }

    private func run() {
        do {
            try build()
            if session?.isRunning == false { session?.startRunning() }
        } catch { fail("Microphone error: \(error.localizedDescription)") }
    }

    private func fail(_ message: String) {
        let report = failed
        failed = nil
        discard()
        delivery.sync { sink = nil }
        report?(message)
    }

    private func reopen() {
        discard()
        if failed == nil { idle() } else { run() }
    }

    /// The state between dictations.
    private func idle() {
        if session?.isRunning == true { session?.stopRunning() }
        // Without permission, a touch of the microphone opens a system dialog. Only the setup may cause that.
        let allowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        // Do not touch a headset microphone between dictations: it can put media at call quality.
        if !allowed || Microphone.choose().map(Microphone.isBluetooth) == true { discard() } else { try? build() }
        // Runs after the last samples arrive.
        delivery.sync { sink = nil }
    }

    private func build() throws {
        guard let chosen = Microphone.choose() else {
            discard()
            throw NSError(domain: "TinyVoice", code: 1, userInfo: [NSLocalizedDescriptionKey: "no microphone found"])
        }
        if session != nil, device?.uniqueID == chosen.uniqueID { return }
        discard()
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: delivery)
        let input = try AVCaptureDeviceInput(device: chosen)
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw NSError(domain: "TinyVoice", code: 2, userInfo: [NSLocalizedDescriptionKey: "the microphone is not available"])
        }
        session.addInput(input)
        session.addOutput(output)
        self.session = session
        device = chosen

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .AVCaptureSessionRuntimeError, object: session, queue: nil) { [weak self] note in
                let problem = (note.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription ?? "unknown"
                self?.ifCurrent(session) { $0.fail("Microphone error: \(problem)") }
            },
            // The headset or USB microphone went away: go on with the next one.
            center.addObserver(forName: .AVCaptureDeviceWasDisconnected, object: chosen, queue: nil) { [weak self] _ in
                self?.ifCurrent(session) { $0.reopen() }
            },
        ]
    }

    private func ifCurrent(_ session: AVCaptureSession, _ body: @escaping (Recorder) -> Void) {
        queue.async { [self] in if self.session === session { body(self) } }
    }

    private func discard() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        session?.stopRunning()
        session = nil
        device = nil
    }

    func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
        var pcm = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size)
        guard !pcm.isEmpty, CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: pcm.count * MemoryLayout<Float>.size, destination: &pcm) == noErr else { return }
        sink?(pcm)
    }
}

/// Converts audio files for `--transcribe`.
final class Resampler {
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: target) }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
        var fed = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = fed ? .noDataNow : .haveData
            defer { fed = true }
            return fed ? nil : buffer
        }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }
}
