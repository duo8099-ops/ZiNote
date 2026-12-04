import AppKit
import SwiftUI
import os

struct SkinColor: Codable {
    let light: String
    let dark: String
    var lightOpacity: Double? = nil
    var darkOpacity: Double? = nil

    init(_ light: String, _ dark: String, opacity: (Double, Double)? = nil) {
        self.light = light
        self.dark = dark
        lightOpacity = opacity?.0
        darkOpacity = opacity?.1
    }

    var valid: Bool {
        [light, dark].allSatisfy { $0.count == 7 && $0.hasPrefix("#") && UInt32($0.dropFirst(), radix: 16) != nil }
            && [lightOpacity ?? 1, darkOpacity ?? 1].allSatisfy { (0...1).contains($0) }
    }

    func nsColor() -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = UInt32((isDark ? dark : light).dropFirst(), radix: 16) ?? 0
            return NSColor(srgbRed: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                           blue: Double(hex & 255) / 255, alpha: (isDark ? darkOpacity : lightOpacity) ?? 1)
        }
    }

    var color: Color { Color(nsColor: nsColor()) }
}

struct SkinColorSlot: Codable {
    let foreground: SkinColor
    let background: SkinColor
}

struct SkinColors: Codable {
    let windowBg, canvas, sidebar, raised, hairline, ink, ink2, ink3, accent, accentSoft, separatorStrong: SkinColor
    var editorPalette: [String: SkinColorSlot] = [:]

