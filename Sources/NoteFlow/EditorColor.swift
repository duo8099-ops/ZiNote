import AppKit

enum EditorColor: String, CaseIterable, Identifiable, Codable {
    case red, orange, yellow, green, blue, purple, gray

    var id: Self { self }

    var title: String {
        switch self {
        case .red: "红色"
        case .orange: "橙色"
        case .yellow: "黄色"
        case .green: "绿色"
        case .blue: "蓝色"
        case .purple: "紫色"
        case .gray: "灰色"
        }
    }

    func color(for target: TextColorTarget) -> NSColor {
        if let slot = Theme.colors.editorPalette[rawValue] {
            return (target == .foreground ? slot.foreground : slot.background).nsColor()
        }
        return NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            switch target {
            case .foreground:
                return Self.rgb(dark ? lightInk : darkInk)
            case .background:
                return Self.rgb(dark ? darkWash : lightWash)
            }
        }
    }

    private var darkInk: UInt32 {
        switch self {
        case .red: 0xA62736
        case .orange: 0x8C4A08
        case .yellow: 0x745800
        case .green: 0x28614A
        case .blue: 0x2257A5
        case .purple: 0x67419B
        case .gray: 0x575E68
        }
    }

    private var lightInk: UInt32 {
        switch self {
        case .red: 0xFF9BA7
        case .orange: 0xFFC38C
        case .yellow: 0xF4D56C
        case .green: 0x91D7B2
        case .blue: 0x9DC2FF
        case .purple: 0xD1AEFF
        case .gray: 0xB8C0CB
        }
    }

    private var lightWash: UInt32 {
        switch self {
        case .red: 0xFCE3E7
        case .orange: 0xFFEBCD
        case .yellow: 0xFFF1B5
        case .green: 0xDBF1E4
        case .blue: 0xDFECFF
        case .purple: 0xEFE3FC
        case .gray: 0xE9ECEF
        }
    }

    private var darkWash: UInt32 {
        switch self {
        case .red: 0x533039
        case .orange: 0x513922
        case .yellow: 0x51451C
        case .green: 0x284537
        case .blue: 0x283C55
        case .purple: 0x433353
        case .gray: 0x3A4149
        }
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum TextColorTarget {
    case foreground, background

    var attribute: NSAttributedString.Key { self == .foreground ? .foregroundColor : .backgroundColor }

    var paletteAttribute: NSAttributedString.Key {
        .init(self == .foreground ? "NoteFlowTextColor" : "NoteFlowBackgroundColor")
    }

    func apply(_ color: EditorColor?, to attributes: inout [NSAttributedString.Key: Any]) {
        attributes[paletteAttribute] = color?.rawValue
        attributes[attribute] = color?.color(for: self) ?? (self == .foreground ? Theme.colors.ink.nsColor() : nil)
    }
}

struct EditorColorRun: Codable, Equatable {
    let range: NSRange
    let foreground: EditorColor?
    let background: EditorColor?

    func restore(in text: NSMutableAttributedString) {
        guard range.location >= 0, range.length > 0, range.location <= text.length,
              range.length <= text.length - range.location else { return }
        for (target, color) in [(TextColorTarget.foreground, foreground), (.background, background)] {
            guard let color else { continue }
            text.addAttribute(target.paletteAttribute, value: color.rawValue, range: range)
            text.addAttribute(target.attribute, value: color.color(for: target), range: range)
        }
    }
}
