import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreTransferable

private struct SidebarPageDrag: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.noteflow.sidebar-page"))
    }
}

struct WorkspaceView: View {
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    private enum SidebarLocation: Hashable {
        case pages
        case group(UUID)
        case page(UUID)
    }

    @ObservedObject var store: Store
    @ObservedObject var planner: PlannerStore
    @ObservedObject private var localFiles = LocalFiles.shared
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.openWindow) private var openWindow
    @Binding var showSearch: Bool
    let sidebarFilterRequest: Int
    let connectWorkspace: (Store, @escaping (UUID) -> Void, @escaping (UUID) -> Void, @escaping (String) -> Void) -> Void
    @State private var sidebarVisible = true
    @State private var windowPinned = false
    @State private var editingWhiteboard: PageRow?
    @AppStorage("sidebarWidth") private var sidebarWidth: Double = Double(SkinMetrics.sidebarWidth)
    @State private var dragStartWidth: CGFloat?
    @State private var tagsNoteID: UUID?
    @State private var showArchive = false
    @State private var selectedTag: String?
    @State private var sidebarLocation: SidebarLocation?
    @AppStorage("sidebarFavoritesExpanded") private var favoritesExpanded = true
    @AppStorage("sidebarPagesExpanded") private var pagesExpanded = true
    @AppStorage("sidebarTagsExpanded") private var tagsExpanded = false
    @State private var sidebarQuery = ""
    @State private var fullSearchQuery = ""
    @FocusState private var sidebarFilterFocused: Bool
    @State private var sidebarSearchHovered = false
    @State private var groupName = ""
    @State private var editingGroup: UUID?
    @State private var showGroupEditor = false
    @State private var showTrash = false
    @State private var showImport = false
    @State private var importError = ""
    @State private var pageToMove: Note?
    @State private var pendingSearchResult: NoteSearch.Result?
    @State private var searchJump: EditorRequest?
    @StateObject private var commandPalette = CommandPaletteOverlay()
    @State private var plannerPage: PlannerPage?
    @State private var plannerFilter = PlannerFilter.today
    @State private var plannerListDraft: PlannerList?
    @State private var plannerListToDelete: PlannerList?
    @State private var plannerQuery = ""
    @State private var plannerEditedTask: PlannerTask?
    @State private var calendarDate = Calendar.planner.startOfDay(for: .now)
    @State private var calendarMode = PlannerCalendarMode.month
    @State private var calendarDayOnly = false
    @State private var calendarShowsCompleted = false
    @State private var calendarJumpRequest = 0
    @State private var calendarDocumentSnapshot: [Date: [UUID]] = [:]
    @State private var calendarSnapshotFolder: URL?
    @AppStorage("planner.calendarShowsTasks") private var calendarShowsTasks = true
    @AppStorage("planner.calendarShowsDocuments") private var calendarShowsDocuments = true

    var body: some View {
        workspaceCore
            .background(WindowPinning(pinned: windowPinned).frame(width: 0, height: 0))
        .background(PrismWindowChrome().frame(width: 0, height: 0))
        .disabled(showSearch || tagsNoteID != nil)
        .accessibilityHidden(showSearch || tagsNoteID != nil)
        .onAppear {
            planner.ensureLoaded(from: store.storageFolder)
            DispatchQueue.main.async {
                if sidebarQuery.isEmpty && plannerQuery.isEmpty {
                    sidebarFilterFocused = false
                }
            }
        }
        .onChange(of: store.storageFolder) { _, folder in
            editingWhiteboard = nil
            planner.load(from: folder)
            plannerFilter = .today
            plannerEditedTask = nil
        }
        .onChange(of: store.selected) { _, _ in
            editingWhiteboard = nil
            localFiles.clearSelection()
            selectPlannerPage(nil)
        }
        .onChange(of: localFiles.selectedPath) { _, path in
            if path != nil {
                editingWhiteboard = nil
                selectPlannerPage(nil)
            }
        }
        .onChange(of: plannerPage) { _, page in
            if page != nil { editingWhiteboard = nil }
        }
        .onChange(of: sidebarFilterRequest) { _, _ in
            if !showSearch && tagsNoteID == nil {
                openSidebarFilter()
            }
        }
        .overlay { workspaceModalOverlay }
        .onChange(of: showSearch) { _, visible in
            if visible {
                tagsNoteID = nil
            } else {
                openSearchResult()
            }
        }
        .sheet(item: $pageToMove) { note in
            let candidates = store.validParents(for: note.id).filter { $0.id != note.parentID }
            NoteSearchSheet(notes: candidates, recent: candidates.map(\.id), location: searchLocation,
                            title: "选择父页面", titleOnly: true) { result in
                store.move(note.id, to: nil, parent: result.id)
                pageToMove = nil
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { workspaceBottomStatus }
        .alert(editingGroup == nil ? "新建分组" : "重命名分组", isPresented: $showGroupEditor) {
            TextField("分组名称", text: $groupName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                if let editingGroup {
                    store.renameGroup(editingGroup, to: groupName)
                } else if let group = store.addGroup(groupName) {
                    selectPlannerPage(nil)
                    revealSidebarPages(at: .group(group))
                }
            }
        }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [UTType(filenameExtension: "md") ?? .plainText]) { result in
            do { try store.importMarkdown(from: result.get()) }
            catch { importError = error.localizedDescription }
        }
        .alert("无法导入 Markdown", isPresented: Binding(get: { !importError.isEmpty },
                                                          set: { if !$0 { importError = "" } })) {
            Button("好", role: .cancel) { importError = "" }
        } message: {
            Text(importError)
        }
        .frame(minWidth: 850, minHeight: 560)
        .background(skins.current.colors.windowBg.color)
        .tint(skins.current.colors.accent.color)
        .onAppear {
            connectWorkspace(
                store,
                { openPlannerNote($0) },
                { openWindow(id: DocumentWindow.sceneID, value: $0) },
                { openWindow(id: LocalDocumentWindow.sceneID, value: $0) }
            )
        }
        .overlay { CommandPaletteLayer(palette: commandPalette) }
        .overlay(alignment: .bottomTrailing) {
            if plannerPage == nil, editingWhiteboard == nil, let action = store.pageUndo, store.error == nil {
                let colors = skins.current.colors
                let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.lg, style: .continuous)
                HStack(spacing: 10) {
                    Text(action.message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(colors.ink.color)
                        .lineLimit(2)
                    Button("撤销") { store.undoPageChange(action.id) }
                        .buttonStyle(PrismButtonStyle(height: 26, horizontalPadding: 10, fontSize: 12))
                    Button { store.dismissPageUndo(action.id) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(colors.ink3.color)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                            .accessibilityLabel("关闭操作提示")
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(colors.canvas.color, in: shape)
                .overlay {
                    shape.strokeBorder(colors.separatorStrong.color.opacity(0.85), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .shadow(color: skins.current.metrics.panelShadow.color, radius: 16, y: 6)
                .padding(16)
            }
        }
        .task(id: store.pageUndo?.id) {
            guard let id = store.pageUndo?.id else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                store.dismissPageUndo(id)
            } catch {}
        }
        .environmentObject(commandPalette)
    }

    private func searchLocation(_ note: Note) -> String {
        ([locationName(note)] + store.ancestors(of: note.id).map(\.name)).joined(separator: " › ")
    }

    private func locationName(_ note: Note) -> String {
        locationGroup(note)?.name ?? "我的页面"
    }

    private func locationGroup(_ note: Note) -> NoteGroup? {
        let root = store.ancestors(of: note.id).first ?? note
        return store.data.groups.first { $0.id == root.groupID }
    }

    private var sidebarTopBar: some View {
        HStack(spacing: 8) {
            sidebarTabs
            Button {
                withAnimation(.easeOut(duration: 0.16)) { sidebarVisible = false }
            } label: {
                SidebarGlyph.sidebar.icon(16)
                    .foregroundStyle(skins.current.colors.ink3.color)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
            .help("隐藏侧边栏")
            .accessibilityLabel("隐藏侧边栏")
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .frame(height: 46)
        .background(WindowDragArea())
    }

    private var sidebarBackground: some View {
        let skin = skins.current
        return ZStack {
            if skin.id == Skin.creamFruit.id {
                skin.colors.sidebar.color
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .white, location: 0.085),
                            .init(color: .white, location: 0.945),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .mask {
                        HStack(spacing: 0) {
                            Color.white
                            LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 14)
                        }
                    }
            } else {
                skin.colors.sidebar.color
            }
        }
    }

    private var calendarDocumentsByDay: [Date: [Note]] {
        let notes = Dictionary(store.visibleNotes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return calendarDocumentSnapshot.reduce(into: [:]) { grouped, day in
            let visible = day.value.compactMap { notes[$0] }
            if !visible.isEmpty { grouped[day.key] = visible }
        }
    }

    private var calendarDocumentRequest: Int? {
        plannerPage == .calendar && calendarShowsDocuments ? store.calendarDocumentRevision : nil
    }

    private func refreshCalendarDocuments() async {
        guard calendarDocumentRequest != nil else { return }
        let folder = store.storageFolder
        let snapshot = await store.calendarDocumentIDs()
        guard !Task.isCancelled, store.storageFolder == folder else { return }
        calendarDocumentSnapshot = snapshot
        calendarSnapshotFolder = folder
    }

    private func selectPlannerPage(_ page: PlannerPage?) {
        guard plannerPage != page else { return }
        // The native editor keeps its scheduled save when it unmounts. Flush before
        // reopening a note so a quick round trip never reads a stale draft.
        if plannerPage == .calendar || (plannerPage == nil && page == .tasks) {
            NativeEditor.flushPendingDocuments()
        }
        plannerPage = page
    }

    private var sidebarTabs: some View {
        let colors = skins.current.colors
        let trackShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 2) {
            sidebarDestination("笔记", glyph: .notes, page: nil)
            sidebarDestination("待办", glyph: .todo, page: .tasks)
            sidebarDestination("日历", glyph: .calendar, page: .calendar)
        }
        .padding(3)
        .frame(maxWidth: .infinity)
        .background(colors.ink.color.opacity(0.045), in: trackShape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("工作区")
    }

    private func sidebarDestination(_ title: String, glyph: SidebarGlyph, page: PlannerPage?) -> some View {
        let selected = plannerPage == page
        let skin = skins.current
        let colors = skin.colors
        let useElevatedPill = skin.id == Skin.prism.id || skin.id == Skin.creamFruit.id
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        return Button { selectPlannerPage(page) } label: {
            HStack(spacing: 4) {
                glyph.icon(16)
                if selected {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
                .foregroundStyle(selected ? colors.accent.color : colors.ink3.color)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background {
                    if selected {
                        shape
                            .fill(useElevatedPill ? colors.canvas.color : colors.accentSoft.color)
                            .shadow(color: useElevatedPill ? skin.metrics.panelShadow.color.opacity(0.22) : .clear,
                                    radius: 2, y: 1)
                    }
                }
                .overlay {
                    if selected && useElevatedPill {
                        shape.strokeBorder(colors.hairline.color.opacity(0.85), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: selected))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func revealSidebarLocation(for note: Note) {
        let group = locationGroup(note)
        if let group { store.expanded.insert(group.id) }
        revealSidebarPages(at: group.map { .group($0.id) } ?? .pages)
    }

    private func revealSidebarPages(at location: SidebarLocation) {
        closeSidebarFilter()
        showArchive = false
        selectedTag = nil
        pagesExpanded = true
        sidebarVisible = true
        sidebarLocation = location
    }

    private func beginNewGroup() {
        groupName = ""
        editingGroup = nil
        showGroupEditor = true
    }

    private var sidebarScroll: some View {
        ScrollViewReader { proxy in
            GeometryReader { viewport in
                let keyword = sidebarQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if keyword.isEmpty {
                            sidebarContents
                        } else {
                            let matches = filteredNotes(matching: keyword)
                            if matches.isEmpty {
                                Text("没有标题匹配“\(keyword)”")
                                    .lineLimit(2)
                                    .font(.system(size: 12))
                                    .foregroundStyle(skins.current.colors.ink3.color)
                                    .padding(8)
                                Button("搜索标签和正文") { searchLibrary(keyword) }
                                    .buttonStyle(.link)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 8)
                            }
                            ForEach(matches) { pageButton($0, depth: 0, expandable: false) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .topLeading)
                    .background {
                        if keyword.isEmpty && !showArchive && selectedTag == nil {
                            Color.clear
                                .contentShape(Rectangle())
                                .prismContextMenu {
                                    [
                                        .item(title: "新建页面", designGlyph: .cmNewPage) {
                                            if store.add() != nil { revealSidebarPages(at: .pages) }
                                        },
                                        .item(title: "新建分组…", designGlyph: .cmNewFolder, action: beginNewGroup),
                                        .divider,
                                        .item(title: "全部展开", designGlyph: .cmExpandAll) { setSidebarExpanded(true) },
                                        .item(title: "全部收起", designGlyph: .cmCollapseAll) { setSidebarExpanded(false) }
                                    ]
                                }
                        }
                    }
                }
            }
            .onChange(of: sidebarLocation) { _, location in
                guard let location else { return }
                proxy.scrollTo(location, anchor: .top)
                sidebarLocation = nil
            }
        }
    }

    @AppStorage("sidebarLocalFilesExpanded") private var localFilesExpanded = true
    private func setSidebarExpanded(_ expanded: Bool) {
        favoritesExpanded = expanded
        pagesExpanded = expanded
        localFilesExpanded = expanded
        tagsExpanded = expanded
        if expanded {
            store.expanded = Set(store.data.groups.map(\.id))
                .union(sidebarTreePages.compactMap(\.parentID))
        } else {
            store.expanded = []
        }
    }

    private func searchLibrary(_ query: String) {
        NativeEditor.flushPendingDocuments()
        fullSearchQuery = query
        showSearch = true
    }

    private func openSearchResult() {
        fullSearchQuery = ""
        guard let result = pendingSearchResult else { return }
        pendingSearchResult = nil
        localFiles.clearSelection()
        selectPlannerPage(nil)
        store.select(result.id)
        searchJump = result.jump
    }

    private var workspaceCore: some View {
        let currentSidebarWidth = CGFloat(min(340, max(Double(SkinMetrics.sidebarMinWidth), sidebarWidth)))
        let calendarTasks = plannerPage == .calendar && calendarShowsTasks
            ? planner.tasks.filter { $0.completedAt == nil || calendarShowsCompleted } : []
        let calendarDocuments = plannerPage == .calendar && calendarShowsDocuments && calendarSnapshotFolder == store.storageFolder
            ? calendarDocumentsByDay : [:]
        return HStack(spacing: 0) {
            if sidebarVisible && editingWhiteboard == nil {
                VStack(spacing: 0) {
                    sidebarTopBar
                    sidebarSearchField
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 16)
                    if plannerPage == nil {
                        sidebarScroll
                    } else if !plannerKeyword.isEmpty {
                        plannerSearchResults
                    } else if plannerPage == .tasks {
                        PlannerSidebar(planner: planner, selectedFilter: plannerFilter,
                                       selectFilter: { plannerFilter = $0 },
                                       editList: { plannerListDraft = $0 },
                                       removeList: { plannerListToDelete = $0 })
                    } else {
                        PlannerCalendarSidebar(
                            date: $calendarDate, mode: $calendarMode, dayOnly: $calendarDayOnly,
                            showTasks: $calendarShowsTasks, showDocuments: $calendarShowsDocuments,
                            showCompleted: $calendarShowsCompleted, tasks: calendarTasks,
                            documentDays: Set(calendarDocuments.keys), recenter: { calendarJumpRequest += 1 },
                            createTask: { day in
                                guard planner.isReady else { return }
                                plannerEditedTask = PlannerTask(due: Calendar.planner.plannerDefaultStart(on: day), timed: true)
                            }
                        )
                    }
                    sidebarFooter
                }
                .frame(width: currentSidebarWidth)
                .foregroundStyle(skins.current.colors.ink2.color)
                .background { sidebarBackground }
                .overlay(alignment: .trailing) {
                    ZStack(alignment: .trailing) {
                        if !(plannerPage == nil ? skins.current.insetDocumentWorkspace : skins.current.insetWorkspace) {
                            skins.current.colors.hairline.color.frame(width: Theme.metrics.hairlineWidth)
                        }
                        Color.clear
                            .frame(width: plannerPage == .calendar ? 10 : 6)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                                    .onChanged { value in
                                        let base = dragStartWidth ?? currentSidebarWidth
                                        if dragStartWidth == nil { dragStartWidth = base }
                                        sidebarWidth = Double(min(340, max(SkinMetrics.sidebarMinWidth, base + value.translation.width)))
                                    }
                                    .onEnded { _ in dragStartWidth = nil }
                            )
                            .onHover { inside in
                                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                            }
                            .onTapGesture(count: 2) { sidebarWidth = Double(SkinMetrics.sidebarWidth) }
                            .accessibilityLabel("调整侧栏宽度")
                            .accessibilityValue("\(Int(currentSidebarWidth)) 点")
                            .accessibilityAdjustableAction { direction in
                                switch direction {
                                case .increment: sidebarWidth = Double(min(340, currentSidebarWidth + 16))
                                case .decrement: sidebarWidth = Double(max(SkinMetrics.sidebarMinWidth, currentSidebarWidth - 16))
                                @unknown default: break
                                }
                            }
                    }
                }
                .sheet(isPresented: $showTrash) { trashSheet }
            }

            Group {
                if let plannerPage {
                    PlannerView(page: plannerPage,
                                filter: $plannerFilter, listDraft: $plannerListDraft, listToDelete: $plannerListToDelete,
                                editedTask: $plannerEditedTask,
                                planner: planner, store: store, sidebarVisible: sidebarVisible,
                                showSidebar: { sidebarVisible = true }, openNote: openPlannerNote,
                                date: $calendarDate, calendarMode: $calendarMode, dayOnly: $calendarDayOnly,
                                showCompleted: $calendarShowsCompleted, showTasks: $calendarShowsTasks,
                                showDocuments: $calendarShowsDocuments, calendarTasks: calendarTasks,
                                calendarDocuments: calendarDocuments, calendarJumpRequest: calendarJumpRequest)
                        .id(store.storageFolder)
                        .task(id: calendarDocumentRequest) {
                            await refreshCalendarDocuments()
                        }
                } else if let session = localFiles.activeSession {
                    localFilePane(session)
                } else if let note = store.note(store.selected) {
                    PageView(note: note, store: store, locationName: locationName(note), searchJump: $searchJump,
                             editingWhiteboard: $editingWhiteboard,
                             openLocation: { revealSidebarLocation(for: note) },
                             chooseParent: { pageToMove = note }, selectTag: { filterTag($0) },
                             editTags: { tagsNoteID = note.id },
                             windowPinned: $windowPinned,
                             sidebarVisible: sidebarVisible,
                             toggleSidebar: {
                                 withAnimation(.easeOut(duration: 0.16)) { sidebarVisible.toggle() }
                             })
                        .id(note.id)
                } else {
                    WorkspaceEmptyState(sidebarVisible: sidebarVisible, toggleSidebar: {
                        withAnimation(.easeOut(duration: 0.16)) { sidebarVisible.toggle() }
                    }) {
                        store.addPageInCurrentGroup()
                    } importAction: {
                        showImport = true
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var workspaceModalOverlay: some View {
        if showSearch {
            WorkspaceModal(onBackgroundClick: closeSearch) { size in
                NoteSearchSheet(notes: store.visibleNotes, recent: store.recentPages, location: searchLocation,
                                initialQuery: fullSearchQuery, close: closeSearch, availableSize: size) { result in
                    pendingSearchResult = result
                    closeSearch()
                }
            }
        } else if let tagsNoteID, let note = store.note(tagsNoteID) {
            WorkspaceModal(onBackgroundClick: nil) { size in
                NoteTagsSheet(note: note, existingTags: NoteTags.all(in: store.visibleNotes),
                              availableSize: size, close: { self.tagsNoteID = nil }) { tags in
                    store.update(note.id) { $0.tags = tags.isEmpty ? nil : tags }
                }
                .id(note.id)
            }
        }
    }

    private var workspaceBottomStatus: some View {
        VStack(spacing: 0) {
            WorkspaceSaveStatus(store: store)
            if let session = localFiles.activeSession {
                LocalFileSaveStatus(session: session)
            }
        }
    }

    @ViewBuilder private func localFilePane(_ session: ExternalMarkdownSession) -> some View {
        if let note = session.store.note(session.store.selected) {
            PageView(note: note, store: session.store,
                     locationName: localFiles.breadcrumbLocation(for: session.path),
                     searchJump: .constant(nil),
                     editingWhiteboard: $editingWhiteboard,
                     openLocation: { localFilesExpanded = true },
                     chooseParent: {}, selectTag: nil, editTags: {},
                     windowPinned: $windowPinned,
                     sidebarVisible: sidebarVisible,
                     toggleSidebar: {
                         withAnimation(.easeOut(duration: 0.16)) { sidebarVisible.toggle() }
                     },
                     externalActions: ExternalPageActions(
                         url: session.url,
                         openInWindow: {
                             session.flush()
                             openWindow(id: LocalDocumentWindow.sceneID, value: session.path)
                         },
                         save: { session.flush() },
                         revealInFinder: { NSWorkspace.shared.activateFileViewerSelecting([session.url]) },
                         openRelativeLink: { relative in session.openRelativeLink(relative, inWindow: false) }
                     ))
                .id(session.path)
                .focusedSceneValue(\.localDocumentPath, session.path)
        }
    }

    private func openPlannerNote(_ id: UUID) {
        localFiles.clearSelection()
        selectPlannerPage(nil)
        store.select(id)
    }

    @ViewBuilder private var sidebarPages: some View {
        let favorites = store.visibleNotes.filter { $0.favorite == true && $0.archived != true }
        VStack(alignment: .leading, spacing: 1) {
            SidebarPrimaryHeader("收藏", glyph: .favorites, expanded: favoritesExpanded) {
                favoritesExpanded.toggle()
            }
            if favoritesExpanded {
                SidebarChildrenContainer {
                    if favorites.isEmpty {
                        SidebarEmptyRow("暂无收藏")
                    } else {
                        ForEach(favorites) { note in pageButton(note, depth: 0, expandable: false) }
                    }
                }
            }
        }
        .padding(.bottom, 2)

        VStack(alignment: .leading, spacing: 1) {
            SidebarPrimaryHeader("页面", glyph: .pages, expanded: pagesExpanded, action: {
                pagesExpanded.toggle()
            }) { hovered in
                Button {
                    showArchive = false
                    selectedTag = nil
                    closeSidebarFilter()
                    if store.add() != nil { revealSidebarPages(at: .pages) }
                } label: {
                    SidebarGlyph.plus.icon(12)
                        .foregroundStyle(skins.current.colors.ink3.color)
                        .frame(width: 22, height: 22)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
                .opacity(hovered ? 1 : 0)
                .allowsHitTesting(hovered)
                .help(shortcuts.hint("新建页面", for: .newPage))
                .accessibilityLabel("在页面中新建")
            }
            .id(SidebarLocation.pages)
            .dropDestination(for: SidebarPageDrag.self) { items, _ in dropPage(items, into: nil) }

            if pagesExpanded {
                SidebarChildrenContainer {
                    ForEach(sidebarTreeRows) { row in
                        switch row {
                        case .group(let group):
                            sidebarGroupRow(group)
                        case .page(let note, let depth, let expandable):
                            SidebarPageDropRow(note: note) { id, after in
                                NativeEditor.flushPendingDocuments()
                                return store.dropPage(id, beside: note.id, after: after)
                            } content: {
                                pageButton(note, depth: depth, expandable: expandable)
                                    .draggable(SidebarPageDrag(id: note.id))
                            }
                        }
                    }
                }
            }
        }
        .padding(.bottom, 2)
    }

    private enum SidebarTreeRow: Identifiable {
        case group(NoteGroup)
        case page(Note, depth: Int, expandable: Bool)

        var id: SidebarLocation {
            switch self {
            case .group(let group): .group(group.id)
            case .page(let note, _, _): .page(note.id)
            }
        }
    }

    private var sidebarTreePages: [Note] {
        store.visibleNotes.filter { $0.archived != true }
    }

    private var sidebarTreeRows: [SidebarTreeRow] {
        let pages = sidebarTreePages
        let roots = Dictionary(grouping: pages.filter { $0.parentID == nil }, by: \.groupID)
        let children = Dictionary(grouping: pages.filter { $0.parentID != nil }, by: \.parentID)
        var rows: [SidebarTreeRow] = []
        func append(_ notes: [Note], depth: Int) {
            for note in notes.sorted(by: { ($0.order ?? Int.max) < ($1.order ?? Int.max) }) {
                let descendants = children[note.id] ?? []
                rows.append(.page(note, depth: depth, expandable: !descendants.isEmpty))
                if store.expanded.contains(note.id) { append(descendants, depth: depth + 1) }
            }
        }
        append(roots[nil] ?? [], depth: 0)
        for group in store.data.groups {
            rows.append(.group(group))
            if store.expanded.contains(group.id) { append(roots[group.id] ?? [], depth: 1) }
        }
        return rows
    }

    private func sidebarGroupRow(_ group: NoteGroup) -> some View {
        let expanded = store.expanded.contains(group.id)
        return Button { toggle(group.id) } label: {
            HStack(spacing: 8.5) {
                SidebarGlyph.folder.icon(14.5)
                    .foregroundStyle(skins.current.colors.ink3.color.opacity(0.8))
                    .frame(width: 16)
                Text(group.name)
                    .font(.system(size: 13))
                    .foregroundStyle(skins.current.colors.ink2.color)
                    .lineLimit(1)
                Spacer(minLength: 4)
                SidebarDisclosure(expanded: expanded)
            }
            .frame(height: 31)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(SidebarItem())
        .accessibilityValue(expanded ? "已展开" : "已折叠")
        .contextMenu {
            Button("在分组中新建页面", systemImage: "doc.badge.plus") { store.add(group: group.id) }
            Button("重命名分组…", systemImage: "pencil") {
                groupName = group.name
                editingGroup = group.id
                showGroupEditor = true
            }
        }
        .dropDestination(for: SidebarPageDrag.self) { items, _ in
            dropPage(items, into: group.id)
        }
    }

    private func dropPage(_ items: [SidebarPageDrag], into group: UUID?) -> Bool {
        guard let item = items.first, store.visibleNotes.contains(where: { $0.id == item.id && $0.archived != true }) else { return false }
        NativeEditor.flushPendingDocuments()
        return store.move(item.id, to: group)
    }

    private func sidebarSection(_ title: String, count: Int? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title)
            if let count {
                Text(verbatim: String(count))
                    .monospacedDigit()
                    .foregroundStyle(skins.current.colors.ink3.color)
            }
            Spacer(minLength: 0)
        }
            .font(.system(size: SkinMetrics.sectionFont, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(skins.current.colors.ink3.color)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private var trashSheet: some View {
        let colors = skins.current.colors
        let deleted = store.data.notes.filter { $0.trashed == true }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    WorkspaceGlyph.trash.icon(15)
                        .foregroundStyle(colors.ink2.color)
                    Text("废纸篓")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(colors.ink.color)
                }
                Spacer()
                Button("完成") { showTrash = false }
                    .buttonStyle(PrismButtonStyle(prominent: true, height: 30, horizontalPadding: 14, fontSize: 12))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 14)

            if deleted.isEmpty {
                VStack(spacing: 10) {
                    WorkspaceGlyph.trash.icon(24)
                        .foregroundStyle(colors.ink3.color)
                    Text("废纸篓为空")
                        .font(.system(size: 13))
                        .foregroundStyle(colors.ink3.color)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(deleted.enumerated()), id: \.element.id) { index, note in
                            if index > 0 {
                                colors.hairline.color.frame(height: 1)
                            }
                            HStack(spacing: 12) {
                                Text(note.name)
                                    .font(.system(size: 13))
                                    .foregroundStyle(colors.ink.color)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button("恢复") { store.restore(note.id); showTrash = false }
                                    .buttonStyle(PrismButtonStyle(height: 26, horizontalPadding: 11, fontSize: 11.5))
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                        }
                    }
                    .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(colors.hairline.color, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 460, height: 300)
        .background(colors.canvas.color)
    }

    private func closeSearch() {
        showSearch = false
    }

    @ViewBuilder private var sidebarContents: some View {
        if showArchive {
            Button { showArchive = false } label: { Label("返回我的页面", systemImage: "chevron.left") }
                .buttonStyle(.plain).padding(8)
            sidebarSection("归档")
            ForEach(store.visibleNotes.filter { $0.archived == true }) { pageButton($0, depth: 0, expandable: false) }
        } else if let selectedTag {
            Button { self.selectedTag = nil } label: { Label("返回我的页面", systemImage: "chevron.left") }
                .buttonStyle(.plain).padding(8)
            let matches = NoteTags.matching(selectedTag, in: store.visibleNotes)
            sidebarSection(selectedTag, count: matches.count)
            ForEach(matches) { pageButton($0, depth: 0, expandable: false) }
        } else {
            sidebarPages
            let tags = NoteTags.all(in: store.visibleNotes)
            VStack(alignment: .leading, spacing: 1) {
                SidebarPrimaryHeader("标签", glyph: .tag, expanded: tagsExpanded) {
                    tagsExpanded.toggle()
                }
                if tagsExpanded {
                    SidebarChildrenContainer {
                        if tags.isEmpty {
                            SidebarEmptyRow("暂无标签")
                        } else {
                            ForEach(tags, id: \.self) { tag in
                                Button { filterTag(tag) } label: {
                                    HStack(spacing: 8.5) {
                                        SidebarGlyph.hash.icon(13.5)
                                            .foregroundStyle(skins.current.colors.ink3.color.opacity(0.78))
                                            .frame(width: 16)
                                        Text(tag)
                                            .font(.system(size: 13))
                                            .foregroundStyle(skins.current.colors.ink2.color)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                    }
                                    .frame(height: 31)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))))
                                .modifier(SidebarItem())
                                .help("查看带有标签「\(tag)」的笔记")
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 2)
            LocalFilesSidebar(isPlannerActive: plannerPage != nil)
                .padding(.bottom, 2)
        }
    }

    private func filterTag(_ tag: String) {
        sidebarVisible = true
        sidebarQuery = ""
        showArchive = false
        selectedTag = tag
    }

    private var sidebarFooter: some View {
        let colors = skins.current.colors
        let newPageShape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        return VStack(spacing: 0) {
            colors.hairline.color
                .frame(height: 1)
                .padding(.horizontal, 12)
            HStack(spacing: 8) {
                Button {
                    showArchive = false
                    selectedTag = nil
                    closeSidebarFilter()
                    store.addPageInCurrentGroup()
                } label: {
                    HStack(spacing: 6) {
                        SidebarGlyph.plus.icon(14)
                        Text("新建")
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(colors.accent.color)
                    .padding(.horizontal, 13)
                    .frame(height: 32)
                    .background(colors.accentSoft.color, in: newPageShape)
                    .contentShape(newPageShape)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(newPageShape)))
                .accessibilityLabel("新建页面")
                .help(shortcuts.hint("新建页面", for: .newPage))

                Spacer(minLength: 4)

                HStack(spacing: 2) {
                    SidebarDockMenu(help: "全文搜索、分组、废纸篓和导入", accessibilityLabel: "更多侧栏操作", entries: {
                        [
                            .item(title: shortcuts.hint("全文搜索…", for: .search), symbol: "magnifyingglass") { searchLibrary(sidebarQuery) },
                            .divider,
                            .item(title: "新建分组…", symbol: "folder.badge.plus", action: beginNewGroup),
                            .item(title: "废纸篓", symbol: "trash") { showTrash = true },
                            .divider,
                            .item(title: "归档", symbol: "archivebox") {
                                closeSidebarFilter()
                                showArchive = true
                            },
                            .item(title: "导入 Markdown…", symbol: "square.and.arrow.down") { showImport = true }
                        ]
                    }) {
                        SidebarGlyph.more.icon(15)
                    }

                    SidebarDockSettingsLink()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
    }

    private var sidebarSearchField: some View {
        let isPlanner = plannerPage != nil
        let label = isPlanner ? "搜索任务" : "搜索"
        let query = isPlanner ? $plannerQuery : $sidebarQuery
        let hasQuery = !query.wrappedValue.isEmpty
        let showDetails = sidebarSearchHovered || sidebarFilterFocused || hasQuery
        let colors = skins.current.colors
        let fieldShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return HStack(spacing: 8) {
            Button { sidebarFilterFocused = true } label: {
                SidebarGlyph.search.icon(14)
                    .foregroundStyle(sidebarFilterFocused ? colors.accent.color : colors.ink3.color)
                    .frame(height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            TextField(label, text: query,
                      prompt: Text(label).foregroundStyle(colors.ink3.color))
                .textFieldStyle(.plain)
                .focusEffectDisabled()
                .font(.system(size: 13))
                .foregroundStyle(colors.ink.color)
                .focused($sidebarFilterFocused)
                .onSubmit {
                    if isPlanner {
                        if let task = matchingPlannerTasks.first { openPlannerTask(task) }
                    } else {
                        let keyword = sidebarQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !keyword.isEmpty, let note = filteredNotes(matching: keyword).first {
                            store.select(note.id)
                        }
                    }
                }
                .onExitCommand(perform: clearSidebarSearch)
                .opacity(showDetails ? 1 : 0)
                .accessibilityHidden(!showDetails)
            if !hasQuery, let shortcut = shortcuts.combination(.sidebarSearch) {
                Text(shortcut.label)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(colors.ink3.color)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(colors.ink.color.opacity(0.055), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .opacity(showDetails ? 1 : 0)
                    .accessibilityHidden(true)
            } else if hasQuery {
                Button(action: clearSidebarSearch) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(colors.ink3.color)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                .accessibilityLabel("清除侧栏筛选")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(
            fieldShape.fill(
                sidebarFilterFocused
                    ? colors.canvas.color
                    : colors.ink.color.opacity(showDetails ? (sidebarSearchHovered ? 0.06 : 0.04) : 0)
            )
        )
        .overlay {
            fieldShape
                .strokeBorder(
                    sidebarFilterFocused ? colors.accent.color : .clear,
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        }
        .overlay {
            if sidebarFilterFocused {
                fieldShape
                    .inset(by: -1.5)
                    .stroke(colors.accent.color.opacity(0.22), lineWidth: 3)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active: sidebarSearchHovered = true
            case .ended: sidebarSearchHovered = false
            }
        }
        .onDisappear { sidebarSearchHovered = false }
        .animation(.easeOut(duration: 0.16), value: sidebarFilterFocused)
        .animation(.easeOut(duration: 0.14), value: sidebarSearchHovered)
    }

    private var plannerKeyword: String {
        plannerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingPlannerTasks: [PlannerTask] {
        let keyword = plannerKeyword
        guard !keyword.isEmpty else { return [] }
        return planner.tasks.filter {
            NoteSearch.matches(keyword, in: $0.title) || NoteSearch.matches(keyword, in: $0.details)
        }.sorted { $0.plannerPrecedes($1) }
    }

    private var plannerSearchResults: some View {
        let matches = matchingPlannerTasks
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if matches.isEmpty {
                    Text("没有匹配的任务")
                        .font(.system(size: 12))
                        .foregroundStyle(skins.current.colors.ink3.color)
                        .padding(8)
                }
                ForEach(matches) { task in
                    Button { openPlannerTask(task) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: task.completedAt == nil ? "circle" : "checkmark.circle")
                                .frame(width: 15)
                                .accessibilityHidden(true)
                            Text(task.title).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 12.5))
                        .modifier(SidebarItem())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(task.completedAt == nil ? task.title : "\(task.title)，已完成")
                    .disabled(!planner.isReady)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
        }
    }

    private func openPlannerTask(_ task: PlannerTask) {
        guard planner.isReady else { return }
        sidebarFilterFocused = false
        plannerEditedTask = task
    }

    private func clearSidebarSearch() {
        if plannerPage == nil {
            closeSidebarFilter()
        } else {
            plannerQuery = ""
            sidebarFilterFocused = false
        }
    }

    private func filteredNotes(matching keyword: String) -> [Note] {
        store.visibleNotes.filter { NoteSearch.matches(keyword, in: $0.name) }
    }

    private func openSidebarFilter() {
        sidebarVisible = true
        sidebarFilterFocused = true
    }

    private func closeSidebarFilter() {
        sidebarQuery = ""
        sidebarFilterFocused = false
    }

    func toggle(_ id: UUID) {
        if !store.expanded.insert(id).inserted { store.expanded.remove(id) }
    }

    func pageButton(_ note: Note, depth: Int, expandable: Bool, skin: Skin? = nil) -> some View {
        SidebarPageRow(note: note, depth: depth, expandable: expandable, skin: skin ?? skins.current,
                       store: store, selected: plannerPage == nil && localFiles.selectedPath == nil && store.selected == note.id,
                       expanded: store.expanded.contains(note.id),
                       onSelect: { openPlannerNote(note.id) },
                       onOpenWindow: {
                           NativeEditor.flushPendingDocuments()
                           openWindow(id: DocumentWindow.sceneID, value: note.id)
                       },
                       onToggle: { toggle(note.id) },
                       chooseParent: { pageToMove = note })
    }
}

private struct SidebarPageRow: View {
    let note: Note
    let depth: Int
    let expandable: Bool
    let skin: Skin
    let store: Store
    let selected: Bool
    let expanded: Bool
    let onSelect: () -> Void
    let onOpenWindow: () -> Void
    let onToggle: () -> Void
    let chooseParent: () -> Void
    @State private var hovered = false
    @FocusState private var focusedControl: RowControl?

    private enum RowControl: Hashable {
        case disclosure, menu
    }

    var body: some View {
        let colors = skin.colors
        let markerColor = selected
            ? colors.accent.color
            : colors.ink3.color.opacity(hovered ? 0.95 : 0.72)
        let showsControls = hovered || focusedControl != nil
        Button(action: onSelect) {
            HStack(spacing: 8.5) {
                (selected ? SidebarGlyph.pageActive : SidebarGlyph.page).icon(14.5)
                    .foregroundStyle(markerColor)
                    .frame(width: 16)
                Text(note.name)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? colors.ink.color : colors.ink2.color)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, CGFloat(min(6, depth)) * 11)
            .frame(height: 31)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { onOpenWindow() })
        .padding(.trailing, showsControls ? (expandable ? 40 : 20) : 0)
        .overlay(alignment: .trailing) {
            HStack(spacing: 4) {
                if expandable {
                    Button(action: onToggle) {
                        (expanded ? SidebarGlyph.chevronDown : SidebarGlyph.chevronRight).icon(11)
                            .foregroundStyle(colors.ink3.color)
                            .frame(width: 16, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focusedControl, equals: .disclosure)
                    .accessibilityLabel(expanded ? "折叠子页面" : "展开子页面")
                }
                PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
                    [
                        .item(title: "在独立窗口中打开", designGlyph: .cmWindow, action: onOpenWindow),
                        .divider
                    ] + pageMenuEntries(note, store: store, chooseParent: chooseParent)
                }) {
                    SidebarGlyph.more.icon(14)
                        .foregroundStyle(colors.ink3.color)
                        .frame(width: 18, height: 22)
                        .contentShape(Rectangle())
                }
                .focused($focusedControl, equals: .menu)
                .help("页面操作")
                .accessibilityLabel("页面操作")
            }
            .opacity(showsControls ? 1 : 0)
            .allowsHitTesting(showsControls)
        }
        .modifier(SidebarItem(selected: selected, hovered: hovered))
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .prismContextMenu {
            var items: [PrismMenuEntry] = [
                .item(title: "在独立窗口中打开", designGlyph: .cmWindow, action: onOpenWindow),
                .divider
            ]
            if expandable {
                items.append(.item(title: expanded ? "折叠子页面" : "展开子页面",
                                   designGlyph: expanded ? .cmCollapseAll : .cmExpandAll,
                                   action: onToggle))
            }
            items += pageMenuEntries(note, store: store, chooseParent: chooseParent)
            return items
        }
    }

    private var openWindowAction: some View {
        Button("在独立窗口中打开", systemImage: "macwindow", action: onOpenWindow)
    }
}

struct SidebarItem: ViewModifier {
    @ObservedObject private var skins = SkinStore.shared
    var selected = false
    /// 行自己已经跟踪了悬停时传进来，省掉一层重复的 hit test。
    var hovered: Bool? = nil
    @State private var localHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isHovered = hovered ?? localHovered
        let skin = skins.current
        let isPrism = skin.id == Skin.prism.id
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        content
            .padding(.horizontal, 9)
            .frame(minHeight: 31)
            .foregroundStyle(selected ? skin.colors.ink.color : skin.colors.ink2.color)
            .background {
                shape
                    .fill(selected ? (isPrism ? skin.colors.canvas.color : skin.colors.accentSoft.color)
                          : (isHovered ? skin.colors.ink.color.opacity(0.045) : .clear))
                    .shadow(color: (selected && isPrism) ? skin.metrics.panelShadow.color.opacity(0.20) : .clear,
                            radius: 3, y: 1)
            }
            .overlay {
                if selected && isPrism {
                    shape
                        .strokeBorder(skin.colors.hairline.color.opacity(0.9), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
            }
            .onHover { if hovered == nil { localHovered = $0 } }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
            .animation(reduceMotion ? nil : skin.type.motion, value: selected)
    }
}

private struct SidebarPageDropRow<Content: View>: View {
    let note: Note
    let drop: (UUID, Bool) -> Bool
    @ViewBuilder let content: () -> Content
    @ObservedObject private var skins = SkinStore.shared
    @State private var targeted = false

    var body: some View {
        content()
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: skins.current.metrics.itemRadius)
                        .strokeBorder(skins.current.colors.accent.color)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: SidebarPageDrag.self) { items, location in
                guard let item = items.first, item.id != note.id else { return false }
                return drop(item.id, location.y >= skins.current.metrics.sidebarItemHeight / 2)
            } isTargeted: { targeted = $0 }
    }
}

@MainActor private func pageMenuEntries(_ note: Note, store: Store, chooseParent: @escaping () -> Void) -> [PrismMenuEntry] {
    let siblings = store.siblings(parent: note.parentID, group: note.groupID)
    let index = siblings.firstIndex { $0.id == note.id }
    let groupItems: [PrismMenuEntry] = [
        .item(title: "我的页面", designGlyph: .doc, checked: note.groupID == nil && note.parentID == nil) {
            store.move(note.id, to: nil)
        }
    ] + store.data.groups.map { group in
        .item(title: group.name, designGlyph: .folder, checked: note.groupID == group.id && note.parentID == nil) {
            store.move(note.id, to: group.id)
        }
    }
    return [
        .item(title: "新建子页面", designGlyph: .cmSubpage, keyEquivalent: "n", modifiers: [.command, .shift]) {
            store.add(parent: note.id)
        },
        .item(title: note.favorite == true ? "取消收藏" : "收藏页面",
              designGlyph: note.favorite == true ? .cmStarFill : .cmStar,
              keyEquivalent: "d", modifiers: [.command, .shift]) {
            store.toggleFavorite(note.id)
        },
        .submenu(title: "移动到分组", designGlyph: .folder, items: groupItems),
        .item(title: "移到父页面…", designGlyph: .cmParent, action: chooseParent),
        .item(title: note.archived == true ? "取消归档" : "归档",
              designGlyph: .cmArchive) {
            store.update(note.id) { $0.archived = note.archived == true ? nil : true }
        },
        .item(title: "上移", designGlyph: .cmUp, enabled: index != nil && index != 0) {
            store.reorder(note.id, by: -1)
        },
        .item(title: "下移", designGlyph: .cmDown, enabled: index != nil && index != siblings.count - 1) {
            store.reorder(note.id, by: 1)
        },
        .divider,
        .item(title: "移到废纸篓", designGlyph: .cmTrash, destructive: true) {
            store.trash(note.id)
        }
    ]
}

@MainActor @ViewBuilder private func pageActions(_ note: Note, store: Store, chooseParent: @escaping () -> Void) -> some View {
    Button("新建子页面", systemImage: "doc.badge.plus") { store.add(parent: note.id) }
    Button(note.favorite == true ? "取消收藏" : "收藏页面", systemImage: note.favorite == true ? "star.slash" : "star") {
        store.toggleFavorite(note.id)
    }
    Menu("移动到分组", systemImage: "folder") {
        Button("我的页面", systemImage: "doc.on.doc") { store.move(note.id, to: nil) }
        ForEach(store.data.groups) { group in
            Button(group.name, systemImage: "folder") { store.move(note.id, to: group.id) }
        }
    }
    Button("移到父页面…", systemImage: "arrow.turn.up.right", action: chooseParent)
    Button(note.archived == true ? "取消归档" : "归档", systemImage: note.archived == true ? "tray.and.arrow.up" : "archivebox") {
        store.update(note.id) { $0.archived = note.archived == true ? nil : true }
    }
    let siblings = store.siblings(parent: note.parentID, group: note.groupID)
    let index = siblings.firstIndex { $0.id == note.id }
    Button("上移", systemImage: "arrow.up") { store.reorder(note.id, by: -1) }
        .disabled(index == nil || index == 0)
    Button("下移", systemImage: "arrow.down") { store.reorder(note.id, by: 1) }
        .disabled(index == nil || index == siblings.count - 1)
    Divider()
    Button("移到废纸篓", systemImage: "trash", role: .destructive) { store.trash(note.id) }
}

struct PageView: View {
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    let note: Note
    @ObservedObject var store: Store
    let locationName: String?
    @Binding var searchJump: EditorRequest?
    @Binding var editingWhiteboard: PageRow?
    let openLocation: () -> Void
    let chooseParent: () -> Void
    let selectTag: ((String) -> Void)?
    let editTags: () -> Void
    var openDocument: ((UUID) -> Void)?
    @Binding var windowPinned: Bool
    var sidebarVisible: Bool = true
    var toggleSidebar: (() -> Void)? = nil
    var finishExternalEditing: (() -> Void)? = nil
    var externalActions: ExternalPageActions? = nil
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("widePages") private var widePages = false
    @AppStorage("editorTypeface") private var typeface = EditorTypeface.pingFang
    @State private var focusedCell: UUID?
    @State private var focusedCodeRow: UUID?
    @FocusState private var selectedColumnRow: UUID?
    @StateObject private var columnDragBounds = ColumnDragBounds()
    @State private var image: ImagePreview?
    @State private var assistantSession: EditorSession?
    @State private var showAssistantSetup = false
    @State private var assistantModelEditor: AIModelEditorContext?
    @State private var assistantCompact = false
    @State private var assistantPlacement = AssistantPlacement.bottom
    @State private var assistantFrame: CGRect?
    @StateObject private var formatBrush = SelectionFormatBrush()
    @StateObject private var standaloneAssistant = EditorSession()
    @State private var lastEditedCell: UUID?
    @State private var tableEditor: PageTextView?
    @State private var tableColumnCount = 0
    @State private var request: EditorRequest?
    @State private var headings: [UUID: [PageHeading]] = [:]
    @State private var headingPositions: [UUID: [Int: HeadingPosition]] = [:]
    @State private var collapsedHeadings: Set<OutlineEntry> = []
    @State private var foldControlsVersion = 0
    @State private var rowTops: [UUID: CGFloat] = [:]
    @State private var plannerTaskStatus = ""
    @State private var scrollOffset: CGFloat = 0
    @State private var lastRowTop: CGFloat = 0
    @State private var tagRowHeight: CGFloat = Self.tagHeight
    @State private var pageHeaderHovered = false
    @State private var editingTitle = false
    @State private var editorFocused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outlineHovered = false
    @State private var outlinePaused = false
    @AppStorage("pageOutlinePinned") private var outlinePinned = false
    @FocusState private var titleFocused: Bool

    var body: some View {
        GeometryReader { viewport in
            let assistantWidth = min(356, max(296, viewport.size.width * 0.25))
            let docked = assistantSession != nil && !assistantCompact
                && assistantPlacement == .right
                && viewport.size.width >= 860
            let paneHeight = viewport.size.height
            let useSheet = skins.current.insetDocumentWorkspace
            let sheetShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            let leadingSheetPad: CGFloat = (useSheet && (!sidebarVisible || locationName == nil)) ? 8 : 0
            let trailingSheetPad: CGFloat = useSheet ? 8 : 0
            let verticalInset: CGFloat = useSheet ? 16 : 0
            HStack(spacing: useSheet ? 8 : 0) {
                VStack(spacing: 0) {
                    sheetHeader
                    skins.current.colors.hairline.color.frame(height: 1)
                    readingPane()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if useSheet {
                        sheetShape
                            .fill(skins.current.colors.canvas.color)
                            .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.28), radius: 10, y: 2)
                            .overlay {
                                sheetShape
                                    .strokeBorder(skins.current.colors.hairline.color, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                    } else {
                        skins.current.colors.canvas.color
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: useSheet ? 12 : 0, style: .continuous))
                .frame(width: max(0, viewport.size.width - (docked ? assistantWidth + (useSheet ? 16 : 10) : 0) - leadingSheetPad - (docked ? 0 : trailingSheetPad)),
                       height: max(0, paneHeight - verticalInset))
                .padding(.top, useSheet ? 8 : 0)
                .padding(.bottom, useSheet ? 8 : 0)
                .padding(.leading, leadingSheetPad)
                .padding(.trailing, (useSheet && !docked) ? 8 : 0)
                if let assistantSession, docked {
                    CornerAssistantChat(
                        session: assistantSession,
                        placement: $assistantPlacement,
                        viewport: CGSize(width: assistantWidth, height: max(0, paneHeight - (useSheet ? 16 : 10))),
                        docked: true,
                        close: closeAssistant
                    )
                    .id("dock-\(ObjectIdentifier(assistantSession))")
                    .frame(width: assistantWidth, height: max(0, paneHeight - (useSheet ? 16 : 10)))
                    .padding(.top, useSheet ? 8 : 0)
                    .padding(.trailing, useSheet ? 8 : 10)
                    .padding(.bottom, useSheet ? 8 : 10)
                }
            }
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                if let assistantSession, !docked {
                    if assistantCompact {
                        CompactAssistantChat(session: assistantSession, expand: { assistantCompact = false },
                                             close: closeAssistant)
                            .frame(width: min(260, max(1, viewport.size.width - 24)))
                            .padding(16)
                    } else {
                        FloatingAssistantChat(session: assistantSession, placement: $assistantPlacement,
                                              savedFrame: $assistantFrame, viewport: viewport.size,
                                              close: closeAssistant)
                            .id(ObjectIdentifier(assistantSession))
                    }
                }
            }
        }
        .onChange(of: assistantPlacement) { _, _ in assistantFrame = nil }
        .clipped()
        .background(skins.current.colors.windowBg.color)
        .overlay(alignment: .top) {
            if formatBrush.isActive {
                HStack(spacing: 10) {
                    Label("选择要套用格式的文字", systemImage: "paintbrush")
                    Button("取消") { formatBrush.cancel() }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
                .foregroundStyle(skins.current.colors.ink.color)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(skins.current.colors.raised.color, in: Capsule())
                .overlay { Capsule().strokeBorder(skins.current.colors.hairline.color).allowsHitTesting(false) }
                .padding(.top, Self.documentTopInset - 10)
            }
        }
        .overlay(alignment: .bottom) { plannerTaskFeedback }
        .overlay {
            Button(action: toggleAssistant) { EmptyView() }
                .keyboardShortcut(shortcuts.keyboardShortcut(.assistant))
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .navigationTitle(locationName.map { ([$0] + parentPages.map(\.name) + [note.name]).joined(separator: " › ") }
            ?? note.name)
        .focusedSceneValue(\.documentID, note.id)
        .task(id: searchJump) {
            guard let searchJump,
                  note.rows?.contains(where: { $0.cells.contains { $0.id == searchJump.cell } }) == true else { return }
            if case .jump(let range) = searchJump.action,
               headingFolds.hides(range.location, in: searchJump.cell) {
                collapsedHeadings.removeAll()
                DispatchQueue.main.async { request = searchJump }
            } else {
                request = searchJump
            }
            self.searchJump = nil
        }
        .onDisappear { standaloneAssistant.deactivate() }
        .alert("先配置 AI 模型", isPresented: $showAssistantSetup) {
            Button("立即配置") {
                assistantModelEditor = AIModelEditorContext(endpoint: nil, initialSettings: AIModelSettings.current())
            }
            .keyboardShortcut(.defaultAction)
            Button("取消", role: .cancel) {}
        } message: {
            Text("选择云端模型后，请填写服务商提供的 API Key。使用本地模型时，API Key 可选。")
        }
        .sheet(item: $assistantModelEditor) { context in
            AIModelEditor(context: context)
        }
        .sheet(item: $image) { ImagePreviewSheet(preview: $0) }
        .disabled(editingWhiteboard != nil)
        .allowsHitTesting(editingWhiteboard == nil)
        .accessibilityHidden(editingWhiteboard != nil)
        .overlay {
            if let row = editingWhiteboard, let board = row.whiteboard {
                WhiteboardEditor(board: board) { updated in
                    store.update(note.id) { page in
                        guard let index = page.rows?.firstIndex(where: { $0.id == row.id }) else { return }
                        page.rows?[index].whiteboard = updated
                    }
                } close: {
                    store.flush()
                    editingWhiteboard = nil
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.colors.canvas.color)
                .id(row.id)
            }
        }
    }

    private static let documentTopInset: CGFloat = 42
    private static let outlineInset: CGFloat = 16
    private static let outlineGap: CGFloat = 16
    private static let readingPaneMargin: CGFloat = 22
    private static let standardEditorWidth: CGFloat = 700
    private static let toolbarLeadingInset: CGFloat = 4
    private static let toolbarTrailingInset: CGFloat = 2

    private func readingPane() -> some View {
        ScrollViewReader { scroll in
            GeometryReader { viewport in
                let folds = headingFolds
                let outlineEntries = entries(folds: folds)
                let current = currentEntry(folds: folds)
                let outlineWidth = min(OutlineRail.panelWidth, viewport.size.width * 0.35)
                let dockWidth = outlinePinned ? Self.outlineInset + outlineWidth + Self.outlineGap : 0
                let editorViewport = CGSize(width: max(0, viewport.size.width - dockWidth), height: viewport.size.height)
                let outlineBand: CGFloat = outlinePinned || outlineEntries.isEmpty
                    ? 0
                    : Self.outlineInset + OutlineRail.laneWidth
                let readingWidth = max(0, editorViewport.width - outlineBand)
                let sideMargin: CGFloat = readingWidth < 600 ? 16 : Self.readingPaneMargin
                let minLeftGap = EditorCell.gutterWidth + (outlineBand > 0 ? Self.outlineGap : max(0, sideMargin - 14))
                let symmetricMax = max(0, readingWidth - 2 * minLeftGap)
                let asymmetricMax = max(0, readingWidth - minLeftGap - sideMargin)
                let useAsymmetric = symmetricMax < min(pageWidth, 440)
                let documentWidth = min(pageWidth, useAsymmetric ? asymmetricMax : symmetricMax)
                let extraLeft: CGFloat = useAsymmetric ? max(0, minLeftGap - sideMargin) : 0
                let contentWidth = max(0, readingWidth - extraLeft)
                pageScrollView(viewport: CGSize(width: contentWidth, height: editorViewport.height),
                               documentWidth: documentWidth, folds: folds)
                    .padding(.leading, dockWidth + outlineBand + extraLeft)
                    .overlay(alignment: outlinePinned ? .topLeading : .leading) {
                        if outlinePinned || !outlineEntries.isEmpty {
                            OutlineRail(entries: outlineEntries,
                                        current: outlinePinned ? (scrollOffset <= 1 ? nil : current) : (current ?? outlineEntries.first?.id),
                                        expanded: outlineHovered && !outlinePaused,
                                        pinned: outlinePinned, pageTitle: note.name,
                                        width: outlinePinned ? outlineWidth : OutlineRail.panelWidth,
                                        availableHeight: viewport.size.height - (outlinePinned ? Self.documentTopInset : 0),
                                        onTogglePinned: {
                                            outlineHovered = false
                                            outlinePaused = true
                                            outlinePinned.toggle()
                                        },
                                        onJumpToTop: { scroll.scrollTo(note.id, anchor: .top) },
                                        onHover: { inside in
                                            outlineHovered = inside
                                            if inside { outlinePaused = false }
                                        },
                                        onDismiss: noteTyping,
                                        onJump: jump)
                                .padding(.top, outlinePinned ? Self.documentTopInset : 0)
                                .padding(.leading, Self.outlineInset)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: outlineHovered)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let tagHeight: CGFloat = 21
    private static let tagLineSpacing: CGFloat = 5

    private var isEditingPage: Bool { editingTitle || editorFocused }

    private var pageHeader: some View {
        let showDetails = pageHeaderHovered && !isEditingPage
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                pageTitle
                    .frame(maxWidth: .infinity, alignment: .leading)
                pageTitleActions
            }
            .padding(.trailing, 3)
            VStack(alignment: .leading, spacing: 5) {
                pageTags
                pageMetadata
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(showDetails ? 1 : 0)
            .allowsHitTesting(showDetails)
            .accessibilityHidden(!showDetails)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 14)
        .contentShape(Rectangle())
        .onHover { pageHeaderHovered = $0 }
        .padding(.horizontal, SkinMetrics.editorTextInset)
    }

    private var pageTags: some View {
        ScrollView(.vertical) {
            TagWrapLayout(spacing: 6, lineSpacing: Self.tagLineSpacing) {
                ForEach(note.tags ?? [], id: \.self) { tag in
                    Button {
                        if let selectTag { selectTag(tag) }
                        else { editTags() }
                    } label: {
                        Text(tag)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.colors.accent.color)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: Self.tagHeight)
                            .background(Theme.colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(selectTag == nil ? "编辑标签" : "按标签「\(tag)」筛选")
                    .contextMenu { Button("编辑标签…", systemImage: "tag") { editTags() } }
                }
                Button { editTags() } label: {
                    Label("添加标签", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.colors.ink3.color)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(height: Self.tagHeight)
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Theme.colors.separatorStrong.color,
                                              style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
                                .allowsHitTesting(false)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { tagRowHeight = $0 }
        }
        .frame(height: min(3 * Self.tagHeight + 2 * Self.tagLineSpacing, max(Self.tagHeight, tagRowHeight)))
    }

    private func pageScrollView(viewport: CGSize, documentWidth: CGFloat, folds: HeadingFoldLayout) -> some View {
        let children = store.siblings(parent: note.id, group: nil)
        let rows = note.rows ?? []
        let visibleRows = rows.filter { !folds.hiddenRows.contains($0.id) }
        return ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !store.isExternal { pageHeader }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            let hidden = folds.hiddenRows.contains(row.id)
                            let isLastRow = row.id == visibleRows.last?.id
                            Group {
                                if let code = row.codeBlock {
                                    CodeBlockView(code: code, focusOnMount: focusedCodeRow == row.id,
                                                  didFocus: { focusedCodeRow = nil; noteTyping() },
                                                  updateText: { value in
                                                      updateCodeBlock(row.id) { $0.text = value }
                                                      noteTyping()
                                                  },
                                                  updateLanguage: { value in updateCodeBlock(row.id) { $0.language = value } },
                                                  remove: { store.deleteCodeRow(row.id, from: note.id, undoManager: NSApp.keyWindow?.undoManager) })
                                        .padding(.horizontal, SkinMetrics.editorTextInset)
                                } else if let board = row.whiteboard {
                                    WhiteboardBlock(
                                        board: board,
                                        preview: row.whiteboardPreview ?? WhiteboardPreviewSettings(),
                                        availableWidth: max(0, documentWidth - 2 * SkinMetrics.editorTextInset),
                                        edit: {
                                            NativeEditor.flushPendingDocuments()
                                            editingWhiteboard = row
                                        },
                                        updatePreview: { preview in
                                            store.update(note.id) { page in
                                                guard let index = page.rows?.firstIndex(where: { $0.id == row.id }) else { return }
                                                page.rows?[index].whiteboardPreview = preview
                                            }
                                        },
                                        remove: { removeWhiteboard(row.id) }
                                    )
                                } else if row.cells.count > 1 {
                                    PageColumns(spacing: 0) {
                                        ForEach(Array(row.cells.enumerated()), id: \.element.id) { column, cell in
                                            cellContent(cell, row: row, column: column,
                                                        isLastRow: isLastRow, children: children, height: viewport.height, folds: folds)
                                                .background(column.isMultiple(of: 2) ? skins.current.colors.raised.color.opacity(0.75) : skins.current.colors.canvas.color)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(selectedColumnRow == row.id ? skins.current.colors.accent.color
                                                          : skins.current.colors.hairline.color,
                                                          lineWidth: selectedColumnRow == row.id ? 2 : 1)
                                            .allowsHitTesting(false)
                                    }
                                    .background {
                                        if !hidden {
                                            ColumnDragAnchor { columnDragBounds.register($0, for: row.id) }
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .padding(.horizontal, SkinMetrics.editorTextInset)
                                    .focusable()
                                    .focusEffectDisabled()
                                    .focused($selectedColumnRow, equals: row.id)
                                    .onDeleteCommand {
                                        if selectedColumnRow == row.id { deleteColumns(row.id) }
                                    }
                                    .onKeyPress(keys: [.delete, .deleteForward, KeyEquivalent("\u{8}")]) { _ in
                                        guard selectedColumnRow == row.id else { return .ignored }
                                        deleteColumns(row.id)
                                        return .handled
                                    }
                                    .onKeyPress(.escape) {
                                        selectedColumnRow = nil
                                        return .handled
                                    }
                                } else {
                                    PageColumns(spacing: 0) {
                                        ForEach(Array(row.cells.enumerated()), id: \.element.id) { column, cell in
                                            cellContent(cell, row: row, column: column,
                                                        isLastRow: isLastRow, children: children, height: viewport.height, folds: folds)
                                        }
                                    }
                                }
                            }
                            .padding(.top, row.cells.count > 1 ? 7 : 0)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                geometry.frame(in: .named("pageBody")).minY
                            } action: { top in
                                if rowTops[row.id] != top { rowTops[row.id] = top }
                                if isLastRow, lastRowTop != top { lastRowTop = top }
                            }
                            .overlay(alignment: .topTrailing) {
                                if row.cells.count > 1 {
                                    columnMenu(row.id)
                                        .padding(3).offset(x: -10, y: -22)
                                }
                            }
                            .padding(.top, row.id == visibleRows.first?.id ? 0 : SkinMetrics.blockGap)
                            .frame(height: hidden ? 0 : nil)
                            .opacity(hidden ? 0 : 1)
                            .allowsHitTesting(!hidden)
                            .accessibilityHidden(hidden)
                        }
                        if !children.isEmpty {
                            Divider().padding(.top, SkinMetrics.blockGap + 10)
                            ForEach(children) { child in
                                Button { navigate(to: child.id) } label: { Label { Text(child.name) } icon: { WorkspaceGlyph.page.icon() } }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).padding(.top, SkinMetrics.blockGap)
                            }
                        }
                    }
                }
                .frame(width: documentWidth, alignment: .leading)
                .coordinateSpace(name: "pageBody")
                .padding(.top, Self.documentTopInset)
                .padding(.bottom, children.isEmpty ? 28 : 44)
                .frame(width: viewport.width, alignment: .top)
                .id(note.id)
                .background {
                    ScrollOffsetObserver(initialOffset: locationName != nil && searchJump == nil ? store.readingOffset(for: note.id) : nil) { offset in
                        if abs(offset - scrollOffset) > 0.5 { scrollOffset = offset }
                        if locationName != nil { store.rememberReadingOffset(offset, for: note.id) }
                    }
                    .frame(width: 0, height: 0)
                }
        }
    }

    private func columnMenu(_ id: UUID) -> some View {
        PrismMenuButton(edge: .bottom, alignTrailing: true, entries: {
            [
                .item(title: "合并为正文", symbol: "rectangle.compress.vertical") { flatten(id) },
                .divider,
                .item(title: "删除分栏", symbol: "trash", destructive: true) { deleteColumns(id) }
            ]
        }) {
            WorkspaceGlyph.more.icon(14)
                .foregroundStyle(skins.current.colors.ink3.color)
                .frame(width: 24, height: 20)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("分栏选项")
    }

    private func deleteColumns(_ id: UUID) {
        store.deleteColumnRow(id, from: note.id, undoManager: NSApp.keyWindow?.undoManager)
        selectedColumnRow = nil
    }

    @ViewBuilder private var pageTitleActions: some View {
        if let parent = parentPages.last {
            PageTitleActions(parentName: parent.name) { navigate(to: parent.id) }
        }
    }

    private var pageMoreMenu: some View {
        PageMoreMenu {
            if let externalActions {
                var items: [PrismMenuEntry] = [WindowPinning.menuEntry($windowPinned)]
                if let openInWindow = externalActions.openInWindow {
                    items.append(.item(title: "在独立窗口中打开", designGlyph: .cmWindow, action: openInWindow))
                }
                items.append(.item(title: "复制文件路径", symbol: "doc.on.doc") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(externalActions.url.path, forType: .string)
                })
                items.append(.item(title: "在访达中显示", symbol: "folder", action: externalActions.revealInFinder))
                items.append(.divider)
                items.append(.item(title: "保存", symbol: "square.and.arrow.down",
                                   keyEquivalent: "s", modifiers: [.command], action: externalActions.save))
                return items
            }
            var items: [PrismMenuEntry] = [WindowPinning.menuEntry($windowPinned), .divider]
            items.append(.item(title: "编辑标签…", symbol: "tag", action: editTags))
            if !parentPages.isEmpty {
                items.append(.submenu(title: "转到父页面", symbol: "arrow.uturn.left", items: parentPages.map { parent in
                    .item(title: parent.name, symbol: "doc.text") { navigate(to: parent.id) }
                }))
            }
            items.append(.divider)
            items.append(contentsOf: pageMenuEntries(note, store: store, chooseParent: chooseParent))
            return items
        }
    }

    private var pageTitle: some View {
        let typography = skins.current.type
        let titleFont = Font(typeface.font(size: typography.titleSize, weight: typography.titleWeight.fontWeight))
        return Group {
            if editingTitle {
                TextField("无标题", text: Binding(get: { note.title }, set: { title in
                    store.update(note.id) { $0.title = title }
                }))
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .onAppear {
                    DispatchQueue.main.async {
                        if editingTitle { titleFocused = true }
                    }
                }
                .onChange(of: titleFocused) { _, focused in
                    if !focused { editingTitle = false }
                }
                .background {
                    TitleReturnHandler { title in
                        guard editingTitle, titleFocused else { return false }
                        finishTitleEditing(committing: title)
                        return true
                    }
                }
                .onSubmit { finishTitleEditing() }
            } else {
                Button {
                    noteTyping()
                    editingTitle = true
                } label: {
                    Text(note.title.isEmpty ? "无标题" : note.title)
                        .foregroundStyle(note.title.isEmpty ? Theme.colors.ink3.color : Theme.colors.ink.color)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .font(titleFont)
        .tracking(typography.titleSize * typography.tracking)
        .foregroundStyle(Theme.colors.ink.color)
    }

    private var pageWidth: CGFloat {
        widePages ? SkinMetrics.widePage : min(Self.standardEditorWidth, skins.current.metrics.pageWidth)
    }

    private var pageMetadata: some View {
        HStack(spacing: 6) {
            Text("\(savedWordCount) 字")
            if let date = store.modificationDate(for: note.id) {
                Text("·")
                Text("更新于 \(date.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        .font(.system(size: Theme.type.meta))
        .foregroundStyle(Theme.colors.ink3.color)
        .frame(height: Theme.type.meta + 4, alignment: .leading)
        .allowsHitTesting(false)
    }

    private var savedWordCount: Int {
        (note.rows ?? []).reduce(0) { total, row in
            total + (row.codeBlock.map { WordCount.count($0.text) } ?? row.cells.reduce(0) { $0 + WordCount.count($1.content) })
        }
    }

    private func finishTitleEditing(committing title: String? = nil) {
        guard editingTitle else { return }
        if let title, store.note(note.id)?.title != title {
            store.update(note.id) { $0.title = title }
        }
        editingTitle = false
        titleFocused = false
        guard let cell = note.rows?.first?.cells.first else { return }
        // Let SwiftUI remove the title field before the native body editor takes focus.
        DispatchQueue.main.async {
            if !editingTitle { request = EditorRequest(cell: cell.id, action: .focusStart) }
        }
    }

    /// 集成在浮纸文档顶部的 48pt 页眉（面包屑 / 独立窗口标题 + 表格上下文 + Prism AI + 星标 + 更多）。
    private var sheetHeader: some View {
        let colors = skins.current.colors
        let needsTrafficClearance = !sidebarVisible || locationName == nil
        return HStack(spacing: 10) {
            if !sidebarVisible, let toggleSidebar {
                Button(action: toggleSidebar) {
                    WorkspaceGlyph.sidebar.icon(15)
                        .foregroundStyle(colors.ink2.color)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
                .help("显示侧边栏")
                .accessibilityLabel("显示侧边栏")
            }

            if let locationName {
                PageBreadcrumb(locationName: locationName, parents: parentPages, current: note.name,
                               openLocation: openLocation, open: navigate)
            } else {
                Text(note.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(colors.ink.color)
                    .lineLimit(1)
            }
            if windowPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(colors.accent.color)
                    .frame(width: 20, height: 20)
                    .background(colors.accentSoft.color, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .help("已置顶")
                    .accessibilityLabel("已置顶")
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                assistantButton
                if let finishExternalEditing {
                    Button("完成编辑", action: finishExternalEditing)
                } else if externalActions != nil {
                    pageMoreMenu
                } else {
                    favoriteButton
                    pageMoreMenu
                }
            }
        }
        .padding(.leading, needsTrafficClearance ? 78 : 20)
        .padding(.trailing, 16)
        .frame(height: 48)
        .background(WindowDragArea())
    }

    private var favoriteButton: some View {
        let colors = skins.current.colors
        let isFavorite = note.favorite == true
        let label = isFavorite ? "取消收藏" : "收藏页面"
        return Button { store.toggleFavorite(note.id) } label: {
            Group {
                if isFavorite {
                    WorkspaceGlyph.starFilled.icon(15)
                } else {
                    WorkspaceGlyph.star.icon(15)
                }
            }
            .foregroundStyle(isFavorite ? SkinColors.starColor : colors.ink2.color)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))))
        .accessibilityLabel(label)
        .help(label)
    }

    private var assistantButton: some View {
        let colors = skins.current.colors
        let isOpen = assistantSession != nil
        let background = isOpen ? colors.accentSoft : colors.accent
        let glyph = isOpen ? colors.accent.color : colors.accentInk
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        return Button(action: toggleAssistant) {
            WorkspaceGlyph.ai.icon(15)
                .foregroundStyle(glyph)
                .frame(width: 28, height: 28)
                .background {
                    if isOpen {
                        shape.fill(background.color)
                            .overlay { shape.strokeBorder(colors.accent.color.opacity(0.28), lineWidth: 1) }
                    } else {
                        shape.fill(background.color)
                            .shadow(color: colors.accent.color.opacity(0.28), radius: 6, y: 2)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape)))
        .accessibilityLabel(isOpen ? "收起 AI 助手" : "问 AI")
        .help(shortcuts.hint(isOpen ? "收起 AI 助手" : "问 AI", for: .assistant))
    }

    private var parentPages: [Note] { store.ancestors(of: note.id) }

    private func navigate(to id: UUID) {
        NativeEditor.flushPendingDocuments()
        if let openDocument { openDocument(id) }
        else { store.select(id) }
    }

    private func toggleAssistant() {
        if assistantSession != nil {
            if assistantCompact { assistantCompact = false }
            else { closeAssistant() }
            return
        }
        do {
            let endpoint = try AIModelSettings.current().endpoint()
            _ = try endpoint.requestKey()
        } catch {
            showAssistantSetup = true
            return
        }
        let cells = (note.rows ?? []).flatMap(\.cells)
        if let cell = cells.first(where: { $0.id == lastEditedCell }) ?? cells.first {
            request = EditorRequest(cell: cell.id, action: .ask)
        } else {
            standaloneAssistant.startStandaloneChat()
            setPanel(standaloneAssistant, active: true)
        }
    }

    private func closeAssistant() {
        guard let assistantSession else { return }
        assistantSession.dismiss(restoreFocus: !assistantCompact)
        setPanel(assistantSession, active: false)
    }

    private var headingFolds: HeadingFoldLayout {
        HeadingFoldLayout(rows: note.rows ?? [], headings: headings, collapsed: collapsedHeadings)
    }

    private func entries(folds: HeadingFoldLayout) -> [OutlineEntry] {
        (note.rows ?? []).flatMap { row in
            row.cells.flatMap { cell in
                (headings[cell.id] ?? []).compactMap { heading in
                    let entry = OutlineEntry(cell: cell.id, heading: heading)
                    return heading.level <= 3 && !folds.hides(entry) ? entry : nil
                }
            }
        }
    }

    private func currentEntry(folds: HeadingFoldLayout) -> OutlineEntry.ID? {
        let limit = scrollOffset + 72
        var current: OutlineEntry.ID?
        for row in note.rows ?? [] where !folds.hiddenRows.contains(row.id) {
            let rowTop = rowTops[row.id] ?? 0
            for cell in row.cells {
                for heading in (headings[cell.id] ?? []) where heading.level <= 3 {
                    let entry = OutlineEntry(cell: cell.id, heading: heading)
                    if !folds.hides(entry), let position = headingPositions[cell.id]?[heading.range.location],
                       rowTop + position.top <= limit {
                        current = entry.id
                    }
                }
            }
        }
        return current
    }

    private func toggleHeadingFold(_ heading: PageHeading, in cell: UUID) {
        NativeEditor.flushPendingDocuments()
        let entry = OutlineEntry(cell: cell, heading: heading)
        if !collapsedHeadings.insert(entry).inserted { collapsedHeadings.remove(entry) }
        noteTyping()
    }

    @ViewBuilder private var plannerTaskFeedback: some View {
        if !plannerTaskStatus.isEmpty {
            Text(plannerTaskStatus)
                .font(.callout)
                .foregroundStyle(Theme.colors.ink.color)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.colors.hairline.color) }
                .padding(.bottom, 16)
                .allowsHitTesting(false)
                .task(id: plannerTaskStatus) {
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { plannerTaskStatus = "" }
                }
        }
    }

    private func cellContent(_ cell: PageText, row: PageRow, column: Int, isLastRow: Bool,
                             children: [Note], height: CGFloat, folds: HeadingFoldLayout) -> some View {
        let single = row.cells.count == 1
        let hasColumnsAbove = single && (note.rows ?? []).prefix { $0.id != row.id }.contains {
            $0.cells.count > 1 && !folds.hiddenRows.contains($0.id)
        }
        let bottomSpace: CGFloat = single && isLastRow ? 160 : 0
        let minimumHeight: CGFloat = single && isLastRow && children.isEmpty
            ? max(0, height - Self.documentTopInset - lastRowTop) : 0
        return EditorCell(cell: cell, formatBrush: formatBrush, focusOnMount: focusedCell == cell.id, permitsColumns: single,
                          immediateSnapshot: store.isExternal,
                          bottomWritingSpace: bottomSpace,
                          minimumWritingHeight: minimumHeight,
                          fillsBlankSpace: !single || bottomSpace > 0,
                          columnRowID: single ? nil : row.id,
                          backspaceFromEmptyBody: { window in
                              guard single else { return false }
                              return focusPreviousTextRow(before: row.id, folds: folds, in: window)
                          },
                          showImage: { image = ImagePreview(image: $0) },
                          openPage: navigate,
                          openExternalLink: externalActions?.openRelativeLink,
                          createPage: { store.add(parent: note.id, select: false) },
                          insertWhiteboard: { board, left, right in
                              insertWhiteboard(board, at: row.id, left: left, right: right)
                          },
                          insertCodeBlock: { code, left, right in
                              insertCodeBlock(code, at: row.id, left: left, right: right)
                          },
                          insertColumns: { count, left, right in
                              insertColumns(count, at: row.id, left: left, right: right)
                          },
                          save: { current in saveCell(current, row: row, cell: cell) },
                          panelChanged: setPanel,
                          request: request,
                          didFocus: {
                              if selectedColumnRow != nil { selectedColumnRow = nil }
                              lastEditedCell = cell.id
                              editorFocused = true
                          },
                          didBlur: { if lastEditedCell == cell.id { editorFocused = false } },
                          tableContextChanged: updateTableToolbar,
                          createPlannerTasks: { items in
                              guard !store.isExternal else { return }
                              let planner = store.planner
                              planner.ensureLoaded(from: store.storageFolder)
                              guard let count = planner.addChecklistItems(items, from: note.id) else {
                                  plannerTaskStatus = planner.error ?? "无法创建待办任务。"
                                  return
                              }
                              plannerTaskStatus = count == 0 ? "这些待办已存在。" : "已创建 \(count) 条待办任务。"
                          },
                          pageWordCount: pageWordCount,
                          reportHeadings: { items, positions in storeHeadings(cell.id, items, positions) },
                          foldingControls: (headings[cell.id] ?? []).compactMap { heading in
                              guard !folds.hides(heading.range.location, in: cell.id),
                                    let position = headingPositions[cell.id]?[heading.range.location] else { return nil }
                              return HeadingFoldControl(heading: heading, centerY: position.firstLineCenter,
                                  hoverRows: position.hoverRows,
                                  collapsed: collapsedHeadings.contains(OutlineEntry(cell: cell.id, heading: heading)))
                          },
                          foldControlsVersion: foldControlsVersion,
                          foldedRanges: folds.ranges[cell.id] ?? [],
                          revealHeadingFolds: { collapsedHeadings.removeAll() },
                          toggleHeadingFold: { toggleHeadingFold($0, in: cell.id) },
                          onEdit: {
                              foldControlsVersion &+= 1
                              noteTyping()
                          },
                          onBodyClick: {
                              if assistantSession != nil { assistantCompact = true }
                          },
                          selectColumnOnDrag: hasColumnsAbove ? { window, start, end in
                              guard let id = columnDragBounds.crossedColumn(in: window, from: start, to: end) else { return false }
                              selectedColumnRow = id
                              return true
                          } : nil)
            .padding(single ? 0 : 8)
            .padding(.horizontal, single ? 0 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .leading) {
                if column > 0 {
                    Theme.colors.hairline.color.frame(width: Theme.metrics.hairlineWidth).allowsHitTesting(false)
                }
            }
            .id(cell.id)
    }

    private func focusPreviousTextRow(before rowID: UUID, folds: HeadingFoldLayout, in window: NSWindow) -> Bool {
        guard let rows = note.rows, let index = rows.firstIndex(where: { $0.id == rowID }),
              let previous = rows[..<index].last(where: { !folds.hiddenRows.contains($0.id) && !$0.cells.isEmpty }),
              let cell = previous.cells.last else { return false }
        return NativeEditor.focusEnd(of: cell.id, in: window)
    }

    private func saveCell(_ current: PageText, row: PageRow, cell: PageText) {
        let current = current.relabeledPageLinks(titleForPage: { store.note($0)?.title }) ?? current
        store.update(note.id) { page in
            guard let rowIndex = page.rows?.firstIndex(where: { $0.id == row.id }),
                  let cellIndex = page.rows?[rowIndex].cells.firstIndex(where: { $0.id == cell.id }) else { return }
            page.rows?[rowIndex].cells[cellIndex] = current
        }
    }

    private func updateTableToolbar(_ editor: PageTextView, _ block: NSTextTableBlock?) {
        if let block {
            if tableEditor !== editor { tableEditor = editor }
            if tableColumnCount != block.table.numberOfColumns { tableColumnCount = block.table.numberOfColumns }
        } else if tableEditor === editor {
            tableEditor = nil
        }
    }

    private func setPanel(_ session: EditorSession, active: Bool) {
        if active {
            if assistantSession !== session { assistantCompact = false }
            assistantSession = session
        } else if assistantSession === session {
            assistantSession = nil
            assistantCompact = false
        }
    }

    private func pageWordCount() -> Int {
        NativeEditor.flushPendingDocuments()
        let rows = store.note(note.id)?.rows ?? []
        return rows.reduce(0) { total, row in
            total + (row.codeBlock.map { WordCount.count($0.text) } ?? row.cells.reduce(0) { $0 + WordCount.count($1.content) })
        }
    }

    private func storeHeadings(_ cell: UUID, _ items: [PageHeading], _ positions: [Int: HeadingPosition]) {
        if headings[cell] != items {
            headings[cell] = items
            collapsedHeadings = collapsedHeadings.filter { $0.cell != cell || items.contains($0.heading) }
        }
        if headingPositions[cell] != positions { headingPositions[cell] = positions }
    }

    private func jump(_ entry: OutlineEntry) {
        request = EditorRequest(cell: entry.cell, action: .jump(entry.range))
    }

    /// Notion 的做法：只要开始打字，目录就退回去；鼠标重新进入细条时才再出现。
    private func noteTyping() {
        guard !outlinePaused else { return }
        outlinePaused = true
        outlineHovered = false
    }

    private func insertWhiteboard(_ canvas: Whiteboard, at rowID: UUID, left: PageText, right: PageText) {
        let board = PageRow(cells: [], whiteboard: canvas)
        NativeEditor.flushPendingDocuments()
        store.update(note.id) { page in
            guard let index = page.rows?.firstIndex(where: { $0.id == rowID && $0.cells.count == 1 }) else { return }
            var replacement = [board, PageRow(cells: [right])]
            if !left.content.isEmpty { replacement.insert(PageRow(cells: [left]), at: 0) }
            page.rows?.replaceSubrange(index...index, with: replacement)
        }
        focusedCell = right.id
    }

    private func removeWhiteboard(_ id: UUID) {
        NativeEditor.flushPendingDocuments()
        store.update(note.id) { page in
            page.rows?.removeAll { $0.id == id && $0.whiteboard != nil }
            if page.rows?.isEmpty != false { page.rows = [PageRow()] }
        }
    }

    private func insertCodeBlock(_ code: CodeBlock, at rowID: UUID, left: PageText, right: PageText) {
        let block = PageRow(cells: [], codeBlock: code)
        NativeEditor.flushPendingDocuments()
        store.update(note.id) { page in
            guard let index = page.rows?.firstIndex(where: { $0.id == rowID && $0.cells.count == 1 }) else { return }
            var replacement = [block, PageRow(cells: [right])]
            if !left.content.isEmpty { replacement.insert(PageRow(cells: [left]), at: 0) }
            page.rows?.replaceSubrange(index...index, with: replacement)
        }
        focusedCell = nil
        focusedCodeRow = block.id
    }

    private func updateCodeBlock(_ id: UUID, change: (inout CodeBlock) -> Void) {
        store.update(note.id) { page in
            guard let index = page.rows?.firstIndex(where: { $0.id == id }),
                  var code = page.rows?[index].codeBlock else { return }
            change(&code)
            page.rows?[index].codeBlock = code
        }
    }

    private func insertColumns(_ count: Int, at rowID: UUID, left: PageText, right: PageText) {
        let row = PageRow(cells: (0..<count).map { _ in PageText() })
        store.update(note.id) { page in
            guard let index = page.rows?.firstIndex(where: { $0.id == rowID && $0.cells.count == 1 }) else { return }
            var newRows = [row, PageRow(cells: [right])]
            if !left.content.isEmpty { newRows.insert(PageRow(cells: [left]), at: 0) }
            page.rows?.replaceSubrange(index...index, with: newRows)
        }
        focusedCell = row.cells.first?.id
    }

    private func flatten(_ id: UUID) {
        NativeEditor.flushPendingDocuments()
        let combined = NSMutableAttributedString()
        guard let row = store.note(note.id)?.rows?.first(where: { $0.id == id }) else { return }
        for cell in row.cells where !cell.content.isEmpty {
            if combined.length > 0 { combined.append(NSAttributedString(string: "\n", attributes: Block.body.attributes)) }
            combined.append(cell.attributed)
        }
        let replacement = PageText(combined)
        store.update(note.id) { page in
            guard let index = page.rows?.firstIndex(where: { $0.id == id }) else { return }
            page.rows?[index] = PageRow(cells: [replacement])
        }
        focusedCell = replacement.id
    }
}

@MainActor private final class ColumnDragBounds: ObservableObject {
    private let views = NSMapTable<NSUUID, NSView>.strongToWeakObjects()

    func register(_ view: NSView, for id: UUID) {
        views.setObject(view, forKey: id as NSUUID)
    }

    func crossedColumn(in window: NSWindow, from start: NSPoint, to end: NSPoint) -> UUID? {
        let rise = end.y - start.y
        guard rise >= 5 else { return nil }
        var closest: (id: UUID, y: CGFloat)?
        for case let key as NSUUID in views.keyEnumerator() {
            guard let view = views.object(forKey: key), view.window === window, !view.bounds.isEmpty else { continue }
            let rect = view.convert(view.bounds, to: nil)
            let lower = max(start.y, rect.minY)
            let upper = min(end.y, rect.maxY)
            guard start.y <= rect.minY, upper - lower >= 2 else { continue }
            let xIn = start.x + (end.x - start.x) * (lower - start.y) / rise
            let xOut = start.x + (end.x - start.x) * (upper - start.y) / rise
            guard max(xIn, xOut) >= rect.minX, min(xIn, xOut) <= rect.maxX else { continue }
            if rect.minY < (closest?.y ?? .infinity) { closest = (key as UUID, rect.minY) }
        }
        return closest?.id
    }
}

private struct ColumnDragAnchor: NSViewRepresentable {
    let register: (NSView) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { register(view) }
}

private struct PageColumns: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 700
        let proposedCell = cellProposal(width, count: subviews.count)
        let height = subviews.map { $0.sizeThatFits(proposedCell).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var size = cellProposal(bounds.width, count: subviews.count)
        size.height = bounds.height
        for (index, cell) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(index) * ((size.width ?? 0) + spacing)
            cell.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: size)
        }
    }

    private func cellProposal(_ width: CGFloat, count: Int) -> ProposedViewSize {
        let count = max(1, count)
        return ProposedViewSize(width: max(18, (width - CGFloat(count - 1) * spacing) / CGFloat(count)), height: nil)
    }
}

private struct SidebarDockMenu<Icon: View>: View {
    @ObservedObject private var skins = SkinStore.shared
    let help: String
    let accessibilityLabel: String
    let entries: () -> [PrismMenuEntry]
    @ViewBuilder let icon: () -> Icon
    @State private var hovered = false

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        PrismMenuButton(edge: .top, entries: entries) {
            icon()
                .foregroundStyle(hovered ? colors.ink.color : colors.ink3.color)
                .frame(width: 30, height: 30)
                .background(hovered ? colors.ink.color.opacity(0.045) : .clear, in: shape)
                .contentShape(shape)
        }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .onHover { hovered = $0 }
        .accessibilityLabel(accessibilityLabel)
        .help(help)
    }
}

private struct SidebarDockSettingsLink: View {
    @ObservedObject private var skins = SkinStore.shared
    @State private var hovered = false

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
        SettingsLink {
            SidebarGlyph.settings.icon(15)
                .foregroundStyle(hovered ? colors.ink.color : colors.ink3.color)
                .frame(width: 30, height: 30)
                .background(hovered ? colors.ink.color.opacity(0.045) : .clear, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .onHover { hovered = $0 }
        .accessibilityLabel("设置")
        .help("设置（⌘,）")
    }
}
