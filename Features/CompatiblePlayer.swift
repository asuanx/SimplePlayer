import SwiftUI

/// Only the decoder without AVKit needs a transport of its own.
struct CompatiblePlayer: View {
    let engine: CompatibleEngine
    let session: Session
    @Binding var expanded: Bool

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var dragging = false
    @State private var activity = 0
    @State private var brightnessStart: Double?

    private var keepsControls: Bool { voiceOver || switchControl || dragging || !session.playing }
    private var showsControls: Bool { visible || keepsControls }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let compact = width > geometry.size.height
            ZStack {
                CompatibleSurface(engine: engine, session: session, controls: showsControls ? 66 : 14)
                    .ignoresSafeArea(.container, edges: expanded ? .all : [])
                    .contentShape(Rectangle())
                    .gesture(taps(width: width))
                    .simultaneousGesture(brightness(width: width),
                                         including: session.prefs.gestures ? .all : .none)
                if showsControls && session.phase != .loading {
                    if brightnessStart == nil {
                        transport
                            .offset(y: compact ? -28 : 0)
                            .transition(.opacity)
                    }
                    CompatibleProgress(session: session, dragging: $dragging, expanded: $expanded, activity: touch)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                }
                if brightnessStart != nil {
                    Label("\(Int((session.brightness * 100).rounded()))%", systemImage: "sun.max.fill")
                        .font(.headline.monospacedDigit())
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                }
            }
            .foregroundStyle(.white)
            .tint(.white)
            .animation(motion, value: showsControls)
        }
        .onChange(of: keepsControls) { _, _ in touch() }
        .task(id: activity) {
            guard !keepsControls, visible else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if !keepsControls { visible = false }
        }
        .accessibilityAction(.escape) {
            if expanded { expanded = false }
            touch()
        }
    }

    private var transport: some View {
        HStack(spacing: 32) {
            TenSecondJump(session: session, forward: false, onSeek: touch)
            playButton
            TenSecondJump(session: session, forward: true, onSeek: touch)
        }
        .buttonStyle(.plain)
        .shadow(color: .black.opacity(0.7), radius: 5, y: 1)
    }

    @ViewBuilder private var playButton: some View {
        let button = Button {
            session.toggle()
            touch()
        } label: {
            Label(session.playing ? "暂停" : "播放", systemImage: session.playing ? "pause.fill" : "play.fill")
                .labelStyle(.iconOnly)
                .font(.title)
                .frame(width: 48, height: 48)
        }
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("compatPlay")
        if #available(iOS 26.0, *) {
            button.buttonStyle(.glass)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private func touch() {
        visible = true
        activity += 1
    }

    private func toggleControls() {
        if showsControls && !keepsControls { visible = false }
        else { touch() }
    }

    private func taps(width: CGFloat) -> some Gesture {
        SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture())
            .onEnded { result in
                switch result {
                case .first(let event):
                    guard session.prefs.gestures else { toggleControls(); return }
                    session.seek(session.position + (event.location.x < width / 2 ? -10000 : 10000))
                    touch()
                case .second:
                    toggleControls()
                }
            }
    }

    private func brightness(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard session.prefs.gestures, value.startLocation.x > 30,
                      value.startLocation.x < width / 2,
                      abs(value.translation.height) > abs(value.translation.width) else { return }
                if brightnessStart == nil { brightnessStart = session.brightness }
                session.changeBrightness((brightnessStart ?? 0) - Double(value.translation.height) / 240)
            }
            .onEnded { _ in brightnessStart = nil }
    }
}

private struct CompatibleProgress: View {
    let session: Session
    @Binding var dragging: Bool
    @Binding var expanded: Bool
    let activity: () -> Void
    @State private var scrub: Double?
    @Environment(\.dynamicTypeSize) private var textSize

    private var progress: Double { scrub ?? Double(min(session.duration, session.position)) }

    var body: some View {
        HStack(spacing: 12) {
            Text(playbackTime(Int(progress))).accessibilityHidden(true)
            Slider(value: Binding(get: { progress }, set: { value in
                if dragging { scrub = value }
                else { session.seek(Int(value)); activity() }
            }), in: 0...Double(max(1, session.duration)), onEditingChanged: { editing in
                dragging = editing
                if !editing {
                    if let scrub { session.seek(Int(scrub)) }
                    scrub = nil
                }
                activity()
            })
            .frame(minHeight: 44)
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(playbackTime(Int(progress)))，共 \(playbackTime(session.duration))")
            .accessibilityIdentifier("compatTimeline")
            .disabled(session.duration == 0)
            if !textSize.isAccessibilitySize {
                Text(playbackTime(session.duration))
                    .foregroundStyle(.white.opacity(0.86)).accessibilityHidden(true)
            }
            Button {
                expanded.toggle()
                activity()
            } label: {
                Label(expanded ? "退出全屏" : "全屏",
                      systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .labelStyle(.iconOnly).font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compatFullscreen")
        }
        .font(.footnote.monospacedDigit().weight(.medium))
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.leading, 22).padding(.trailing, 10).padding(.bottom, 8)
        .padding(.top, 12)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.74)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom))
    }
}
