import SwiftUI
import AppKit
import QuartzCore

extension PageText {
    @MainActor func relabeledPageLinks(titleForPage: (UUID) -> String?) -> PageText? {
        guard content.contains(PageLink.marker) else { return nil }
        let original = attributed
        let source = original.string as NSString
        let updated = NSMutableAttributedString(attributedString: original)
        var changed = false
        original.enumerateAttribute(.link, in: NSRange(location: 0, length: original.length), options: .reverse) { link, range, _ in
            guard let id = PageLink.destination(link), let title = titleForPage(id) else { return }
            let previous = source.substring(with: range)
            let label = PageLink.label(for: title)
            guard previous.hasPrefix(PageLink.marker + " "), previous != label else { return }
            let attributes = original.attributes(at: range.location, effectiveRange: nil)
            updated.replaceCharacters(in: range, with: NSAttributedString(string: label, attributes: attributes))
            changed = true
        }
        guard changed else { return nil }
        var cell = PageText(updated)
        cell.id = id
        return cell
    }

    @MainActor var attributed: NSAttributedString {
        if let richText {
            for type in [NSAttributedString.DocumentType.rtfd, .rtf] {
                if let decoded = try? NSAttributedString(data: richText, options: [.documentType: type], documentAttributes: nil) {
                    let text = NSMutableAttributedString(attributedString: ArticlePaste.normalize(decoded))
                    for range in explicitTypefaceRanges ?? [] where range.location >= 0 && range.length > 0
                        && range.location <= text.length && range.length <= text.length - range.location {
                        text.addAttribute(.explicitEditorTypeface, value: true, range: range)
                    }
                    for run in colorRuns ?? [] { run.restore(in: text) }
                    for run in markdownRuns ?? [] { run.restore(in: text) }
                    return NumberedListPrefix.taskFirst(in: text)
                }
            }
        }
        return NumberedListPrefix.taskFirst(in: NSAttributedString(string: content, attributes: Block.body.attributes))
    }
}

struct EditorCell: View {
    static let gutterWidth: CGFloat = 40

    let cell: PageText
    let formatBrush: SelectionFormatBrush
    let focusOnMount: Bool
    let permitsColumns: Bool
    let immediateSnapshot: Bool
    let bottomWritingSpace: CGFloat
    let minimumWritingHeight: CGFloat
    let fillsBlankSpace: Bool
    let columnRowID: UUID?
    let backspaceFromEmptyBody: (NSWindow) -> Bool
    let showImage: (NSImage) -> Void
    let openPage: (UUID) -> Void
    var openExternalLink: ((URL) -> Bool)? = nil
    let createPage: () -> UUID?
    let insertWhiteboard: (Whiteboard, PageText, PageText) -> Void
    let insertCodeBlock: (CodeBlock, PageText, PageText) -> Void
    let insertColumns: (Int, PageText, PageText) -> Void
    let save: (PageText) -> Void
    let panelChanged: (EditorSession, Bool) -> Void
    let request: EditorRequest?
    let didFocus: () -> Void
    let didBlur: () -> Void
    let tableContextChanged: (PageTextView, NSTextTableBlock?) -> Void
    let createPlannerTasks: ([DocumentChecklistItem]) -> Void
    let pageWordCount: () -> Int
    let reportHeadings: ([PageHeading], [Int: HeadingPosition]) -> Void
    let foldingControls: [HeadingFoldControl]
    let foldControlsVersion: Int
    let foldedRanges: [NSRange]
    let revealHeadingFolds: () -> Void
    let toggleHeadingFold: (PageHeading) -> Void
    let onEdit: () -> Void
    let onBodyClick: () -> Void
    let selectColumnOnDrag: ((NSWindow, NSPoint, NSPoint) -> Bool)?

