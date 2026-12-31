import SwiftUI
import MediaPlayer

#if !targetEnvironment(simulator)
private final class AlignedVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        let base = super.volumeSliderRect(forBounds: bounds)
        let height = base.height > 0 ? min(bounds.height, base.height) : bounds.height
        return CGRect(x: bounds.minX, y: bounds.minY + (bounds.height - height) / 2, width: bounds.width, height: height)
    }

    override func routeButtonRect(forBounds bounds: CGRect) -> CGRect {
        .zero
    }
}

private struct Volume: UIViewRepresentable {
    func makeUIView(context: Context) -> AlignedVolumeView {
        let view = AlignedVolumeView(frame: .zero)
        view.backgroundColor = .clear
        view.clipsToBounds = false
        view.showsVolumeSlider = true
        view.showsRouteButton = false
        view.accessibilityLabel = "系统音量"
        return view
    }

    func updateUIView(_ view: AlignedVolumeView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AlignedVolumeView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: 44)
    }
}
#endif

struct TenSecondJump: View {
    let session: Session
    let forward: Bool
    var inSheet = false
    var onSeek: () -> Void = {}

    private var seconds: Int { session.prefs.skipInterval }
    private var symbolName: String {
        "\(forward ? "goforward" : "gobackward").\(seconds)"
    }
    private var accessibilityText: String {
        forward ? String(localized: "前进 \(seconds) 秒") : String(localized: "后退 \(seconds) 秒")
    }

    var body: some View {
        Button {
            session.seek(session.position + (forward ? session.skipIntervalMs : -session.skipIntervalMs))
            onSeek()
        } label: {
            Label(accessibilityText, systemImage: symbolName)
                .labelStyle(.iconOnly).font(.title2.weight(.medium))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier(inSheet ? (forward ? "adjustForward10" : "adjustBack10") : (forward ? "forward10" : "back10"))
    }
}

struct PlaybackAdjustments: View {
    let session: Session
    var inDrawer = false
    var onDismiss: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    private func close() {
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    var body: some View {
        if inDrawer {
            VStack(spacing: 0) {
                DrawerHeader(title: "播放调节", actionTitle: "完成", onAction: close)
                scrollContent
            }
        } else {
            NavigationStack {
                scrollContent
                    .navigationTitle("播放调节")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { close() } }
                    }
            }
            .modifier(SheetPresentation(enabled: true, height: compactHeight, largeOnly: textSize.isAccessibilitySize))
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        TenSecondJump(session: session, forward: false, inSheet: true)
                        AdjustmentTime(session: session, forward: false)
                        Text("/").foregroundStyle(.secondary).accessibilityHidden(true)
                        AdjustmentTime(session: session, forward: true)
                        TenSecondJump(session: session, forward: true, inSheet: true)
                    }
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            AdjustmentTime(session: session, forward: false)
                            Text("/").foregroundStyle(.secondary).accessibilityHidden(true)
                            AdjustmentTime(session: session, forward: true)
                        }
                        HStack(spacing: 24) {
                            TenSecondJump(session: session, forward: false, inSheet: true)
                            TenSecondJump(session: session, forward: true, inSheet: true)
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.body.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                HStack(spacing: 16) {
                    Image(systemName: "sun.min.fill").accessibilityHidden(true).frame(width: 24)
                    Slider(value: Binding(get: { session.brightness }, set: session.changeBrightness))
                        .frame(height: 44)
                        .accessibilityLabel("屏幕亮度")
                        .accessibilityIdentifier("brightness")
                    Image(systemName: "sun.max.fill").accessibilityHidden(true).frame(width: 24)
                }
                .frame(height: 44)
                #if !targetEnvironment(simulator)
                HStack(spacing: 16) {
                    Image(systemName: "speaker.fill").accessibilityHidden(true).frame(width: 24)
                    Volume()
                        .frame(height: 44)
                    Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true).frame(width: 24)
                }
                .frame(height: 44)
                #endif
                if session.supportsAudioDelay {
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("音频同步延迟")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text(session.audioDelayMs == 0 ? "0 毫秒" : "\(session.audioDelayMs > 0 ? "+" : "")\(session.audioDelayMs) 毫秒")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                audioDelayButtons
                            }
                            VStack(spacing: 8) {
                                HStack(spacing: 8) {
                                    Button("-50 毫秒") { session.setAudioDelay(session.audioDelayMs - 50) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                    Button("+50 毫秒") { session.setAudioDelay(session.audioDelayMs + 50) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                Button("归零") { session.setAudioDelay(0) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(session.audioDelayMs == 0)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        Text("用于修正蓝牙耳机或音箱的音画延迟。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let info = session.mediaInfoSummary {
                    Text(info)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, inDrawer ? 16 : 24)
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { session.syncBrightness() }
    }

    @ViewBuilder private var audioDelayButtons: some View {
        Button("-50 毫秒") { session.setAudioDelay(session.audioDelayMs - 50) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
        Button("归零") { session.setAudioDelay(0) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .lineLimit(1)
            .disabled(session.audioDelayMs == 0)
            .frame(minHeight: 44)
        Button("+50 毫秒") { session.setAudioDelay(session.audioDelayMs + 50) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var compactHeight: CGFloat {
        let base: CGFloat
        #if targetEnvironment(simulator)
        base = 240
        #else
        base = 300
        #endif
        return session.supportsAudioDelay ? base + 120 : base
    }
}

private struct SheetPresentation: ViewModifier {
    let enabled: Bool
    let height: CGFloat
    let largeOnly: Bool

    func body(content: Content) -> some View {
        if enabled {
            content
                .presentationDragIndicator(.visible)
                .presentationDetents(largeOnly ? [.large] : [.height(height), .large])
        } else {
            content
        }
    }
}

// The position clock changes continuously. Keep the sheet and native slider
// stable by confining that observation to this readout.
private struct AdjustmentTime: View {
    let session: Session
    let forward: Bool

    var body: some View {
        let value = forward ? session.duration : session.displayPosition
        Text(playbackTime(value))
            .foregroundStyle(forward ? .secondary : .primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
            .accessibilityLabel(forward ? "总时长" : "已播放")
            .accessibilityValue(playbackTime(value))
            .onTapGesture(count: 2) {
                if session.prefs.gestures {
                    session.seek(session.position + (forward ? session.skipIntervalMs : -session.skipIntervalMs))
                }
            }
    }
}
