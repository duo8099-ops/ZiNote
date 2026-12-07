import SwiftUI
import AppKit

extension FocusedValues {
    private struct DocumentID: FocusedValueKey {
        typealias Value = UUID
    }

    private struct LocalDocumentPath: FocusedValueKey {
        typealias Value = String
    }

    var documentID: UUID? {
        get { self[DocumentID.self] }
        set { self[DocumentID.self] = newValue }
    }

    var localDocumentPath: String? {
        get { self[LocalDocumentPath.self] }
        set { self[LocalDocumentPath.self] = newValue }
    }
}

struct DocumentWindow: View {
    static let sceneID = "document"

    let noteID: UUID?
    @ObservedObject var store: Store
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage("appearance") private var appearance = Appearance.system
    @StateObject private var commandPalette = CommandPaletteOverlay()
    @State private var pinned = false
    @State private var showTags = false
    @State private var chooseParent = false
    @State private var editingWhiteboard: PageRow?

    var body: some View {
        Group {
            if let note = store.note(noteID), note.trashed != true,
               !store.ancestors(of: note.id).contains(where: { $0.trashed == true }) {
                PageView(note: note, store: store, locationName: nil, searchJump: .constant(nil),
                         editingWhiteboard: $editingWhiteboard,
                         openLocation: {}, chooseParent: { chooseParent = true }, selectTag: nil,
                         editTags: { showTags = true }, openDocument: { id in
                             guard store.visibleNotes.contains(where: { $0.id == id }) else { return }
                             openWindow(id: Self.sceneID, value: id)
                         }, windowPinned: $pinned)
                    .id(note.id)
                    .disabled(showTags)
                    .accessibilityHidden(showTags)
                    .overlay {
                        if showTags {
                            WorkspaceModal(onBackgroundClick: nil) { size in
                                NoteTagsSheet(note: note, existingTags: NoteTags.all(in: store.visibleNotes),
                                              availableSize: size, close: { showTags = false }) { tags in
                                    store.update(note.id) { $0.tags = tags.isEmpty ? nil : tags }
                                }
                            }
                        }
                    }
                    .sheet(isPresented: $chooseParent) {
                        let candidates = store.validParents(for: note.id).filter { $0.id != note.parentID }
                        NoteSearchSheet(notes: candidates, recent: candidates.map(\.id), location: { page in
                            store.ancestors(of: page.id).map(\.name).joined(separator: " › ")
                        }, title: "选择父页面", titleOnly: true) { result in
                            store.move(note.id, to: nil, parent: result.id)
                            chooseParent = false
                        }
                    }
            } else {
                ContentUnavailableView("此文档当前不可用", systemImage: "doc")
                    .navigationTitle("ZiNote")
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            PageMoreMenu {
                                [WindowPinning.menuEntry($pinned)]
                            }
                        }
                    }
            }
        }
        .background(WindowPinning(pinned: pinned).frame(width: 0, height: 0))
        .background(PrismWindowChrome().frame(width: 0, height: 0))
        .background(skins.current.colors.windowBg.color)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            WorkspaceSaveStatus(store: store) { original, copy in
                if noteID == original { editingWhiteboard = nil }
                openWindow(id: Self.sceneID, value: copy)
            }
        }
        .frame(minWidth: 420, minHeight: 300)
        .environmentObject(commandPalette)
        .preferredColorScheme(appearance.scheme ?? skins.current.preferredWorkspaceScheme)
        .tint(skins.current.colors.accent.color)
        .onChange(of: noteID) { _, _ in editingWhiteboard = nil }
        .onDisappear {
            Task { @MainActor in
                NativeEditor.flushPendingDocuments()
                store.flush()
            }
        }
    }
}

struct LocalDocumentWindow: View {
    static let sceneID = "local-document"

    let path: String?
    @ObservedObject private var localFiles = LocalFiles.shared
    @ObservedObject private var skins = SkinStore.shared
    @AppStorage("appearance") private var appearance = Appearance.system
    @StateObject private var commandPalette = CommandPaletteOverlay()
    @State private var pinned = false
    @State private var editingWhiteboard: PageRow?