    @EnvironmentObject private var palette: CommandPaletteOverlay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("editorTypeface") private var typeface = EditorTypeface.pingFang
    @StateObject private var session = EditorSession()
    @ObservedObject private var skins = SkinStore.shared
    @State private var revision = 0
    @State private var pasteStatus = ""
    @State private var pendingTable: (NSRange, TableSize)?
    @State private var foldPointer: CGPoint?
    @State private var hoveredFold: Int?
    @FocusState private var focusedFold: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            NativeEditor(cell: cell, session: session, formatBrush: formatBrush, revision: revision,
                         typeface: typeface, skin: skins.current, focusOnMount: focusOnMount,
                         immediateSnapshot: immediateSnapshot,
                         bottomWritingSpace: bottomWritingSpace, minimumWritingHeight: minimumWritingHeight,
                         fillsBlankSpace: fillsBlankSpace,
                         columnRowID: columnRowID, backspaceFromEmptyBody: backspaceFromEmptyBody,
                         showImage: showImage, openPage: openPage, openExternalLink: openExternalLink,
                         save: save, changed: { revision &+= 1; onEdit() },
                         restyled: { revision &+= 1 }, pasteStatus: { pasteStatus = $0 },
                         didFocus: didFocus, didBlur: didBlur, tableContextChanged: tableContextChanged,
                         onPointerDown: onEdit, onBodyClick: onBodyClick,
                         createPlannerTasks: createPlannerTasks,
                         pageWordCount: pageWordCount,
                         reportHeadings: reportHeadings, foldedRanges: foldedRanges, revealHeadingFolds: revealHeadingFolds)
                .overlay {
                    if cell.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let selectColumnOnDrag {
                        ColumnDragSurface(select: selectColumnOnDrag) { point in
                            session.view?.placeCaretInBlankBody(at: point)
                            onBodyClick()
                        }
                    }
                }
            if !pasteStatus.isEmpty {
                Text(pasteStatus).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, Self.gutterWidth)
        .overlay(alignment: .topLeading) {
            if let line = session.lineControl, let editor = session.view {
                let isHeading = foldingControls.contains { $0.heading.range.location == line.line.paragraph.location }
                LineGutter(control: line, editor: editor)
                    .frame(width: isHeading ? 24 : 36, height: 20, alignment: .trailing)
                    .offset(y: line.centerY - 10)
            }
        }
        .overlay(alignment: .topLeading) {
            if let guides = session.tableGuides {
                TableBorderGuideLinesOverlay(guides: guides, hoveredAxis: session.hoveredTableAxis, gutterWidth: Self.gutterWidth)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if let guides = session.tableGuides, let editor = session.view {
                TableGuideRowHandleOverlay(guides: guides, hoveredAxis: session.hoveredTableAxis, editor: editor, gutterWidth: Self.gutterWidth)
            }
        }
        .overlay(alignment: .topLeading) {
            if let guides = session.tableGuides, guides.canAddColumn, let editor = session.view {
                TableGuideColumnHandleOverlay(guides: guides, hoveredAxis: session.hoveredTableAxis, editor: editor, gutterWidth: Self.gutterWidth)
            }
        }
        .overlay(alignment: .topLeading) {
            ForEach(foldingControls) { control in
                let visible = hoveredFold == control.id || focusedFold == control.id
                Button {
                    toggleHeadingFold(control.heading)
                } label: {
                    Image(systemName: "triangle.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .rotationEffect(.degrees(control.collapsed ? 90 : 180))
                        .foregroundStyle(Theme.colors.ink.color)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focusedFold, equals: control.id)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .offset(x: Self.gutterWidth + SkinMetrics.editorTextInset - 22, y: control.centerY - 10)
                .help(control.collapsed ? "展开标题下的内容" : "折叠标题下的内容")
                .accessibilityLabel((control.collapsed ? "展开 " : "折叠 ") + control.heading.title)
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                session.view?.updateLineControl(at: NSPoint(x: location.x - Self.gutterWidth, y: location.y))
                if foldPointer != location {
                    foldPointer = location
                    hoveredFold = foldingControls.first { $0.hoverRows.contains(location.y) }?.id
                }
            case .ended:
                session.view?.updateLineControl(at: nil)
                foldPointer = nil
                hoveredFold = nil
            }
        }
        .onChange(of: foldControlsVersion) { _, _ in hoveredFold = nil }
        .padding(.leading, -Self.gutterWidth)
        .sheet(item: $session.tableInsertion, onDismiss: finishTableInsertion) { request in
            TableInsertionPicker {
                pendingTable = (request.range, $0)
                session.tableInsertion = nil
            } cancel: {
                session.tableInsertion = nil
            }
        }
        .onAppear {
            let notify = panelChanged
            session.onShowAssistant = { [weak session] in
                if let session { notify(session, true) }
            }
            session.commandOverlay = palette
            session.createPage = createPage
            session.insertWhiteboard = insertWhiteboard
            session.insertCodeBlock = insertCodeBlock
            session.insertColumns = insertColumns
            session.permitsColumns = permitsColumns
        }
        .onChange(of: session.panel) { _, panel in
            if panel == nil { panelChanged(session, false) }
        }
        .onChange(of: request) { _, request in
            guard let request, request.cell == cell.id, let editor = session.view else { return }
            switch request.action {
            case .ask:
                session.askAtCaret(useContext: false)
            case .focusStart:
                guard editor.window?.makeFirstResponder(editor) == true else { return }
                editor.setSelectedRange(NSRange(location: 0, length: 0))
            case .focus:
                editor.window?.makeFirstResponder(editor)
            case .jump(let range):
                guard range.length > 0, NSMaxRange(range) <= (editor.string as NSString).length,
                      let manager = editor.layoutManager, let container = editor.textContainer else { return }
                manager.ensureLayout(for: container)
                let glyph = manager.glyphIndexForCharacter(at: range.location)
                let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let local = line.offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y)
                editor.window?.makeFirstResponder(editor)
                editor.setSelectedRange(NSRange(location: range.location, length: 0))
                guard let scrollView = editor.enclosingScrollView else {
                    editor.scrollToVisible(local)
                    return
                }
                let clip = scrollView.contentView
                let heading = editor.convert(local, to: clip)
                var target = clip.bounds
                let contentArea = clip.window.map { clip.convert($0.contentLayoutRect, from: nil) } ?? clip.bounds
                let coveredTop = clip.isFlipped ? contentArea.minY - target.minY : target.maxY - contentArea.maxY
                let inset = max(0, coveredTop) + 20
                target.origin.y = clip.isFlipped ? heading.minY - inset : heading.maxY + inset - target.height
                let origin = clip.constrainBoundsRect(target).origin
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = reduceMotion ? 0 : 0.26
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    clip.animator().setBoundsOrigin(origin)
                } completionHandler: {
                    scrollView.reflectScrolledClipView(clip)
                }
            }
        }
        .onDisappear {
            session.onShowAssistant = nil
            session.deactivate()
            panelChanged(session, false)
        }
    }

    private func finishTableInsertion() {
        let insertion = pendingTable
        pendingTable = nil
        guard let editor = session.view else { return }
        if let (range, size) = insertion {
            editor.insertTable(replacing: range, rows: size.rows, columns: size.columns)
        } else {
            editor.window?.makeFirstResponder(editor)
        }
    }
}

