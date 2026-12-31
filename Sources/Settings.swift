import AVFoundation
import SwiftUI

/// What the Settings tab shows. App connects the actions.
final class SettingsModel: ObservableObject {
    @Published var key = HoldKey.current { didSet { if key != oldValue { onKey(key) } } }
    /// Nil: TinyVoice chooses.
    @Published var microphone = Microphone.preferred?.id { didSet { if microphone != oldValue { saveMicrophone() } } }
    @Published private(set) var microphones: [Microphone.Choice] = []
    @Published private(set) var missing: String?
    @Published private(set) var automatic: String?
    @Published private(set) var opensAtLogin = LoginItem.isOn
    @Published private(set) var problem: String?

    let languages: LanguageStore
    var onKey: (HoldKey) -> Void = { _ in }
    var onMicrophone: () -> Void = {}
    var onSetup: () -> Void = {}
    var onCheck: () -> Void = {}

    init(languages: LanguageStore) {
        self.languages = languages
        for name in [Notification.Name.AVCaptureDeviceWasConnected, .AVCaptureDeviceWasDisconnected] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        microphones = Microphone.all()
        missing = nil
        // Keep the user's choice in the list while it is unplugged.
        if let saved = Microphone.preferred, !microphones.contains(where: { $0.id == saved.id }) {
            microphones.append(saved)
            missing = saved.id
        }
        automatic = Microphone.automatic()?.localizedName
        opensAtLogin = LoginItem.isOn
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on); problem = nil } catch { problem = "Could not change this: \(error.localizedDescription)" }
        opensAtLogin = LoginItem.isOn
    }

    var usesBluetooth: Bool { microphones.contains { $0.id == microphone && $0.isBluetooth } }

    private func saveMicrophone() {
        Microphone.preferred = microphones.first { $0.id == microphone }
        onMicrophone()
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage("saveHistory") private var saveHistory = true
    @AppStorage("spokenCommands") private var spokenCommands = true
    @AppStorage("checkUpdates") private var checkUpdates = true
    @AppStorage("autoUpdate") private var autoUpdate = true

    var body: some View {
        Form {
            Section {
                Picker("Hold key", selection: $model.key) { ForEach(HoldKey.allCases, id: \.self) { Text($0.title) } }
                LanguagePicker(title: "Language", store: model.languages)
                Picker("Microphone", selection: $model.microphone) {
                    Text(model.automatic.map { "Automatic (\($0))" } ?? "Automatic").tag(String?.none)
                    ForEach(model.microphones) { Text($0.id == model.missing ? "\($0.name) (not connected)" : $0.name).tag(String?.some($0.id)) }
                }
                if model.usesBluetooth {
                    Text("Media can play at call quality while you dictate with a Bluetooth microphone.").foregroundStyle(.secondary)
                }
                LabeledContent("Paste the last dictation again", value: "⌃⌘V")
                LabeledContent("Correct the last dictation", value: "⌃⌘E")
                Toggle(isOn: $spokenCommands) {
                    Text("Spoken commands (English)")
                    Text("“New line”, “new paragraph” and “scratch that”, with a pause before and after.")
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: model.setLogin))
                Toggle("Save history", isOn: $saveHistory)
                if let problem = model.problem { Text(problem).foregroundStyle(.red) }
                LabeledContent("Permissions, key and test") { Button("Open Setup…", action: model.onSetup) }
            }
            Section {
                LabeledContent("Version", value: Updater.version)
                if Updater.isRelease {
                    Toggle("Check for updates every day", isOn: $checkUpdates)
                    Toggle("Install updates automatically", isOn: $autoUpdate).disabled(!checkUpdates)
                    LabeledContent("Updates") { Button("Check Now…", action: model.onCheck) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: model.refresh)
    }
}
