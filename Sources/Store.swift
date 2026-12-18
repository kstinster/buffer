import Foundation

struct Item: Codable, Equatable {
    var id = UUID()
    var text: String
    var date = Date()
    var pinned = false
}

/// Clipboard history. `items` is most-recent-first; pinned items are never trimmed.
@MainActor
final class Store {
    private(set) var items: [Item] = []
    let maxItems: Int
    private var listeners: [() -> Void] = []
    private var saveScheduled = false
    private let url = Config.dir.appendingPathComponent("history.json")

    init(maxItems: Int) {
        self.maxItems = max(1, maxItems)
        if let d = try? Data(contentsOf: url),
           let i = try? JSONDecoder().decode([Item].self, from: d) {
            items = i
        }
    }

    /// Pinned first, then by recency.
    var ordered: [Item] { items.filter(\.pinned) + items.filter { !$0.pinned } }

    func observe(_ f: @escaping () -> Void) { listeners.append(f) }

    func item(_ id: UUID) -> Item? { items.first { $0.id == id } }

    func add(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count < 2_000_000 else { return }
        if let i = items.firstIndex(where: { $0.text == text }) {
            var it = items.remove(at: i)
            it.date = Date()
            items.insert(it, at: 0)
        } else {
            items.insert(Item(text: text), at: 0)
        }
        trim()
        changed()
    }

    func update(_ id: UUID, text: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].text = text
        changed()
    }

    func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        trim()
        changed()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        changed()
    }

    func clearUnpinned() {
        items.removeAll { !$0.pinned }
        changed()
    }

    private func trim() {
        var unpinned = 0
        items = items.filter {
            if $0.pinned { return true }
            unpinned += 1
            return unpinned <= maxItems
        }
    }

    private func changed() {
        listeners.forEach { $0() }
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                self?.saveScheduled = false
                self?.save()
            }
        }
    }

    func save() {
        guard let d = try? JSONEncoder().encode(items) else { return }
        try? d.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