private struct ColumnDragSurface: NSViewRepresentable {
    let select: (NSWindow, NSPoint, NSPoint) -> Bool
    let placeCaret: (NSPoint) -> Void

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.select = select
        view.placeCaret = placeCaret
    }

    final class Surface: NSView {
        var select: ((NSWindow, NSPoint, NSPoint) -> Bool)?
        var placeCaret: ((NSPoint) -> Void)?
        private var start: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
        }

        override func mouseDragged(with event: NSEvent) {}

        override func mouseUp(with event: NSEvent) {
            guard let start, let window else { return }
            self.start = nil
            if select?(window, start, event.locationInWindow) != true {
                placeCaret?(start)
            }
        }
    }
}

struct NativeEditor: NSViewRepresentable {
    let cell: PageText
    let session: EditorSession
    let formatBrush: SelectionFormatBrush
    let revision: Int
    let typeface: EditorTypeface
    let skin: Skin
    let focusOnMount: Bool
    let immediateSnapshot: Bool
    let bottomWritingSpace: CGFloat
    let minimumWritingHeight: CGFloat
    let fillsBlankSpace: Bool
    let columnRowID: UUID?
    let backspaceFromEmptyBody: (NSWindow) -> Bool
    let showImage: (NSImage) -> Void
    let openPage: (UUID) -> Void
    let openExternalLink: ((URL) -> Bool)?
    let save: (PageText) -> Void
    let changed: () -> Void
    let restyled: () -> Void
    let pasteStatus: (String) -> Void
    let didFocus: () -> Void
    let didBlur: () -> Void
    let tableContextChanged: (PageTextView, NSTextTableBlock?) -> Void
    let onPointerDown: () -> Void
    let onBodyClick: () -> Void
    let createPlannerTasks: ([DocumentChecklistItem]) -> Void
    let pageWordCount: () -> Int
    let reportHeadings: ([PageHeading], [Int: HeadingPosition]) -> Void
    let foldedRanges: [NSRange]
    let revealHeadingFolds: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PageTextView {
        let storage = NSTextStorage()
        let manager = EditorLayoutManager()
        manager.allowsNonContiguousLayout = false
        let container = NSTextContainer(containerSize: NSSize(width: 396, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        let view = PageTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 36), textContainer: container)
        context.coordinator.storage = storage
        Self.live.add(context.coordinator)
        view.isRichText = true
        view.importsGraphics = true
        view.allowsImageEditing = false
        view.allowsUndo = true
        view.usesFontPanel = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.drawsBackground = false
        view.wantsLayer = true
        // This view draws into its backing layer. Keep the layer's rendered
        // content in step with SwiftUI's frame updates, including height-only changes.
        view.layerContentsRedrawPolicy = .duringViewResize
        view.insertionPointColor = skin.colors.ink.nsColor()
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = NSSize(width: SkinMetrics.editorTextInset, height: 4)
        view.textStorage?.setAttributedString(cell.attributed)
        view.updateTypeface(typeface)
        view.applySkin(skin)
        view.delegate = context.coordinator
        storage.delegate = context.coordinator
        view.didFocus = didFocus
        view.didBlur = didBlur
        view.tableContextChanged = tableContextChanged
        view.onPointerDown = onPointerDown
        view.onBodyClick = onBodyClick
        view.createPlannerTasks = createPlannerTasks
        view.fillsBlankSpace = fillsBlankSpace
        view.columnRowID = columnRowID
        view.backspaceFromEmptyBody = backspaceFromEmptyBody
        view.session = session
        view.formatBrush = formatBrush
        view.reportHeadings = reportHeadings
        view.revealHeadingFolds = revealHeadingFolds
        view.applyHeadingFolds(foldedRanges)
        session.view = view
        DispatchQueue.main.async { [weak view] in
            view?.reportHeadingLayout()
        }
        if focusOnMount {
            DispatchQueue.main.async { [weak view] in
                if let view { view.window?.makeFirstResponder(view) }
            }
        }
        return view
    }

