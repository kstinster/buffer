import AppKit

/// Borderless panel that can take keyboard focus without activating the app.
final class PickerPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if keyHandler?(e) == true { return true }
        return super.performKeyEquivalent(with: e)
    }
}

/// Always draws selection in accent color (table never becomes first responder).
private final class Row: NSTableRowView {
    override var isEmphasized: Bool { get { true } set {} }
}

/// Hotkey popup: search field + list. ⏎ paste, ⇧⏎ copy, ⌘E edit, ⌘P pin, ⌘⌫ delete, ⌘1–9 pick.
@MainActor
final class Picker: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    private let store: Store
    private let clipboard: Clipboard
    private let onEdit: (Item) -> Void
    private let panel: PickerPanel
    private let search = NSSearchField()
    private let table = NSTableView()
    private var rows: [Item] = []
    private var prevApp: NSRunningApplication?

    init(store: Store, clipboard: Clipboard, onEdit: @escaping (Item) -> Void) {
        self.store = store
        self.clipboard = clipboard
        self.onEdit = onEdit
        panel = PickerPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        super.init()
        build()
        store.observe { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.reload(keep: true)
        }
    }

    private func build() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self
        panel.keyHandler = { [weak self] e in
            MainActor.assumeIsolated { self?.handleCommandKey(e) ?? false }
        }

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.state = .active
        bg.blendingMode = .behindWindow
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        search.placeholderString = "Search clipboard"
        search.delegate = self
        search.focusRingType = .none
        search.font = .systemFont(ofSize: 14)

        let col = NSTableColumn(identifier: .init("t"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 24
        table.style = .plain
        table.backgroundColor = .clear
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        let hint = NSTextField(labelWithString: "⏎ paste   ⇧⏎ copy   ⌘E edit   ⌘P pin   ⌘⌫ delete   esc close")
        hint.font = .systemFont(ofSize: 10)
        hint.textColor = .secondaryLabelColor

        for v in [search, scroll, hint] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(v)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: bg.topAnchor, constant: 12),
            search.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -6),
            hint.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            hint.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            hint.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -8),
        ])
    }

    // MARK: show / hide

    func toggle() { panel.isVisible ? close() : show() }

    func show() {
        prevApp = NSWorkspace.shared.frontmostApplication
        search.stringValue = ""
        reload(keep: false)
        positionNearMouse()
        panel.makeKeyAndOrderFront(nil)
        if !panel.isKeyWindow { NSApp.activate() }
        panel.makeFirstResponder(search)
    }

    func close() { panel.orderOut(nil) }

    func windowDidResignKey(_ n: Notification) { close() }

    private func positionNearMouse() {
        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { panel.center(); return }
        let s = panel.frame.size
        var o = NSPoint(x: m.x - 24, y: m.y - s.height + 12)
        o.x = min(max(o.x, vf.minX + 8), vf.maxX - s.width - 8)
        o.y = min(max(o.y, vf.minY + 8), vf.maxY - s.height - 8)
        panel.setFrameOrigin(o)
    }

    // MARK: data

    private func reload(keep: Bool) {
        let oldRow = table.selectedRow
        let oldID = rows.indices.contains(oldRow) ? rows[oldRow].id : nil
        let words = search.stringValue.split(separator: " ").map(String.init)
        rows = store.ordered.filter { it in words.allSatisfy { it.text.localizedCaseInsensitiveContains($0) } }
        table.reloadData()
        guard !rows.isEmpty else { return }
        var r = 0
        if keep {
            r = oldID.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(max(oldRow, 0), rows.count - 1)
        }
        select(r)
    }

    private func select(_ r: Int) {
        table.selectRowIndexes([r], byExtendingSelection: false)
        table.scrollRowToVisible(r)
    }

    private var selected: Item? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil }

    private func commit(paste: Bool, index: Int? = nil) {
        let i = index ?? table.selectedRow
        guard rows.indices.contains(i) else { return }
        let text = rows[i].text
        let app = prevApp
        close()
        if paste { clipboard.paste(text, into: app) } else { clipboard.copy(text) }
    }

    @objc private func doubleClicked() { commit(paste: true, index: table.clickedRow) }

    // MARK: keys

    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveUp(_:)):
            if !rows.isEmpty { select(max(0, table.selectedRow - 1)) }
        case #selector(NSResponder.moveDown(_:)):
            if !rows.isEmpty { select(min(rows.count - 1, table.selectedRow + 1)) }
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            commit(paste: !NSEvent.modifierFlags.contains(.shift))
        case #selector(NSResponder.cancelOperation(_:)):
            if search.stringValue.isEmpty { close() } else { search.stringValue = ""; reload(keep: false) }
        default:
            return false
        }
        return true
    }

    func controlTextDidChange(_ n: Notification) { reload(keep: false) }

    private func handleCommandKey(_ e: NSEvent) -> Bool {
        guard e.type == .keyDown, e.modifierFlags.contains(.command) else { return false }
        let ch = e.charactersIgnoringModifiers ?? ""
        if let n = Int(ch), (1...9).contains(n) {
            commit(paste: true, index: n - 1)
            return true
        }
        switch ch {
        case "e":
            guard let it = selected else { return true }
            close()
            onEdit(it)
        case "p":
            if let it = selected { store.togglePin(it.id) }
        case "\u{7f}", "\u{8}":
            if let it = selected { store.delete(it.id) }
        case "w":
            close()
        default:
            return false
        }
        return true
    }

    // MARK: table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tv: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { Row() }

    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (tv.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeCell(id)
        let it = rows[row]
        cell.textField?.stringValue = (it.pinned ? "★ " : "") + preview(it.text, 200)
        (cell.viewWithTag(1) as? NSTextField)?.stringValue = row < 9 ? "⌘\(row + 1)" : ""
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let c = NSTableCellView()
        c.identifier = id
        let t = NSTextField(labelWithString: "")
        t.font = .systemFont(ofSize: 13)
        t.lineBreakMode = .byTruncatingTail
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let k = NSTextField(labelWithString: "")
        k.tag = 1
        k.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        k.textColor = .tertiaryLabelColor
        k.setContentHuggingPriority(.required, for: .horizontal)
        k.setContentCompressionResistancePriority(.required, for: .horizontal)
        for v in [t, k] {
            v.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(v)
        }
        c.textField = t
        NSLayoutConstraint.activate([
            t.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 8),
            t.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            t.trailingAnchor.constraint(lessThanOrEqualTo: k.leadingAnchor, constant: -8),
            k.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -8),
            k.centerYAnchor.constraint(equalTo: c.centerYAnchor),
        ])
        return c
    }
}
