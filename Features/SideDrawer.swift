import SwiftUI

/// Trailing split-pane panel for landscape playback settings.
/// Sits alongside the video stage (never over it with a transparent hit blocker)
/// so the full picture and subtitles remain visible on the leading side.
struct SideDrawer<Content: View>: View {
    let width: CGFloat
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 0.5)
                    .ignoresSafeArea(edges: [.top, .bottom])
                Button(action: onDismiss) {
                    Image(systemName: "chevron.compact.right")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 64)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭面板")
                .accessibilityIdentifier("collapseSideDrawer")
            }
            .frame(width: 44)
            .frame(maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: [.top, .bottom])
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        if value.translation.width > 44 && abs(value.translation.width) > abs(value.translation.height) {
                            onDismiss()
                        }
                    }
            )

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: [.top, .bottom, .trailing])
        .shadow(color: .black.opacity(0.45), radius: 14, x: -4, y: 0)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { onDismiss() }
    }
}
