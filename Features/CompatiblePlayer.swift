import SwiftUI
import UIKit

/// Unified system-composed player transport shared by native and compatible decoders.
struct CompatiblePlayer<CaptionsMenu: View, PlaybackMenu: View>: View {
    let engine: any PlaybackEngine
    let session: Session
    let immersive: Bool
    let panelOpen: Bool
    let title: String
    let notice: String?
    let onBack: () -> Void
    let onToggleFullscreen: () -> Void
    let onDismissPanel: () -> Void
    let onOpenChapters: () -> Void
    @ViewBuilder let captionsMenu: (@escaping () -> Void) -> CaptionsMenu
    @ViewBuilder let playbackMenu: (@escaping () -> Void) -> PlaybackMenu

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
    @State private var scrubCancelling = false
    @State private var sliderScrubTarget: Int?
    @State private var sliderScrubStart = 0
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
    // Keep controls visible when playback has ended so replay and back stay reachable.
    private var keepsControls: Bool { voiceOver || switchControl || dragging || session.phase == .ended }
    private var showsControls: Bool { !locked && !panelOpen && (transportState.visible || keepsControls) }
    private var activeScrubTarget: Int? { scrubTarget ?? sliderScrubTarget }
    private var activeScrubDelta: Int {
        if scrubTarget != nil { return scrubDelta }
        guard let target = sliderScrubTarget else { return 0 }
        return target - sliderScrubStart
    }
    private var motion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }
    private var tapMotion: Animation? { reduceMotion ? nil : .easeOut(duration: 0.12) }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width > geometry.size.height
            ZStack {
                PlayerSurfaceHost(
                    engine: engine,
                    session: session,
                    immersive: immersive,
                    panelOpen: panelOpen,
                    locked: locked,
                    isControlsVisible: { transportState.visible },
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
                    scrubbing: { target, delta, cancelling in
                        guard let target else {
                            if scrubTarget != nil { scrubTarget = nil }
                            if scrubDelta != 0 { scrubDelta = 0 }
                            if scrubCancelling { scrubCancelling = false }
                            return
                        }
                        if scrubCancelling != cancelling { scrubCancelling = cancelling }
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
                    if !adjusting && activeScrubTarget == nil && jumpDelta == 0 {
                        transport
                            .offset(y: compact ? -14 : 0)
                            .transition(.opacity)
                    }
                    VStack(spacing: 4) {
                        if !adjusting && activeScrubTarget == nil {
                            StatusPillStrip(
                                session: session,
                                onOpenChapters: {
                                    touch()
                                    onOpenChapters()
                                },
                                onActivity: touch
                            )
                        }
                        CompatibleProgress(
                            session: session,
                            dragging: $dragging,
                            scrubTarget: $sliderScrubTarget,
                            scrubStart: $sliderScrubStart,
                            immersive: immersive,
                            onToggleFullscreen: onToggleFullscreen,
                            activity: touch
                        )
                    }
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
        .onChange(of: session.phase) { _, phase in
            if phase == .ended {
                menuGrace = false
                locked = false
                showLockHint = false
                dragging = false
                sliderScrubTarget = nil
                sliderScrubStart = 0
                withAnimation(motion) {
                    transportState.reveal()
                }
            } else if phase == .loading {
                dragging = false
                sliderScrubTarget = nil
                sliderScrubStart = 0
            }
        }
        .onChange(of: locked) { _, isLocked in
            if isLocked {
                dragging = false
                sliderScrubTarget = nil
                sliderScrubStart = 0
                ScreenOrientation.lockCurrentOrientation()
            } else {
                ScreenOrientation.unlockOrientation()
            }
        }
        .onDisappear {
            if locked { ScreenOrientation.unlockOrientation() }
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
                dragging = false
                sliderScrubTarget = nil
                sliderScrubStart = 0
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
                captionsMenu(touch)
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                playbackMenu(touch)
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

            if let target = activeScrubTarget {
                let deltaSeconds = Int((Double(activeScrubDelta) / 1000).rounded())
                let sign = deltaSeconds >= 0 ? "+" : ""
                let cancelling = scrubTarget != nil && scrubCancelling
                let targetChapter = session.chapters.count >= 2 ? session.chapter(at: target) : nil
                VStack(spacing: 4) {
                    if cancelling {
                        Label("松手取消跳转", systemImage: "xmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    }
                    Text("\(playbackTime(target)) / \(playbackTime(session.duration))")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("\(sign)\(deltaSeconds) 秒")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let targetChapter {
                        Text(targetChapter.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 220)
                    }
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
        let ended = session.phase == .ended
        let label: LocalizedStringKey = ended ? "重新播放" : (session.playing ? "暂停" : "播放")
        let symbol = ended ? "arrow.counterclockwise" : (session.playing ? "pause.fill" : "play.fill")
        let button = Button {
            session.toggle()
            touch()
        } label: {
            Label(label, systemImage: symbol)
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

/// Isolate caption, style, and gesture observation so updates push directly
/// into `CompatibleSurface` without invalidating the transport bars or drawer.
private struct PlayerSurfaceHost: View {
    let engine: any PlaybackEngine
    let session: Session
    let immersive: Bool
    let panelOpen: Bool
    let locked: Bool
    let isControlsVisible: () -> Bool
    let isJumpActive: Bool
    let jumpDirection: Int
    let tapped: (Bool) -> Void
    let tappedWhileLocked: () -> Void
    let tappedWhilePanelOpen: () -> Void
    let activitySnapshot: () -> Int
    let bumpIfVisible: () -> Void
    let adjusting: (Bool) -> Void
    let jumped: (Int) -> Void
    let centerToggled: (Bool) -> Void
    let scrubbing: (Int?, Int, Bool) -> Void
    let fillToggled: (Bool) -> Void
    let leaveFullscreen: () -> Void

    var body: some View {
        CompatibleSurface(
            engine: engine,
            session: session,
            active: session.active,
            style: session.prefs.style,
            order: session.entry?.order ?? .automatic,
            gesturesEnabled: session.prefs.gestures,
            speedBoosted: session.isSpeedBoosted,
            immersive: immersive,
            panelOpen: panelOpen,
            locked: locked,
            isControlsVisible: isControlsVisible,
            isJumpActive: isJumpActive,
            jumpDirection: jumpDirection,
            tapped: tapped,
            tappedWhileLocked: tappedWhileLocked,
            tappedWhilePanelOpen: tappedWhilePanelOpen,
            activitySnapshot: activitySnapshot,
            bumpIfVisible: bumpIfVisible,
            adjusting: adjusting,
            jumped: jumped,
            centerToggled: centerToggled,
            scrubbing: scrubbing,
            fillToggled: fillToggled,
            leaveFullscreen: leaveFullscreen
        )
    }
}

/// Contextual active-mode status strip above the progress bar.
/// Renders nothing during normal default playback (zero chapters, no repeat, no sleep timer).
private struct StatusPillStrip: View {
    let session: Session
    let onOpenChapters: () -> Void
    let onActivity: () -> Void

    private var currentChapterTitle: String? {
        guard session.chapters.count >= 2 else { return nil }
        if let id = session.currentChapterID,
           let found = session.chapters.first(where: { $0.id == id }) {
            return found.title
        }
        return session.chapters.first?.title
    }

    private var sleepLabel: String? {
        switch session.sleepTimer {
        case .off: return nil
        case .endOfVideo: return String(localized: "播完当前")
        default:
            let minutes = session.sleepRemainingMinutes ?? session.sleepTimer.rawValue
            return String(localized: "\(minutes) 分钟")
        }
    }

    private var hasAnyPill: Bool {
        currentChapterTitle != nil || session.isRepeatingCue || session.abLoop != .off || sleepLabel != nil
    }

    var body: some View {
        if hasAnyPill {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let chapterTitle = currentChapterTitle {
                        pillButton(
                            systemImage: "list.bullet.indent",
                            text: chapterTitle,
                            accessibilityLabel: String(localized: "章节：\(chapterTitle)"),
                            identifier: "statusChapterPill"
                        ) {
                            onOpenChapters()
                        }
                    }
                    if session.isRepeatingCue {
                        pillButton(
                            systemImage: "repeat.1",
                            text: String(localized: "单句循环"),
                            accessibilityLabel: String(localized: "停止单句循环"),
                            identifier: "statusCueRepeatPill"
                        ) {
                            session.toggleCueRepeat()
                            onActivity()
                        }
                    }
                    switch session.abLoop {
                    case .off:
                        EmptyView()
                    case .pointA(let start):
                        pillButton(
                            systemImage: "a.circle",
                            text: "A: \(playbackTime(start))",
                            accessibilityLabel: String(localized: "清除 A 点"),
                            identifier: "statusABLoopPill"
                        ) {
                            session.clearABLoop()
                            onActivity()
                        }
                    case .active(let range):
                        pillButton(
                            systemImage: "repeat",
                            text: "A–B \(playbackTime(range.lowerBound))–\(playbackTime(range.upperBound))",
                            accessibilityLabel: String(localized: "停止 A–B 循环"),
                            identifier: "statusABLoopPill"
                        ) {
                            session.clearABLoop()
                            onActivity()
                        }
                    }
                    if let sleep = sleepLabel {
                        pillButton(
                            systemImage: "moon.zzz",
                            text: sleep,
                            accessibilityLabel: String(localized: "关闭定时停止"),
                            identifier: "statusSleepPill"
                        ) {
                            session.setSleepTimer(.off)
                            onActivity()
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }

    private func pillButton(systemImage: String, text: String,
                            accessibilityLabel: String, identifier: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                Text(text)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 180)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier(identifier)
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
    @Binding var scrubTarget: Int?
    @Binding var scrubStart: Int
    let immersive: Bool
    let onToggleFullscreen: () -> Void
    let activity: () -> Void
    @State private var scrub: Double?
    @State private var lastChapterID: Int?
    @State private var selectionFeedback: UISelectionFeedbackGenerator?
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
                if dragging {
                    scrub = value
                    let target = Int(value)
                    if scrubTarget == nil || (target / 1000) != ((scrubTarget ?? -1000) / 1000) {
                        scrubTarget = target
                    }
                    if session.chapters.count >= 2 {
                        let chapterID = session.chapter(at: target)?.id
                        if chapterID != lastChapterID {
                            lastChapterID = chapterID
                            selectionFeedback?.selectionChanged()
                        }
                    }
                } else {
                    session.seek(Int(value))
                    activity()
                }
            }), in: 0...Double(max(1, session.duration)), onEditingChanged: { editing in
                dragging = editing
                if editing {
                    let start = session.position
                    scrubStart = start
                    scrubTarget = start
                    lastChapterID = session.chapter(at: start)?.id
                    let generator = selectionFeedback ?? UISelectionFeedbackGenerator()
                    selectionFeedback = generator
                    generator.prepare()
                } else {
                    if let scrub { session.seek(Int(scrub)) }
                    scrub = nil
                    scrubTarget = nil
                    lastChapterID = nil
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
                        .frame(minWidth: 44, minHeight: 44)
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
                        .ignoresSafeArea(edges: immersive ? [.bottom, .horizontal] : [.horizontal]))
        .onDisappear {
            if dragging { dragging = false }
            scrub = nil
            scrubTarget = nil
            lastChapterID = nil
        }
    }
}