    var body: some View {
        let session = path.flatMap { localFiles.session(for: $0) }
        Group {
            if let session, let note = session.store.note(session.store.selected) {
                PageView(
                    note: note,
                    store: session.store,
                    locationName: nil,
                    searchJump: .constant(nil),
                    editingWhiteboard: $editingWhiteboard,
                    openLocation: {},
                    chooseParent: {},
                    selectTag: nil,
                    editTags: {},
                    windowPinned: $pinned,
                    externalActions: ExternalPageActions(
                        url: session.url,
                        openInWindow: nil,
                        save: { session.flush() },
                        revealInFinder: { NSWorkspace.shared.activateFileViewerSelecting([session.url]) },
                        openRelativeLink: { relative in session.openRelativeLink(relative, inWindow: true) }
                    )
                )
                .id(session.path)
                .focusedSceneValue(\.localDocumentPath, session.path)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    LocalFileSaveStatus(session: session)
                }
            } else {
                ContentUnavailableView("此本地文档当前不可用", systemImage: "doc")
                    .navigationTitle("ZiNote")
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            PageMoreMenu {
                                [WindowPinning.menuEntry($pinned)]
                            }
                        }
                    }
            }
        }
        .background(WindowPinning(pinned: pinned).frame(width: 0, height: 0))
        .background(PrismWindowChrome().frame(width: 0, height: 0))
        .background(skins.current.colors.windowBg.color)
        .frame(minWidth: 420, minHeight: 300)
        .environmentObject(commandPalette)
        .preferredColorScheme(appearance.scheme ?? skins.current.preferredWorkspaceScheme)
        .tint(skins.current.colors.accent.color)
        .onAppear {
            if let path { _ = try? localFiles.ensureSession(forPath: path) }
        }
        .onChange(of: path) { _, newPath in
            editingWhiteboard = nil
            if let newPath { _ = try? localFiles.ensureSession(forPath: newPath) }
        }
        .onDisappear {
            Task { @MainActor in
                if let path { localFiles.session(for: path)?.flush() }
            }
        }
    }
}

struct LocalFileSaveStatus: View {
    @ObservedObject var session: ExternalMarkdownSession

    var body: some View {
        if let error = session.saveError {
            HStack(spacing: 12) {
                Text(error).foregroundStyle(.red)
                Spacer(minLength: 0)
                Button("重试保存") { session.saveToDisk() }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
    }
}

struct WorkspaceSaveStatus: View {
    @ObservedObject var store: Store
    var openCopy: (UUID, UUID) -> Void = { _, _ in }

    var body: some View {
        if let error = store.error {
            HStack(spacing: 12) {
                Text(error).foregroundStyle(.red)
                if store.conflict != nil {
                    Button("保存并打开编辑副本") {
                        if let result = store.resolveSaveConflict() { openCopy(result.original, result.copy) }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        } else if let notice = store.recoveryNotice {
            HStack(spacing: 12) {
                Text(notice).foregroundStyle(.secondary)
                Button("关闭") { store.dismissRecoveryNotice() }
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
    }
}

struct WindowPinning: NSViewRepresentable {
    let pinned: Bool

    static func menuEntry(_ pinned: Binding<Bool>) -> PrismMenuEntry {
        .item(title: pinned.wrappedValue ? "取消窗口置顶" : "窗口置顶",
              symbol: pinned.wrappedValue ? "pin.slash" : "pin") { pinned.wrappedValue.toggle() }
    }

    func makeNSView(context: Context) -> PinningView { PinningView() }

    func updateNSView(_ view: PinningView, context: Context) {
        view.pinned = pinned
    }

    final class PinningView: NSView {
        var pinned = false {
            didSet { updateWindow() }
        }

        private var previous: (level: NSWindow.Level, behavior: NSWindow.CollectionBehavior, hidesOnDeactivate: Bool)?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow !== window { restoreWindow() }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateWindow()
        }

        private func updateWindow() {
            guard let window else { return }
            guard pinned else {
                restoreWindow()
                return
            }
            if previous == nil {
                previous = (window.level, window.collectionBehavior, window.hidesOnDeactivate)
            }
            window.hidesOnDeactivate = false
            window.level = .floating
            window.collectionBehavior.subtract([.moveToActiveSpace, .primary, .auxiliary, .fullScreenPrimary, .fullScreenNone])
            window.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications])
        }

        private func restoreWindow() {
            guard let window, let previous else { return }
            window.collectionBehavior = previous.behavior
            window.level = previous.level
            window.hidesOnDeactivate = previous.hidesOnDeactivate
            self.previous = nil
        }
    }
}
