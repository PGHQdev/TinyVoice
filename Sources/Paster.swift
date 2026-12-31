import AppKit

/// Inserts text at the cursor of the front app: put it on the clipboard, press Cmd+V, put the old clipboard back.
enum Paster {
    /// The user's clipboard, while a restore is pending.
    private static var original: (items: [NSPasteboardItem], ours: Int)?
    static var isRestoring: Bool { original != nil }

    static func paste(_ text: String) {
        let board = NSPasteboard.general
        let current = (board.pasteboardItems ?? []).map { old in
            let copy = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        // A second paste before the restore must not save the first dictation as the user's clipboard.
        let saved = original?.ours == board.changeCount ? original!.items : current
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers skip items with this type (nspasteboard.org).
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.clearContents()
        board.writeObjects([item])
        let mine = board.changeCount
        original = (saved, mine)

        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down) // 9 = V
            event?.flags = .maskCommand
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }
        // The front app reads the clipboard later, on its own time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard original?.ours == mine else { return }
            original = nil
            guard board.changeCount == mine else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
    }
}
