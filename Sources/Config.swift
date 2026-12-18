import Foundation
import Carbon.HIToolbox

/// User settings, stored as JSON at ~/Library/Application Support/Buffer/config.json.
/// Edit by hand, then use "Restart" from the tray menu.
struct Config: Codable {
    var hotkey = "cmd+opt+v"
    var maxItems = 200
    var menuItems = 20
    var ignoredApps: [String] = []   // bundle IDs whose copies are not recorded

    init() {}

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = Config()
        hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? def.hotkey
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? def.maxItems
        menuItems = try c.decodeIfPresent(Int.self, forKey: .menuItems) ?? def.menuItems
        ignoredApps = try c.decodeIfPresent([String].self, forKey: .ignoredApps) ?? def.ignoredApps
    }

    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Buffer", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static var fileURL: URL { dir.appendingPathComponent("config.json") }

    static func load() -> Config {
        if let data = try? Data(contentsOf: fileURL),
           let c = try? JSONDecoder().decode(Config.self, from: data) {
            return c
        }
        let c = Config()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try? enc.encode(c).write(to: fileURL)
        }
        return c
    }
}

/// Parses "cmd+opt+v" style strings into a Carbon (keyCode, modifiers) pair.
func parseHotkey(_ s: String) -> (key: UInt32, mods: UInt32)? {
    var mods: UInt32 = 0
    var key: UInt32?
    for raw in s.lowercased().split(separator: "+") {
        let part = raw.trimmingCharacters(in: .whitespaces)
        switch part {
        case "cmd", "command": mods |= UInt32(cmdKey)
        case "opt", "option", "alt": mods |= UInt32(optionKey)
        case "shift": mods |= UInt32(shiftKey)
        case "ctrl", "control": mods |= UInt32(controlKey)
        default: key = keyCodes[part].map(UInt32.init)
        }
    }
    guard let k = key, mods != 0 else { return nil }
    return (k, mods)
}

/// Human-readable form, e.g. "⌥⌘V".
func hotkeyLabel(_ s: String) -> String {
    var out = ""
    let parts = s.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.contains(where: { $0 == "ctrl" || $0 == "control" }) { out += "⌃" }
    if parts.contains(where: { $0 == "opt" || $0 == "option" || $0 == "alt" }) { out += "⌥" }
    if parts.contains("shift") { out += "⇧" }
    if parts.contains(where: { $0 == "cmd" || $0 == "command" }) { out += "⌘" }
    if let k = parts.first(where: { keyCodes[$0] != nil }) { out += k == "space" ? "Space" : k.uppercased() }
    return out
}

private let keyCodes: [String: Int] = [
    "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E,
    "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J,
    "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O,
    "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
    "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y,
    "z": kVK_ANSI_Z,
    "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4,
    "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
    "space": kVK_Space, "`": kVK_ANSI_Grave,
]

/// One-line preview of a clip, whitespace collapsed, truncated to `n` chars.
func preview(_ s: String, _ n: Int) -> String {
    let head = s.prefix(n * 4)
    let flat = head.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if flat.count > n || s.count > head.count { return String(flat.prefix(n)) + "…" }
    return flat
}
