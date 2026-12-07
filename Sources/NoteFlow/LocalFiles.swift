import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class LocalFiles: ObservableObject {
    struct Reference: Codable, Equatable {
        var path: String
        var bookmark: Data?

        var name: String { URL(fileURLWithPath: path).lastPathComponent }

        func resolved(isDirectory: Bool = false) -> URL {
            if let bookmark {
                var stale = false
                if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                      relativeTo: nil, bookmarkDataIsStale: &stale) { return url }
            }
            return URL(fileURLWithPath: path, isDirectory: isDirectory)
        }
    }

    struct File: Identifiable, Codable, Equatable {
        var reference: Reference
        var group: UUID?
        var id: String { reference.path }
    }

    struct Group: Identifiable, Codable, Equatable {
        var id = UUID()
        var name: String
        var directory: Reference?
    }

    struct Item: Identifiable {
        let url: URL
        let directoryAccess: URL?
        let savedPath: String?
        var id: String { LocalFiles.path(of: url) }
    }

    private struct Index: Codable {
        var files: [File] = []
        var groups: [Group] = []
    }

    static let shared = LocalFiles()
    private let defaults: UserDefaults
    private let storageKey = "noteFlow.localFiles.v1"
    @Published private var index: Index
    @Published private var folderContents: [UUID: [URL]] = [:]
    @Published private(set) var unavailableFolders: Set<UUID> = []
    @Published var selectedPath: String?
    @Published private(set) var sessions: [String: ExternalMarkdownSession] = [:]

    var resolveLibraryNote: ((URL) -> UUID?)?
    var openLibraryInline: ((UUID) -> Void)?
    var openLibraryWindow: ((UUID) -> Void)?
    var openLocalWindow: ((String) -> Void)?
    var bringMainWindowToFront: (() -> Void)?

    var activeSession: ExternalMarkdownSession? {
        selectedPath.flatMap { sessions[$0] }
    }

    func session(for path: String) -> ExternalMarkdownSession? {
        sessions[path]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        index = defaults.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode(Index.self, from: $0) } ?? Index()
    }

    var groups: [Group] { index.groups }
    nonisolated static func path(of url: URL) -> String { url.resolvingSymlinksInPath().standardizedFileURL.path }
    nonisolated static func isMarkdown(_ url: URL) -> Bool {
        url.isFileURL && ["md", "markdown"].contains(url.pathExtension.lowercased())
    }

    private func reference(_ url: URL) -> Reference {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return Reference(path: Self.path(of: url),
                         bookmark: try? url.bookmarkData(options: .withSecurityScope,
                                                         includingResourceValuesForKeys: nil, relativeTo: nil))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(index) { defaults.set(data, forKey: storageKey) }
    }

    func remember(_ url: URL) {
        guard Self.isMarkdown(url) else { return }
        let path = Self.path(of: url)
        if let i = index.files.firstIndex(where: { $0.id == path || Self.path(of: $0.reference.resolved()) == path }) {
            let updated = reference(url)
            guard updated.bookmark != nil, index.files[i].reference != updated else { return }
            index.files[i].reference = updated
        } else {
            let parent = Self.path(of: url.deletingLastPathComponent())
            guard !index.groups.contains(where: { $0.directory.map { Self.path(of: $0.resolved(isDirectory: true)) } == parent }) else { return }
            index.files.append(File(reference: reference(url), group: nil))
        }
        persist()
    }

    func addFolders(_ urls: [URL]) {
        for url in urls {
            let path = Self.path(of: url)
            let folder = reference(url)
            if let i = index.groups.firstIndex(where: { $0.directory.map { Self.path(of: $0.resolved(isDirectory: true)) } == path }) {
                index.groups[i].directory = folder
            } else {
                index.groups.append(Group(name: url.lastPathComponent, directory: folder))
            }
        }
        persist()
        refreshFolders()
    }

    func editGroup(_ id: UUID?, name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if let id, let i = index.groups.firstIndex(where: { $0.id == id }) {
            index.groups[i].name = value
        } else {
            index.groups.append(Group(name: value))
        }
        persist()
    }

    func removeGroup(_ group: Group) {
        if let selectedPath, group.directory.map({ Self.path(of: $0.resolved(isDirectory: true)) }) == Self.path(of: URL(fileURLWithPath: selectedPath).deletingLastPathComponent()) {
            clearSelection()
        }
        index.groups.removeAll { $0.id == group.id }
        for i in index.files.indices where index.files[i].group == group.id { index.files[i].group = nil }
        persist()
        refreshFolders()
    }

    func move(path: String, to group: UUID?) {
        guard let i = index.files.firstIndex(where: { $0.id == path }) else { return }
        index.files[i].group = group
        persist()
    }

    func forget(path: String) {
        if selectedPath == path { clearSelection() }
        if let session = sessions.removeValue(forKey: path) { session.close() }
        index.files.removeAll { $0.id == path }
        persist()
    }

    func clearSelection() {
        activeSession?.flush()
        if selectedPath != nil { selectedPath = nil }
    }

    func flushAllSessions() {
        for session in sessions.values { session.flush() }
    }

    func breadcrumbLocation(for path: String) -> String {
        if let file = index.files.first(where: { $0.id == path }),
           let groupID = file.group,
           let group = index.groups.first(where: { $0.id == groupID }) {
            return "本地文件 › \(group.name)"
        }
        let parent = Self.path(of: URL(fileURLWithPath: path).deletingLastPathComponent())
        if let group = index.groups.first(where: { $0.directory.map { Self.path(of: $0.resolved(isDirectory: true)) } == parent }) {
            return "本地文件 › \(group.name)"
        }
        return "本地文件"
    }

    func ensureSession(for url: URL, directoryAccess: URL? = nil) throws -> ExternalMarkdownSession {
        let key = Self.path(of: url)
        if let existing = sessions[key] {
            existing.reloadIfChangedOnDisk()
            return existing
        }
        let session = try ExternalMarkdownSession(url: url, directoryAccess: directoryAccess)
        sessions[key] = session
        return session
    }

    func ensureSession(forPath path: String) throws -> ExternalMarkdownSession {
        if let existing = sessions[path] {
            existing.reloadIfChangedOnDisk()
            return existing
        }
        if let file = index.files.first(where: { $0.id == path }) {
            return try ensureSession(for: file.reference.resolved(), directoryAccess: nil)
        }
        let url = URL(fileURLWithPath: path)
        let parent = Self.path(of: url.deletingLastPathComponent())
        let directory = index.groups.first(where: { $0.directory.map { Self.path(of: $0.resolved(isDirectory: true)) } == parent })?.directory?.resolved(isDirectory: true)
        return try ensureSession(for: url, directoryAccess: directory)
    }

    func refreshFolders() {
        var contents: [UUID: [URL]] = [:]
        var unavailable: Set<UUID> = []
        for group in index.groups {
            guard let directory = group.directory?.resolved(isDirectory: true) else { continue }
            let scoped = directory.startAccessingSecurityScopedResource()
            defer { if scoped { directory.stopAccessingSecurityScopedResource() } }
            do {
                let files = try FileManager.default.contentsOfDirectory(at: directory,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
                contents[group.id] = files.filter { url in
                    guard Self.isMarkdown(url), let keys = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
                    return keys.isRegularFile == true && keys.isSymbolicLink != true
                }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } catch {
                unavailable.insert(group.id)
            }
        }
        if contents != folderContents { folderContents = contents }
        if unavailable != unavailableFolders { unavailableFolders = unavailable }
    }

    func items(in group: Group?) -> [Item] {
        if let group, let folder = group.directory {
            let directory = folder.resolved(isDirectory: true)
            return (folderContents[group.id] ?? []).map { Item(url: $0, directoryAccess: directory, savedPath: nil) }
        }
        let folderPaths = Set(index.groups.compactMap { $0.directory.map { Self.path(of: $0.resolved(isDirectory: true)) } })
        var seen: Set<String> = []
        return index.files.compactMap { file in
            guard file.group == group?.id else { return nil }
            let url = file.reference.resolved()
            guard !folderPaths.contains(Self.path(of: url.deletingLastPathComponent())),
                  seen.insert(Self.path(of: url)).inserted else { return nil }
            return Item(url: url, directoryAccess: nil, savedPath: file.id)
        }
    }

    func open(_ items: [Item], grouping: UUID? = nil, inWindow: Bool = false) throws {
        var opened: Set<String> = []
        var errors: [String] = []
        var didSelectInline = false

        for item in items where opened.insert(item.id).inserted {
            do {
                if let libraryID = resolveLibraryNote?(item.url) {
                    if inWindow {
                        openLibraryWindow?(libraryID)
                    } else if !didSelectInline {
                        clearSelection()
                        openLibraryInline?(libraryID)
                        bringMainWindowToFront?()
                        didSelectInline = true
                    }
                    continue
                }

                if item.savedPath == nil && item.directoryAccess == nil {
                    remember(item.url)
                    if let grouping { move(path: item.id, to: grouping) }
                }

                if inWindow {
                    let session = try ensureSession(for: item.url, directoryAccess: item.directoryAccess)
                    session.flush()
                    openLocalWindow?(session.path)
                } else if !didSelectInline {
                    let session = try ensureSession(for: item.url, directoryAccess: item.directoryAccess)
                    if selectedPath != session.path {
                        activeSession?.flush()
                        selectedPath = session.path
                    }
                    bringMainWindowToFront?()
                    didSelectInline = true
                }
            } catch {
                errors.append(item.url.lastPathComponent + "：" + error.localizedDescription)
            }
        }
        if !errors.isEmpty { throw StorageLocationError(errors.joined(separator: "\n")) }
    }

    func open(_ urls: [URL], grouping: UUID? = nil, inWindow: Bool = false) throws {
        try open(urls.filter(Self.isMarkdown).map { Item(url: $0, directoryAccess: nil, savedPath: nil) },
                 grouping: grouping, inWindow: inWindow)
    }
}

