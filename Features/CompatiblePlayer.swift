import SwiftUI
import UIKit

/// Only the decoder without AVKit needs a transport of its own.
struct CompatiblePlayer<CaptionsMenu: View, PlaybackMenu: View>: View {
    let engine: CompatibleEngine
    let session: Session
    let immersive: Bool
    let panelOpen: Bool
    let title: String
    let notice: String?
    let onBack: () -> Void
    let onToggleFullscreen: () -> Void
    let onDismissPanel: () -> Void
    @ViewBuilder let captionsMenu: () -> CaptionsMenu
    @ViewBuilder let playbackMenu: () -> PlaybackMenu

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var transportState = TransportVisibility()
    @State private var dragging = false
    @State private var adjusting = false
    @State private var locked = false
    @State private var lockHintToken = 0
    @State private var showLockHint = false
    @State private var jumpDelta = 0
    @State private var jumpToken = 0
    @State private var centerFlashToken = 0
    @State private var centerFlashPlaying = false
    @State private var scrubTarget: Int?
    @State private var scrubDelta = 0
    @State private var fillToast: String?
    @State private var fillToastToken = 0
    @State private var menuGrace = false

    private struct IdleKey: Equatable {
        let activity: Int
        let visible: Bool
        let keep: Bool
        let panelOpen: Bool
        let locked: Bool
        let loading: Bool
        let menuGrace: Bool
    }

    private var idleKey: IdleKey {
        IdleKey(
            activity: transportState.activity,
            visible: transportState.visible,
            keep: keepsControls,
            panelOpen: panelOpen,
            locked: locked,
            loading: session.phase == .loading,
            menuGrace: menuGrace
        )
    }

