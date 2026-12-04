import AppKit
import SwiftUI

struct ShortcutCombination: Codable, Hashable {
    static let supportedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
    let key: String
    let modifierBits: UInt

    init(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) {
        self.key = key.lowercased()
        modifierBits = modifiers.intersection(Self.supportedModifiers).rawValue
    }

    init?(event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        self.init(key, event.modifierFlags)
        guard isValid else { return nil }
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: modifierBits) }

    var isValid: Bool {
        guard !modifiers.intersection([.command, .control, .option]).isEmpty,
              modifiers.subtracting(Self.supportedModifiers).isEmpty, key.count == 1 else { return false }
        return key.unicodeScalars.count == 1 && key.unicodeScalars.contains {
            (0x20...0x7e).contains($0.value) || Self.specialKeys[key] != nil
        }
    }

    var shortcut: KeyboardShortcut? {
        guard isValid, let character = key.first else { return nil }
        var flags: EventModifiers = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: flags)
    }

    var keycaps: [String] {
        var result: [String] = []
        if modifiers.contains(.command) { result.append("⌘") }
        if modifiers.contains(.control) { result.append("⌃") }
        if modifiers.contains(.option) { result.append("⌥") }
        if modifiers.contains(.shift) { result.append("⇧") }
        result.append(Self.specialKeys[key] ?? key.uppercased())
        return result
    }

    var label: String { keycaps.joined() }

    private static let specialKeys: [String: String] = {
        var keys = [" ": "Space", "\t": "Tab", "\r": "↩", "\u{8}": "⌫", "\u{7F}": "⌫",
                    "\u{F728}": "⌦", "\u{F700}": "↑", "\u{F701}": "↓",
                    "\u{F702}": "←", "\u{F703}": "→"]
        for index in 1...19 {
            if let scalar = UnicodeScalar(0xF703 + index) { keys[String(scalar)] = "F\(index)" }
        }
        return keys
    }()
}

enum ShortcutCategory: String, CaseIterable {
    case pages = "页面与导航"
    case format = "文本格式"
    case ai = "AI"
}

enum ShortcutCommand: Hashable, Identifiable {
    case newPage, newChild, save, sidebarSearch, search, fullSearch, copyPage, favorite, assistant
    case quickTask, quickDocument
    case editor(EditorShortcut)

    static let global: [Self] = [.quickTask, .quickDocument]
    static let all: [Self] = global + [.newPage, .newChild, .save, .sidebarSearch, .search, .fullSearch, .copyPage, .favorite]
        + EditorShortcut.allCases.filter { $0 != .improve }.map(Self.editor)
        + [.editor(.improve), .assistant]

    var id: String {
        switch self {
        case .newPage: "newPage"
        case .newChild: "newChild"
        case .save: "save"
        case .sidebarSearch: "sidebarSearch"
        case .search: "search"
        case .fullSearch: "fullSearch"
        case .copyPage: "copyPage"
        case .favorite: "favorite"
        case .assistant: "assistant"
        case .quickTask: "quickTask"
        case .quickDocument: "quickDocument"
        case .editor(let command): "editor." + command.rawValue
        }
    }

    var title: String {
        switch self {
        case .newPage: "新建页面"
        case .newChild: "新建子页面"
        case .save: "保存笔记"
        case .sidebarSearch: "搜索页面 / 任务"
        case .search: "搜索笔记"
        case .fullSearch: "全文搜索"
        case .copyPage: "复制整页"
        case .favorite: "收藏 / 取消收藏页面"
        case .assistant: "打开 AI 助手"
        case .quickTask: "快速新增待办"
        case .quickDocument: "快速添加文档"
        case .editor(let command): command.title
        }
    }

    var category: ShortcutCategory {
        switch self {
        case .assistant, .editor(.improve): .ai
        case .editor: .format
        default: .pages
        }
    }

    var scope: String {
        switch self {
        case .editor: "正文编辑"
        case .assistant, .newChild, .copyPage, .favorite: "文档内"
        case .quickTask, .quickDocument: "全局"
        default: "应用内"
        }
    }

    var defaultCombination: ShortcutCombination {
        switch self {
        case .newPage: .init("n")
        case .newChild: .init("n", [.command, .shift])
        case .save: .init("s")
        case .sidebarSearch: .init("f")
        case .search: .init("k")
        case .fullSearch: .init("f", [.command, .shift])
        case .copyPage: .init("c", [.command, .shift])
        case .favorite: .init("d", [.command, .shift])
        case .assistant: .init("j", [.command, .shift])
        case .quickTask: .init("t", [.command, .option, .shift])
        case .quickDocument: .init("n", [.command, .option, .shift])
        case .editor(let command): command.defaultCombination
        }
    }

    func triggers(for combination: ShortcutCombination) -> Set<ShortcutCombination> {
        if self == .editor(.bigger), combination == defaultCombination {
            return [combination, .init("+"), .init("+", [.command, .shift]), .init("=", [.command, .shift])]
        }
        return [combination]
    }
}