struct LocalFilesSidebar: View {
    var isPlannerActive: Bool = false
    @ObservedObject var files = LocalFiles.shared
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage("sidebarLocalFilesExpanded") private var expanded = true
    @State private var collapsedGroups: Set<UUID> = []
    @State private var groupEditor = false
    @State private var editingGroup: UUID?
    @State private var name = ""
    @State private var error = ""
    @State private var lastFileClick: (path: String, time: TimeInterval)?
    private let refresh = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        let colors = skins.current.colors
        VStack(alignment: .leading, spacing: 1) {
            SidebarPrimaryHeader("本地文件", glyph: .localFiles, expanded: expanded, action: {
                expanded.toggle()
            }) { hovered in
                PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                    [
                        .item(title: "打开本地文件…", symbol: "doc.badge.plus") { pickFiles() },
                        .item(title: "添加本地文件夹…", symbol: "folder.badge.plus") { pickFolders() },
                        .divider,
                        .item(title: "新建分组…", symbol: "folder") { edit(nil) },
                        .item(title: "刷新文件夹", symbol: "arrow.clockwise") { files.refreshFolders() }
                    ]
                }) {
                    SidebarGlyph.plus.icon(12)
                        .foregroundStyle(hovered ? colors.ink.color : colors.ink3.color)
                        .frame(width: 22, height: 22)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .opacity(hovered ? 1 : 0)
                .allowsHitTesting(hovered)
                .help("添加本地文件或文件夹")
                .accessibilityLabel("添加本地文件")
            }

