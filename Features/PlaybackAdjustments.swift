import SwiftUI
import MediaPlayer

#if !targetEnvironment(simulator)
private struct Volume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsRouteButton = false
        view.accessibilityLabel = "系统音量"
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
#endif

struct TenSecondJump: View {
    let session: Session
    let forward: Bool
    var inSheet = false
    var onSeek: () -> Void = {}

    var body: some View {
        Button {
            session.seek(session.position + (forward ? 10000 : -10000))
            onSeek()
        } label: {
            Label(forward ? "前进十秒" : "后退十秒", systemImage: forward ? "goforward.10" : "gobackward.10")
                .labelStyle(.iconOnly).font(.title2.weight(.medium))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier(inSheet ? (forward ? "adjustForward10" : "adjustBack10") : (forward ? "forward10" : "back10"))
    }
}

struct PlaybackAdjustments: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 0) {
                        TenSecondJump(session: session, forward: false, inSheet: true)
                        AdjustmentTime(session: session, forward: false)
                        Text("/").foregroundStyle(.secondary).accessibilityHidden(true)
                        AdjustmentTime(session: session, forward: true)
                        TenSecondJump(session: session, forward: true, inSheet: true)
                    }
                    .buttonStyle(.plain)
                    .font(.body.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    HStack(spacing: 16) {
                        Image(systemName: "sun.min.fill").accessibilityHidden(true).frame(width: 24)
                        Slider(value: Binding(get: { session.brightness }, set: session.changeBrightness))
                            .accessibilityLabel("屏幕亮度")
                            .accessibilityIdentifier("brightness")
                        Image(systemName: "sun.max.fill").accessibilityHidden(true).frame(width: 24)
                    }.frame(minHeight: 44)
                    #if !targetEnvironment(simulator)
                    HStack(spacing: 16) {
                        Image(systemName: "speaker.fill").accessibilityHidden(true).frame(width: 24)
                        Volume().frame(minHeight: 44)
                        Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true).frame(width: 24)
                    }.frame(minHeight: 44)
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("播放调节")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear { session.syncBrightness() }
        }
        .presentationDragIndicator(.visible)
        .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.height(compactHeight), .large])
    }

    private var compactHeight: CGFloat {
        #if targetEnvironment(simulator)
        226
        #else
        292
        #endif
    }

}

// The position clock changes continuously. Keep the sheet and native slider
// stable by confining that observation to this readout.
private struct AdjustmentTime: View {
    let session: Session
    let forward: Bool
    @State private var start: Double?

    var body: some View {
        let value = forward ? session.duration : session.position
        Text(playbackTime(value))
            .foregroundStyle(forward ? .secondary : .primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
            .accessibilityLabel(forward ? "总时长" : "已播放")
            .accessibilityValue(playbackTime(value))
            .onTapGesture(count: 2) {
                if session.prefs.gestures { session.seek(session.position + (forward ? 10000 : -10000)) }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { event in
                guard session.prefs.gestures, !forward else { return }
                if start == nil {
                    session.syncBrightness()
                    start = session.brightness
                }
                session.changeBrightness((start ?? 0) - Double(event.translation.height) / 180)
            }.onEnded { _ in start = nil }, including: session.prefs.gestures && !forward ? .all : .none)
    }
}