    // Do NOT keep controls permanently pinned while paused; tapping hides them
    // immediately and idle playback or pause auto-hides after 4 seconds.
    private var keepsControls: Bool { voiceOver || switchControl || dragging }
    private var showsControls: Bool { !locked && !panelOpen && (transportState.visible || keepsControls) }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }
    private var tapMotion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.12) }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width > geometry.size.height
            ZStack {
                CompatibleSurface(
                    engine: engine,
                    session: session,
                    immersive: immersive,
                    panelOpen: panelOpen,
                    locked: locked,
                    controlsVisible: transportState.visible,
                    isJumpActive: jumpDelta != 0,
                    jumpDirection: jumpDelta,
                    tapped: { targetVisible in
                        menuGrace = false
                        withAnimation(tapMotion) {
                            transportState.setVisible(targetVisible)
                        }
                    },
                    tappedWhileLocked: {
                        showLockHint = true
                        lockHintToken += 1
                    },
                    tappedWhilePanelOpen: onDismissPanel,
                    activitySnapshot: { transportState.activity },
                    bumpIfVisible: { transportState.bumpIfVisible() },
                    adjusting: { adjusting = $0 },
                    jumped: { delta in
                        jumpDelta = (jumpDelta == 0 || (jumpDelta > 0) != (delta > 0)) ? delta : jumpDelta + delta
                        jumpToken += 1
                    },
                    centerToggled: { playingAfterToggle in
                        centerFlashPlaying = playingAfterToggle
                        centerFlashToken += 1
                    },
                    scrubbing: { target, delta in
                        guard let target else {
                            if scrubTarget != nil { scrubTarget = nil }
                            if scrubDelta != 0 { scrubDelta = 0 }
                            return
                        }
                        let newDeltaSec = Int((Double(delta) / 1000).rounded())
                        let oldDeltaSec = Int((Double(scrubDelta) / 1000).rounded())
                        if scrubTarget == nil || (target / 1000) != ((scrubTarget ?? -1000) / 1000) || newDeltaSec != oldDeltaSec {
                            scrubTarget = target
                            scrubDelta = delta
                        }
                    },
                    fillToggled: { filled in
                        fillToast = filled ? "填充画面" : "适应画面"
                        fillToastToken += 1
                    },
                    leaveFullscreen: {
                        onToggleFullscreen()
                        touch()
                    }
                )
                .ignoresSafeArea(.container, edges: immersive ? .all : [])

                if showsControls && session.phase != .loading {
                    if immersive && !panelOpen {
                        TopBarHost(onTouch: touchTopBar) {
                            topBar
                                .foregroundStyle(.white)
                                .tint(.white)
                                .environment(\.colorScheme, .dark)
                        }
                        .background(
                            LinearGradient(colors: [.black.opacity(0.72), .clear], startPoint: .top, endPoint: .bottom)
                                .ignoresSafeArea(edges: [.top, .horizontal])
                        )
                        .frame(maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                    }
                    if !adjusting && scrubTarget == nil {
                        transport
                            .offset(y: compact ? -14 : 0)
                            .transition(.opacity)
                    }
                    CompatibleProgress(
                        session: session,
                        dragging: $dragging,
                        immersive: immersive,
                        onToggleFullscreen: onToggleFullscreen,
                        activity: touch
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
                }

                if immersive && !voiceOver && !panelOpen && session.phase != .loading {
                    lockOverlay(compact: compact)
                }

                hudOverlay
            }
            .foregroundStyle(.white)
            .tint(.white)
            .animation(motion, value: locked)
            .animation(motion, value: showLockHint)
        }
        .persistentSystemOverlays(immersive && !showsControls && !panelOpen ? .hidden : .automatic)
        .onChange(of: keepsControls) { _, keep in
            if keep { touch() }
        }
        .onChange(of: immersive) { _, active in
            if !active {
                menuGrace = false
                locked = false
                showLockHint = false
            }
        }
        .onChange(of: panelOpen) { _, open in
            if open {
                menuGrace = false
                locked = false
                showLockHint = false
            }
        }
        .onChange(of: voiceOver) { _, enabled in
            if enabled { locked = false }
        }
        .task(id: idleKey) {
            guard !keepsControls, !panelOpen, !locked, !idleKey.loading, transportState.visible else { return }
            let delay = idleKey.menuGrace ? 12 : 4
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            if !keepsControls && !panelOpen && !locked && session.phase != .loading {
                menuGrace = false
                withAnimation(motion) {
                    transportState.hide()
                }
            }
        }
        .task(id: jumpToken) {
            guard jumpDelta != 0 else { return }
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            jumpDelta = 0
        }
        .task(id: centerFlashToken) {
            guard centerFlashToken > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            centerFlashToken = 0
        }
        .task(id: lockHintToken) {
            guard showLockHint else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            showLockHint = false
        }
        .task(id: fillToastToken) {
            guard fillToast != nil else { return }
            do { try await Task.sleep(for: .milliseconds(1100)) } catch { return }
            fillToast = nil
        }
        .accessibilityAction(.escape) {
            if locked { locked = false }
            else if immersive { onToggleFullscreen() }
            touch()
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                onBack()
            } label: {
                Label("返回", systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compatBack")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let notice {
                    Text(notice)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                Menu {
                    Picker("播放速度", selection: Binding(get: { session.rate }, set: {
                        session.setSpeed($0)
                        touch()
                    })) {
                        ForEach(speeds, id: \.self) { speed in Text(speedLabel(speed)).tag(speed) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(speedLabel(session.rate))
                        .font(.footnote.monospacedDigit().weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("播放速度")
                .accessibilityValue(speedLabel(session.rate))
                captionsMenu()
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                playbackMenu()
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    @ViewBuilder private func lockOverlay(compact: Bool) -> some View {
        let verticalAlignment: Alignment = compact ? .leading : .bottomLeading
        let bottomInset: CGFloat = compact ? 0 : 78
        if locked {
            if showLockHint {
                HStack {
                    Button {
                        locked = false
                        showLockHint = false
                        touch()
                    } label: {
                        Label("解锁屏幕", systemImage: "lock.fill")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("unlockScreen")
                    Spacer()
                }
                .padding(.leading, 16)
                .padding(.bottom, bottomInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: verticalAlignment)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .transition(.opacity)
            }
        } else if showsControls {
            HStack {
                Button {
                    menuGrace = false
                    locked = true
                    transportState.hide()
                    showLockHint = true
                    lockHintToken += 1
                } label: {
                    Label("锁定屏幕", systemImage: "lock.open")
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lockScreen")
                Spacer()
            }
            .padding(.leading, 16)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: verticalAlignment)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var hudOverlay: some View {
        let topHudOffset: CGFloat = (immersive && showsControls) ? 72 : (immersive ? 18 : 14)
        ZStack {
            if session.isSpeedBoosted {
                VStack {
                    Label("\(speedLabel(session.boostedRate)) 倍速播放中", systemImage: "forward.fill")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, topHudOffset)
                        .accessibilityIdentifier("speedBoostBadge")
                    Spacer()
                }
                .allowsHitTesting(false)
            } else if let fillToast {
                VStack {
                    Text(fillToast)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, topHudOffset)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if let target = scrubTarget {
                let deltaSeconds = Int((Double(scrubDelta) / 1000).rounded())
                let sign = deltaSeconds >= 0 ? "+" : ""
                VStack(spacing: 4) {
                    Text("\(playbackTime(target)) / \(playbackTime(session.duration))")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("\(sign)\(deltaSeconds) 秒")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(false)
            } else if adjusting {
                BrightnessHUD(session: session)
                    .allowsHitTesting(false)
            } else if jumpDelta != 0 {
                let forward = jumpDelta > 0
                let symbol = forward ? "goforward.\(session.prefs.skipInterval)" : "gobackward.\(session.prefs.skipInterval)"
                HStack {
                    if forward { Spacer() }
                    Label(forward ? "+\(jumpDelta) 秒" : "\(jumpDelta) 秒", systemImage: symbol)
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.horizontal, 32)
                    if !forward { Spacer() }
                }
                .allowsHitTesting(false)
            } else if centerFlashToken > 0 && !showsControls {
                Image(systemName: centerFlashPlaying ? "play.fill" : "pause.fill")
                    .font(.title2)
                    .frame(width: 52, height: 52)
                    .background(.regularMaterial, in: Circle())
                    .allowsHitTesting(false)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var transport: some View {
        HStack(spacing: 32) {
            TenSecondJump(session: session, forward: false, onSeek: touch)
            playButton
            TenSecondJump(session: session, forward: true, onSeek: touch)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
        menuGrace = false
        withAnimation(tapMotion) {
            transportState.reveal()
        }
    }

    private func touchTopBar() {
        menuGrace = true
        withAnimation(tapMotion) {
            transportState.reveal()
        }
    }
}

/// Isolate brightness observation so vertical brightness panning refreshes only
/// this HUD pill instead of invalidating the full player surface and top bar.
private struct BrightnessHUD: View {
    let session: Session

    var body: some View {
        Label("\(Int((session.brightness * 100).rounded()))%", systemImage: "sun.max.fill")
            .font(.headline.monospacedDigit())
            .lineLimit(1)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
    }
}

private final class TouchObservingView: UIView {
    var onTouch: (@MainActor () -> Void)?
    private var lastTouch: CFTimeInterval = 0

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if hit != nil, event?.type == .touches {
            let now = CACurrentMediaTime()
            if now - lastTouch > 0.15 {
                lastTouch = now
                let callback = onTouch
                Task { @MainActor in callback?() }
            }
        }
        return hit
    }
}

private final class TopBarContainerController<Content: View>: UIViewController {
    let hosting: UIHostingController<Content>
    var onTouch: (@MainActor () -> Void)? {
        didSet { (view as? TouchObservingView)?.onTouch = onTouch }
    }

    init(rootView: Content, onTouch: @escaping @MainActor () -> Void) {
        self.hosting = UIHostingController(rootView: rootView)
        self.onTouch = onTouch
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let container = TouchObservingView()
        container.backgroundColor = .clear
        container.onTouch = onTouch
        view = container
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hosting.view.backgroundColor = .clear
        hosting.safeAreaRegions = []
        addChild(hosting)
        hosting.view.frame = view.bounds
        hosting.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hosting.view)
        hosting.didMove(toParent: self)
    }
}

private struct TopBarHost<Content: View>: UIViewControllerRepresentable {
    let onTouch: @MainActor () -> Void
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> TopBarContainerController<Content> {
        TopBarContainerController(rootView: content(), onTouch: onTouch)
    }

    func updateUIViewController(_ controller: TopBarContainerController<Content>, context: Context) {
        controller.onTouch = onTouch
        controller.hosting.rootView = content()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: TopBarContainerController<Content>, context: Context) -> CGSize? {
        let width = proposal.width ?? uiViewController.view.bounds.width
        let target = CGSize(width: width > 0 ? width : 320, height: UIView.layoutFittingExpandedSize.height)
        let size = uiViewController.hosting.sizeThatFits(in: target)
        return CGSize(width: proposal.width ?? size.width, height: max(68, size.height))
    }
}

@Observable @MainActor private final class TransportVisibility {
    var visible = true
    private(set) var activity = 0

    func reveal() {
        visible = true
        activity += 1
    }

    func setVisible(_ next: Bool) {
        if next { reveal() }
        else { visible = false }
    }

    func bumpIfVisible() {
        if visible { activity += 1 }
    }

    func hide() {
        visible = false
    }
}

private struct CompatibleProgress: View {
    let session: Session
    @Binding var dragging: Bool
    let immersive: Bool
    let onToggleFullscreen: () -> Void
    let activity: () -> Void
    @State private var scrub: Double?
    @Environment(\.dynamicTypeSize) private var textSize

    private var progress: Double { scrub ?? Double(min(session.duration, session.displayPosition)) }

    private var trailingTime: String {
        if session.prefs.showRemainingTime && session.duration > 0 {
            let remaining = max(0, session.duration - Int(progress))
            return "-\(playbackTime(remaining))"
        }
        return playbackTime(session.duration)
    }

    var body: some View {
        HStack(spacing: 10) {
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
                Button {
                    session.prefs.showRemainingTime.toggle()
                    activity()
                } label: {
                    Text(trailingTime)
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.prefs.showRemainingTime ? "切换为总时长" : "切换为剩余时间")
                .accessibilityValue(trailingTime)
            }
            Button {
                onToggleFullscreen()
                activity()
            } label: {
                Label(immersive ? "退出全屏" : "全屏",
                      systemImage: immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .labelStyle(.iconOnly).font(.body.weight(.semibold))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("compatFullscreen")
        }
        .font(.footnote.monospacedDigit().weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.leading, 18).padding(.trailing, 10).padding(.bottom, 6)
        .padding(.top, 12)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.74)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: [.bottom, .horizontal]))
    }
}
