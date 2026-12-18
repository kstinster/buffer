import AppKit

/// Small plain-text editor window for one clip. ⌘S save, ⌘⏎ save & copy, esc cancel.
@MainActor
final class Editor: NSObject, NSWindowDelegate {
    private let store: Store
    private let clipboard: Clipboard
    private var window: NSWindow?
    private var textView: NSTextView!
    private var itemID: UUID?

    init(store: Store, clipboard: Clipboard) {
        self.store = store
        self.clipboard = clipboard
    }

    func open(_ item: Item) {
        if window == nil { build() }
        guard let window else { return }
        itemID = item.id
        textView.string = item.text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.undoManager?.removeAllActions()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "Edit Clip"
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 320, height: 200)
        w.delegate = self
        w.center()
        w.setFrameAutosaveName("BufferEditor")

        let scroll = NSTextView.scrollableTextView()
        let tv = scroll.documentView as! NSTextView
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        textView = tv

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let saveCopy = NSButton(title: "Save & Copy", target: self, action: #selector(saveAndCopy))
        saveCopy.keyEquivalent = "\r"
        saveCopy.keyEquivalentModifierMask = .command
        let save = NSButton(title: "Save", target: self, action: #selector(save))
        save.keyEquivalent = "s"
        save.keyEquivalentModifierMask = .command
        save.bezelColor = .controlAccentColor

        let buttons = NSStackView(views: [cancel, NSView(), saveCopy, save])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let content = NSView()
        for v in [scroll, buttons] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10),
            buttons.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
        w.contentView = content
        window = w
    }

    private func commit() {
        guard let id = itemID else { return }
        store.update(id, text: textView.string)
    }

    @objc private func save() { commit(); window?.close() }
    @objc private func saveAndCopy() { commit(); clipboard.copy(textView.string); window?.close() }
    @objc private func cancel() { window?.close() }

    func windowWillClose(_ n: Notification) { itemID = nil }
}