@MainActor final class ShortcutSettings: ObservableObject {
    static let shared = ShortcutSettings()
    private static let storageKey = "zinote.shortcutOverrides.v1"

    private enum Override: Codable, Equatable {
        case assigned(ShortcutCombination)
        case unassigned
    }

    @Published private var overrides: [String: Override]
    @Published var globalRegistrationErrors: [ShortcutCommand: String] = [:]
    var globalBindingsChanged: (() -> Void)?
    var shortcutRecordingChanged: ((Bool) -> Void)?
    var validateGlobalBinding: ((ShortcutCommand, ShortcutCombination) -> String?)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let decoded = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: Override].self, from: $0) } ?? [:]
        let ids = Set(ShortcutCommand.all.map(\.id))
        overrides = decoded.filter { id, value in
            guard ids.contains(id) else { return false }
            if case .assigned(let combination) = value { return combination.isValid }
            return true
        }
    }

    var hasOverrides: Bool { !overrides.isEmpty }
    func customized(_ command: ShortcutCommand) -> Bool { overrides[command.id] != nil }

    func combination(_ command: ShortcutCommand) -> ShortcutCombination? {
        switch overrides[command.id] {
        case .assigned(let value): value
        case .unassigned: nil
        case nil: command.defaultCombination
        }
    }

    func keyboardShortcut(_ command: ShortcutCommand) -> KeyboardShortcut? { combination(command)?.shortcut }

    func hint(_ title: String, for command: ShortcutCommand) -> String {
        guard let key = combination(command) else { return title }
        return "\(title)（\(key.label)）"
    }

    func conflict(for combination: ShortcutCombination, command: ShortcutCommand) -> String? {
        guard combination.isValid else { return "请使用 ⌘、⌃ 或 ⌥，再配合一个普通键。" }
        let triggers = command.triggers(for: combination)
        let isGlobal = ShortcutCommand.global.contains(command)
        let systemKey = isGlobal ? combination.globalKey : nil
        if isGlobal, systemKey == nil { return "当前键盘布局无法注册此全局快捷键。" }
        if let reserved = triggers.compactMap({ Self.reserved[$0] }).sorted().first {
            return "「\(reserved)」使用此组合键，请换一个组合键。"
        }
        if let systemKey,
           let reserved = Self.reserved.filter({ $0.key.modifiers == combination.modifiers && $0.key.globalKey == systemKey })
               .values.sorted().first {
            return "「\(reserved)」使用此组合键，请换一个组合键。"
        }
        for other in ShortcutCommand.all where other != command {
            guard let value = self.combination(other) else { continue }
            let otherTriggers = other.triggers(for: value)
            let comparePhysical = isGlobal || ShortcutCommand.global.contains(other)
            let matchesPhysical = comparePhysical && otherTriggers.contains { otherTrigger in
                triggers.contains { trigger in
                    guard trigger.modifiers == otherTrigger.modifiers,
                          let key = trigger.globalKey else { return false }
                    return key == otherTrigger.globalKey
                }
            }
            if !triggers.isDisjoint(with: otherTriggers) || matchesPhysical {
                return "已分配给「\(other.title)」，请换一个组合键。"
            }
        }
        return nil
    }

    @discardableResult func set(_ combination: ShortcutCombination?, for command: ShortcutCommand) -> Bool {
        if let combination, conflict(for: combination, command: command) != nil { return false }
        if combination == command.defaultCombination {
            overrides.removeValue(forKey: command.id)
        } else {
            overrides[command.id] = combination.map(Override.assigned) ?? .unassigned
        }
        persist()
        globalBindingsChanged?()
        return true
    }

    func resetAll() {
        overrides.removeAll()
        persist()
        globalBindingsChanged?()
    }

    private func persist() {
        if overrides.isEmpty { defaults.removeObject(forKey: Self.storageKey) }
        else if let data = try? JSONEncoder().encode(overrides) { defaults.set(data, forKey: Self.storageKey) }
    }

    private static let reserved: [ShortcutCombination: String] = {
        var keys: [ShortcutCombination: String] = [
            .init("q"): "退出应用", .init("w"): "关闭窗口", .init(","): "打开设置",
            .init("z"): "撤销", .init("z", [.command, .shift]): "重做",
            .init("c"): "复制", .init("v"): "粘贴", .init("x"): "剪切", .init("a"): "全选",
            .init("h"): "隐藏应用", .init("m"): "最小化窗口", .init("\t"): "切换应用",
            .init(" "): "聚焦搜索", .init("f", [.command, .control]): "全屏",
            .init("\u{F700}", [.option, .shift]): "表格操作",
            .init("\u{F701}", [.option, .shift]): "表格操作",
            .init("\u{F702}", [.option, .shift]): "表格操作",
            .init("\u{F703}", [.option, .shift]): "表格操作",
        ]
        for index in 1...9 { keys[.init(String(index))] = "打开搜索结果" }
        return keys
    }()
}
