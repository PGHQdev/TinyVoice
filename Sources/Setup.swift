import AVFoundation
import ServiceManagement
import SwiftUI

/// Open at Login, as macOS stores it.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
}

/// The state behind the setup window. It asks for one permission at a time, and only after a click.
final class SetupModel: ObservableObject {
    enum Step: Int, CaseIterable { case welcome, microphone, accessibility, key, finish }

    /// Kept until the first setup ends, so a restart in the middle continues at the same step.
    @Published var step: Step {
        didSet { if !UserDefaults.standard.bool(forKey: "setupDone") { UserDefaults.standard.set(step.rawValue, forKey: "setupStep") } }
    }
    @Published private(set) var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published var key = HoldKey.current { didSet { onKey(key) } }
    @Published private(set) var opensAtLogin = LoginItem.isOn
    @Published private(set) var problem: String?
    /// The last dictation while the window is open.
    @Published var heard: String?

    let languages: LanguageStore
    var onKey: (HoldKey) -> Void = { _ in }
    var onMicrophone: () -> Void = {}
    var onFront: () -> Void = {}
    var onDone: () -> Void = {}
    private var timer: Timer?

    static var needed: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) != .authorized || !AXIsProcessTrusted()
            || UserDefaults.standard.object(forKey: "setupStep") != nil // closed before the end
    }

    init(languages: LanguageStore) {
        self.languages = languages
        let defaults = UserDefaults.standard
        if let saved = defaults.object(forKey: "setupStep") as? Int, let step = Step(rawValue: saved) {
            self.step = step
        } else if defaults.bool(forKey: "setupDone"), AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            step = .microphone
        } else if defaults.bool(forKey: "setupDone"), !AXIsProcessTrusted() {
            step = .accessibility
        } else {
            step = .welcome
        }
    }

    /// macOS sends no event when the user allows Accessibility.
    func watch() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() { timer?.invalidate() }

    private func refresh() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio), trusted = AXIsProcessTrusted()
        if mic != microphone {
            microphone = mic
            if mic == .authorized {
                onMicrophone()
                if step == .microphone { move(1) }
            }
        }
        if trusted != accessibility {
            accessibility = trusted
            if trusted {
                if step == .accessibility { move(1) }
                onFront() // System Settings covers the window at this moment
            }
        }
        if opensAtLogin != LoginItem.isOn { opensAtLogin = LoginItem.isOn }
    }

    func askMicrophone() {
        if microphone == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.refresh() } }
        } else {
            openSettings("com.apple.preference.security?Privacy_Microphone")
        }
    }

    /// The system dialog also puts TinyVoice in the Accessibility list.
    func askAccessibility() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on); problem = nil } catch { problem = "Could not change this: \(error.localizedDescription)" }
        opensAtLogin = LoginItem.isOn
    }

    func openSettings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane)")!) }

    func move(_ by: Int) {
        if let next = Step(rawValue: step.rawValue + by) { step = next } else { finish() }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: "setupDone")
        UserDefaults.standard.removeObject(forKey: "setupStep")
        onDone()
    }
}

struct SetupView: View {
    static let size = NSSize(width: 540, height: 460)
    @ObservedObject var model: SetupModel
    @AppStorage("autoUpdate") private var autoUpdate = true
    @State private var trial = ""
    @FocusState private var trialFocused: Bool

