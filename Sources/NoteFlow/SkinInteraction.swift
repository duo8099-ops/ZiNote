import SwiftUI
import AppKit

// MARK: - 形状

extension SkinMetrics {
    /// 面板内的条目/按钮形状：全圆角皮肤走胶囊，其余走小圆角。
    var chipShape: AnyShape {
        isPill ? AnyShape(Capsule())
               : AnyShape(RoundedRectangle(cornerRadius: max(4, min(itemRadius, 12)), style: .continuous))
    }

    var blockShape: AnyShape {
        AnyShape(RoundedRectangle(cornerRadius: blockRadius, style: .continuous))
    }

    /// 气泡：右下角收窄，指向提问者。
    var bubbleShape: AnyShape {
        let r = isPill ? max(14, blockRadius) : max(7, blockRadius)
        return AnyShape(UnevenRoundedRectangle(
            topLeadingRadius: r, bottomLeadingRadius: r,
            bottomTrailingRadius: 3, topTrailingRadius: r, style: .continuous))
    }
}

extension SkinColors {
    /// 强调容器：胶囊皮肤用实一点的叠色（对应 Material 的 container），紧凑皮肤用 raised 底。
    func container(pill: Bool) -> Color {
        pill ? accent.color.opacity(0.16) : raised.color
    }

    /// 强调色底上的高对比前景色（在深色霜白 #DEDEDE / 深色珊瑚 #FF9A80 上自动切换深色字）。
    var accentInk: Color { Color(nsColor: accentInkNSColor) }

    var accentInkNSColor: NSColor {
        let accentColor = accent
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let bg = isDark ? accentColor.dark : accentColor.light
            let whiteRatio = SkinContrast.ratio("#FFFFFF", bg)
            let darkRatio = SkinContrast.ratio("#14171F", bg)
            if whiteRatio >= darkRatio {
                return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            }
            return NSColor(srgbRed: 20.0 / 255.0, green: 23.0 / 255.0, blue: 31.0 / 255.0, alpha: 1)
        }
    }
}

// MARK: - 状态层

/// 统一的按下/悬停反馈：自动跟踪鼠标悬停并在控件上叠一层柔和 ink（亦兼容外部传入 hovered）。
struct SkinActionStyle: ButtonStyle {
    var shape: AnyShape = AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous))
    var hovered = false
    var mutedHover = false

    func makeBody(configuration: Configuration) -> some View {
        SkinActionBody(configuration: configuration, shape: shape, externalHovered: hovered, mutedHover: mutedHover)
    }

    private struct SkinActionBody: View {
        @ObservedObject private var skins = SkinStore.shared
        @Environment(\.isEnabled) private var isEnabled
        @State private var pointerHovered = false
        let configuration: ButtonStyleConfiguration
        let shape: AnyShape
        let externalHovered: Bool
        let mutedHover: Bool

        var body: some View {
            let metrics = skins.current.metrics
            let ink = skins.current.colors.ink.color
            let isHovering = (externalHovered || pointerHovered) && isEnabled && !mutedHover
            let hoverAmount = isHovering ? max(metrics.stateHover, 0.055) : 0
            let pressAmount = (configuration.isPressed && isEnabled) ? max(metrics.statePress, 0.095) : 0
            let amount = max(hoverAmount, pressAmount)
            configuration.label
                .overlay {
                    shape.fill(ink.opacity(amount))
                        .allowsHitTesting(false)
                        .animation(.easeOut(duration: 0.12), value: amount)
                }
                .contentShape(shape)
                .onHover { pointerHovered = $0 }
        }
    }
}

/// Prism 风格标准主/次按钮（带柔和悬停与按下反馈，全皮肤高对比自适应）。
struct PrismButtonStyle: ButtonStyle {
    var prominent = false
    var height: CGFloat = 32
    var horizontalPadding: CGFloat = 14
    var fontSize: CGFloat = 12.5

    func makeBody(configuration: Configuration) -> some View {
        PrismButtonBody(
            configuration: configuration,
            prominent: prominent,
            height: height,
            horizontalPadding: horizontalPadding,
            fontSize: fontSize
        )
    }

    private struct PrismButtonBody: View {
        @ObservedObject private var skins = SkinStore.shared
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        let height: CGFloat
        let horizontalPadding: CGFloat
        let fontSize: CGFloat

        var body: some View {
            let colors = skins.current.colors
            let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
            let activeHover = hovered && isEnabled
            configuration.label
                .font(.system(size: fontSize, weight: prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? colors.accentInk : colors.ink.color)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .background {
                    if prominent {
                        shape.fill(colors.accent.color)
                            .shadow(color: colors.accent.color.opacity(activeHover ? 0.34 : 0.22),
                                    radius: activeHover ? 7 : 5, y: 1.5)
                    } else {
                        shape.fill(activeHover ? colors.raised.color : colors.canvas.color)
                            .shadow(color: skins.current.metrics.panelShadow.color.opacity(activeHover ? 0.22 : 0.14),
                                    radius: 2, y: 1)
                    }
                }
                .overlay {
                    if !prominent {
                        shape.strokeBorder(activeHover ? colors.separatorStrong.color : colors.separatorStrong.color.opacity(0.85),
                                           lineWidth: 1)
                            .allowsHitTesting(false)
                    } else if activeHover {
                        shape.fill(colors.accentInk.opacity(0.08))
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    if configuration.isPressed && isEnabled {
                        shape.fill(prominent ? Color.black.opacity(0.14) : colors.ink.color.opacity(0.07))
                            .allowsHitTesting(false)
                    }
                }
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(shape)
                .animation(.easeOut(duration: 0.12), value: activeHover)
                .onHover { hovered = $0 }
        }
    }
}

/// 统一的小尺寸图标按钮（用于顶栏、工具栏、日历操作区与侧栏底栏）。
struct PrismIconButtonStyle: ButtonStyle {
    var size: CGFloat = 28
    var active = false
    var bordered = false
    var cornerRadius: CGFloat = SkinMetrics.Radius.sm

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, size: size, active: active, bordered: bordered, cornerRadius: cornerRadius)
    }

