import SwiftUI
import AppKit
import UniformTypeIdentifiers
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }
    var title: String {
        switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" }
    }
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

@MainActor private final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: Store?
    private var workspaceConnected = false
    private var pendingMarkdownURLs: [URL] = []
    private let quickCapture = QuickCapture()
    private lazy var globalShortcuts = GlobalShortcuts(settings: .shared) { [weak self] command in
        self?.showQuickCapture(command)
    }

    func showQuickCapture(_ command: ShortcutCommand) {
        guard let store else { return }
        quickCapture.show(command, store: store)
    }

    func connectWorkspace(_ store: Store,
                          openLibraryInline: @escaping (UUID) -> Void,
                          openLibraryWindow: @escaping (UUID) -> Void,
                          openLocalWindow: @escaping (String) -> Void) {
        self.store = store
        workspaceConnected = true
        LocalFiles.shared.resolveLibraryNote = { [weak self] url in
            self?.store?.visibleMarkdownNoteID(at: url)
        }
        LocalFiles.shared.openLibraryInline = openLibraryInline
        LocalFiles.shared.openLibraryWindow = openLibraryWindow
        LocalFiles.shared.openLocalWindow = openLocalWindow
        LocalFiles.shared.bringMainWindowToFront = {
            NSApp.activate(ignoringOtherApps: true)
            if let mainWindow = NSApp.windows.first(where: {
                $0.identifier?.rawValue.contains("main") == true || $0.title == "ZiNote"
            }) {
                mainWindow.makeKeyAndOrderFront(nil)
            }
        }
        let urls = pendingMarkdownURLs
        pendingMarkdownURLs.removeAll()
        openMarkdownFiles(urls)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let markdown = urls.filter(LocalFiles.isMarkdown)
        guard workspaceConnected else {
            pendingMarkdownURLs.append(contentsOf: markdown)
            return
        }
        openMarkdownFiles(markdown)
    }

    func chooseMarkdownFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(importedAs: "net.daringfireball.markdown")]
        panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            if response == .OK { self?.openMarkdownFiles(panel.urls) }
        }
    }

    private func openMarkdownFiles(_ urls: [URL]) {
        do { try LocalFiles.shared.open(urls) }
        catch { NSApp.presentError(error) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let rawIcon = UserDefaults.standard.string(forKey: NoteFlowIcon.storageKey)
        let icon = rawIcon.flatMap(NoteFlowIcon.init(rawValue:)) ?? .cobalt
        if rawIcon == "frost" {
            UserDefaults.standard.set(icon.rawValue, forKey: NoteFlowIcon.storageKey)
        }
        NoteFlowIdentity.apply(icon)
        globalShortcuts.start()
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidResignKey),
                                               name: NSWindow.didResignKeyNotification, object: nil)
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        NativeEditor.flushPendingDocuments()
        LocalFiles.shared.flushAllSessions()
    }

    func applicationWillTerminate(_ notification: Notification) {
        LocalFiles.shared.flushAllSessions()
        globalShortcuts.stop()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        LocalFiles.shared.flushAllSessions()
        guard let store else { return .terminateNow }
        store.flushEditors()
        guard store.conflict != nil || store.hasUnsavedChanges else { return .terminateNow }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "有编辑尚未保存"
        alert.informativeText = store.conflict.map {
            $0.localizedDescription + "\n退出前可将本次编辑保存为独立笔记，保留磁盘上的原文件。"
        } ?? store.error ?? "请尝试重试保存。"
        alert.addButton(withTitle: store.conflict == nil ? "重试保存并退出" : "保存副本并退出")
        alert.addButton(withTitle: "返回继续编辑")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }

        if store.conflict != nil {
            if store.recoverSaveConflictsForQuit() { return .terminateNow }
        } else {
            store.flush()
            if store.conflict == nil && !store.hasUnsavedChanges { return .terminateNow }
        }

        let failure = NSAlert()
        failure.alertStyle = .warning
        failure.messageText = "编辑仍未保存"
        failure.informativeText = store.error ?? "请返回笔记后重试保存。"
        failure.addButton(withTitle: "返回继续编辑")
        failure.runModal()
        return .terminateCancel
    }
}

