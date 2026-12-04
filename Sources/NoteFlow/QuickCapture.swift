import AppKit
import SwiftUI

@MainActor final class QuickCapture {
    private var windows: [ShortcutCommand: NSPanel] = [:]

    func show(_ command: ShortcutCommand, store: Store) {
        if let panel = windows[command], panel.isVisible {
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            return
        }

        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable],
                            backing: .buffered, defer: false)
        panel.title = command.title
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        let isTask = command == .quickTask
        let form = QuickCaptureForm(isTask: isTask) { [weak panel, weak store] title, body in
            guard let store else { throw StorageLocationError("当前工作区不可用。") }
            if isTask {
                let planner = store.planner
                planner.ensureLoaded(from: store.storageFolder)
                guard planner.save(PlannerTask(title: title)) else {
                    throw StorageLocationError(planner.error ?? "待办未保存。")
                }
            } else {
                try store.saveCapturedNote(title: title, body: body)
            }
            panel?.close()
        } cancel: { [weak panel] in panel?.close() }
        panel.contentViewController = NSHostingController(rootView: form)
        panel.setContentSize(NSSize(width: QuickCaptureForm.width, height: QuickCaptureForm.height(isTask: isTask)))
        panel.center()
        windows[command] = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}

private struct QuickCaptureForm: View {
    static let width: CGFloat = 440
    static func height(isTask: Bool) -> CGFloat { isTask ? 134 : 278 }

    let isTask: Bool
    let save: (String, String) throws -> Void
    let cancel: () -> Void

    @ObservedObject private var skins = SkinStore.shared
    @FocusState private var titleFocused: Bool
    @State private var title = ""
    @State private var content = ""
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(isTask ? "待办名称" : "文档标题", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($titleFocused)
                .onSubmit(commit)
            if !isTask {
                TextEditor(text: $content)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .background(skins.current.colors.raised.color, in: .rect(cornerRadius: 6))
                    .accessibilityLabel("文档正文")
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("取消", action: cancel).keyboardShortcut(.cancelAction)
                Button("保存", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: Self.width, height: Self.height(isTask: isTask), alignment: .topLeading)
        .background(skins.current.colors.canvas.color)
        .tint(skins.current.colors.accent.color)
        .onAppear { titleFocused = true }
    }

    private func commit() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !saving else { return }
        saving = true
        defer { saving = false }
        do {
            try save(name, content)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
