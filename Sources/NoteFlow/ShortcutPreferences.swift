import AppKit
import SwiftUI

struct ShortcutPreferences: View {
    @ObservedObject var settings: ShortcutSettings
    @State private var search = ""
    @State private var category: ShortcutCategory?
    @State private var onlyCustom = false
    @State private var editing: ShortcutCommand?
    @State private var confirmReset = false

    private var commands: [ShortcutCommand] {
        let query = normalized(search)
        return ShortcutCommand.all.filter { command in
            guard category == nil || command.category == category,
                  !onlyCustom || settings.customized(command) else { return false }
            let terms = [command.title, command.scope, settings.combination(command)?.label ?? "未设置",
                         command.defaultCombination.label]
            return query.isEmpty || terms.contains { normalized($0).contains(query) }
        }
    }

    var body: some View {
        let colors = Theme.colors
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    SidebarGlyph.search.icon(13.5)
                        .foregroundStyle(colors.ink3.color)
                    TextField("搜索快捷键", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                }
                .padding(.horizontal, 11)
                .frame(height: 34)
                .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(colors.hairline.color)
                        .allowsHitTesting(false)
                }

                Button { onlyCustom.toggle() } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(onlyCustom ? colors.accent.color : colors.ink3.color.opacity(0.5))
                            .frame(width: 6, height: 6)
                        Text("仅自定义")
                            .font(.system(size: 12.5, weight: onlyCustom ? .semibold : .medium))
                    }
                    .foregroundStyle(onlyCustom ? colors.accent.color : colors.ink2.color)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(onlyCustom ? colors.accentSoft.color : .clear,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(onlyCustom ? .clear : colors.hairline.color)
                            .allowsHitTesting(false)
                    }
                }
                .buttonStyle(.plain)

                Button { confirmReset = true } label: {
                    HStack(spacing: 5) {
                        DesignGlyph.calReset.icon(13)
                        Text("恢复默认")
                    }
                }
                .buttonStyle(PrismButtonStyle(height: 34, horizontalPadding: 11, fontSize: 12))
                .disabled(!settings.hasOverrides)
            }

            HStack(spacing: 2) {
                categoryPill("全部", value: nil)
                ForEach(ShortcutCategory.allCases, id: \.self) { value in
                    categoryPill(value.rawValue, value: value)
                }
            }
            .padding(3)
            .background(colors.raised.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            if commands.isEmpty {
                Text("没有匹配的快捷键")
                    .font(.system(size: 13))
                    .foregroundStyle(colors.ink3.color)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(colors.hairline.color, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .allowsHitTesting(false)
                    }
            } else {
                let groups: [ShortcutCategory] = category.map { [$0] } ?? ShortcutCategory.allCases
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(groups, id: \.self) { group in
                        let items = commands.filter { $0.category == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                if category == nil {
                                    Text(group.rawValue)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(colors.ink3.color)
                                        .padding(.leading, 4)
                                }
                                VStack(spacing: 0) {
                                    ForEach(items) { command in
                                        row(command)
                                        if command != items.last {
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
                    }
                }
            }
        }
        .sheet(item: $editing) { command in
            ShortcutRecordingSheet(settings: settings, command: command)
        }
        .alert("恢复全部默认？", isPresented: $confirmReset) {
            Button("保留配置", role: .cancel) {}
            Button("恢复默认", role: .destructive) {
                settings.resetAll()
                onlyCustom = false
            }
        } message: {
            Text("已修改或取消的绑定将恢复为 ZiNote 默认设置。")
        }
    }

    private func categoryPill(_ title: String, value: ShortcutCategory?) -> some View {
        let colors = Theme.colors
        let active = category == value
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        return Button { category = value } label: {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? colors.ink.color : colors.ink3.color)
                .padding(.horizontal, 12)
                .frame(height: 27)
                .background(active ? colors.canvas.color : .clear, in: shape)
                .shadow(color: active ? Theme.metrics.panelShadow.color.opacity(0.22) : .clear, radius: 2, y: 1)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func row(_ command: ShortcutCommand) -> some View {
        let colors = Theme.colors
        let customized = settings.customized(command)
        return Button { editing = command } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        if customized {
                            Circle()
                                .fill(colors.accent.color)
                                .frame(width: 5.5, height: 5.5)
                        }
                        Text(command.title)
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(colors.ink.color)
                    }
                    if let error = settings.globalRegistrationErrors[command] {
                        Text(error).font(.caption2).foregroundStyle(.red)
                    }
                }
                Spacer(minLength: 12)
                ShortcutKeycaps(combination: settings.combination(command))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle())
        .help("修改「\(command.title)」的快捷键")
        .accessibilityLabel("修改\(command.title)快捷键")
        .accessibilityValue(settings.combination(command)?.label ?? "未设置")
    }

    private func normalized(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: "command|cmd", with: "⌘", options: .regularExpression)
            .replacingOccurrences(of: "control|ctrl", with: "⌃", options: .regularExpression)
            .replacingOccurrences(of: "option|alt", with: "⌥", options: .regularExpression)
            .replacingOccurrences(of: "shift", with: "⇧")
            .filter { !$0.isWhitespace }
    }
}

