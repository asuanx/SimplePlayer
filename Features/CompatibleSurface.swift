import SwiftUI
import UIKit
import AVFoundation

/// Attach recognizers directly to our own video host, never to a system player view
/// or a transparent hit target. Transport buttons and the slider are siblings.
struct CompatibleSurface: UIViewRepresentable {
    let engine: any PlaybackEngine
    let session: Session
    let active: [Cue]
    let style: CaptionStyle
    let order: LineOrder
    let gesturesEnabled: Bool
    let speedBoosted: Bool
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

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private enum PanMode { case brightness, scrub, dismiss }

        let captions = CaptionOverlay(frame: .zero)
        var owner: CompatibleSurface
        private var panMode: PanMode?
        private var pendingPanMode: PanMode?
        private var brightnessStart = 0.5
        private var scrubStart = 0
        private var scrubTarget = 0
        private var scrubCancelling = false
        private var lastScrubChapterID: Int?
        private let selectionFeedback = UISelectionFeedbackGenerator()
        private var pinchHandled = false
        private var tapMachine = CompatibleTapMachine()
        private var pendingSingleTap: Task<Void, Never>?
        private var armedActivity: Int?
        private weak var activeTouch: UITouch?
        private var passiveTouchStart: (point: CGPoint, timeMs: Int, drifted: Bool)?
        var boostedByGesture = false