    func updateNSView(_ view: PageTextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.updateDocument(in: view)
        view.updateTypeface(typeface)
        if view.appliedSkin?.id != skin.id {
            let coordinator = context.coordinator
            DispatchQueue.main.async { [weak view, weak coordinator] in
                guard let view, let coordinator, view.applySkin(coordinator.parent.skin) else { return }
                coordinator.sizes.removeAll(keepingCapacity: true)
                coordinator.parent.restyled()
            }
        }
        view.showImage = showImage
        view.openPage = openPage
        view.layoutChanged = changed
        view.pasteStatus = pasteStatus
        view.didFocus = didFocus
        view.didBlur = didBlur
        view.tableContextChanged = tableContextChanged
        view.onPointerDown = onPointerDown
        view.onBodyClick = onBodyClick
        view.createPlannerTasks = createPlannerTasks
        view.reportHeadings = reportHeadings
        view.revealHeadingFolds = revealHeadingFolds
        view.applyHeadingFolds(foldedRanges)
        if context.coordinator.reportedFolds != foldedRanges {
            context.coordinator.reportedFolds = foldedRanges
            DispatchQueue.main.async { [weak view] in view?.reportHeadingLayout() }
        }
        view.pageWordCount = pageWordCount
        view.fillsBlankSpace = fillsBlankSpace
        view.columnRowID = columnRowID
        view.backspaceFromEmptyBody = backspaceFromEmptyBody
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: PageTextView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        view.updateTypeface(typeface)
        view.applyHeadingFolds(foldedRanges)
        if context.coordinator.measuredSkin != skin.id || context.coordinator.measuredRevision != revision
            || context.coordinator.measuredContentVersion != view.contentVersion
            || context.coordinator.measuredTypeface != typeface || context.coordinator.measuredFolds != foldedRanges {
            context.coordinator.sizes.removeAll(keepingCapacity: true)
            context.coordinator.measuredSkin = skin.id
            context.coordinator.measuredRevision = revision
            context.coordinator.measuredContentVersion = view.contentVersion
            context.coordinator.measuredTypeface = typeface
            context.coordinator.measuredFolds = foldedRanges
        }
        let height = context.coordinator.sizes[width] ?? view.measureHeight(at: width)
        context.coordinator.sizes[width] = height
        let proposedHeight = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return CGSize(width: width, height: max(height + bottomWritingSpace, minimumWritingHeight, proposedHeight))
    }

