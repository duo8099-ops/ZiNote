import SwiftUI
import AppKit

struct PageText: Codable, Identifiable, Equatable {
    var id = UUID()
    var content = ""
    var richText: Data?
    var explicitTypefaceRanges: [NSRange]?
    var colorRuns: [EditorColorRun]?
    var markdownRuns: [MarkdownSemanticRun]?

    init(content: String = "", richText: Data? = nil) {
        self.content = content
        self.richText = richText
    }

    @MainActor init(_ text: NSAttributedString) {
        let snapshot = NSMutableAttributedString(attributedString: ArticlePaste.snapshot(text))
        // RTFD serialization may lay out the table. A snapshot must have its
        // own table and cell objects so it cannot change the live layout.
        MarkdownTable.isolateLayout(in: snapshot)
        content = snapshot.string
        let full = NSRange(location: 0, length: snapshot.length)
        var ranges: [NSRange] = []
        snapshot.enumerateAttribute(.explicitEditorTypeface, in: full) { value, range, _ in
            if value != nil { ranges.append(range) }
        }
        explicitTypefaceRanges = ranges.isEmpty ? nil : ranges
        var colors: [EditorColorRun] = []
        var markdown: [MarkdownSemanticRun] = []
        let inkKey = TextColorTarget.foreground.paletteAttribute
        let backgroundKey = TextColorTarget.background.paletteAttribute
        snapshot.enumerateAttributes(in: full) { attributes, range, _ in
            if let run = MarkdownSemanticRun(attributes: attributes, range: range) { markdown.append(run) }
            let foreground = (attributes[inkKey] as? String).flatMap(EditorColor.init(rawValue:))
            let background = (attributes[backgroundKey] as? String).flatMap(EditorColor.init(rawValue:))
            if foreground != nil || background != nil {
                colors.append(EditorColorRun(range: range, foreground: foreground, background: background))
            }
        }
        colorRuns = colors.isEmpty ? nil : colors
        markdownRuns = markdown.isEmpty ? nil : markdown
        richText = snapshot.rtfd(from: full, documentAttributes: [:])
    }
}

struct PageRow: Codable, Identifiable, Equatable {
    var id = UUID()
    var cells: [PageText] = [PageText()]
    var whiteboard: Whiteboard?
    var whiteboardPreview: WhiteboardPreviewSettings?
    var codeBlock: CodeBlock?
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    // Retained for reading notes created before rows were introduced.
    var content = ""
    var richText: Data?
    var rows: [PageRow]?
    var parentID: UUID?
    var groupID: UUID?
    var favorite: Bool?
    var trashed: Bool?
    var order: Int?
    var tags: [String]?
    var archived: Bool?
    var name: String { title.isEmpty ? "无标题" : title }
}

enum NoteTags {
    static func normalize<S: Sequence>(_ values: S) -> [String] where S.Element == String {
        var seen = Set<String>()
        return values.compactMap { raw in
            let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, seen.insert(key(tag)).inserted else { return nil }
            return tag
        }
    }

    static func all(in notes: [Note]) -> [String] {
        normalize(notes.flatMap { $0.tags ?? [] })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func matching(_ tag: String, in notes: [Note]) -> [Note] {
        let target = key(tag)
        return notes.filter { $0.tags?.contains(where: { key($0) == target }) == true }
    }

    static func key(_ tag: String) -> String {
        tag.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
    }
}

struct NoteGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
}

struct WorkspaceData: Codable {
    var notes: [Note]
    var groups: [NoteGroup] = []
}

@MainActor final class Store: ObservableObject {
    let planner = PlannerStore()
    @Published private(set) var data: WorkspaceData
    @Published var selected: UUID? {
        didSet { if !isExternal { UserDefaults.standard.set(selected?.uuidString, forKey: Self.lastPageKey) } }
    }
    @Published private(set) var error: String?
    @Published private(set) var conflict: MarkdownConflict?
    @Published private(set) var recoveryNotice: String?
    @Published private(set) var pageUndo: PageUndo?
    private(set) var recentPages: [UUID] = []
    private var readingOffsets: [UUID: CGFloat] = [:]

