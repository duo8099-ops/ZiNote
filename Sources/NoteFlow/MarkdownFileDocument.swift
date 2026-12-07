import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ExternalMarkdownSession: ObservableObject, Identifiable {
    let url: URL
    let path: String
    let directoryAccess: URL?
    let store: Store
    @Published var saveError: String?

    nonisolated var id: String { path }

    private var text: String
    private var encoding: String.Encoding
    private var byteOrderMark: Data
    private var originalRows: [PageRow]
    private var scopedURLs: [URL]
    private var lastModified: Date?
    private var pendingSave: Task<Void, Never>?
    private var hasPendingChanges = false

    init(url: URL, directoryAccess: URL? = nil) throws {
        let standardized = url.standardizedFileURL
        self.url = standardized
        self.path = LocalFiles.path(of: standardized)
        self.directoryAccess = directoryAccess

        let scopes = [directoryAccess, standardized].compactMap { $0 }.filter { $0.startAccessingSecurityScopedResource() }
        do {
            let decoded = try Self.readDecoded(from: standardized)
            self.text = decoded.text
            self.encoding = decoded.encoding
            self.byteOrderMark = decoded.bom
            self.lastModified = decoded.modified
            self.scopedURLs = scopes

            let parts = Self.splitDocumentParts(decoded.text)
            let folder = standardized.deletingLastPathComponent()
            let note = Note(title: standardized.deletingPathExtension().lastPathComponent,
                            rows: MarkdownNote.decode(parts.body, in: folder))
            self.originalRows = note.rows ?? []

            final class WeakSessionRef { weak var value: ExternalMarkdownSession? }
            let sessionRef = WeakSessionRef()
            self.store = Store(external: note, directory: folder) {
                sessionRef.value?.markEdited()
            }
            sessionRef.value = self
        } catch {
            for scope in scopes { scope.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    func markEdited() {
        hasPendingChanges = true
        scheduleSave()
    }

    func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.saveToDisk()
        }
    }

    func flush() {
        NativeEditor.flushPendingDocuments()
        WhiteboardEditor.flushDrafts()
        pendingSave?.cancel()
        pendingSave = nil
        saveToDisk()
    }

    func reloadIfChangedOnDisk() {
        guard !hasPendingChanges else { return }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let diskModified = attrs[.modificationDate] as? Date else { return }
        if let lastModified, diskModified <= lastModified { return }
        guard let decoded = try? Self.readDecoded(from: url) else { return }
        text = decoded.text
        encoding = decoded.encoding
        byteOrderMark = decoded.bom
        lastModified = decoded.modified
        let parts = Self.splitDocumentParts(decoded.text)
        let note = Note(title: url.deletingPathExtension().lastPathComponent,
                        rows: MarkdownNote.decode(parts.body, in: url.deletingLastPathComponent()))
        originalRows = note.rows ?? []
        store.reloadExternal(note)
        saveError = nil
    }

    func saveToDisk() {
        guard hasPendingChanges else { return }
        do {
            let updated = try markdownForSave()
            guard let encoded = updated.data(using: encoding) else {
                throw CocoaError(.fileWriteInapplicableStringEncoding)
            }
            let payload = byteOrderMark + encoded
            // Single-file sandbox grants do not authorize creating temporary sibling files, so write directly in place.
            try payload.write(to: url, options: [])
            text = updated
            if let rows = store.note(store.selected)?.rows {
                originalRows = rows
            }
            lastModified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            hasPendingChanges = false
            saveError = nil
        } catch {
            saveError = "无法保存「\(url.lastPathComponent)」：\(error.localizedDescription)"
        }
    }

    func close() {
        flush()
        for scope in scopedURLs { scope.stopAccessingSecurityScopedResource() }
        scopedURLs.removeAll()
    }

    func openRelativeLink(_ relativeURL: URL, inWindow: Bool) -> Bool {
        guard relativeURL.scheme == nil, !relativeURL.path.isEmpty,
              let target = URL(string: relativeURL.relativeString, relativeTo: url)?.absoluteURL,
              LocalFiles.isMarkdown(target) else { return false }
        let linkedFile = target.standardizedFileURL
        let item = LocalFiles.Item(url: linkedFile, directoryAccess: directoryAccess, savedPath: nil)
        do {
            try LocalFiles.shared.open([item], inWindow: inWindow)
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            askToOpenLinkedFile(linkedFile, inWindow: inWindow)
        } catch {
            NSApp.presentError(error)
        }
        return true
    }

    private func askToOpenLinkedFile(_ target: URL, inWindow: Bool) {
        let panel = NSOpenPanel()
        panel.directoryURL = target.deletingLastPathComponent()
        panel.allowedContentTypes = [UTType(importedAs: "net.daringfireball.markdown")]
        panel.message = "请选择「\(target.lastPathComponent)」，以允许 ZiNote 打开这篇关联文档。"
        panel.prompt = "打开关联文档"
        let handleSelection: (NSApplication.ModalResponse) -> Void = { result in
            guard result == .OK, let selected = panel.url else { return }
            do { try LocalFiles.shared.open([selected], inWindow: inWindow) }
            catch { NSApp.presentError(error) }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: handleSelection)
        } else {
            handleSelection(panel.runModal())
        }
    }

    private func markdownForSave() throws -> String {
        guard let note = store.note(store.selected), let rows = note.rows, rows != originalRows else { return text }
        let folder = url.deletingLastPathComponent()
        let parts = Self.splitDocumentParts(text)
        let baseline = try MarkdownNote.encode(originalRows, noteID: note.id, in: folder, inlineAssets: true)
        let edited = try MarkdownNote.encode(rows, noteID: note.id, in: folder, inlineAssets: true)
        return parts.header + ExternalMarkdownChanges.apply(edited: edited, baseline: baseline, original: parts.body,
                                                             separator: parts.newline)
    }

    private static func readDecoded(from url: URL) throws -> (text: String, encoding: String.Encoding, bom: Data, modified: Date?) {
        let data = try Data(contentsOf: url)
        let format: (String.Encoding, [UInt8])
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            format = (.utf8, [0xEF, 0xBB, 0xBF])
        } else if data.starts(with: [0xFF, 0xFE]) {
            format = (.utf16LittleEndian, [0xFF, 0xFE])
        } else if data.starts(with: [0xFE, 0xFF]) {
            format = (.utf16BigEndian, [0xFE, 0xFF])
        } else {
            format = (.utf8, [])
        }
        guard let decoded = String(data: data.dropFirst(format.1.count), encoding: format.0) else {
            throw StorageLocationError("无法读取 Markdown 文档，请确认文件使用 UTF-8 或带 BOM 的 UTF-16 编码。")
        }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        return (decoded, format.0, Data(format.1), modified)
    }

    static func splitDocumentParts(_ text: String) -> (header: String, body: String, newline: String) {
        let newline = text.contains("\r\n") ? "\r\n" : text.contains("\n") ? "\n" : text.contains("\r") ? "\r" : "\n"
        let lines = text.components(separatedBy: newline)
        guard lines.first == "---", let end = lines.indices.dropFirst().first(where: { lines[$0] == "---" || lines[$0] == "..." }),
              lines[1..<end].contains(where: { $0.range(of: #"^\s*[\w.-]+\s*:"#, options: .regularExpression) != nil }) else {
            return ("", text, newline)
        }
        return (lines[...end].joined(separator: newline) + newline, lines.dropFirst(end + 1).joined(separator: newline), newline)
    }
}

@MainActor final class MarkdownFileDocument: NSDocument {
    private static let contentType = "net.daringfireball.markdown"
    private var text = ""
    private var encoding = String.Encoding.utf8
    private var byteOrderMark = Data()
    private var editorStore: Store?
    private var originalRows: [PageRow]?
    private var scopedURLs: [URL] = []

    override class var readableTypes: [String] { [contentType] }
    override class var writableTypes: [String] { [contentType] }
    override class var autosavesInPlace: Bool { true }

    static func open(_ url: URL, using directoryAccess: URL? = nil, inWindow: Bool = false) throws {
        try LocalFiles.shared.open([LocalFiles.Item(url: url, directoryAccess: directoryAccess, savedPath: nil)], inWindow: inWindow)
    }

    override func close() {
        super.close()
        for scope in scopedURLs { scope.stopAccessingSecurityScopedResource() }
        scopedURLs.removeAll()
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let format: (String.Encoding, [UInt8])
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            format = (.utf8, [0xEF, 0xBB, 0xBF])
        } else if data.starts(with: [0xFF, 0xFE]) {
            format = (.utf16LittleEndian, [0xFF, 0xFE])
        } else if data.starts(with: [0xFE, 0xFF]) {
            format = (.utf16BigEndian, [0xFE, 0xFF])
        } else {
            format = (.utf8, [])
        }
        guard let decoded = String(data: data.dropFirst(format.1.count), encoding: format.0) else {
            throw StorageLocationError("无法读取 Markdown 文档，请确认文件使用 UTF-8 或带 BOM 的 UTF-16 编码。")
        }
        MainActor.assumeIsolated {
            text = decoded
            encoding = format.0
            byteOrderMark = Data(format.1)
            if let editorStore, let note = makeEditorNote() {
                originalRows = note.rows
                editorStore.reloadExternal(note)
            }
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        guard let encoded = try markdownForSave().data(using: encoding) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return byteOrderMark + encoded
    }

    override func save(_ sender: Any?) {
        NativeEditor.flushPendingDocuments()
        WhiteboardEditor.flushDrafts()
        super.save(sender)
    }

    private func markdownForSave() throws -> String {
        guard let note = editorStore?.note(editorStore?.selected), let rows = note.rows,
              let originalRows, rows != originalRows, let folder = fileURL?.deletingLastPathComponent() else { return text }
        let parts = ExternalMarkdownSession.splitDocumentParts(text)
        let baseline = try MarkdownNote.encode(originalRows, noteID: note.id, in: folder, inlineAssets: true)
        let edited = try MarkdownNote.encode(rows, noteID: note.id, in: folder, inlineAssets: true)
        return parts.header + ExternalMarkdownChanges.apply(edited: edited, baseline: baseline, original: parts.body,
                                                             separator: parts.newline)
    }

    private func makeEditorNote() -> Note? {
        guard let fileURL else { return nil }
        let parts = ExternalMarkdownSession.splitDocumentParts(text)
        return Note(title: fileURL.deletingPathExtension().lastPathComponent,
                    rows: MarkdownNote.decode(parts.body, in: fileURL.deletingLastPathComponent()))
    }

    override func makeWindowControllers() {
        guard let fileURL, let note = makeEditorNote() else { return }
        originalRows = note.rows
        let store = Store(external: note, directory: fileURL.deletingLastPathComponent()) { [weak self] in
            self?.updateChangeCount(.changeDone)
        }
        editorStore = store
        let rootView = ExternalMarkdownDocumentRootView(store: store, url: fileURL, save: { [weak self] in self?.save(nil) })
        let hosting = NSHostingView(rootView: rootView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.contentView = hosting
        window.center()
        addWindowController(NSWindowController(window: window))
    }
}

private struct ExternalMarkdownDocumentRootView: View {
    @ObservedObject var store: Store
    let url: URL
    let save: () -> Void
    @ObservedObject private var skins = SkinStore.shared
    @AppStorage("appearance") private var appearance = Appearance.system
    @StateObject private var commandPalette = CommandPaletteOverlay()
    @State private var pinned = false
    @State private var editingWhiteboard: PageRow?

    var body: some View {
        Group {
            if let note = store.note(store.selected) {
                PageView(note: note, store: store, locationName: nil, searchJump: .constant(nil),
                         editingWhiteboard: $editingWhiteboard, openLocation: {}, chooseParent: {}, selectTag: nil,
                         editTags: {}, windowPinned: $pinned,
                         externalActions: ExternalPageActions(
                            url: url,
                            openInWindow: nil,
                            save: save,
                            revealInFinder: { NSWorkspace.shared.activateFileViewerSelecting([url]) },
                            openRelativeLink: { relative in
                                guard relative.scheme == nil, !relative.path.isEmpty,
                                      let target = URL(string: relative.relativeString, relativeTo: url)?.absoluteURL,
                                      LocalFiles.isMarkdown(target) else { return false }
                                try? LocalFiles.shared.open([target.standardizedFileURL], inWindow: true)
                                return true
                            }
                         ))
                    .id(note.id)
            }
        }
        .background(WindowPinning(pinned: pinned).frame(width: 0, height: 0))
        .background(PrismWindowChrome().frame(width: 0, height: 0))
        .background(skins.current.colors.windowBg.color)
        .frame(minWidth: 420, minHeight: 300)
        .environmentObject(commandPalette)
        .preferredColorScheme(appearance.scheme ?? skins.current.preferredWorkspaceScheme)
        .tint(skins.current.colors.accent.color)
    }
}

enum ExternalMarkdownChanges {
    private struct Change {
        let old: Range<Int>
        let new: Range<Int>
    }

    // Project edits from the rich editor's Markdown representation onto the original lines.
    // This keeps untouched syntax such as alternate heading styles and HTML comments intact.
    static func apply(edited: String, baseline: String, original: String, separator: String) -> String {
        guard edited != baseline else { return original }
        let source = baseline.components(separatedBy: "\n")
        let target = edited.components(separatedBy: "\n")
        var raw = original.components(separatedBy: separator)
        var lower = Array(0...source.count)
        var upper = lower
        var delta = 0
        var cursor = 0
        for change in changes(from: source, to: raw) {
            while cursor < change.old.lowerBound {
                lower[cursor] = cursor + delta
                upper[cursor] = lower[cursor]
                cursor += 1
            }
            if change.old.isEmpty {
                lower[cursor] = change.new.lowerBound
                upper[cursor] = change.new.upperBound
                cursor += 1
            } else {
                while cursor < change.old.upperBound {
                    let offset = cursor - change.old.lowerBound
                    lower[cursor] = change.new.lowerBound + offset * change.new.count / change.old.count
                    upper[cursor] = lower[cursor]
                    cursor += 1
                }
            }
            delta = change.new.upperBound - change.old.upperBound
        }
        while cursor <= source.count {
            lower[cursor] = cursor + delta
            upper[cursor] = lower[cursor]
            cursor += 1
        }
        for change in changes(from: source, to: target).reversed() {
            let start = upper[change.old.lowerBound]
            let end = max(start, lower[change.old.upperBound])
            raw.replaceSubrange(start..<end, with: target[change.new])
        }
        return raw.joined(separator: separator)
    }

    private static func changes(from source: [String], to target: [String]) -> [Change] {
        let difference = target.difference(from: source)
        var removed: Set<Int> = []
        var inserted: Set<Int> = []
        for edit in difference {
            switch edit {
            case .remove(let index, _, _): removed.insert(index)
            case .insert(let index, _, _): inserted.insert(index)
            }
        }
        var result: [Change] = []
        var left = 0
        var right = 0
        while left < source.count || right < target.count {
            let start = (left, right)
            while removed.contains(left) { left += 1 }
            while inserted.contains(right) { right += 1 }
            if start == (left, right) {
                left += 1
                right += 1
            } else {
                result.append(Change(old: start.0..<left, new: start.1..<right))
            }
        }
        return result
    }
}

struct ExternalPageActions {
    let url: URL
    let openInWindow: (() -> Void)?
    let save: () -> Void
    let revealInFinder: () -> Void
    let openRelativeLink: (URL) -> Bool
}
