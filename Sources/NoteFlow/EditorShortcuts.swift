import SwiftUI
import AppKit

enum EditorShortcut: String, CaseIterable {
    case bigger, smaller, resetSize, bold, italic, underline, highlight, improve, paragraphMenu

    var title: String {
        switch self {
        case .bigger: "放大所选文字"
        case .smaller: "缩小所选文字"
        case .resetSize: "恢复正文字号"
        case .bold: "加粗"
        case .italic: "斜体"
        case .underline: "下划线"
        case .highlight: "高亮"
        case .improve: "用 AI 优化选中文字"
        case .paragraphMenu: "打开段落菜单"
        }
    }

    var key: Character {
        switch self {
        case .bigger: "="
        case .smaller: "-"
        case .resetSize: "0"
        case .bold: "b"
        case .italic: "i"
        case .underline: "u"
        case .highlight: "h"
        case .improve: "j"
        case .paragraphMenu: "/"
        }
    }

    var defaultCombination: ShortcutCombination {
        switch self {
        case .highlight: .init(String(key), [.command, .shift])
        case .improve: .init(String(key), [.command, .option])
        default: .init(String(key))
        }
    }

    @MainActor static func matching(_ event: NSEvent) -> Self? {
        guard let pressed = ShortcutCombination(event: event) else { return nil }
        return allCases.first {
            let command = ShortcutCommand.editor($0)
            guard let configured = ShortcutSettings.shared.combination(command) else { return false }
            return command.triggers(for: configured).contains(pressed)
        }
    }

    @MainActor @discardableResult func run(in editor: PageTextView) -> Bool {
        guard editor.isEditable, !editor.hasMarkedText() else { return false }
        switch self {
        case .bigger, .smaller, .resetSize, .improve:
            guard editor.selectedRange().length > 0 else { return false }
        default: break
        }
        editor.session?.closeCommands()
        switch self {
        case .bigger: editor.adjustSelectionFontSize(by: 2)
        case .smaller: editor.adjustSelectionFontSize(by: -2)
        case .resetSize: editor.setSelectionFontSize(16)
        case .bold: editor.toggleFont(.boldFontMask)
        case .italic: editor.toggleFont(.italicFontMask)
        case .underline: editor.toggleSelectionUnderline()
        case .highlight: editor.toggleHighlight()
        case .improve: editor.startSelectionImprovement()
        case .paragraphMenu: editor.openLineMenu()
        }
        if self != .paragraphMenu && self != .improve {
            editor.hideSelectionToolbar()
            editor.scheduleSelectionToolbar()
        }
        return true
    }
}