    struct PageUndo: Identifiable {
        let id = UUID()
        let page: UUID
        let message: String
        let change: Change

        enum Change {
            case trash
            case move(parent: UUID?, group: UUID?, order: Int?)
        }
    }
    @Published private(set) var storageFolder: URL
    @Published private(set) var calendarDocumentRevision = 0
    @Published var expanded: Set<UUID> = []
    private var pendingSave: Task<Void, Never>?
    private var pageLinkTitlesChanged = true
    private var readFailed = false

    private static let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NoteFlow")
    private static let markdownFolder = base.appendingPathComponent("Markdown", isDirectory: true)
    private static let legacyFile = base.appendingPathComponent("notes.json")
    private static let bookmarkKey = "noteFlow.storageBookmark"
    private static let lastPageKey = "noteFlow.lastPage"
    private static let pathKey = "noteFlow.storagePath"
    private var scopedFolder: URL?
    private var library: MarkdownLibrary
    private var externalEdit: (() -> Void)?
    var isExternal: Bool { externalEdit != nil }

    init(external note: Note, directory: URL, onEdit: @escaping () -> Void) {
        storageFolder = directory
        library = MarkdownLibrary(directory: directory)
        data = WorkspaceData(notes: [note])
        selected = note.id
        externalEdit = onEdit
    }

    func reloadExternal(_ note: Note) {
        guard isExternal else { return }
        data = WorkspaceData(notes: [note])
        selected = note.id
    }