    private struct BodyView: View {
        @ObservedObject private var skins = SkinStore.shared
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        let active: Bool
        let bordered: Bool
        let cornerRadius: CGFloat

        var body: some View {
            let colors = skins.current.colors
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            let isHover = hovered && isEnabled
            configuration.label
                .foregroundStyle(active ? colors.accent.color : (isHover ? colors.ink.color : colors.ink2.color))
                .frame(width: size, height: size)
                .background {
                    if active {
                        shape.fill(colors.accentSoft.color)
                    } else if bordered {
                        shape.fill(isHover ? colors.raised.color : colors.canvas.color)
                            .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.14), radius: 2, y: 1)
                    } else if isHover {
                        shape.fill(colors.ink.color.opacity(0.06))
                    }
                }
                .overlay {
                    if active && bordered {
                        shape.strokeBorder(colors.accent.color.opacity(0.36), lineWidth: 1).allowsHitTesting(false)
                    } else if bordered {
                        shape.strokeBorder(colors.separatorStrong.color.opacity(isHover ? 1 : 0.85), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .overlay {
                    if configuration.isPressed && isEnabled {
                        shape.fill(colors.ink.color.opacity(0.08)).allowsHitTesting(false)
                    }
                }
                .opacity(isEnabled ? 1 : 0.42)
                .contentShape(shape)
                .animation(.easeOut(duration: 0.12), value: isHover)
                .onHover { hovered = $0 }
        }
    }
}

/// 隐藏原生灰色标题栏外壳，保留 macOS 交通灯并让浮纸层延展至窗口顶部。
struct PrismWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView { ChromeView() }
    func updateNSView(_ nsView: ChromeView, context: Context) { nsView.apply() }

    final class ChromeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        func apply() {
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            window.isMovableByWindowBackground = false
        }
    }
}

/// 可拖动窗口的区域（放在侧栏顶条和文档页眉空白处）。
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

// MARK: - 焦点环

struct SkinFocusRing: ViewModifier {
    var active: Bool
    var radius: CGFloat

    func body(content: Content) -> some View {
        let metrics = Theme.metrics
        content.overlay {
            if active, metrics.focusRingWidth > 0 {
                RoundedRectangle(cornerRadius: radius + metrics.focusRingWidth, style: .continuous)
                    .strokeBorder(Theme.colors.accent.color.opacity(metrics.focusRingOpacity),
                                  lineWidth: metrics.focusRingWidth)
                    .padding(-(metrics.focusRingWidth + 1))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
    }
}

extension View {
    func skinFocusRing(_ active: Bool, radius: CGFloat) -> some View {
        modifier(SkinFocusRing(active: active, radius: radius))
    }
}

// MARK: - 对比度自检

enum SkinContrast {
    struct Report: Identifiable {
        let id = UUID()
        let label: String
        let ratio: Double
        let required: Double
        var passes: Bool { ratio >= required }
        var text: String { String(format: "%.2f : 1", ratio) }
    }

    static func luminance(_ hex: String) -> Double {
        guard let value = UInt32(hex.dropFirst(), radix: 16) else { return 0 }
        func channel(_ raw: UInt32) -> Double {
            let c = Double(raw) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = channel((value >> 16) & 255)
        let g = channel((value >> 8) & 255)
        let b = channel(value & 255)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func ratio(_ foreground: String, _ background: String) -> Double {
        let a = luminance(foreground), b = luminance(background)
        let light = max(a, b), dark = min(a, b)
        return (light + 0.05) / (dark + 0.05)
    }

    static func badgeForeground(_ preferred: SkinColor, on background: SkinColor, dark: Bool) -> Color {
        let base = dark ? background.dark : background.light
        let ink = dark ? preferred.dark : preferred.light
        if ratio(ink, base) >= 4.5 { return preferred.color }
        return ratio("#FFFFFF", base) >= ratio("#000000", base) ? .white : .black
    }

    /// 按主题算关键配对的对比度。`dark` 为 true 时取深色值。
    static func reports(for skin: Skin, dark: Bool) -> [Report] {
        let colors = skin.colors
        func hex(_ color: SkinColor) -> String { dark ? color.dark : color.light }
        let canvas = hex(colors.canvas)
        return [
            Report(label: "正文 ink / canvas", ratio: ratio(hex(colors.ink), canvas), required: 7),
            Report(label: "次要 ink2 / canvas", ratio: ratio(hex(colors.ink2), canvas), required: 4.5),
            Report(label: "三级 ink3 / canvas", ratio: ratio(hex(colors.ink3), canvas), required: 3),
            Report(label: "强调 accent / canvas", ratio: ratio(hex(colors.accent), canvas), required: 3),
        ]
    }

    /// 只返回不达标的项，用于设置页提示。
    static func warnings(for skin: Skin) -> [String] {
        var result: [String] = []
        for (index, dark) in [false, true].enumerated() {
            let mode = index == 0 ? "浅色" : "深色"
            for report in reports(for: skin, dark: dark) where !report.passes {
                result.append("\(mode) · \(report.label) 只有 \(report.text)，低于 \(String(format: "%.1f", report.required))")
            }
        }
        return result
    }
}
