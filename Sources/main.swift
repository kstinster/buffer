import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let config = Config.load()
    lazy var store = Store(maxItems: config.maxItems)
    lazy var clipboard = Clipboard(store: store, ignoredApps: config.ignoredApps)
    lazy var editor = Editor(store: store, clipboard: clipboard)
    lazy var picker = Picker(store: store, clipboard: clipboard) { [unowned self] in self.editor.open($0) }
    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = makeMainMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Buffer")
        img?.isTemplate = true
        statusItem.button?.image = img
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        clipboard.start()

        if let hk = parseHotkey(config.hotkey) {
            hotKey = HotKey(keyCode: hk.key, modifiers: hk.mods) { [weak self] in self?.picker.toggle() }
        }
        if hotKey == nil { NSLog("Buffer: could not register hotkey '%@'", config.hotkey) }
    }

    func applicationWillTerminate(_ n: Notification) { store.save() }

    // MARK: tray menu (rebuilt lazily each time it opens)

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let items = store.ordered.prefix(config.menuItems)
        if items.isEmpty {
            let e = NSMenuItem(title: "No items yet", action: nil, keyEquivalent: "")
            e.isEnabled = false
            menu.addItem(e)
        }
        for it in items {
            let title = (it.pinned ? "★ " : "") + preview(it.text, 60)
            let tip = String(it.text.prefix(600))

            let copy = NSMenuItem(title: title, action: #selector(copyItem(_:)), keyEquivalent: "")
            copy.target = self
            copy.representedObject = it.id
            copy.toolTip = tip
            menu.addItem(copy)

            // Hold ⌥ to turn the row into "Edit".
            let edit = NSMenuItem(title: "✎ " + title, action: #selector(editItem(_:)), keyEquivalent: "")
            edit.target = self
            edit.representedObject = it.id
            edit.keyEquivalentModifierMask = .option
            edit.isAlternate = true
            menu.addItem(edit)
        }

        menu.addItem(.separator())
        let label = hotkeyLabel(config.hotkey)
        add(menu, "Open Picker" + (label.isEmpty ? "" : "   \(label)"), #selector(openPicker))
        add(menu, "Clear History (keeps pinned)", #selector(clearHistory))
        let hint = NSMenuItem(title: "Click = copy · ⌥-click = edit", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        menu.addItem(.separator())
        let login = add(menu, "Launch at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        if !Clipboard.hasAccessibility(prompt: false) {
            add(menu, "Enable Paste (Accessibility)…", #selector(requestAccessibility))
        }
        add(menu, "Edit Config…", #selector(openConfig))
        add(menu, "Restart", #selector(restart))
        add(menu, "Quit Buffer", #selector(quit), key: "q")
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.target = self
        menu.addItem(mi)
        return mi
    }

    @objc private func copyItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let it = store.item(id) else { return }
        clipboard.copy(it.text)
    }

    @objc private func editItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let it = store.item(id) else { return }
        editor.open(it)
    }

    @objc private func openPicker() { picker.show() }
    @objc private func clearHistory() { store.clearUnpinned() }

    @objc private func toggleLogin() {
        let s = SMAppService.mainApp
        do {
            if s.status == .enabled { try s.unregister() } else { try s.register() }
        } catch {
            let a = NSAlert(error: error)
            NSApp.activate()
            a.runModal()
        }
    }

    @objc private func requestAccessibility() {
        _ = Clipboard.hasAccessibility(prompt: true)
    }

    @objc private func openConfig() {
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([Config.fileURL], withApplicationAt: textEdit,
                                configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func restart() {
        store.save()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// Accessory apps have no visible menu bar, but an Edit menu is still needed
    /// so ⌘C/⌘V/⌘X/⌘A/⌘Z work inside the search field and editor.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        return main
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
