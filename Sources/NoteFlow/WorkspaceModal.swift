import SwiftUI

struct WorkspaceModal<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let onBackgroundClick: (() -> Void)?
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View {
        GeometryReader { viewport in
            ZStack {
                Color.black.opacity(colorScheme == .dark ? 0.48 : 0.32)
                    .contentShape(Rectangle())
                    .onTapGesture { onBackgroundClick?() }
                    .accessibilityHidden(true)
                content(CGSize(width: max(1, viewport.size.width - 32),
                               height: max(1, viewport.size.height - 32)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    func workspaceModalSurface(radius: CGFloat = 14) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Theme.colors.canvas.color, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(Theme.colors.separatorStrong.color.opacity(0.75), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: Theme.metrics.panelShadow.color, radius: 26, y: 12)
    }
}
