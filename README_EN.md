<p align="center">
  <img src="docs/screenshots/icon-cobalt.png" width="112" height="112" alt="ZiNote Icon" />
</p>

<h1 align="center">ZiNote</h1>

<p align="center">
  <strong>A native, calm, local-first personal workspace for macOS</strong><br />
  Markdown Notes · Todo Lists · Calendar Planning · Offline Whiteboard · Optional BYOK AI
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20(Apple%20Silicon)-2E5BFF?style=flat-square" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9%20%2F%20SwiftUI%20%2B%20AppKit-F05138?style=flat-square" alt="Swift" />
  <img src="https://img.shields.io/badge/version-v1.0.2-1E7E4C?style=flat-square" alt="v1.0.2" />
  <img src="https://img.shields.io/badge/license-Apache--2.0-blue?style=flat-square" alt="Apache-2.0" />
</p>

<p align="center">
  <a href="README.md">中文</a> · <strong>English</strong>
</p>

---

## Screenshots

### Notes Workspace
<img src="docs/screenshots/notes-workspace.png" alt="ZiNote Notes Workspace" width="100%" />

### Todo Lists & Calendar
<img src="docs/screenshots/todo-workspace.png" alt="ZiNote Todo Workspace" width="100%" />
<img src="docs/screenshots/calendar-workspace.png" alt="ZiNote Calendar View" width="100%" />

---

## Highlights

- **Pure Native macOS Experience**: Built with SwiftUI and AppKit — fast startup, low memory footprint, automatic Light/Dark mode, three built-in themes (**Cobalt / Frost / Coral**) with matching app icons, plus custom JSON skin support.
- **Local-First Markdown Storage & External Files**: Every note is stored as a standalone `.md` file with local image assets in a folder of your choice; open external `.md` / `.markdown` files directly from Finder or `⌘O` inline in the workspace (double-click for a standalone window) with diff-preserving save-back, plus a dedicated **Local Files** sidebar section for folders and groups.
- **Fluid Writing & Formatting**:
  - Slash commands (`/`), Markdown shortcuts, floating outline, up to 6-column layouts, adaptive-width Markdown tables with on-border `+` row/column guides and smart multi-cell copy/paste, and collapsible multi-language code blocks with line numbers, wrap toggle, and one-click copy;
  - Clean floating selection toolbar (font, size, alignment, bold, italic, underline, strikethrough, colors, highlight, format painter, and checklist-to-todo);
  - Smart rich web clipping with automatic local image caching.
- **Integrated Todo & Calendar**:
  - Built-in filters (`Today`, `This Week`, `Inbox`, `All`, `Completed`) and custom lists with priority rings, recurrence, note linking, collapsible overdue section, and completion undo;
  - Month / Week / Day calendar views with drag-to-schedule and collapsible layer toggles.
- **Built-in Offline Whiteboard**: Mind maps, shapes, sticky notes, arrows, frames, swimlanes, PlantUML diagram generation, and PNG / PDF export — saved right alongside your notes.
- **Optional BYOK AI Assistant**: Supports DeepSeek and OpenAI-compatible cloud or local models (such as Ollama). AI suggestions always preview first and are only inserted or replaced on your confirmation. API keys are encrypted locally.
- **Global Shortcuts**: Includes customizable system-wide quick-capture shortcuts for adding tasks (`⌘⌥⇧T`) and documents (`⌘⌥⇧N`).

---

## Download & Install

1. Download the latest release from the **[Releases](../../releases)** page:
   - Recommended: `ZiNote-1.0.2-macOS-arm64.dmg`
   - Portable archive: `ZiNote-1.0.2-macOS-arm64.zip`
2. Open the `.dmg` and drag **ZiNote** into **Applications**:

<p align="center">
  <img src="docs/screenshots/dmg-installer.png" alt="ZiNote DMG Installer" width="540" />
</p>

### macOS Gatekeeper Notice (First Launch)

This open-source release is ad-hoc signed with macOS App Sandbox enabled (not notarized with a paid Apple Developer ID yet). When downloaded from the web, macOS Gatekeeper displays *"Apple could not verify 'ZiNote' is free of malware"*. After verifying the download with `SHA256SUMS.txt`, you can allow it once in macOS System Settings:

1. Click **Done** on the alert (do not click *Move to Trash*);
2. Open **System Settings → Privacy & Security** and scroll down to **Security**;
3. Click **Open Anyway** next to the *"ZiNote was blocked"* notice and authenticate.

> For frictionless public distribution without this prompt, sign with an Apple Developer ID certificate and notarize with Apple.

Verify download integrity with `SHA256SUMS.txt`:
```bash
shasum -a 256 -c SHA256SUMS.txt
```

---

## Build from Source

### Requirements

- macOS 14.0 (Sonoma) or later
- Xcode Command Line Tools (Swift 5.9+)

### Build

```bash
git clone https://github.com/duo8099-ops/ZiNote.git
cd ZiNote
chmod +x scripts/build.sh
./scripts/build.sh
```

The built app bundle will be placed at `dist/ZiNote.app`. Launch it with `open dist/ZiNote.app`.

---

## Privacy

- **Zero accounts, zero telemetry, zero forced cloud sync**: All notes, attachments, tasks, and whiteboards live locally on your Mac.
- **Opt-in AI**: Network requests are only sent when you explicitly configure an AI endpoint and trigger an AI action. Everything else works 100% offline.

---

## Contributing

Bug reports, feature ideas, and pull requests are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting changes.

---

## License

Licensed under the [Apache License 2.0](LICENSE).