private struct ShortcutKeycaps: View {
    let combination: ShortcutCombination?

    var body: some View {
        if let combination {
            HStack(spacing: 3) {
                ForEach(Array(combination.keycaps.enumerated()), id: \.offset) { _, key in
                    Text(key)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 4)
                        .frame(minWidth: 18, minHeight: 22)
                        .background(Theme.colors.raised.color, in: .rect(cornerRadius: 4))
                        .overlay {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.colors.hairline.color)
                        }
                }
            }
            .fixedSize()
        } else {
            Text("未设置").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ShortcutRecordingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var settings: ShortcutSettings
    let command: ShortcutCommand
    @State private var candidate: ShortcutCombination?
    @State private var invalid = false
    @State private var registrationError: String?

    init(settings: ShortcutSettings, command: ShortcutCommand) {
        self.settings = settings
        self.command = command
        _candidate = State(initialValue: settings.combination(command))
    }

    private var conflict: String? {
        if invalid { return "请使用 ⌘、⌃ 或 ⌥，再配合一个普通键。" }
        guard let candidate else { return nil }
        return settings.conflict(for: candidate, command: command) ?? registrationError
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("修改「\(command.title)」").font(.title3.weight(.semibold))
            Text("直接按下新的组合键，Esc 可取消。")
                .font(.callout).foregroundStyle(.secondary)
            ShortcutKeycaps(combination: candidate)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Theme.colors.raised.color, in: .rect(cornerRadius: 8))
                .accessibilityLabel("已录入的快捷键")
                .accessibilityValue(candidate?.label ?? "未设置")
            if let conflict {
                Label(conflict, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.red)
                    .accessibilityIdentifier("shortcut-conflict")
            }
            HStack {
                Button("恢复默认") { stage(command.defaultCombination) }
                Button("取消绑定") { stage(nil) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if ShortcutCommand.global.contains(command), let candidate,
                       let error = settings.validateGlobalBinding?(command, candidate) {
                        registrationError = error
                        return
                    }
                    if settings.set(candidate, for: command) { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(conflict != nil)
            }
        }
        .padding(22)
        .frame(width: 440)
        .background {
            ShortcutKeyRecorder { event in
                if let combination = ShortcutCombination(event: event) {
                    stage(combination)
                } else {
                    invalid = true
                    registrationError = nil
                }
            }
            .frame(width: 0, height: 0)
        }
        .onAppear { settings.shortcutRecordingChanged?(true) }
        .onDisappear { settings.shortcutRecordingChanged?(false) }
    }

    private func stage(_ combination: ShortcutCombination?) {
        candidate = combination
        invalid = false
        registrationError = nil
    }
}

private struct ShortcutKeyRecorder: NSViewRepresentable {
    let record: (NSEvent) -> Void

    func makeNSView(context: Context) -> CaptureView { CaptureView() }

    func updateNSView(_ view: CaptureView, context: Context) { view.record = record }

    static func dismantleNSView(_ view: CaptureView, coordinator: ()) { view.stop() }

    final class CaptureView: NSView {
        var record: ((NSEvent) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.isKeyWindow else { return event }
                let flags = event.modifierFlags.intersection(ShortcutCombination.supportedModifiers)
                if flags.isEmpty && [UInt16(36), 48, 53, 76].contains(event.keyCode) { return event }
                if event.keyCode == 48 && flags == .shift { return event }
                if !event.isARepeat { self.record?(event) }
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