    var panelFill: LinearGradient {
        LinearGradient(colors: [canvas.color, raised.color], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// ZiNote Prism AI 专属棱光渐变（仅用于 AI 入口与星标徽章）。
    static var aiGradient: LinearGradient {
        LinearGradient(
            colors: [
                SkinColor("#2E5BFF", "#5B7BFF").color,
                SkinColor("#635BFF", "#7C6CFF").color,
                SkinColor("#0EA5E9", "#22B8EE").color
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var starColor: Color {
        SkinColor("#F59E0B", "#FBBF24").color
    }

    var valid: Bool {
        [windowBg, canvas, sidebar, raised, hairline, ink, ink2, ink3, accent, accentSoft, separatorStrong]
            .allSatisfy(\.valid) && editorPalette.values.allSatisfy { $0.foreground.valid && $0.background.valid }
    }
}

struct SkinMetrics: Codable {
    let itemRadius, panelRadius, blockRadius, hairlineWidth, pageWidth, pageInset: CGFloat
    let sidebarItemHeight, sidebarInset, commandRowHeight: CGFloat
    let panelShadow: SkinColor
    let shadowRadius, shadowY: CGFloat
    /// 面板内控件高度：动作按钮、输入框、列表行。
    var controlHeight: CGFloat = 30
    /// 状态层不透明度：hover / pressed 都叠 ink，不叠强调色。
    var stateHover: CGFloat = 0.05
    var statePress: CGFloat = 0.09
    /// 键盘焦点环，画在控件外侧，不改尺寸。
    var focusRingWidth: CGFloat = 2
    var focusRingOpacity: CGFloat = 0.30
    /// 正文首行到页头下方的留白。
    var pageTop: CGFloat = 44

    /// 形状语汇：默认全部使用小圆角；保留该判断供外部皮肤使用胶囊形态。
    var isPill: Bool { itemRadius >= 99 }

    /// 全软件统一连续曲率圆角分级（严格五级：小徽章 5 · 按钮/行项 8 · 卡片/输入 10 · 浮层/工作区 12 · 弹窗 14）。
    enum Radius {
        static let xs: CGFloat = 5
        static let sm: CGFloat = 8
        static let md: CGFloat = 10
        static let lg: CGFloat = 12
        static let xl: CGFloat = 14
    }

    /// 全局骨架：所有配色共享，不再由皮肤控制。
    static let sidebarWidth: CGFloat = 244
    static let sidebarMinWidth: CGFloat = 196
    static let railWidth: CGFloat = 24
    static let footerHeight: CGFloat = 48
    static let controlRadius: CGFloat = 8
    static let widePage: CGFloat = 1120
    static let editorTextInset: CGFloat = 9
    static let blockGap: CGFloat = 28
    static let titleGap: CGFloat = 18
    static let gridRadius: CGFloat = 4
    static let toolbarInset: CGFloat = 7
    static let toolbarIcon: CGFloat = 13
    static let sectionFont: CGFloat = 11
}

enum SkinWeight: String, Codable {
    case medium, semibold
    var fontWeight: NSFont.Weight { self == .medium ? .medium : .semibold }
}

/// 动效曲线：easeOut 干脆，standard 中性，emphasized 缓出。
enum SkinCurve: String, Codable {
    case easeOut, standard, emphasized
}

struct SkinType: Codable {
    let titleSize: CGFloat
    let titleWeight, headingWeight: SkinWeight
    let tracking, h1, h2, h3, body, bodyLineHeight, meta, selectionDuration: CGFloat
    var motionCurve: SkinCurve = .easeOut

    var motion: Animation {
        switch motionCurve {
        case .easeOut: return .easeOut(duration: selectionDuration)
        case .standard: return .timingCurve(0.2, 0, 0, 1, duration: selectionDuration)
        case .emphasized: return .timingCurve(0.05, 0.7, 0.1, 1, duration: selectionDuration)
        }
    }

    func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: h1
        case 2: h2
        default: h3
        }
    }

    var lineSpacing: CGFloat { max(0, body * (bodyLineHeight - 1.30)) }
}

enum SidebarStyle: String, Codable { case flat, floating }
enum ActionStyle: String, Codable { case toolbar, fab }
enum ColumnStyle: String, Codable { case rule, tint }
enum PanelStyle: String, Codable { case material, solid }
/// 页面行的标记：带文档图标，或只有文字（Notion 式，把注意力全部给标题）。
enum SidebarRowStyle: String, Codable { case icon, plain }

struct SkinStructure: Codable {
    let sidebar: SidebarStyle
    let primaryAction: ActionStyle
    let columns: ColumnStyle
    let panel: PanelStyle
    var sidebarRow: SidebarRowStyle = .icon
}

struct Skin: Codable, Identifiable {
    let id, name: String
    var description: String = ""
    let colors: SkinColors
    let metrics: SkinMetrics
    let type: SkinType
    let structure: SkinStructure

    /// 全局骨架：所有配色共享同一组尺寸与字阶，切肤只换颜色。
    static let sharedMetrics = SkinMetrics(
        itemRadius: 8, panelRadius: 14, blockRadius: 10, hairlineWidth: 1, pageWidth: 760, pageInset: 40,
        sidebarItemHeight: 32, sidebarInset: 0, commandRowHeight: 34,
        panelShadow: SkinColor("#0F1422", "#000000", opacity: (0.12, 0.48)), shadowRadius: 20, shadowY: 8,
        controlHeight: 30, stateHover: 0.045, statePress: 0.08, focusRingWidth: 2, focusRingOpacity: 0.28,
        pageTop: 42)

    static let sharedType = SkinType(
        titleSize: 31, titleWeight: .semibold, headingWeight: .semibold, tracking: -0.022,
        h1: 24, h2: 20, h3: 16.5, body: 15.5, bodyLineHeight: 1.74, meta: 12, selectionDuration: 0.10,
        motionCurve: .easeOut)

    static let sharedStructure = SkinStructure(sidebar: .flat, primaryAction: .toolbar,
                                               columns: .rule, panel: .solid, sidebarRow: .icon)

    /// 澄光 · Prism：Apple HIG 浮纸层 + Linear 精密微对比 + 钴蓝强调（浅色澄光 / 深色曜石）。
    static let prism = Skin(id: "prism", name: "钴蓝", description: "默认 · 浮纸通透与精准钴蓝", colors: SkinColors(
        windowBg: SkinColor("#F2F4F7", "#101218"),
        canvas: SkinColor("#FFFFFF", "#161A23"),
        sidebar: SkinColor("#F2F4F7", "#101218"),
        raised: SkinColor("#F7F8FA", "#1D222E"),
        hairline: SkinColor("#E5E8EE", "#262C3A"),
        ink: SkinColor("#14171F", "#F2F4F8"),
        ink2: SkinColor("#4E5668", "#9AA3B5"),
        ink3: SkinColor("#6E778B", "#7E889C"),
        accent: SkinColor("#2E5BFF", "#6889FF"),
        accentSoft: SkinColor("#EBF0FF", "#202B4A"),
        separatorStrong: SkinColor("#CFD5E0", "#353E50"),
        editorPalette: [
            "red": slot("#BE123C", "#FDA4AF", "#FFF1F2", "#471D2A"),
            "orange": slot("#C2410C", "#FDBA74", "#FFF7ED", "#472A18"),
            "yellow": slot("#925A06", "#FDE047", "#FEF9C3", "#433817"),
            "green": slot("#047857", "#6EE7B7", "#ECFDF5", "#163B2F"),
            "blue": slot("#1D4ED8", "#93C5FD", "#EFF6FF", "#1A2F52"),
            "purple": slot("#6D28D9", "#C4B5FD", "#F5F3FF", "#30214F"),
            "gray": slot("#475569", "#CBD5E1", "#F1F5F9", "#28303E"),
        ]),
        metrics: sharedMetrics, type: sharedType, structure: sharedStructure)

    private static let neutralEditorPalette: [String: SkinColorSlot] = [
        "red": slot("#B4232A", "#FF8A8A", "#FBE7E8", "#4A2325"),
        "orange": slot("#9A5B13", "#FFB067", "#FAEEDF", "#4A3420"),
        "yellow": slot("#7A6000", "#E8CE5A", "#FAF1CE", "#453D1C"),
        "green": slot("#0F7B5C", "#63D3A8", "#DFF3EA", "#1F4034"),
        "blue": slot("#1A5FBF", "#8BB8FF", "#E3EDFD", "#1F3149"),
        "purple": slot("#6A3FB5", "#BE9BF5", "#EDE5FB", "#322747"),
        "gray": slot("#5A6272", "#A5AEBD", "#EEF1F5", "#2C313A"),
    ]

    static let pureWhite = desktopPalette("pure-white", "霜白", "白底与灰阶", colors: SkinColors(
        windowBg: SkinColor("#FFFFFF", "#161616"), canvas: SkinColor("#FFFFFF", "#191919"),
        sidebar: SkinColor("#FFFFFF", "#191919"), raised: SkinColor("#F7F7F7", "#242424"),
        hairline: SkinColor("#E6E6E6", "#363636"), ink: SkinColor("#191919", "#F4F4F4"),
        ink2: SkinColor("#484848", "#C2C2C2"), ink3: SkinColor("#696969", "#A1A1A1"),
        accent: SkinColor("#303030", "#DEDEDE"), accentSoft: SkinColor("#EFEFEF", "#343434"),
        separatorStrong: SkinColor("#C9C9C9", "#626262"), editorPalette: neutralEditorPalette))

    /// 旧版自定义皮肤省略字段时沿用这份配色。
    fileprivate static let customSkinDefaults = Skin(id: "calm", name: "静水深流", description: "冷灰侧栏 · 墨蓝强调", colors: SkinColors(
        windowBg: SkinColor("#F6F8FA", "#101418"), canvas: SkinColor("#FFFFFF", "#151A20"),
        sidebar: SkinColor("#EEF1F5", "#1A1F26"), raised: SkinColor("#F4F6F9", "#20262E"),
        hairline: SkinColor("#E1E5EB", "#2D343D"), ink: SkinColor("#101828", "#E7ECF2"),
        ink2: SkinColor("#475467", "#A9B4C2"), ink3: SkinColor("#667085", "#7B8794"),
        accent: SkinColor("#255989", "#9CC5E8"), accentSoft: SkinColor("#E4EEF6", "#1E3345"),
        separatorStrong: SkinColor("#C6CFDA", "#3E4753"), editorPalette: neutralEditorPalette),
        metrics: sharedMetrics, type: sharedType, structure: sharedStructure)

    static let creamFruit = desktopPalette("cream-fruit", "珊瑚", "奶油白 · 珊瑚强调", colors: SkinColors(
        windowBg: SkinColor("#FFF4EC", "#261A16"), canvas: SkinColor("#FFFFFC", "#2B201B"),
        sidebar: SkinColor("#FCECE2", "#31221B"), raised: SkinColor("#FFF2E9", "#402C23"),
        hairline: SkinColor("#F0DACD", "#503A30"), ink: SkinColor("#392822", "#FFECE0"),
        ink2: SkinColor("#655044", "#E1BEAC"), ink3: SkinColor("#816A5A", "#C19D8E"),
        accent: SkinColor("#B33A21", "#FF9A80"), accentSoft: SkinColor("#FCE1D3", "#562F27"),
        separatorStrong: SkinColor("#C5A394", "#876C60"), editorPalette: neutralEditorPalette))

    var preferredWorkspaceScheme: ColorScheme? { id == Self.pureWhite.id ? .light : nil }
    var insetWorkspace: Bool { id == Self.prism.id || id == Self.creamFruit.id }
    var insetDocumentWorkspace: Bool { insetWorkspace || id == Self.pureWhite.id }
    var footerHasFilledAdd: Bool { id == Self.prism.id || id == Self.creamFruit.id }

    private static func desktopPalette(_ id: String, _ name: String, _ description: String, colors: SkinColors) -> Skin {
        Skin(id: id, name: name, description: description, colors: colors,
             metrics: sharedMetrics, type: sharedType, structure: sharedStructure)
    }

    private static func slot(_ ink: String, _ darkInk: String, _ wash: String, _ darkWash: String) -> SkinColorSlot {
        SkinColorSlot(foreground: SkinColor(ink, darkInk), background: SkinColor(wash, darkWash))
    }

    /// 内置皮肤：设置页不加「自定义」角标，也不能被同名文件覆盖。
    static let builtIns: [Skin] = [.prism, .pureWhite, .creamFruit]
    static let builtInIDs = Set(builtIns.map(\.id))
    fileprivate static let retiredIDs: Set<String> = [
        "warm-paper", "business-navy", "hig", "material", "calm", "studio", "night-neon", "plain", "clear"
    ]

    var valid: Bool {
        colors.valid && metrics.panelShadow.valid && (320...1600).contains(metrics.pageWidth)
            && (0...100).contains(metrics.pageInset) && (20...64).contains(metrics.sidebarItemHeight)
            && (0...32).contains(metrics.sidebarInset)
            && [metrics.itemRadius, metrics.panelRadius, metrics.blockRadius].allSatisfy { (0...999).contains($0) }
            && (0.5...3).contains(metrics.hairlineWidth) && (22...56).contains(metrics.commandRowHeight)
            && (0...64).contains(metrics.shadowRadius) && (0...32).contains(metrics.shadowY)
            && (22...56).contains(metrics.controlHeight)
            && (0...0.3).contains(metrics.stateHover) && (0...0.4).contains(metrics.statePress)
            && (0...6).contains(metrics.focusRingWidth) && (0...0.4).contains(metrics.focusRingOpacity)
            && (0...200).contains(metrics.pageTop)
            && [type.titleSize, type.h1, type.h2, type.h3, type.body, type.meta].allSatisfy { (8...64).contains($0) }
            && (1...3).contains(type.bodyLineHeight) && (-0.2...0.2).contains(type.tracking)
            && (0...0.5).contains(type.selectionDuration)
    }
}

enum Theme {
    fileprivate static let snapshot = OSAllocatedUnfairLock(initialState: Skin.prism)
    static var skin: Skin { snapshot.withLock { $0 } }
    static var colors: SkinColors { skin.colors }
    static var metrics: SkinMetrics { skin.metrics }
    static var type: SkinType { skin.type }
}

extension Notification.Name {
    static let noteFlowSkinDidChange = Notification.Name("NoteFlowSkinDidChange")
}

@MainActor final class SkinStore: ObservableObject {
    static let shared = SkinStore()
    @Published private(set) var current: Skin
    let skins: [Skin]
    let errors: [String]
    let folder: URL
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, folder: URL? = nil) {
        self.defaults = defaults
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NoteFlow/Skins", isDirectory: true)
        let loaded = Self.load(from: self.folder)
        skins = loaded.skins
        errors = loaded.errors
        let prismMigrationKey = "migratedToPrismUI_0_2_136"
        if !defaults.bool(forKey: prismMigrationKey) {
            defaults.set(true, forKey: prismMigrationKey)
            defaults.set(Skin.prism.id, forKey: "skinID")
        }
        let saved = defaults.string(forKey: "skinID")
        let initial = skins.first(where: { $0.id == saved }) ?? .prism
        current = initial
        if let saved, saved != initial.id { defaults.set(initial.id, forKey: "skinID") }
        Theme.snapshot.withLock { $0 = initial }
    }

    func select(_ id: String) {
        guard id != current.id, let skin = skins.first(where: { $0.id == id }) else { return }
        Theme.snapshot.withLock { $0 = skin }
        current = skin
        defaults.set(id, forKey: "skinID")
        NotificationCenter.default.post(name: .noteFlowSkinDidChange, object: self)
    }

    private static func load(from folder: URL) -> (skins: [Skin], errors: [String]) {
        var skins = Skin.builtIns
        var errors: [String] = []
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                     options: [.skipsHiddenFiles])
            let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Skin.customSkinDefaults)) as? [String: Any] ?? [:]
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension.lowercased() == "json" {
                do {
                    guard let values = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
                          let id = values["id"] as? String, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw SkinImportError("需要有效且不重复的 id 和名称")
                    }
                    guard !Skin.retiredIDs.contains(id) else { continue }
                    guard let name = values["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          !skins.contains(where: { $0.id == id }) else {
                        throw SkinImportError("需要有效且不重复的 id 和名称")
                    }
                    let merged = merge(defaults, values)
                    let skin = try JSONDecoder().decode(Skin.self, from: JSONSerialization.data(withJSONObject: merged))
                    guard skin.valid else { throw SkinImportError("颜色或尺寸超出允许范围") }
                    skins.append(skin)
                } catch {
                    errors.append("\(file.lastPathComponent) · \(error is SkinImportError ? error.localizedDescription : "JSON 格式或字段有误")")
                }
            }
        } catch {
            errors.append("皮肤文件夹无法读取")
        }
        return (skins, errors)
    }

    private static func merge(_ defaults: [String: Any], _ custom: [String: Any]) -> [String: Any] {
        defaults.merging(custom) { existing, incoming in
            if let base = existing as? [String: Any], let patch = incoming as? [String: Any] {
                return merge(base, patch)
            }
            return incoming
        }
    }
}

private struct SkinImportError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