    @MainActor static let live = NSHashTable<Coordinator>.weakObjects()

    @MainActor static func neighboringColumnBaseline(near point: NSPoint, in view: PageTextView) -> CGFloat? {
        guard let row = view.columnRowID, let window = view.window else { return nil }
        let click = view.convert(point, to: nil)
        let baselines = live.allObjects.compactMap { coordinator -> CGFloat? in
            guard coordinator.parent.columnRowID == row, let other = coordinator.parent.session.view,
                  other !== view, other.window === window else { return nil }
            let local = other.convert(click, from: nil)
            guard let baseline = other.textBaseline(near: local.y) else { return nil }
            return view.convert(NSPoint(x: 0, y: baseline), from: other).y
        }
        return baselines.min { abs($0 - point.y) < abs($1 - point.y) }
    }

    @MainActor static func flushPendingDocuments() {
        for editor in live.allObjects { editor.flushPendingDocument() }
    }

    @MainActor static func focusEnd(of cell: UUID, in window: NSWindow) -> Bool {
        guard let editor = live.allObjects.lazy.compactMap({ coordinator in
            coordinator.parent.cell.id == cell ? coordinator.parent.session.view : nil
        }).first(where: { $0.window === window }),
              window.makeFirstResponder(editor) else { return false }
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.scrollInsertionCaretIntoView()
        return true
    }

