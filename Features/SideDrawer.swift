import SwiftUI

/// Trailing overlay drawer for landscape playback settings.
/// Overlays the trailing edge without squeezing the video stage or placing a
/// transparent hit blocker over the leading video, so subtitles stay at their
/// true size and position for accurate live judgment.
struct SideDrawer<Content: View>: View {
    let width: CGFloat
    var extendsToTopEdge = true
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0

    private var verticalEdges: Edge.Set {
        extendsToTopEdge ? [.top, .bottom] : [.bottom]
    }

    private var backgroundEdges: Edge.Set {
        extendsToTopEdge ? [.top, .bottom, .trailing] : [.bottom, .trailing]
    }

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color(uiColor: .separator))
                    .frame(width: 0.5)
                    .ignoresSafeArea(edges: verticalEdges)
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
            .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: verticalEdges)
            .gesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        if dx > 0 && abs(dx) > abs(dy) * 0.7 {
                            dragOffset = dx
                        } else if dragOffset != 0 {
                            dragOffset = 0
                        }
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        let predicted = value.predictedEndTranslation.width
                        if (dx > 44 || predicted > 96) && abs(dx) > abs(dy) {
                            dragOffset = 0
                            onDismiss()
                        } else {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                dragOffset = 0
                            }
                        }
                    }
            )

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: backgroundEdges)
        .shadow(color: .black.opacity(0.45), radius: 14, x: -4, y: 0)
        .offset(x: max(0, dragOffset))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { onDismiss() }
    }
}

/// Compact inline header for panels rendered inside `SideDrawer`.
/// Keeps landscape panels out of a nested `NavigationStack` so opening a drawer
/// never conflicts with the outer library `NavigationStack`.
struct DrawerHeader: View {
    let title: LocalizedStringKey
    var backTitle: LocalizedStringKey? = nil
    var onBack: (() -> Void)? = nil
    let actionTitle: LocalizedStringKey
    let onAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let backTitle, let onBack {
                    Button(action: onBack) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.backward")
                                .font(.body.weight(.semibold))
                            Text(backTitle)
                                .font(.body)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .layoutPriority(1)
                }
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: backTitle == nil ? .leading : .center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("drawerTitle")
                Button(action: onAction) {
                    Text(actionTitle)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .layoutPriority(1)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: [.trailing])
            Divider()
        }
    }
}