            if expanded {
                SidebarChildrenContainer {
                    let loose = files.items(in: nil)
                    if loose.isEmpty && files.groups.isEmpty {
                        Button("打开本地文件…") { pickFiles() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(colors.ink3.color.opacity(0.82))
                            .padding(.horizontal, 9)
                            .frame(height: 24, alignment: .leading)
                    }
                    ForEach(loose) { item in fileRow(item, indented: false) }
                    ForEach(files.groups) { group in groupRow(group) }
                }
            }
        }
        .onAppear { files.refreshFolders() }
        .onReceive(refresh) { _ in if expanded && !files.groups.isEmpty { files.refreshFolders() } }
        .alert(editingGroup == nil ? "新建本地分组" : "重命名本地分组", isPresented: $groupEditor) {
            TextField("分组名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("保存") { files.editGroup(editingGroup, name: name) }
        }
        .alert("无法打开本地文件", isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button("好", role: .cancel) { error = "" }
        } message: { Text(error) }
    }

    private func groupRow(_ group: LocalFiles.Group) -> some View {
        let colors = skins.current.colors
        let items = files.items(in: group)
        let isExpanded = !collapsedGroups.contains(group.id)
        return VStack(alignment: .leading, spacing: 1) {
            Button {
                if !collapsedGroups.insert(group.id).inserted { collapsedGroups.remove(group.id) }
            } label: {
                HStack(spacing: 8.5) {
                    SidebarGlyph.folder.icon(14.5)
                        .foregroundStyle(colors.ink3.color.opacity(0.8))
                        .frame(width: 16)
                    Text(group.name)
                        .font(.system(size: 13))
                        .foregroundStyle(colors.ink2.color)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    SidebarDisclosure(expanded: isExpanded)
                }
                .frame(height: 31)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(SidebarItem())
            .accessibilityValue(isExpanded ? "已展开" : "已折叠")
            .help(group.directory?.path ?? group.name)
            .prismContextMenu {
                var entries: [PrismMenuEntry] = [
                    .item(title: "在独立窗口中打开全部", designGlyph: .cmWindow, enabled: !items.isEmpty) {
                        open(items, inWindow: true)
                    }
                ]
                if let directory = group.directory?.resolved(isDirectory: true) {
                    entries.append(.item(title: "复制文件夹路径", symbol: "doc.on.doc") {
                        copyPath(directory.path)
                    })
                    entries.append(.item(title: "在访达中显示", symbol: "folder") {
                        NSWorkspace.shared.activateFileViewerSelecting([directory])
                    })
                } else {
                    entries.append(.item(title: "批量添加文件…", designGlyph: .cmNewPage) {
                        pickFiles(group.id)
                    })
                }
                entries.append(.divider)
                entries.append(.item(title: "重命名分组…", symbol: "pencil") { edit(group) })
                entries.append(.item(title: "移除分组", designGlyph: .cmTrash, destructive: true) {
                    files.removeGroup(group)
                })
                return entries
            }
            if isExpanded {
                if files.unavailableFolders.contains(group.id) {
                    Text("文件夹不可访问")
                        .font(.system(size: 11.5))
                        .foregroundStyle(colors.ink3.color.opacity(0.8))
                        .padding(.leading, 20)
                        .frame(height: 24, alignment: .leading)
                }
                ForEach(items) { item in fileRow(item, indented: true) }
            }
        }
    }

    private func fileRow(_ item: LocalFiles.Item, indented: Bool) -> some View {
        LocalFileRow(
            item: item,
            indented: indented,
            selected: !isPlannerActive && files.selectedPath == item.id,
            groups: files.groups.filter { $0.directory == nil },
            onTap: { handleFileClick(item) },
            onOpenWindow: { openInStandaloneWindow(item) },
            onCopyPath: { copyPath(item.url.path) },
            onRevealInFinder: { NSWorkspace.shared.activateFileViewerSelecting([item.url]) },
            onMoveToGroup: { groupID in
                if let path = item.savedPath { files.move(path: path, to: groupID) }
            },
            onForget: {
                if let path = item.savedPath { files.forget(path: path) }
            }
        )
    }

    private func handleFileClick(_ item: LocalFiles.Item) {
        let now = ProcessInfo.processInfo.systemUptime
        let eventClicks = NSApp.currentEvent?.clickCount ?? 0
        let threshold = max(NSEvent.doubleClickInterval, 0.55)
        let withinInterval = lastFileClick.map {
            $0.path == item.id && (now - $0.time) <= threshold
        } ?? false
        if eventClicks >= 2 || withinInterval {
            lastFileClick = nil
            openInStandaloneWindow(item)
        } else {
            lastFileClick = (item.id, now)
            open([item], inWindow: false)
        }
    }

    private func openInStandaloneWindow(_ item: LocalFiles.Item) {
        if let libraryID = files.resolveLibraryNote?(item.url) {
            openWindow(id: DocumentWindow.sceneID, value: libraryID)
            return
        }
        do {
            let session = try files.ensureSession(for: item.url, directoryAccess: item.directoryAccess)
            session.flush()
            openWindow(id: LocalDocumentWindow.sceneID, value: session.path)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func copyPath(_ path: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(path, forType: .string)
    }

    private func edit(_ group: LocalFiles.Group?) {
        editingGroup = group?.id
        name = group?.name ?? ""
        groupEditor = true
    }

    private func pickFiles(_ group: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(importedAs: "net.daringfireball.markdown")]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        do { try files.open(panel.urls, grouping: group, inWindow: false) }
        catch { self.error = error.localizedDescription }
    }

    private func pickFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "添加文件夹"
        if panel.runModal() == .OK { files.addFolders(panel.urls) }
    }

    private func open(_ items: [LocalFiles.Item], inWindow: Bool = false) {
        do { try files.open(items, inWindow: inWindow) }
        catch { self.error = error.localizedDescription }
    }
}

private struct LocalFileRow: View {
    let item: LocalFiles.Item
    let indented: Bool
    let selected: Bool
    let groups: [LocalFiles.Group]
    let onTap: () -> Void
    let onOpenWindow: () -> Void
    let onCopyPath: () -> Void
    let onRevealInFinder: () -> Void
    let onMoveToGroup: (UUID?) -> Void
    let onForget: () -> Void