        private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))

        init(_ owner: CompatibleSurface) { self.owner = owner }

        private var nowMs: Int { Int((CACurrentMediaTime() * 1000).rounded()) }
        var isCurrentEngine: Bool {
            guard let current = owner.session.engine else { return false }
            return ObjectIdentifier(current) == ObjectIdentifier(owner.engine)
        }

        func install(on host: UIControl) {
            // Drive single- and double-tap directly from UIControl touch events using
            // a short 150 ms up-to-down window so recognized double-taps freeze Tap 1
            // before controls ever flash, without UIKit's longer multi-tap wait.
            host.addTarget(self, action: #selector(handleTouchDown(_:forEvent:)), for: .touchDown)
            host.addTarget(self, action: #selector(handleTouchDrag(_:forEvent:)), for: [.touchDragInside, .touchDragOutside])
            host.addTarget(self, action: #selector(handleTouchUp(_:forEvent:)), for: .touchUpInside)
            host.addTarget(self, action: #selector(handleTouchCancel(_:)), for: [.touchUpOutside, .touchCancel])

            longPress.minimumPressDuration = 0.40
            longPress.allowableMovement = 20
            longPress.delegate = self

            pan.maximumNumberOfTouches = 1
            pan.delegate = self

            pinch.delegate = self

            for recognizer in [longPress, pan, pinch] {
                host.addGestureRecognizer(recognizer)
            }
            updateGestures()
        }

        private func cancelPendingTimer() {
            pendingSingleTap?.cancel()
            pendingSingleTap = nil
            armedActivity = nil
        }

        func cancelTap() {
            cancelPendingTimer()
            tapMachine.cancel()
        }

        private func trackedTouch(in event: UIEvent, preferEnded: Bool = false) -> UITouch? {
            if let activeTouch, event.allTouches?.contains(activeTouch) == true {
                return activeTouch
            }
            if preferEnded {
                return event.allTouches?.first(where: { $0.phase == .ended })
            }
            return event.allTouches?.first(where: { $0.phase != .ended && $0.phase != .cancelled })
        }

        func updateGestures() {
            let voiceOver = UIAccessibility.isVoiceOverRunning
            let interactive = !owner.locked && !owner.panelOpen
            let enhanced = owner.gesturesEnabled && interactive && !voiceOver
            longPress.isEnabled = enhanced
            pan.isEnabled = interactive && !voiceOver && (owner.gesturesEnabled || owner.immersive)
            pinch.isEnabled = enhanced
            if !interactive || voiceOver {
                cancelTap()
                cancelPan()
                if boostedByGesture {
                    boostedByGesture = false
                    if isCurrentEngine {
                        owner.session.endSpeedBoost()
                    }
                }
            }
        }

        @objc private func handleTouchDown(_ sender: UIControl, forEvent event: UIEvent) {
            guard !owner.session.isSpeedBoosted else {
                activeTouch = nil
                passiveTouchStart = nil
                cancelTap()
                return
            }
            let activeTouches = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled } ?? []
            guard activeTouches.count == 1, let touch = activeTouches.first else {
                activeTouch = nil
                passiveTouchStart = nil
                cancelTap()
                return
            }
            activeTouch = touch
            let point = touch.location(in: sender)
            if owner.locked || owner.panelOpen {
                passiveTouchStart = (point, nowMs, false)
                cancelTap()
                return
            }
            passiveTouchStart = nil
            guard owner.session.phase != .loading else {
                activeTouch = nil
                cancelTap()
                return
            }
            let previousArmed = armedActivity
            switch tapMachine.touchDown(x: Double(point.x), y: Double(point.y), at: nowMs) {
            case .none:
                break
            case .cancelPendingSingleTap:
                cancelPendingTimer()
            case let .commitExpiredSingleTap(targetVisible):
                cancelPendingTimer()
                if previousArmed == nil || owner.activitySnapshot() == previousArmed,
                   isCurrentEngine {
                    owner.tapped(targetVisible)
                }
            }
            if tapMachine.isTrackingFirst {
                owner.bumpIfVisible()
            }
        }

        @objc private func handleTouchDrag(_ sender: UIControl, forEvent event: UIEvent) {
            guard let touch = trackedTouch(in: event) else { return }
            let point = touch.location(in: sender)
            if owner.locked || owner.panelOpen {
                if var start = passiveTouchStart, !start.drifted,
                   hypot(Double(point.x - start.point.x), Double(point.y - start.point.y)) > CompatibleTapMachine.maxTapDrift {
                    start.drifted = true
                    passiveTouchStart = start
                }
                return
            }
            tapMachine.touchMoved(x: Double(point.x), y: Double(point.y))
        }

        @objc private func handleTouchCancel(_ sender: UIControl) {
            activeTouch = nil
            passiveTouchStart = nil
            cancelTap()
        }

        @objc private func handleTouchUp(_ sender: UIControl, forEvent event: UIEvent) {
            defer {
                activeTouch = nil
                passiveTouchStart = nil
            }
            guard !owner.session.isSpeedBoosted else {
                cancelTap()
                return
            }
            guard let touch = trackedTouch(in: event, preferEnded: true) else {
                cancelTap()
                return
            }
            let point = touch.location(in: sender)
            if owner.panelOpen || owner.locked {
                cancelTap()
                guard let start = passiveTouchStart, !start.drifted else { return }
                let elapsed = nowMs - start.timeMs
                let drift = hypot(Double(point.x - start.point.x), Double(point.y - start.point.y))
                guard elapsed >= 0, elapsed <= CompatibleTapMachine.maxTapDurationMs,
                      drift <= CompatibleTapMachine.maxTapDrift else { return }
                if owner.panelOpen {
                    owner.tappedWhilePanelOpen()
                } else {
                    owner.tappedWhileLocked()
                }
                return
            }
            guard owner.session.phase != .loading else {
                cancelTap()
                return
            }
            let enhanced = owner.gesturesEnabled && !UIAccessibility.isVoiceOverRunning
            let action = tapMachine.touchUp(
                x: Double(point.x),
                y: Double(point.y),
                width: Double(sender.bounds.width),
                at: nowMs,
                enhanced: enhanced,
                controlsVisible: owner.isControlsVisible(),
                isJumpActive: owner.isJumpActive,
                jumpDirection: owner.jumpDirection
            )
            switch action {
            case .none:
                break
            case let .singleTap(targetVisible):
                cancelPendingTimer()
                owner.tapped(targetVisible)
            case let .armSingleTapTimer(delayMs):
                cancelPendingTimer()
                let expectedActivity = owner.activitySnapshot()
                armedActivity = expectedActivity
                pendingSingleTap = Task { @MainActor [weak self] in
                    var sleepMs = delayMs
                    while sleepMs > 0 {
                        do { try await Task.sleep(for: .milliseconds(sleepMs)) } catch { return }
                        guard let self, !Task.isCancelled else { return }
                        guard !self.owner.locked, !self.owner.panelOpen,
                              self.owner.session.phase != .loading,
                              !self.owner.session.isSpeedBoosted,
                              self.isCurrentEngine,
                              self.owner.activitySnapshot() == expectedActivity else {
                            self.cancelTap()
                            return
                        }
                        let now = self.nowMs
                        if let targetVisible = self.tapMachine.timerFired(at: now) {
                            self.pendingSingleTap = nil
                            self.armedActivity = nil
                            self.owner.tapped(targetVisible)
                            return
                        }
                        guard let remaining = self.tapMachine.remainingWindowMs(at: now), remaining > 0 else {
                            self.pendingSingleTap = nil
                            self.armedActivity = nil
                            return
                        }
                        sleepMs = remaining
                    }
                }
            case let .doubleTap(ratio):
                cancelPendingTimer()
                if ratio < 0.35 {
                    performSkip(forward: false)
                } else if ratio > 0.65 {
                    performSkip(forward: true)
                } else {
                    let willPlay = !owner.session.playing
                    owner.session.toggle()
                    owner.centerToggled(willPlay)
                    owner.bumpIfVisible()
                }
            case let .sameSideSkip(forward):
                cancelPendingTimer()
                performSkip(forward: forward)
            }
        }

        private func performSkip(forward: Bool) {
            guard owner.session.phase != .loading, owner.session.duration > 0 else { return }
            let ms = forward ? owner.session.skipIntervalMs : -owner.session.skipIntervalMs
            owner.session.seek(owner.session.position + ms)
            owner.jumped(ms / 1000)
            // Keep hidden controls hidden; only extend timeout if already visible.
            owner.bumpIfVisible()
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                cancelTap()
                guard !owner.locked, !owner.panelOpen, !UIAccessibility.isVoiceOverRunning,
                      owner.session.playing, owner.session.canBoostSpeed,
                      isCurrentEngine else { return }
                owner.session.beginSpeedBoost()
                if owner.session.isSpeedBoosted {
                    boostedByGesture = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            case .ended, .cancelled, .failed:
                guard boostedByGesture else { return }
                boostedByGesture = false
                if isCurrentEngine {
                    owner.session.endSpeedBoost()
                }
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard !UIAccessibility.isVoiceOverRunning, let host = gesture.view else { return false }
            if gesture === longPress {
                return !owner.locked && !owner.panelOpen && owner.gesturesEnabled
                    && owner.session.playing && owner.session.canBoostSpeed
                    && gesture.numberOfTouches == 1
            }
            if gesture === pinch {
                return !owner.locked && !owner.panelOpen && owner.session.phase != .loading
                    && !owner.session.isSpeedBoosted && owner.gesturesEnabled
            }
            guard gesture === pan else { return true }
            pendingPanMode = nil
            guard !owner.locked, !owner.panelOpen, owner.session.phase != .loading,
                  !owner.session.isSpeedBoosted else { return false }
            let location = pan.location(in: host)
            let velocity = pan.velocity(in: host)
            // Keep iOS interactive back-swipe and landscape Dynamic Island edges clear.
            let leadingGuard = max(36, host.safeAreaInsets.left + 8)
            guard location.x > leadingGuard else { return false }
            let absX = abs(velocity.x)
            let absY = abs(velocity.y)
            if absX > absY * 1.25 {
                guard owner.gesturesEnabled && owner.session.duration > 0 else { return false }
                pendingPanMode = .scrub
                return true
            }
            if absY > absX * 1.25 {
                if owner.gesturesEnabled && location.x < host.bounds.midX {
                    pendingPanMode = .brightness
                    return true
                }
                let topGuard = max(44, host.safeAreaInsets.top + 20)
                if owner.immersive && velocity.y > 0 && location.x >= host.bounds.midX && location.y > topGuard {
                    pendingPanMode = .dismiss
                    return true
                }
            }
            return false
        }

        @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let host = gesture.view, !owner.locked, !owner.panelOpen else {
                cancelPan()
                return
            }
            let translation = gesture.translation(in: host)
            switch gesture.state {
            case .began:
                cancelTap()
                gesture.setTranslation(.zero, in: host)
                let mode = pendingPanMode
                pendingPanMode = nil
                switch mode {
                case .scrub:
                    panMode = .scrub
                    scrubStart = owner.session.position
                    scrubTarget = scrubStart
                    scrubCancelling = false
                    lastScrubChapterID = owner.session.chapter(at: scrubStart)?.id
                    selectionFeedback.prepare()
                    owner.scrubbing(scrubTarget, 0, false)
                case .brightness:
                    panMode = .brightness
                    owner.session.syncBrightness()
                    brightnessStart = owner.session.brightness
                    owner.adjusting(true)
                case .dismiss:
                    panMode = .dismiss
                case nil:
                    break
                }
            case .changed:
                switch panMode {
                case .brightness:
                    owner.session.changeBrightness(brightnessStart - Double(translation.y) / 240)
                case .scrub:
                    let cancelling = PlaybackRules.shouldCancelHorizontalScrub(
                        translationX: Double(translation.x),
                        translationY: Double(translation.y)
                    )
                    if cancelling != scrubCancelling {
                        scrubCancelling = cancelling
                        if cancelling { selectionFeedback.selectionChanged() }
                    }
                    let delta = PlaybackRules.horizontalSeekDelta(
                        translationX: Double(translation.x),
                        width: Double(host.bounds.width),
                        duration: owner.session.duration
                    )
                    scrubTarget = PlaybackRules.seek(scrubStart + delta, duration: owner.session.duration)
                    let chapterID = owner.session.chapter(at: scrubTarget)?.id
                    if !cancelling && chapterID != lastScrubChapterID {
                        lastScrubChapterID = chapterID
                        if owner.session.chapters.count >= 2 { selectionFeedback.selectionChanged() }
                    }
                    owner.scrubbing(scrubTarget, scrubTarget - scrubStart, cancelling)
                case .dismiss, nil:
                    break
                }
            case .ended:
                switch panMode {
                case .scrub:
                    let duration = owner.session.duration
                    let hitBoundary = scrubTarget == 0 || (duration > 0 && scrubTarget == duration)
                    if !scrubCancelling && (hitBoundary || abs(scrubTarget - scrubStart) >= 500) {
                        owner.session.seek(scrubTarget)
                    }
                    scrubCancelling = false
                    lastScrubChapterID = nil
                    owner.scrubbing(nil, 0, false)
                case .brightness:
                    owner.adjusting(false)
                case .dismiss:
                    if translation.y > 80 && abs(translation.y) > abs(translation.x) * 1.2 {
                        owner.leaveFullscreen()
                    }
                case nil:
                    break
                }
                panMode = nil
            case .cancelled, .failed:
                cancelPan()
            default:
                break
            }
        }

        func cancelPan(notify: Bool = true) {
            pendingPanMode = nil
            let previous = panMode
            panMode = nil
            scrubCancelling = false
            lastScrubChapterID = nil
            guard notify else { return }
            if previous == .brightness { owner.adjusting(false) }
            if previous == .scrub { owner.scrubbing(nil, 0, false) }
        }

        @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard !owner.locked, !owner.panelOpen, !UIAccessibility.isVoiceOverRunning,
                  !owner.session.isSpeedBoosted else {
                pinchHandled = false
                return
            }
            switch gesture.state {
            case .began:
                cancelTap()
                pinchHandled = false
            case .changed:
                guard !pinchHandled else { return }
                if gesture.scale > 1.15 && !owner.session.fill {
                    pinchHandled = true
                    owner.session.fill = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    owner.fillToggled(true)
                } else if gesture.scale < 0.85 && owner.session.fill {
                    pinchHandled = true
                    owner.session.fill = false
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    owner.fillToggled(false)
                }
            case .ended, .cancelled, .failed:
                pinchHandled = false
            default:
                break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let host = UIControl()
        host.overrideUserInterfaceStyle = .dark
        host.isAccessibilityElement = false
        host.accessibilityIdentifier = "compatVideo"
        host.isUserInteractionEnabled = true
        host.clipsToBounds = true
        host.backgroundColor = .black
        let captions = context.coordinator.captions
        // Keep captions at their natural no-controls position; the transport bar
        // may temporarily overlay them without shifting automatic or manual placement.
        captions.controls = 0
        captions.picture = { [weak engine] view in
            guard let size = engine?.fittedSize, size.width > 0, size.height > 0 else { return view.bounds }
            return AVMakeRect(aspectRatio: size, insideRect: view.bounds)
        }
        engine.onGeometryChange = { [weak captions] in captions?.setNeedsLayout() }
        for view in [engine.surface, captions] {
            view.frame = host.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.isUserInteractionEnabled = false
            host.addSubview(view)
        }
        captions.update(active, style, order)
        context.coordinator.install(on: host)
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.owner = self
        if !speedBoosted { coordinator.boostedByGesture = false }
        coordinator.updateGestures()
        coordinator.captions.update(active, style, order)
    }

    static func dismantleUIView(_ host: UIView, coordinator: Coordinator) {
        coordinator.cancelTap()
        coordinator.cancelPan(notify: false)
        if coordinator.owner.engine.surface.superview === host {
            coordinator.owner.engine.onGeometryChange = nil
            coordinator.owner.engine.surface.removeFromSuperview()
        }
        if coordinator.boostedByGesture {
            coordinator.boostedByGesture = false
            if coordinator.isCurrentEngine {
                coordinator.owner.session.endSpeedBoost()
            }
        }
    }
}