@main struct NoteFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store()
    @StateObject private var skins = SkinStore.shared
    @StateObject private var shortcuts = ShortcutSettings.shared
    @State private var showSearch = false
    @State private var sidebarFilterRequest = 0
    @AppStorage("appearance") private var appearance = Appearance.system
    @FocusedValue(\.documentID) private var focusedDocumentID
    @FocusedValue(\.localDocumentPath) private var focusedLocalDocumentPath
    @FocusedValue(\.plannerPage) private var focusedPlannerPage

    private var currentDocumentID: UUID? {
        guard focusedPlannerPage == nil,
              focusedLocalDocumentPath == nil,
              !(NSApp.keyWindow?.windowController?.document is MarkdownFileDocument) else { return nil }
        return focusedDocumentID ?? (LocalFiles.shared.selectedPath == nil ? store.selected : nil)
    }

    var body: some Scene {
        Window("ZiNote", id: "main") {
            WorkspaceView(store: store, planner: store.planner, showSearch: $showSearch,
                          sidebarFilterRequest: sidebarFilterRequest,
                          connectWorkspace: appDelegate.connectWorkspace)
                .preferredColorScheme(appearance.scheme ?? skins.current.preferredWorkspaceScheme)
                .tint(skins.current.colors.accent.color)
        }
        .defaultSize(width: 1360, height: 860)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("撤销") { undoEdit() }.keyboardShortcut("z")
                Button("重做") { undoEdit(redo: true) }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .newItem) {
                Button("新建页面") { store.addPageInCurrentGroup() }.keyboardShortcut(shortcuts.keyboardShortcut(.newPage))
                Button("打开 Markdown…", action: appDelegate.chooseMarkdownFiles).keyboardShortcut("o")
                ForEach(ShortcutCommand.global) { command in
                    Button(command.title + "…") { appDelegate.showQuickCapture(command) }
                        .keyboardShortcut(shortcuts.globalRegistrationErrors[command] == nil
                                          ? shortcuts.keyboardShortcut(command) : nil)
                }
            }
            CommandGroup(replacing: .saveItem) {
                Button("保存") {
                    if let document = NSApp.keyWindow?.windowController?.document as? MarkdownFileDocument {
                        document.save(nil)
                    } else if let focusedLocalDocumentPath {
                        LocalFiles.shared.session(for: focusedLocalDocumentPath)?.flush()
                    } else {
                        LocalFiles.shared.flushAllSessions()
                        store.flushEditors()
                    }
                }.keyboardShortcut(shortcuts.keyboardShortcut(.save))
            }
            CommandMenu("页面") {
                Button(focusedPlannerPage == nil ? "搜索页面" : "搜索任务") { sidebarFilterRequest += 1 }
                    .keyboardShortcut(shortcuts.keyboardShortcut(.sidebarSearch))
                    .disabled(showSearch)
                Button("搜索笔记", action: openSearch)
                    .keyboardShortcut(shortcuts.keyboardShortcut(.search))
                    .disabled(showSearch)
                Button("全文搜索", action: openSearch)
                    .keyboardShortcut(shortcuts.keyboardShortcut(.fullSearch))
                    .disabled(showSearch)
                Button("复制整页", action: copyPage)
                    .keyboardShortcut(shortcuts.keyboardShortcut(.copyPage))
                    .disabled(currentDocumentID == nil)
                Button("导出 Markdown 与附件…", action: exportPage)
                    .disabled(currentDocumentID == nil)
                Button("新建子页面") {
                    if let id = currentDocumentID { store.add(parent: id) }
                }
                .keyboardShortcut(shortcuts.keyboardShortcut(.newChild))
                .disabled(currentDocumentID == nil)
                Button(store.note(currentDocumentID)?.favorite == true ? "取消收藏" : "收藏页面") {
                    if let id = currentDocumentID { store.toggleFavorite(id) }
                }
                .keyboardShortcut(shortcuts.keyboardShortcut(.favorite))
                .disabled(currentDocumentID == nil)
            }
            CommandMenu("格式") {
                ForEach(EditorShortcut.allCases, id: \.self) { shortcut in
                    Button(shortcut.title) {
                        let window = NSApp.keyWindow
                        if let editor = (window?.firstResponder as? PageTextView)
                            ?? (window?.parent?.firstResponder as? PageTextView) {
                            shortcut.run(in: editor)
                        }
                    }
                    .keyboardShortcut(shortcuts.keyboardShortcut(.editor(shortcut)))
                }
            }
        }

        WindowGroup("文档", id: DocumentWindow.sceneID, for: UUID.self) { $noteID in
            DocumentWindow(noteID: noteID, store: store)
                .onAppear { appDelegate.store = store }
        }
        .defaultSize(width: 900, height: 680)
        .windowStyle(.hiddenTitleBar)

        WindowGroup("文档", id: LocalDocumentWindow.sceneID, for: String.self) { $path in
            LocalDocumentWindow(path: path)
        }
        .defaultSize(width: 900, height: 680)
        .windowStyle(.hiddenTitleBar)

        Settings {
            PreferencesView(store: store, shortcuts: shortcuts)
                .preferredColorScheme(appearance.scheme ?? skins.current.preferredWorkspaceScheme)
                .tint(skins.current.colors.accent.color)
        }
    }

    private func copyPage() {
        NativeEditor.flushPendingDocuments()
        guard let note = store.note(currentDocumentID) else { return }
        let skin = skins.current
        let appearance = NSApp.mainWindow?.effectiveAppearance ?? NSApp.effectiveAppearance
        let face = EditorTypeface(rawValue: UserDefaults.standard.string(forKey: "editorTypeface") ?? "") ?? .pingFang
        let width = UserDefaults.standard.bool(forKey: "widePages") ? SkinMetrics.widePage : skin.metrics.pageWidth
        var result: PageCopyHTML.Content?
        appearance.performAsCurrentDrawingAppearance {
            result = PageCopyHTML.render(note, skin: skin, face: face, appearance: appearance, pageWidth: width)
        }
        guard let result else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(result.html, forType: .html)
        pasteboard.setString(result.text, forType: .string)
    }

    private func exportPage() {
        NativeEditor.flushPendingDocuments()
        guard let note = store.note(currentDocumentID) else { return }
        let panel = NSOpenPanel()
        panel.title = "选择导出位置"
        panel.prompt = "导出"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        do {
            try MarkdownNote.export(note, to: destination)
        } catch {
            let alert = NSAlert(error: StorageLocationError("无法导出笔记：\(error.localizedDescription)"))
            alert.runModal()
        }
    }

    private func openSearch() {
        guard !showSearch else { return }
        NativeEditor.flushPendingDocuments()
        showSearch = true
    }

    private func undoEdit(redo: Bool = false) {
        let window = NSApp.keyWindow
        let responder = window?.firstResponder
        if !redo, focusedPlannerPage != nil, window?.sheetParent == nil, store.planner.canUndoCompletion {
            let editingText = responder is NSTextView && responder?.undoManager?.canUndo == true
            if !editingText {
                store.planner.undoCompletion()
                return
            }
        }
        let editor = (responder as? PageTextView) ?? (NSApp.mainWindow?.firstResponder as? PageTextView)
        let textHistory = responder?.undoManager ?? editor?.undoManager
        let canUseTextHistory = textHistory.map { redo ? $0.canRedo : $0.canUndo } == true
        guard let history = canUseTextHistory ? textHistory : window?.undoManager else { return }
        if redo {
            guard history.canRedo else { return }
            history.redo()
        } else {
            guard history.canUndo else { return }
            history.undo()
        }
        if history === editor?.undoManager {
            editor?.session?.closeCommands()
            editor?.hideSelectionToolbar()
            editor?.scheduleSelectionToolbar()
        }
    }
}