    init() {
        let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey)
        let savedPath = UserDefaults.standard.string(forKey: Self.pathKey)
        let initialFolder = savedPath.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Self.markdownFolder
        storageFolder = initialFolder
        library = MarkdownLibrary(directory: initialFolder)
        do {
            if let bookmark {
                var stale = false
                let resolved = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                       relativeTo: nil, bookmarkDataIsStale: &stale)
                guard resolved.startAccessingSecurityScopedResource() else {
                    throw StorageLocationError("请在「设置 → 数据」重新选择笔记文件夹。")
                }
                scopedFolder = resolved
                storageFolder = resolved
                library = MarkdownLibrary(directory: resolved)
                guard library.exists else { throw StorageLocationError("未找到原来的笔记文件夹，请在「设置 → 数据」重新选择。") }
                data = try library.load()
                if stale, let refreshed = try? resolved.bookmarkData(options: [.withSecurityScope]) {
                    UserDefaults.standard.set(refreshed, forKey: Self.bookmarkKey)
                    UserDefaults.standard.set(resolved.path, forKey: Self.pathKey)
                }
            } else if library.exists {
                data = try library.load()
            } else {
                let raw = try Data(contentsOf: Self.legacyFile)
                let decoder = JSONDecoder()
                if let current = try? decoder.decode(WorkspaceData.self, from: raw) {
                    data = current
                } else {
                    data = WorkspaceData(notes: try decoder.decode([Note].self, from: raw))
                }
            }
        } catch let issue as CocoaError where issue.code == .fileReadNoSuchFile && bookmark == nil {
            data = WorkspaceData(notes: [Note(title: "开始使用 ZiNote", content: """
                在这里写下想法，像平常一样使用 Markdown 快捷输入。

                输入 /，试试用 bt、biaoti 或 heading 找到标题。
                输入 /columns 并选择栏数，或输入 /page 创建子页面。
                输入 @ 或 $ 向 AI 提问。选中文字后，也可以先预览优化结果。
                从网页复制一段图文，再回到这里按 ⌘V。
                """)])
        } catch {
            data = WorkspaceData(notes: [])
            readFailed = true
            self.error = bookmark == nil ? "无法读取本地笔记。为保护原文件，已暂停保存。"
                : "无法打开所选笔记文件夹。请在「设置 → 数据」重新选择原文件夹。"
        }
        for index in data.notes.indices where data.notes[index].rows == nil {
            let note = data.notes[index]
            data.notes[index].rows = [PageRow(cells: [PageText(content: note.content, richText: note.richText)])]
            data.notes[index].content = ""
            data.notes[index].richText = nil
        }
        let lastPage = UserDefaults.standard.string(forKey: Self.lastPageKey).flatMap(UUID.init(uuidString:))
        if let page = visibleNotes.first(where: { $0.id == lastPage }) ?? visibleNotes.first { select(page.id) }
        if !readFailed && (!library.exists || library.hasLegacyNotes) { flush() }
    }

    deinit { scopedFolder?.stopAccessingSecurityScopedResource() }

    func changeStorageFolder(to destination: URL) throws {
        if !readFailed, destination.resolvingSymlinksInPath().standardizedFileURL.path ==
            storageFolder.resolvingSymlinksInPath().standardizedFileURL.path { return }

        let accessed = destination.startAccessingSecurityScopedResource()
        var retainedScope = false
        defer {
            if accessed && !retainedScope { destination.stopAccessingSecurityScopedResource() }
        }
        let bookmark = try destination.bookmarkData(options: [.withSecurityScope])
        let next: MarkdownLibrary
        if readFailed {
            // Recover access to the original files without creating an empty replacement library.
            next = MarkdownLibrary(directory: destination)
            guard next.exists else {
                throw StorageLocationError("请选择包含原笔记的文件夹。")
            }
            data = try next.load()
            selected = visibleNotes.first?.id
        } else {
            NativeEditor.flushPendingDocuments()
            try library.save(data)
            next = try library.copyWorkspace(to: destination)
        }

        scopedFolder?.stopAccessingSecurityScopedResource()
        scopedFolder = accessed ? destination : nil
        retainedScope = accessed
        UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
        UserDefaults.standard.set(destination.path, forKey: Self.pathKey)
        library = next
        storageFolder = destination
        readFailed = false
        pageLinkTitlesChanged = true
        refreshPageLinkTitles()
        error = nil
        conflict = nil
        pageUndo = nil
        recentPages = selected.map { [$0] } ?? []
        readingOffsets = [:]
    }

    func addPageInCurrentGroup() {
        add(group: currentGroup)
    }

    private var currentGroup: UUID? {
        var current = note(selected)
        var visited = Set<UUID>()
        while let page = current, let parent = page.parentID, visited.insert(parent).inserted {
            current = note(parent)
        }
        return current?.groupID
    }

    func importMarkdown(from file: URL) throws {
        guard !readFailed else { throw StorageLocationError("笔记目录当前不可写。") }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        var imported = try library.readImportedNote(at: file)
        imported.groupID = currentGroup
        NativeEditor.flushPendingDocuments()
        data.notes.append(imported)
        pageLinkTitlesChanged = true
        if let group = imported.groupID { expanded.insert(group) }
        select(imported.id)
        flush()
    }

    func modificationDate(for id: UUID) -> Date? { library.modificationDate(for: id) }

    func visibleMarkdownNoteID(at url: URL) -> UUID? {
        guard let id = library.noteID(at: url), visibleNotes.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    func calendarDocumentIDs() async -> [Date: [UUID]] { await library.calendarDocumentIDs() }

    @discardableResult func add(parent: UUID? = nil, group: UUID? = nil, select: Bool = true) -> UUID? {
        guard !readFailed, !isExternal else { return nil }
        let note = Note(rows: [PageRow()], parentID: parent, groupID: group)
        data.notes.append(note)
        if let parent { expanded.insert(parent) }
        if let group { expanded.insert(group) }
        if select { self.select(note.id) }
        flush()
        return note.id
    }

    func saveCapturedNote(title: String, body: String) throws {
        guard !readFailed else { throw StorageLocationError("笔记目录当前不可写。") }
        let note = Note(title: title, rows: [PageRow(cells: [PageText(content: body)])])
        try library.save(note)
        data.notes.append(note)
        calendarDocumentRevision &+= 1
    }

    func addGroup(_ name: String) -> UUID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !readFailed else { return nil }
        let group = NoteGroup(name: name)
        data.groups.append(group)
        expanded.insert(group.id)
        flush()
        return group.id
    }

    func renameGroup(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, let index = data.groups.firstIndex(where: { $0.id == id }) {
            data.groups[index].name = name
            flush()
        }
    }

    var visibleNotes: [Note] {
        let blocked = Set(data.notes.filter { $0.trashed == true }.map(\.id))
        guard !blocked.isEmpty else { return data.notes }
        return data.notes.filter { !blocked.contains($0.id) && !ancestors(of: $0.id).contains { blocked.contains($0.id) } }
    }

    func note(_ id: UUID?) -> Note? { data.notes.first { $0.id == id } }

    func trash(_ id: UUID) {
        guard let page = note(id), page.trashed != true else { return }
        let hidesChildren = visibleNotes.contains { $0.parentID == id }
        update(id) { $0.trashed = true }
        if !visibleNotes.contains(where: { $0.id == selected }) { selected = visibleNotes.first?.id }
        let message = hidesChildren ? "「\(page.name)」及其子页面已移入废纸篓" : "「\(page.name)」已移入废纸篓"
        pageUndo = PageUndo(page: id, message: message, change: .trash)
        flush()
    }

    func restore(_ id: UUID) {
        if pageUndo?.page == id { pageUndo = nil }
        for ancestor in ancestors(of: id) where ancestor.trashed == true {
            update(ancestor.id) { $0.trashed = false }
        }
        update(id) { $0.trashed = false }
        select(id)
        flush()
    }

    func ancestors(of id: UUID) -> [Note] {
        var result: [Note] = []
        var seen: Set<UUID> = [id]
        var parent = note(id)?.parentID
        while let current = note(parent), seen.insert(current.id).inserted {
            result.insert(current, at: 0)
            parent = current.parentID
        }
        return result
    }

    func select(_ id: UUID) {
        guard let target = visibleNotes.first(where: { $0.id == id }) else { return }
        refreshPageLinkTitles()
        let parents = ancestors(of: id)
        expanded.formUnion(parents.map(\.id))
        if let group = (parents.first ?? target).groupID { expanded.insert(group) }
        selected = id
        recentPages.removeAll { $0 == id }
        recentPages.insert(id, at: 0)
        if recentPages.count > 30 { recentPages.removeLast() }
    }

    @discardableResult
    func move(_ id: UUID, to group: UUID?, parent: UUID? = nil) -> Bool {
        guard let page = note(id), page.parentID != parent || page.groupID != group else { return false }
        if let parent {
            guard validParents(for: id).contains(where: { $0.id == parent }) else { return false }
        }
        relocate(page, to: group, parent: parent, order: nil)
        flush()
        return true
    }

    func dropPage(_ id: UUID, beside targetID: UUID, after: Bool) -> Bool {
        guard let page = note(id), let target = note(targetID), id != targetID,
              page.archived != true, target.archived != true,
              visibleNotes.contains(where: { $0.id == id }),
              !ancestors(of: targetID).contains(where: { $0.id == id }) else { return false }
        let parent = target.parentID
        let group = parent == nil ? target.groupID : nil
        var ordered = siblings(parent: parent, group: group).filter { $0.id != id }
        guard let targetIndex = ordered.firstIndex(where: { $0.id == targetID }) else { return false }
        let destination = targetIndex + (after ? 1 : 0)
        ordered.insert(page, at: destination)
        if page.parentID != parent || (parent == nil && page.groupID != group) {
            relocate(page, to: group, parent: parent, order: destination)
        } else {
            select(id)
        }
        applySiblingOrder(ordered)
        flush()
        return true
    }

    private func relocate(_ page: Note, to group: UUID?, parent: UUID?, order: Int?) {
        update(page.id) { $0.parentID = parent; $0.groupID = group; $0.order = order }
        select(page.id)
        pageUndo = PageUndo(page: page.id, message: "已移动「\(page.name)」",
                            change: .move(parent: page.parentID, group: page.groupID, order: page.order))
    }

    func readingOffset(for id: UUID) -> CGFloat? { readingOffsets[id] }

    func rememberReadingOffset(_ offset: CGFloat, for id: UUID) {
        readingOffsets[id] = offset
    }

    func siblings(parent: UUID?, group: UUID?) -> [Note] {
        visibleNotes.filter { $0.parentID == parent && (parent != nil || $0.groupID == group) }
            .sorted { ($0.order ?? Int.max) < ($1.order ?? Int.max) }
    }

    func reorder(_ id: UUID, by offset: Int) {
        guard let note = note(id) else { return }
        var pages = siblings(parent: note.parentID, group: note.groupID)
        guard let index = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index + offset) else { return }
        pages.swapAt(index, index + offset)
        applySiblingOrder(pages)
        flush()
    }

    private func applySiblingOrder(_ pages: [Note]) {
        let orders = Dictionary(uniqueKeysWithValues: pages.enumerated().map { ($0.element.id, $0.offset) })
        for index in data.notes.indices {
            if let order = orders[data.notes[index].id], order != data.notes[index].order {
                data.notes[index].order = order
            }
        }
    }

    func validParents(for id: UUID) -> [Note] {
        visibleNotes.filter { $0.id != id && !ancestors(of: $0.id).contains(where: { $0.id == id }) }
    }

    func dismissPageUndo(_ id: UUID) {
        if pageUndo?.id == id { pageUndo = nil }
    }

    func undoPageChange(_ id: UUID) {
        guard let action = pageUndo, action.id == id else { return }
        pageUndo = nil
        switch action.change {
        case .trash:
            restore(action.page)
        case .move(let parent, let group, let order):
            guard let page = note(action.page), page.trashed != true else { return }
            update(action.page) { $0.parentID = parent; $0.groupID = group; $0.order = order }
            select(action.page)
            flush()
        }
    }

    func deleteColumnRow(_ id: UUID, from page: UUID, undoManager: UndoManager?) {
        deleteEditorRow(id, from: page, actionName: "删除分栏", undoManager: undoManager) { $0.cells.count > 1 }
    }

    func deleteCodeRow(_ id: UUID, from page: UUID, undoManager: UndoManager?) {
        deleteEditorRow(id, from: page, actionName: "删除代码块", undoManager: undoManager) { $0.codeBlock != nil }
    }

    private func deleteEditorRow(_ id: UUID, from page: UUID, actionName: String, undoManager: UndoManager?,
                                 matching: (PageRow) -> Bool = { _ in true }) {
        NativeEditor.flushPendingDocuments()
        guard var rows = note(page)?.rows,
              let index = rows.firstIndex(where: { $0.id == id && matching($0) }) else { return }
        let removed = rows.remove(at: index)
        let nextID = rows.indices.contains(index) ? rows[index].id : nil
        let placeholder = rows.isEmpty ? PageRow() : nil
        if let placeholder { rows.append(placeholder) }
        update(page) { $0.rows = rows }
        if let undoManager {
            undoManager.registerUndo(withTarget: self) { [weak undoManager] store in
                store.restoreEditorRow(removed, to: page, index: index, nextID: nextID,
                                       placeholder: placeholder, actionName: actionName, undoManager: undoManager)
            }
            undoManager.setActionName(actionName)
        }
    }

    private func restoreEditorRow(_ row: PageRow, to page: UUID, index: Int, nextID: UUID?,
                                  placeholder: PageRow?, actionName: String, undoManager: UndoManager?) {
        NativeEditor.flushPendingDocuments()
        guard var rows = note(page)?.rows, !rows.contains(where: { $0.id == row.id }) else { return }
        if let placeholder { rows.removeAll { $0 == placeholder } }
        let next = nextID.flatMap { id in rows.firstIndex { $0.id == id } }
        rows.insert(row, at: next ?? min(index, rows.count))
        update(page) { $0.rows = rows }
        if let undoManager {
            undoManager.registerUndo(withTarget: self) { [weak undoManager] store in
                store.deleteEditorRow(row.id, from: page, actionName: actionName, undoManager: undoManager)
            }
            undoManager.setActionName(actionName)
        }
    }

    func toggleFavorite(_ id: UUID) {
        update(id) { $0.favorite = !($0.favorite ?? false) }
    }

    func update(_ id: UUID, _ change: (inout Note) -> Void) {
        guard let index = data.notes.firstIndex(where: { $0.id == id }) else { return }
        if let externalEdit {
            var note = data.notes[index]
            change(&note)
            guard note != data.notes[index] else { return }
            data.notes[index] = note
            externalEdit()
            return
        }
        let title = data.notes[index].title
        change(&data.notes[index])
        if data.notes[index].title != title { pageLinkTitlesChanged = true }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { self?.flush() }
        }
    }

    var hasUnsavedChanges: Bool { !isExternal && !readFailed && library.hasPendingChanges(data) }

    func flushEditors() {
        NativeEditor.flushPendingDocuments()
        WhiteboardEditor.flushDrafts()
        flush()
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard !readFailed, !isExternal else { return }
        defer { calendarDocumentRevision &+= 1 }
        refreshPageLinkTitles()
        do {
            try library.save(data)
            conflict = nil
            error = nil
        } catch let conflict as MarkdownConflict {
            self.conflict = conflict
            error = conflict.localizedDescription
        } catch {
            conflict = nil
            self.error = "无法保存笔记：\(error.localizedDescription)"
        }
    }

    private func refreshPageLinkTitles() {
        guard pageLinkTitlesChanged else { return }
        pageLinkTitlesChanged = false
        let titles = Dictionary(data.notes.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        var notes = data.notes
        var changed = false
        for noteIndex in notes.indices {
            guard var rows = notes[noteIndex].rows else { continue }
            for rowIndex in rows.indices {
                for cellIndex in rows[rowIndex].cells.indices {
                    if let cell = rows[rowIndex].cells[cellIndex].relabeledPageLinks(titleForPage: { titles[$0] }) {
                        rows[rowIndex].cells[cellIndex] = cell
                        changed = true
                    }
                }
            }
            notes[noteIndex].rows = rows
        }
        if changed { data.notes = notes }
    }

    func resolveSaveConflict() -> (original: UUID, copy: UUID)? {
        flushEditors()
        guard let conflict, let copy = preserveConflict(conflict, openCopy: true) else { return nil }
        return (conflict.id, copy)
    }

    func recoverSaveConflictsForQuit() -> Bool {
        var recovered = Set<UUID>()
        while let conflict, recovered.insert(conflict.id).inserted {
            guard preserveConflict(conflict, openCopy: false) != nil else { return false }
        }
        return self.conflict == nil && !hasUnsavedChanges
    }

    func dismissRecoveryNotice() {
        recoveryNotice = nil
    }

    private func preserveConflict(_ conflict: MarkdownConflict, openCopy: Bool) -> UUID? {
        guard let index = data.notes.firstIndex(where: { $0.id == conflict.id }) else { return nil }
        do {
            let result = try library.preserveEditAndReadExternal(data.notes[index])
            if data.notes[index].title != result.original.title { pageLinkTitlesChanged = true }
            data.notes[index] = result.original
            data.notes.append(result.copy)
            if pageUndo?.page == conflict.id { pageUndo = nil }
            if openCopy {
                select(result.copy.id)
                recoveryNotice = result.reloaded
                    ? "编辑副本已保存，原笔记已载入磁盘版本。"
                    : "编辑副本已保存，原文件暂时无法重新载入。"
            }
            flush()
            return result.copy.id
        } catch {
            self.error = "无法保存编辑副本：\(error.localizedDescription)"
            return nil
        }
    }
}
