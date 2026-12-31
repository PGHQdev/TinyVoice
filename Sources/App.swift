import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pill = Pill()
    private let recorder = Recorder()
    private let speech = DispatchQueue(label: "tinyvoice.speech", qos: .userInteractive)
    private var recognizer: Recognizer? // used on `speech` only
    private lazy var hotkey = Hotkey { [weak self] in self?.handle($0) }

    private var ready = false
    private var modelFailed = false
    private var hasKeyboard = false
    private var problem: String?
    private let history = History()
    private let dictionary = DictionaryModel()
    private var window: NSWindow?
    private var saveHistory: Bool {
        get { UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "saveHistory") }
    }
    private var checkUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "checkUpdates") }
    }
    private var autoUpdate: Bool {
        get { UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoUpdate") }
    }
    /// The newer version on GitHub.
    private var update: String? {
        didSet {
            UserDefaults.standard.set(update, forKey: "update")
            showIcon()
        }
    }
    private var updating = false
    /// One automatic try per daily check, so a failure does not repeat each minute.
    private var autoTried = false
    private var transcribing = 0
    /// Counts dictations, so a late result does not touch the pill of a newer one.
    private var current = 0

    func applicationDidFinishLaunching(_: Notification) {
        showIcon()
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
        NSApp.mainMenu = shortcuts()

        speech.async { [self] in
            do {
                recognizer = try Recognizer(resources: Bundle.main.resourceURL!)
                DispatchQueue.main.async { self.ready = true }
            } catch {
                DispatchQueue.main.async {
                    self.modelFailed = true
                    self.problem = "Model error: \(error)"
                }
            }
        }
        AVCaptureDevice.requestAccess(for: .audio) { [self] ok in if ok { recorder.prepare() } }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        installHotkey()
        if Updater.isRelease {
            // The next check can be a day away, so remember a version that an earlier run found.
            if let found = UserDefaults.standard.string(forKey: "update") {
                update = Updater.isNewer(found, than: Updater.version) ? found : nil
            }
            let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.updateTick() }
            timer.tolerance = 30
        }
    }

    private func showIcon() {
        statusItem.button?.image = NSImage(
            systemSymbolName: update == nil ? "waveform" : "arrow.down.circle",
            accessibilityDescription: update == nil ? "TinyVoice" : "TinyVoice, update available")
    }

    private func installHotkey() {
        hasKeyboard = AXIsProcessTrusted() && hotkey.install()
        if !hasKeyboard { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.installHotkey() } }
    }

    // MARK: Dictation

    private func handle(_ action: HoldDetector.Action) {
        switch action {
        case .none: break
        case .start: start()
        case .lock: pill.show(.locked)
        case .finish: finish()
        case .cancel:
            pill.hide()
            recorder.stop(tail: 0) { [self] in speech.async { self.recognizer?.cancel() } }
        }
    }

    private func start() {
        // While the model loads, `speech` holds the sound until the model is there.
        guard !modelFailed, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            NSSound.beep()
            return hotkey.reset()
        }
        problem = nil
        current += 1
        let id = current
        pill.show(.opening)
        recorder.start(
            began: { [self] in speech.async { self.recognizer?.start(vocabulary: PersonalDictionary.load().vocabulary) } },
            samples: { [self] pcm in
                speech.async { self.recognizer?.push(pcm) }
                let rms = (pcm.reduce(0) { $0 + $1 * $1 } / Float(pcm.count)).squareRoot()
                DispatchQueue.main.async { if self.current == id { self.pill.level(rms) } }
            },
            failed: { message in
                DispatchQueue.main.async { [self] in
                    // A late error must not reset the keys of a newer dictation: its microphone would stay on.
                    guard current == id else { return }
                    problem = message
                    hotkey.reset()
                    pill.hide()
                    NSSound.beep()
                }
            })
    }

    private func finish() {
        let id = current
        transcribing += 1
        recorder.stop(tail: 0.15) { [self] in
            DispatchQueue.main.async { if self.current == id { self.pill.show(.working) } }
            speech.async { [self] in
                let text = TextCleaner.clean(recognizer?.finish() ?? "", dictionary: .load())
                DispatchQueue.main.async { [self] in
                    transcribing -= 1
                    if current == id { pill.hide() }
                    guard !text.isEmpty else { return }
                    do {
                        try history.add(text, app: NSWorkspace.shared.frontmostApplication?.localizedName, save: saveHistory)
                    } catch { problem = "History error: \(error.localizedDescription)" }
                    Paster.paste(text + " ")
                }
            }
        }
    }

    // MARK: Updates

    private func updateTick() {
        guard checkUpdates, !updating else { return }
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        // A clock that was set back must not stop the checks.
        if abs(last.timeIntervalSinceNow) > 24 * 3600 {
            UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
            Task { @MainActor in
                do {
                    update = try await Updater.check()
                    autoTried = false
                } catch {} // without a connection, the next daily check tries again
            }
        } else if update != nil, autoUpdate, !autoTried, isUnused {
            autoTried = true
            installUpdate(automatic: true)
        }
    }

    private var hasUnsaved: Bool { history.entries.contains { $0.unsaved == true } }
    private var isBusy: Bool { hotkey.isActive || transcribing > 0 || Paster.isRestoring }

    /// Nobody is at the Mac, and a restart loses nothing.
    private var isUnused: Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 300
            && !isBusy && window?.isVisible != true && !hasUnsaved
    }

    private func installUpdate(automatic: Bool) {
        guard !updating else { return }
        updating = true
        problem = nil
        Task { @MainActor in
            do {
                let new = try await Updater.download()
                // A dictation that began during the download finishes first.
                while isBusy { try await Task.sleep(nanoseconds: 200_000_000) }
                // The user can come back, or turn updates off, during the download.
                if automatic, !(isUnused && checkUpdates && autoUpdate) {
                    new.discard()
                } else {
                    try Updater.install(new)
                    Updater.restart()
                }
            } catch { problem = "Update error: \(error.localizedDescription)" }
            updating = false
        }
    }

    @objc private func offerUpdate() {
        guard let update else { return }
        let alert = NSAlert()
        alert.messageText = "TinyVoice \(update) is available"
        alert.informativeText = "You have \(Updater.version). TinyVoice restarts after the update."
            + (hasUnsaved ? " Dictations that are not saved in the history will be lost." : "")
        alert.addButton(withTitle: "Install and Restart")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { installUpdate(automatic: false) }
    }

    @objc private func checkNow() {
        Task { @MainActor in
            var title = "TinyVoice is up to date", text = "You have \(Updater.version).", found = false
            do {
                update = try await Updater.check()
                found = update != nil
                UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
            } catch {
                title = "The update check failed"
                text = error.localizedDescription
            }
            // An alert inside this task would block the main queue, and with it the paste of a dictation.
            RunLoop.main.perform { [self, title, text, found] in
                if found { return offerUpdate() }
                let alert = NSAlert()
                alert.messageText = title
                alert.informativeText = text
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
    }

    @objc private func toggleCheck() { checkUpdates.toggle() }
    @objc private func toggleAuto() { autoUpdate.toggle() }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !hasKeyboard {
            add(menu, "Allow Accessibility…", #selector(openSettings), "Privacy_Accessibility")
        }
        if AVCaptureDevice.authorizationStatus(for: .audio) == .denied {
            add(menu, "Allow Microphone…", #selector(openSettings), "Privacy_Microphone")
        }
        add(menu, problem ?? (ready ? "Hold \(hotkey.key.title) and speak" : "The model loads…"), nil)
        if updating {
            add(menu, "The update downloads…", nil)
        } else if let update {
            add(menu, "Install Update \(update)…", #selector(offerUpdate))
        }
        menu.addItem(.separator())

        let recent = history.entries.prefix(5).map(\.text)
        if !recent.isEmpty {
            add(menu, "Recent (click to copy)", nil)
            for text in recent {
                let line = text.replacingOccurrences(of: "\n", with: " ")
                add(menu, line.count > 48 ? line.prefix(47) + "…" : line, #selector(copyText), text)
            }
            menu.addItem(.separator())
        }

        add(menu, "History and Dictionary…", #selector(openWindow))
        let keys = NSMenu()
        for key in HoldKey.allCases {
            add(keys, key.title, #selector(chooseKey), key.rawValue).state = key == hotkey.key ? .on : .off
        }
        add(menu, "Hold Key", nil).submenu = keys
        add(menu, "Save History", #selector(toggleHistory)).state = saveHistory ? .on : .off
        add(menu, "Open at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        if Updater.isRelease {
            let updates = NSMenu()
            add(updates, "Version \(Updater.version)", nil)
            add(updates, "Check Now…", #selector(checkNow))
            updates.addItem(.separator())
            add(updates, "Check Every Day", #selector(toggleCheck)).state = checkUpdates ? .on : .off
            add(updates, "Install Automatically", checkUpdates ? #selector(toggleAuto) : nil).state = autoUpdate ? .on : .off
            add(menu, "Updates", nil).submenu = updates
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit TinyVoice", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ value: Any? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = action == nil ? nil : self
        item.representedObject = value
        menu.addItem(item)
        return item
    }

    @objc private func openSettings(_ item: NSMenuItem) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(item.representedObject!)")!)
    }

    @objc private func copyText(_ item: NSMenuItem) {
        copyToClipboard(item.representedObject as! String)
    }

    @objc private func chooseKey(_ item: NSMenuItem) {
        if hotkey.isActive { handle(.cancel) }
        hotkey.key = HoldKey(rawValue: item.representedObject as! String)!
    }

    @objc private func toggleHistory() { saveHistory.toggle() }

    @objc private func openWindow() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: MainView(history: history, dictionary: dictionary)))
            w.title = "TinyVoice"
            w.setContentSize(NSSize(width: 560, height: 480))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        dictionary.reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// A menu bar app shows no main menu, but Cmd+C, Cmd+V and Cmd+W in its window need one.
    private func shortcuts() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
            ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"), ("Close", "performClose:", "w"),
        ] { edit.addItem(withTitle: title, action: Selector((action)), keyEquivalent: key) }
        let main = NSMenu()
        main.addItem(withTitle: "", action: nil, keyEquivalent: "") // the first item is the app menu
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
    }

    @objc private func toggleLogin() {
        let app = SMAppService.mainApp
        do { try app.status == .enabled ? app.unregister() : app.register() } catch {
            problem = "Login item error: \(error.localizedDescription)"
        }
    }
}