    @MainActor static func dismantleNSView(_ view: PageTextView, coordinator: Coordinator) {
        view.hideSelectionToolbar()
        view.session?.selectionAssistant.close(restoreFocus: false)
        // The timer retains its coordinator long enough to save edits after a page switch.
        coordinator.scheduleSaveIfNeeded()
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: NativeEditor
        private var pending: Task<Void, Never>?
        private var dirty = false
        private var observedCell: PageText
        private var displayedCell: PageText
        var storage: NSTextStorage?
        var measuredRevision = -1
        var measuredContentVersion = -1
        var measuredFolds: [NSRange] = []
        var reportedFolds: [NSRange] = []
        var measuredSkin: String?
        var measuredTypeface: EditorTypeface?
        var sizes: [CGFloat: CGFloat] = [:]
        init(_ parent: NativeEditor) {
            self.parent = parent
            observedCell = parent.cell
            displayedCell = parent.cell
        }

        @MainActor func updateDocument(in view: PageTextView) {
            let cell = parent.cell
            guard !dirty, observedCell != cell, !view.hasMarkedText() else { return }
            observedCell = cell
            guard displayedCell != cell, let storage else { return }
            displayedCell = cell
            let selection = view.selectedRange()
            let styled = PageTextView.styledCopy(cell.attributed, skin: parent.skin, face: parent.typeface)
            storage.setAttributedString(styled)
            let start = min(selection.location, storage.length)
            view.setSelectedRange(NSRange(location: start, length: min(selection.length, storage.length - start)))
            view.undoManager?.removeAllActions()
            view.hideSelectionToolbar()
            parent.session.closeCommands()
            (view.layoutManager as? EditorLayoutManager)?.refreshQuotes()
            view.contentVersion &+= 1
            view.layoutText(at: view.bounds.width)
            view.needsDisplay = true
            sizes.removeAll(keepingCapacity: true)
            DispatchQueue.main.async { [weak view, weak self] in
                self?.parent.restyled()
                view?.reportHeadingLayout()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            let view = notification.object as? PageTextView
            if let view, let manager = view.layoutManager as? EditorLayoutManager,
               view.selectedRange().length == 0, manager.hidesCharacter(at: view.selectedRange().location) {
                view.revealHeadingFolds?()
            }
            view?.scheduleSelectionToolbar()
            view?.reportTableContext()
        }

        func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            if editedMask.contains(.editedCharacters) {
                MainActor.assumeIsolated {
                    parent.session.trackEdit(editedRange, change: delta, currentLength: textStorage.length)
                }
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? PageTextView, view.textStorage != nil else { return }
            if let manager = view.layoutManager as? EditorLayoutManager, !manager.foldedRanges.isEmpty {
                view.revealHeadingFolds?()
                view.applyHeadingFolds([])
            }
            (view.layoutManager as? EditorLayoutManager)?.refreshQuotes()
            view.contentVersion &+= 1
            view.layoutText(at: view.bounds.width)
            view.needsDisplay = true
            view.suppressLineControlWhileTyping()
            parent.changed()
            let version = view.contentVersion
            if !view.keepsTableViewport {
                DispatchQueue.main.async { [weak view] in
                    guard let view, view.contentVersion == version else { return }
                    view.scrollInsertionCaretIntoView()
                }
            }
            view.reportHeadingLayout()
            dirty = true
            if parent.immediateSnapshot { flushPendingDocument() }
            else { scheduleSaveIfNeeded() }
        }

        @MainActor func scheduleSaveIfNeeded() {
            guard dirty else { return }
            pending?.cancel()
            pending = Task {
                try? await Task.sleep(for: .milliseconds(165))
                if !Task.isCancelled { flushPendingDocument() }
            }
        }

        @MainActor func flushPendingDocument() {
            pending?.cancel()
            pending = nil
            guard dirty, let storage else { return }
            dirty = false
            var updated = PageText(storage)
            updated.id = parent.cell.id
            displayedCell = updated
            parent.save(updated)
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let url = (link as? URL) ?? (link as? String).flatMap({ URL(string: $0) }) else { return true }
            if let id = PageLink.destination(url) {
                parent.openPage(id)
                return true
            }
            if let openExternalLink = parent.openExternalLink, openExternalLink(url) {
                return true
            }
            return !["https", "http", "mailto"].contains(url.scheme ?? "")
        }
    }
}

struct ImagePreview: Identifiable {
    let id = UUID()
    let image: NSImage
}

struct ImagePreviewSheet: View {
    let preview: ImagePreview
    @Environment(\.dismiss) private var dismiss
    @State private var actualSize = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("图片预览", systemImage: "photo").font(.headline)
                Spacer()
                Button(actualSize ? "适应窗口" : "原始大小") { actualSize.toggle() }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(14)
            Divider()
            if actualSize {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: preview.image).fixedSize().padding(12)
                }
            } else {
                Image(nsImage: preview.image).resizable().scaledToFit().padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 700, height: 490)
    }
}
