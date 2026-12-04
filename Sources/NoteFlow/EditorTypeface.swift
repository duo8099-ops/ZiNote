import AppKit

extension NSAttributedString.Key {
    static let explicitEditorTypeface = Self("NoteFlowExplicitEditorTypeface")
}

enum EditorTypeface: String, CaseIterable, Identifiable {
    case system, pingFang, yaHei, heiTi

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "系统无衬线"
        case .pingFang: "苹方"
        case .yaHei: "微软雅黑"
        case .heiTi: "黑体"
        }
    }

    var isInstalled: Bool { installedFont(size: 16, emphasized: false) != nil }

    private func installedFont(size: CGFloat, emphasized: Bool) -> NSFont? {
        let names: [String]
        switch self {
        case .system: return .systemFont(ofSize: size, weight: emphasized ? .semibold : .regular)
        case .pingFang: names = emphasized ? ["PingFangSC-Semibold"] : ["PingFangSC-Regular"]
        case .yaHei: names = emphasized ? ["MicrosoftYaHei-Bold", "Microsoft YaHei Bold"] : ["MicrosoftYaHei", "Microsoft YaHei"]
        case .heiTi: names = emphasized ? ["STHeitiSC-Medium"] : ["STHeitiSC-Light"]
        }
        return names.lazy.compactMap { NSFont(name: $0, size: size) }.first
    }

    func font(size: CGFloat, emphasized: Bool = false) -> NSFont {
        installedFont(size: size, emphasized: emphasized)
            ?? installedFont(size: size, emphasized: false)
            ?? Self.pingFang.installedFont(size: size, emphasized: emphasized)
            ?? .systemFont(ofSize: size, weight: emphasized ? .semibold : .regular)
    }

    func font(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        if self == .system { return .systemFont(ofSize: size, weight: weight) }
        if weight == .medium, self == .pingFang,
           let medium = NSFont(name: "PingFangSC-Medium", size: size) { return medium }
        return font(size: size, emphasized: weight == .semibold)
    }

    func replacingFamily(of source: NSFont) -> NSFont {
        let manager = NSFontManager.shared
        let traits = manager.traits(of: source)
        let chosen = font(size: source.pointSize, emphasized: traits.contains(.boldFontMask))
        return traits.contains(.italicFontMask) ? manager.convert(chosen, toHaveTrait: .italicFontMask) : chosen
    }

    func adapted(_ source: NSFont) -> NSFont {
        let manager = NSFontManager.shared
        let traits = manager.traits(of: source)
        let name = source.fontName.lowercased()
        let appFont = [".applesystemui", ".sfns", "helveticaneue", "pingfangsc", "microsoftyahei", "stheitisc"]
            .contains { name.hasPrefix($0) }
        // Keep pasted font families, existing italic faces, and monospaced code.
        guard appFont, !source.isFixedPitch, !traits.contains(.italicFontMask) else { return source }
        return font(size: source.pointSize, emphasized: traits.contains(.boldFontMask) || manager.weight(of: source) >= 7)
    }

    func apply(to text: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: text.length)
        var changes: [(NSRange, NSFont)] = []
        text.enumerateAttributes(in: fullRange) { attributes, range, _ in
            guard attributes[.explicitEditorTypeface] == nil, let current = attributes[.font] as? NSFont else { return }
            let next = adapted(current)
            if current != next { changes.append((range, next)) }
        }
        guard !changes.isEmpty else { return }
        text.beginEditing()
        for (range, font) in changes { text.addAttribute(.font, value: font, range: range) }
        text.endEditing()
    }

    func apply(to attributes: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        var result = attributes
        if attributes[.explicitEditorTypeface] == nil, let font = attributes[.font] as? NSFont {
            result[.font] = adapted(font)
        }
        return result
    }
}