    private static let orange = Color(red: 1, green: 0.624, blue: 0.039)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.horizontal, 40).padding(.top, 36)
            Divider()
            footer.padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .welcome:
            VStack(alignment: .leading, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).padding(.leading, -9)
                title("Hold a key. Speak. It’s typed.", "TinyVoice types what you say, in any app. Your voice never leaves this Mac.")
                Text("The setup has two permissions, one key and a quick test. It takes about a minute.").foregroundStyle(.secondary)
            }
        case .microphone:
            VStack(alignment: .leading, spacing: 20) {
                symbol("mic.fill")
                title("Let TinyVoice hear you", "The microphone is on only while you dictate. Nothing is recorded to a file.")
                permission(model.microphone == .authorized, model.microphone == .denied ? "Open Microphone Settings" : "Allow Microphone", model.askMicrophone)
                if model.microphone == .denied {
                    note("The microphone is off for TinyVoice. Turn it on in the list.")
                }
            }
        case .accessibility:
            VStack(alignment: .leading, spacing: 20) {
                symbol("keyboard.fill")
                title("Let TinyVoice type for you", "macOS calls this Accessibility. TinyVoice needs it to notice your hold key in every app and to paste the text.")
                permission(model.accessibility, "Allow Accessibility", model.askAccessibility)
                if !model.accessibility {
                    VStack(alignment: .leading, spacing: 6) {
                        note("macOS shows a message. Choose Open System Settings, then turn on TinyVoice in the list. The setup then continues by itself.")
                        Button("No message? Open the list") { model.openSettings("com.apple.preference.security?Privacy_Accessibility") }.buttonStyle(.link)
                    }
                }
            }
        case .key:
            VStack(alignment: .leading, spacing: 16) {
                title("Choose your key and try it", "Hold the key, wait for the white bars, speak, then release.")
                Picker("Hold key", selection: $model.key) { ForEach(HoldKey.allCases, id: \.self) { Text($0.title) } }.fixedSize()
                LanguagePicker(title: "Language", store: model.languages).frame(maxWidth: 340, alignment: .leading)
                if model.key == .fn {
                    HStack(alignment: .firstTextBaseline) {
                        note("Set “Press 🌐 key to” to “Do Nothing”, or macOS also reacts to it.")
                        Button("Open Keyboard Settings") { model.openSettings("com.apple.Keyboard-Settings.extension") }.buttonStyle(.link)
                    }
                }
                TextField("Hold \(model.key.title) and say: “This is my first dictation.”", text: $trial, axis: .vertical)
                    .textFieldStyle(.plain).font(.title3).lineLimit(2, reservesSpace: true).focused($trialFocused)
                    .padding(14).background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor)))
                if model.heard != nil {
                    done("It works. You can do this in any app.")
                } else if model.microphone != .authorized || !model.accessibility {
                    note("The test needs both permissions. Go back to allow them.")
                } else {
                    note("Double-tap the key to dictate without holding it. Press Esc to discard.")
                }
            }
            .onAppear { trialFocused = true }
        case .finish:
            VStack(alignment: .leading, spacing: 20) {
                symbol("waveform")
                title("TinyVoice lives in the menu bar", "Look for the waveform at the top of the screen. It has your history, your dictionary and the settings.")
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Open TinyVoice when I log in", isOn: Binding(get: { model.opensAtLogin }, set: model.setLogin))
                    if Updater.isRelease { Toggle("Install updates automatically", isOn: $autoUpdate) }
                }
                .toggleStyle(.switch).tint(Self.orange)
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("Step \(model.step.rawValue + 1) of \(SetupModel.Step.allCases.count)").foregroundStyle(.secondary)
            Spacer()
            if model.step != .welcome { Button("Back") { model.move(-1) } }
            if blocked {
                Button("Not Now") { model.move(1) }
            } else {
                Button(model.step == .welcome ? "Set Up" : model.step == .finish ? "Done" : "Continue") { model.move(1) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    private var blocked: Bool {
        (model.step == .microphone && model.microphone != .authorized) || (model.step == .accessibility && !model.accessibility)
    }

    private func title(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 26, weight: .bold, design: .rounded))
            Text(text).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 26, weight: .semibold)).foregroundStyle(Color(white: 0.08))
            .frame(width: 60, height: 60).background(RoundedRectangle(cornerRadius: 14).fill(Self.orange)).accessibilityHidden(true)
    }

    @ViewBuilder private func permission(_ allowed: Bool, _ button: String, _ action: @escaping () -> Void) -> some View {
        if allowed { done("Allowed") } else {
            Button(button, action: action).buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
    }

    private func done(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