private struct ConfiguredModelProviderBadge: View {
    let provider: AIProvider
    @Environment(\.colorScheme) private var colorScheme

    private var palette: (ink: SkinColor, fill: SkinColor) {
        switch provider {
        case .deepSeek:
            (SkinColor("#1849A9", "#B9D4FF"), SkinColor("#E8F0FF", "#21365A"))
        case .volcengine, .volcengineAgentPlan:
            (SkinColor("#94400F", "#FFD1A8"), SkinColor("#FFF0DE", "#482D1D"))
        case .bigModel:
            (SkinColor("#6433A2", "#E1C7FF"), SkinColor("#F2E8FF", "#3C2756"))
        case .dashScope, .dashScopeTokenPlan, .dashScopeCodingPlan:
            (SkinColor("#085F62", "#A9E8E1"), SkinColor("#DFF7F4", "#153D40"))
        case .openAI:
            (SkinColor("#266133", "#BBEDBF"), SkinColor("#E6F5E8", "#1F4129"))
        case .ollama:
            (SkinColor("#414D66", "#CFDAEF"), SkinColor("#E9EEF7", "#293449"))
        case .lmStudio:
            (SkinColor("#982C64", "#F8BFE0"), SkinColor("#FCE8F2", "#49263D"))
        case .custom:
            (SkinColor("#4C4A46", "#DDD9D1"), SkinColor("#F0EEE9", "#363431"))
        }
    }