    @ObservedObject private var skins = SkinStore.shared
    @State private var hovered = false

    private func menuEntries() -> [PrismMenuEntry] {
        var entries: [PrismMenuEntry] = [
            .item(title: "在独立窗口中打开", designGlyph: .cmWindow, action: onOpenWindow),
            .item(title: "复制文件路径", symbol: "doc.on.doc", action: onCopyPath),
            .item(title: "在访达中显示", symbol: "folder", action: onRevealInFinder)
        ]
        if item.savedPath != nil {
            let groupEntries: [PrismMenuEntry] = [
                .item(title: "未分组", designGlyph: .doc) { onMoveToGroup(nil) }
            ] + groups.map { group in
                .item(title: group.name, designGlyph: .folder) { onMoveToGroup(group.id) }
            }
            entries.append(.divider)
            entries.append(.submenu(title: "移动到分组", designGlyph: .folder, items: groupEntries))
            entries.append(.item(title: "从本地文件移除", designGlyph: .cmTrash, destructive: true, action: onForget))
        }
        return entries
    }

    var body: some View {
        let colors = skins.current.colors
        let markerColor = selected
            ? colors.accent.color
            : colors.ink3.color.opacity(hovered ? 0.95 : 0.72)
        Button(action: onTap) {
            HStack(spacing: 8.5) {
                (selected ? SidebarGlyph.pageActive : SidebarGlyph.page).icon(14.5)
                    .foregroundStyle(markerColor)
                    .frame(width: 16)
                Text(item.url.lastPathComponent)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? colors.ink.color : colors.ink2.color)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.leading, indented ? 11 : 0)
            .frame(height: 31)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, hovered ? 20 : 0)
        .overlay(alignment: .trailing) {
            PrismMenuButton(edge: .bottom, alignTrailing: true, entries: menuEntries) {
                SidebarGlyph.more.icon(14)
                    .foregroundStyle(colors.ink3.color)
                    .frame(width: 18, height: 22)
                    .contentShape(Rectangle())
            }
            .opacity(hovered ? 1 : 0)
            .allowsHitTesting(hovered)
            .help("本地文件操作")
            .accessibilityLabel("本地文件操作")
        }
        .modifier(SidebarItem(selected: selected, hovered: hovered))
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(item.url.path)
        .prismContextMenu(entries: menuEntries)
    }
}
