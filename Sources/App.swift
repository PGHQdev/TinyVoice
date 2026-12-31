import AppKit
import AVFoundation
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pill = Pill()
    private let recorder = Recorder()
    private let speech = DispatchQueue(label: "tinyvoice.speech", qos: .userInteractive)
    private var recognizer: Recognizer? // used on `speech` only
    private lazy var hotkey = Hotkey(onAction: { [weak self] in self?.handle($0) }, onShortcut: { [weak self] in
        switch $0 {
        case .pasteLast: self?.pasteLast()
        case .correctLast: self?.correctLast()
        }
    })

    private var ready = false
    private var modelFailed = false
    private var hasKeyboard = false
    private var problem: String?
    private let history = History()
    private let dictionary = DictionaryModel()
    private let languages = LanguageStore()
    private lazy var settings = SettingsModel(languages: languages)
    private let tab = MainTab()
    private var window: NSWindow?
    private var setup: (window: NSWindow, model: SetupModel)?
    private var saveHistory: Bool {
        UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true
    }
    private var commands: Bool {
        UserDefaults.standard.object(forKey: "spokenCommands") as? Bool ?? true
    }
    private var checkUpdates: Bool {
        UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true
    }
    private var autoUpdate: Bool {
        UserDefaults.standard.object(forKey: "autoUpdate") as? Bool ?? true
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
        settings.onKey = { [weak self] in self?.use($0) }
        settings.onMicrophone = { [weak self] in self?.recorder.prepare() }
        settings.onSetup = { [weak self] in self?.openSetup() }
        settings.onCheck = { [weak self] in self?.checkNow() }

        languages.onChange = { [weak self] _ in self?.loadModel() }
        loadModel()
        if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { recorder.prepare() }
        installHotkey()
        if SetupModel.needed {
            openSetup()
        } else {
            // Also for a user who allowed everything in a version without the setup.
            UserDefaults.standard.set(true, forKey: "setupDone")
        }
        if Updater.isRelease {
            // The next check can be a day away, so remember a version that an earlier run found.
            if let found = UserDefaults.standard.string(forKey: "update") {
                update = Updater.isNewer(found, than: Updater.version) ? found : nil
            }
            let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.updateTick() }
            timer.tolerance = 30
        }
    }

    private func loadModel() {
        ready = false
        // A download can end in the middle of a dictation, which must finish with its own model.
        guard !isBusy else { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.loadModel() } }
        let language = languages.current
        speech.async { [self] in
            recognizer = nil // the old model leaves the memory first
            let result = Result {
                guard let pack = LanguageStore.file(of: language) else { throw Recognizer.Failure(description: "The file is missing.") }
                return try Recognizer(resources: Bundle.main.resourceURL!, pack: pack, language: language.code)
            }
            recognizer = try? result.get()
            DispatchQueue.main.async { [self] in
                guard languages.current == language else { return }
                switch result {
                case .success:
                    ready = true
                    if modelFailed { modelFailed = false; problem = nil }
                case .failure(let error):
                    if language == .english {
                        modelFailed = true
                        problem = "Model error: \(error)"
                    } else {
                        languages.failed(language, "\(error)")
                        problem = languages.problem
                        // The bubble of a running dictation shows that the microphone is on.
                        if !hotkey.isActive { pill.show(.message("\(language.name) did not load. English is on")) }
                    }
                }
            }
        }
    }

    /// The app has no Dock icon, so a second start from the launcher must show something.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if setup != nil || SetupModel.needed { openSetup() } else { openWindow(.history) }
        return false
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
        current += 1
        let id = current
        guard !modelFailed, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            pill.show(.message(modelFailed ? "The speech model did not load" : "TinyVoice is not allowed to use the microphone"))
            return hotkey.reset()
        }
        problem = nil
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
                    pill.show(.message("The microphone is not available"))
                }
            })
    }

    private func finish() {
        let id = current
        transcribing += 1
        recorder.stop(tail: 0.15) { [self] in
            DispatchQueue.main.async { if self.current == id { self.pill.show(.working) } }
            speech.async { [self] in
                let raw = recognizer?.finish() ?? ""
                let text = TextCleaner.clean(raw, dictionary: .load(), language: recognizer?.language ?? "en", commands: commands)
                DispatchQueue.main.async { [self] in
                    transcribing -= 1
                    guard !text.isEmpty else {
                        if current == id { pill.show(.message(raw.isEmpty ? "I did not hear any words" : "Nothing left to type")) }
                        return
                    }
                    if current == id { pill.hide() }
                    // "New line" alone is no dictation to keep.
                    let isBlank = text.allSatisfy(\.isWhitespace)
                    if !isBlank { do {
                        try history.add(text, app: NSWorkspace.shared.frontmostApplication?.localizedName, save: saveHistory)
                    } catch { problem = "History error: \(error.localizedDescription)" } }
                    let lost = Focus.hasNoTextField()
                    Paster.paste(text.last == "\n" ? text : text + " ")
                    if lost, current == id { pill.show(.message("No text field here. Press ⌃⌘V where you want the text")) }
                    setup?.model.heard = text
                }
            }
        }
    }

    @objc private func pasteLast() {
        guard !hotkey.isActive else { return }
        guard let last = history.entries.first else { return pill.show(.message("There is no dictation to paste")) }
        Paster.paste(last.text + " ")
    }

    @objc private func correctLast() {
        guard !hotkey.isActive else { return }
        guard let last = history.entries.first else { return pill.show(.message("There is no dictation to correct")) }
        let app = NSWorkspace.shared.frontmostApplication
        tab.onCorrected = { [weak self] in
            // Back to the text, where the wrong words are.
            guard app != .current else { return }
            self?.window?.close()
            app?.activate(options: [])
            let isLast = self?.history.entries.first?.id == last.id // a newer dictation would paste instead
            self?.pill.show(.message(isLast ? "Corrected. Press ⌃⌘V to paste it" : "Corrected"))
        }
        openWindow(.history)
        tab.editing = last
    }

    @objc private func pasteLastFromMenu() {
        // The menu gives the keyboard back to the front app first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in pasteLast() }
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
            && !isBusy && languages.progress == nil && window?.isVisible != true && setup == nil && !hasUnsaved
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

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        // The user removed the permission: wait for it again.
        if hasKeyboard, !AXIsProcessTrusted() { installHotkey() }
        if !hasKeyboard || AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            add(menu, "Finish Setup…", #selector(openSetup))
        }
        add(menu, problem ?? (ready ? "Hold \(hotkey.key.title) and speak" : modelFailed ? "The speech model did not load" : "The model loads…"), nil)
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

        if !recent.isEmpty {
            let again = add(menu, "Paste Last Dictation", #selector(pasteLastFromMenu))
            again.keyEquivalent = "v"
            again.keyEquivalentModifierMask = [.control, .command]
            let correct = add(menu, "Correct Last Dictation…", #selector(correctLast))
            correct.keyEquivalent = "e"
            correct.keyEquivalentModifierMask = [.control, .command]
        }
        let choices = languages.recent
        if choices.count > 1 {
            let submenu = NSMenu()
            for language in choices {
                add(submenu, language.name, #selector(chooseLanguage), language).state = language == languages.current ? .on : .off
            }
            submenu.addItem(.separator())
            add(submenu, "More…", #selector(openPreferences))
            add(menu, "Language", nil).submenu = submenu
        }
        add(menu, "History…", #selector(openHistory))
        add(menu, "Dictionary…", #selector(openDictionary))
        let preferences = add(menu, "Settings…", #selector(openPreferences))
        preferences.keyEquivalent = ","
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

    @objc private func openSetup() {
        if setup == nil {
            let model = SetupModel(languages: languages)
            model.onKey = { [weak self] in self?.use($0) }
            model.onMicrophone = { [weak self] in self?.recorder.prepare() }
            model.onFront = { [weak self] in self?.showSetup() }
            model.onDone = { [weak self] in self?.setup?.window.close() }
            model.watch()
            let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: model)))
            w.title = "TinyVoice Setup"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.setContentSize(SetupView.size) // SwiftUI sets it too late for center()
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            setup = (w, model)
        }
        showSetup()
    }

    private func showSetup() {
        // With a Dock icon, the window is easy to find again behind System Settings.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        setup?.window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_: Notification) {
        setup?.model.stop()
        setup = nil
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func copyText(_ item: NSMenuItem) {
        copyToClipboard(item.representedObject as! String)
    }

    private func use(_ key: HoldKey) {
        if hotkey.isActive { handle(.cancel) }
        hotkey.key = key
        settings.key = key
        if let model = setup?.model, model.key != key { model.key = key }
    }

    @objc private func chooseLanguage(_ item: NSMenuItem) { languages.choose(item.representedObject as! Language) }

    @objc private func openHistory() { openWindow(.history) }
    @objc private func openDictionary() { openWindow(.dictionary) }
    @objc private func openPreferences() { openWindow(.settings) }

    private func openWindow(_ shown: MainTab.Tab) {
        tab.tab = shown
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: MainView(history: history, dictionary: dictionary, settings: settings, selection: tab)))
            w.title = "TinyVoice"
            w.setContentSize(NSSize(width: 560, height: 480))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        dictionary.reload()
        settings.refresh()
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
        let app = NSMenu()
        app.addItem(withTitle: "Quit TinyVoice", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app // the first item is the app menu
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
    }
}