    var body: some View {
        let colors = palette
        return Text(provider.title)
            .font(.system(size: 11.5))
            .foregroundStyle(SkinContrast.badgeForeground(colors.ink, on: colors.fill, dark: colorScheme == .dark))
            .padding(.horizontal, 5)
            .background(colors.fill.color, in: Capsule())
            .fixedSize()
    }
}

struct PreferencesView: View {
    @ObservedObject var store: Store
    @ObservedObject var shortcuts: ShortcutSettings
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("widePages") private var widePages = false
    @AppStorage(NoteFlowIcon.storageKey) private var appIcon = NoteFlowIcon.cobalt
    @AppStorage("editorTypeface") private var typeface = EditorTypeface.pingFang
    @State private var appliedModelSettings = AIModelSettings.current()
    @State private var configuredModels = AIModelSettings.current().configuredEndpoints()
    @State private var modelEditor: AIModelEditorContext?
    @State private var storageStatus = ""
    @State private var storageError = false
    @State private var tab: SettingsTab = .ai

    var body: some View {
        let colors = Theme.colors
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(SettingsTab.allCases) { item in
                    Button { tab = item } label: {
                        HStack(spacing: 9) {
                            item.glyph.icon(15)
                                .foregroundStyle(tab == item ? colors.accent.color : colors.ink3.color)
                            Text(item.title)
                                .font(.system(size: 13.5, weight: tab == item ? .semibold : .regular))
                                .foregroundStyle(tab == item ? colors.ink.color : colors.ink2.color)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background {
                            if tab == item {
                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                    .fill(colors.canvas.color)
                                    .shadow(color: Theme.metrics.panelShadow.color.opacity(0.32), radius: 2.5, y: 1)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                            .strokeBorder(colors.hairline.color, lineWidth: 0.75)
                                    }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
                Spacer(minLength: 0)
                Text("ZiNote \(appVersion)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(colors.ink3.color)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 14)
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .frame(width: 192)
            .background(colors.windowBg.color)

            colors.hairline.color.frame(width: 1)

            GeometryReader { viewport in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(alignment: .center, spacing: 12) {
                            Text(tab.title)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(colors.ink.color)
                            Spacer(minLength: 8)
                            tabHeaderAction
                        }
                        tabContent
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, viewport.size.height - 56), alignment: .topLeading)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 28)
                }
                .background(colors.canvas.color)
            }
        }
        .background(colors.canvas.color)
        .frame(width: 760, height: 530)
        .navigationTitle("设置")
        .sheet(item: $modelEditor, onDismiss: refreshConfiguredModels) { context in
            AIModelEditor(context: context)
        }
    }

