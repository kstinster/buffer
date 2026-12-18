# Buffer

A minimal clipboard manager for macOS. It lives in the menu bar, is written in Swift with AppKit only, has no dependencies, and builds from a single script into an app of about 270 KB.

## Why this exists: an AI agent experiment

This repo is an experiment to see how well an AI coding agent can write a small but real desktop app without help.

- **Input:** a five-line spec. Clipboard manager for macOS, a tray with the clipboard history, hotkeys, items you can edit, as minimal and fast as possible, easy to compile.
- **Agent:** [Claude Code](https://claude.com/claude-code) running Claude Opus 5.5.
- **Process:** "plan the app", then "go on". The agent proposed the architecture and milestones, wrote all the code (about 830 lines across 7 files), built it, fixed one compile error, and checked that clipboard capture and saving work.
- **Human input:** none on the code itself. No manual edits, no debugging.

**Result:** of all the AI-assisted attempts I've tried, this one came out best. It compiled almost straight away, followed the spec closely, made sensible design choices (Carbon hotkeys that need no permissions, skipping password-manager copies, a picker that doesn't steal focus), and stayed small.

## Features

- Menu bar icon with your recent clipboard history. Click an item to copy it, or hold ⌥ and click to edit it.
- Global hotkey **⌥⌘V** opens a picker at the mouse pointer, where you can search, paste, pin, edit and delete.
- Pasting goes straight into the app you were using.
- Pinned items are never trimmed from the history.
- Copies marked as secret by password managers are skipped (the `org.nspasteboard.ConcealedType` marker).
- Launch at login.
- Settings live in a JSON file.

## Build

Requires macOS 14 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh            # -> build/Buffer.app
./build.sh install    # also copies it to /Applications and launches it
```

## Shortcuts

| Where | Keys |
|---|---|
| Menu bar | click = copy · ⌥ + click = edit |
| Anywhere | ⌥⌘V opens the picker |
| Picker | type to filter · ↑↓ move · ⏎ paste · ⇧⏎ copy only · ⌘1–9 paste that item |
| | ⌘E edit · ⌘P pin/unpin · ⌘⌫ delete · esc clears the search, then closes |
| Editor | ⌘S save · ⌘⏎ save & copy · esc cancel |

Pasting into the active app needs **Accessibility** permission (System Settings → Privacy & Security → Accessibility → Buffer). Without it, items are only copied to the clipboard. The app has a throwaway (ad-hoc) signature, so a rebuild can cancel the permission. If paste stops working, remove Buffer from that list and add it back, or run `tccutil reset Accessibility com.local.buffer`.

## Data & config

Files live in `~/Library/Application Support/Buffer/`:

- `history.json` holds the clipboard history. It is text only, and the file can only be read by your user (permissions 600).
- `config.json` holds the settings:

```json
{
  "hotkey": "cmd+opt+v",
  "maxItems": 200,
  "menuItems": 20,
  "ignoredApps": ["com.1password.1password"]
}
```

To change settings, use **Edit Config…** in the tray menu, then **Restart**.

## Layout

```
Sources/
  main.swift       app delegate, tray menu
  Clipboard.swift  clipboard polling, copy/paste (CGEvent ⌘V)
  Store.swift      history model + JSON persistence
  Picker.swift     hotkey popup (non-activating NSPanel)
  Editor.swift     edit window
  HotKey.swift     Carbon RegisterEventHotKey wrapper
  Config.swift     settings, hotkey parsing
build.sh           swiftc → .app bundle, ad-hoc codesign
```
