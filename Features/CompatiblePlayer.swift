import SwiftUI

/// Only the decoder without AVKit needs a transport of its own.
struct CompatiblePlayer: View {
    let engine: CompatibleEngine
    let session: Session
    @Binding var expanded: Bool

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var transportState = TransportVisibility()
    @State private var dragging = false
    @State private var adjusting = false
    @State private var jumpDelta = 0
    @State private var jumpToken = 0

    private var keepsControls: Bool { voiceOver || switchControl || dragging || !session.playing }
    private var showsControls: Bool { transportState.visible || keepsControls }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width > geometry.size.height
            ZStack {
                CompatibleSurface(engine: engine, session: session, controls: showsControls ? 66 : 14,
                                  tapped: { transportState.toggle() }, activity: touch, adjusting: { adjusting = $0 },
                                  jumped: { delta in
                                      jumpDelta = (jumpDelta == 0 || (jumpDelta > 0) != (delta > 0)) ? delta : jumpDelta + delta
                                      jumpToken += 1
                                  },
                                  leaveFullscreen: { expanded = false; touch() }, expanded: expanded)
                    .ignoresSafeArea(.container, edges: expanded ? .all : [])
                if showsControls && session.phase != .loading {
                    if !adjusting {
                        transport
                            .offset(y: compact ? -28 : 0)
                            .transition(.opacity)
                    }
                    CompatibleProgress(session: session, dragging: $dragging, expanded: $expanded, activity: touch)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.opacity)
                }
                if adjusting {
                    Label("\(Int((session.brightness * 100).rounded()))%", systemImage: "sun.max.fill")
                        .font(.headline.monospacedDigit())
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                } else if jumpDelta != 0 {
                    let forward = jumpDelta > 0
                    Label(forward ? "+\(jumpDelta) 秒" : "\(jumpDelta) 秒",
                          systemImage: forward ? "goforward.10" : "gobackward.10")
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
        .task(id: transportState.activity) {
            guard !keepsControls, transportState.visible else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            if !keepsControls { transportState.visible = false }
        }
        .task(id: jumpToken) {
            guard jumpDelta != 0 else { return }
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            jumpDelta = 0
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

    private func touch() { transportState.reveal() }
}

@Observable @MainActor private final class TransportVisibility {
    var visible = true
    private(set) var activity = 0

    func reveal() {
        visible = true
        activity += 1
    }

    func toggle() {
        if visible { visible = false }
        else { reveal() }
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