    @ViewBuilder private var tabHeaderAction: some View {
        switch tab {
        case .skins:
            Button {
                NSWorkspace.shared.open(SkinStore.shared.folder)
            } label: {
                HStack(spacing: 6) {
                    DesignGlyph.folder.icon(14)
                    Text("皮肤文件夹")
                }
            }
            .buttonStyle(PrismButtonStyle(height: 29, horizontalPadding: 11, fontSize: 12))
        case .ai:
            Button {
                modelEditor = AIModelEditorContext(endpoint: nil)
            } label: {
                HStack(spacing: 5) {
                    DesignGlyph.plus.icon(13)
                    Text("新增模型")
                }
            }
            .buttonStyle(PrismButtonStyle(height: 29, horizontalPadding: 11, fontSize: 12))
        case .data:
            Button {
                NSWorkspace.shared.open(store.storageFolder)
            } label: {
                HStack(spacing: 6) {
                    DesignGlyph.folder.icon(14)
                    Text("在访达中打开")
                }
            }
            .buttonStyle(PrismButtonStyle(height: 29, horizontalPadding: 11, fontSize: 12))
            .disabled(!FileManager.default.fileExists(atPath: store.storageFolder.path))
        case .general, .shortcuts, .about:
            EmptyView()
        }
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case .general: generalSettings
        case .skins: skinsSettings
        case .shortcuts: ShortcutPreferences(settings: shortcuts)
        case .ai: aiSettings
        case .data: dataSettings
        case .about: aboutSettings
        }
    }

    private var generalSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(title: "外观") {
                SettingsRow(title: "主题") {
                    Picker("主题", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 230)
                }
            }
            SettingsGroup(title: "阅读") {
                SettingsRow(title: "笔记字体") {
                    Picker("笔记字体", selection: $typeface) {
                        ForEach(EditorTypeface.allCases) { face in
                            Text(face.isInstalled ? face.title : "\(face.title)（未安装）").tag(face)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                if !typeface.isInstalled {
                    SettingsHint(text: "当前使用苹方。可通过「字体册」安装所选字体，再重新打开 ZiNote。")
                }
                SettingsDivider()
                Toggle("使用宽版页面", isOn: $widePages)
                    .font(.system(size: 12.5))
                    .toggleStyle(.switch)
            }
        }
    }

    private var skinsSettings: some View {
        SkinPreferences()
    }

    private var aiSettings: some View {
        configuredModelList
            .font(.system(size: 13))
    }

    private var configuredModelList: some View {
        let colors = Theme.colors
        let models = configuredModels
        let current = try? appliedModelSettings.endpoint()

        return VStack(alignment: .leading, spacing: 10) {
            Text("已配置模型")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(colors.ink3.color)
            if models.isEmpty {
                Text("尚未配置模型")
                    .font(.system(size: 13))
                    .foregroundStyle(colors.ink3.color)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(colors.hairline.color)
                            .allowsHitTesting(false)
                    }
            } else {
                VStack(spacing: 0) {
                    ForEach(models, id: \.self) { endpoint in
                        let isCurrent = endpoint == current
                        Button {
                            modelEditor = AIModelEditorContext(endpoint: endpoint)
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(isCurrent ? colors.accent.color : .clear)
                                        .frame(width: 16, height: 16)
                                        .overlay {
                                            Circle().strokeBorder(isCurrent ? colors.accent.color : colors.separatorStrong.color, lineWidth: 1.4)
                                        }
                                    if isCurrent {
                                        DesignGlyph.check.icon(9)
                                            .foregroundStyle(colors.accentInk)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(endpoint.model)
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(colors.ink.color)
                                    HStack(spacing: 0) {
                                        Text(endpoint.provider.title)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(colors.ink3.color)
                                        if endpoint.provider.acceptsCustomAddress {
                                            Text(" · \(endpoint.baseURL.absoluteString.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(colors.ink3.color)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Spacer(minLength: 8)
                                if isCurrent {
                                    Text("使用中")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(colors.accent.color)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(colors.accentSoft.color, in: Capsule())
                                }
                                DesignGlyph.chevronRight.icon(13)
                                    .foregroundStyle(colors.ink3.color)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 54)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("编辑模型")
                        if endpoint != models.last {
                            colors.hairline.color.frame(height: 1)
                        }
                    }
                }
                .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(colors.hairline.color)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refreshConfiguredModels() {
        let settings = AIModelSettings.current()
        appliedModelSettings = settings
        configuredModels = settings.configuredEndpoints()
    }

    private var dataSettings: some View {
        let colors = Theme.colors
        return VStack(alignment: .leading, spacing: 10) {
            Text("本地存储")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(colors.ink3.color)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Text("存储格式")
                        .font(.system(size: 13.5))
                        .foregroundStyle(colors.ink.color)
                    Spacer(minLength: 8)
                    Text("Markdown")
                        .font(.system(size: 13))
                        .foregroundStyle(colors.ink3.color)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 46)

                colors.hairline.color.frame(height: 1)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("保存位置")
                            .font(.system(size: 13.5))
                            .foregroundStyle(colors.ink.color)
                        Text(store.storageFolder.abbreviatedPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(colors.ink3.color)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(store.storageFolder.path)
                    }
                    Spacer(minLength: 8)
                    Button("更改位置…", action: chooseStorageFolder)
                        .buttonStyle(PrismButtonStyle(height: 28, horizontalPadding: 11, fontSize: 12))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(colors.hairline.color)
                    .allowsHitTesting(false)
            }

            if !storageStatus.isEmpty {
                Text(storageStatus)
                    .font(.system(size: 11.5))
                    .foregroundStyle(storageError ? Color.red : colors.ink3.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var aboutSettings: some View {
        let colors = Theme.colors
        return HStack(spacing: 16) {
            Image(nsImage: NoteFlowIdentity.image(for: appIcon))
                .resizable()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("ZiNote")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(colors.ink.color)
                Text(appVersion)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(colors.ink3.color)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(colors.hairline.color)
                .allowsHitTesting(false)
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
    }

    private func chooseStorageFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = "选择笔记保存位置"
        panel.prompt = "使用此文件夹"
        panel.message = "选择一个空文件夹，ZiNote 会复制现有笔记和图片。重新授权时请选择原来的笔记文件夹。"
        panel.directoryURL = store.storageFolder
        panel.begin { response in
            guard response == .OK, let folder = panel.url else { return }
            do {
                try store.changeStorageFolder(to: folder)
                storageError = false
                storageStatus = "当前保存位置已确认。"
            } catch {
                storageError = true
                storageStatus = error.localizedDescription
            }
        }
    }
}

private extension URL {
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general, skins, shortcuts, ai, data, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "通用"
        case .skins: "皮肤"
        case .shortcuts: "快捷键"
        case .ai: "AI 功能"
        case .data: "数据"
        case .about: "关于"
        }
    }

    var glyph: DesignGlyph {
        switch self {
        case .general: .setGeneral
        case .skins: .setSkins
        case .shortcuts: .setShortcuts
        case .ai: .setAI
        case .data: .setData
        case .about: .setAbout
        }
    }
}

private struct SettingsGroup<Content: View>: View {
    @ObservedObject private var skins = SkinStore.shared
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let colors = skins.current.colors
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(colors.ink3.color)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colors.raised.color)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(colors.hairline.color, lineWidth: 1)
            }
        }
    }
}

private struct SettingsRow<Content: View>: View {
    @ObservedObject private var skins = SkinStore.shared
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(skins.current.colors.ink.color)
            Spacer(minLength: 8)
            content
        }
        .frame(minHeight: 30)
    }
}

private struct SettingsDivider: View {
    @ObservedObject private var skins = SkinStore.shared

    var body: some View {
        skins.current.colors.hairline.color
            .frame(height: 1)
            .padding(.vertical, 10)
            .accessibilityHidden(true)
    }
}

private struct SettingsHint: View {
    @ObservedObject private var skins = SkinStore.shared
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(skins.current.colors.ink3.color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }
}
