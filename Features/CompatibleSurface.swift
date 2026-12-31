import SwiftUI
import AVFoundation

/// Attach recognizers directly to our own decoder host, never to an AVKit view
/// or a transparent hit target. Transport buttons and the slider are siblings.
struct CompatibleSurface: UIViewRepresentable {
    let engine: CompatibleEngine
    let session: Session
    let immersive: Bool
    let panelOpen: Bool
    let locked: Bool
    let isJumpActive: Bool
    let jumpDirection: Int
    let tapped: () -> Void
    let tappedWhileLocked: () -> Void
    let tappedWhilePanelOpen: () -> Void
    let bumpIfVisible: () -> Void
    let adjusting: (Bool) -> Void
    let jumped: (Int) -> Void
    let centerToggled: () -> Void
    let scrubbing: (Int?, Int) -> Void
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
        private var pinchHandled = false
        private var pendingSingleTap: Task<Void, Never>?
        private var lastDoubleTap = Date.distantPast
        var boostedByGesture = false

        private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))

        init(_ owner: CompatibleSurface) { self.owner = owner }

        func install(on host: UIControl) {
            // Use UIControl.touchUpInside for reliable tap delivery inside SwiftUI on iOS 17–27,
            // paired with a short cancelable deferral so double-tap never flashes controls.
            host.addTarget(self, action: #selector(handleTouchUp(_:forEvent:)), for: .touchUpInside)

            doubleTap.numberOfTapsRequired = 2
            doubleTap.delaysTouchesEnded = true
            doubleTap.delegate = self

            longPress.minimumPressDuration = 0.40
            longPress.allowableMovement = 20
            longPress.delegate = self

            pan.maximumNumberOfTouches = 1
            pan.delegate = self

            pinch.delegate = self

            for recognizer in [doubleTap, longPress, pan, pinch] {
                host.addGestureRecognizer(recognizer)
            }
            updateGestures()
        }

        func cancelPendingTap() {
            pendingSingleTap?.cancel()
            pendingSingleTap = nil
        }

        func updateGestures() {
            let interactive = !owner.locked && !owner.panelOpen
            let enhanced = owner.session.prefs.gestures && interactive
            doubleTap.isEnabled = enhanced
            longPress.isEnabled = enhanced
            pan.isEnabled = interactive && (owner.session.prefs.gestures || owner.immersive)
            pinch.isEnabled = enhanced
            if !interactive {
                cancelPendingTap()
                cancelPan()
                if boostedByGesture {
                    boostedByGesture = false
                    if owner.session.engine === owner.engine {
                        owner.session.endSpeedBoost()
                    }
                }
            }
        }

        @objc private func handleTouchUp(_ sender: UIControl, forEvent event: UIEvent) {
            cancelPendingTap()
            guard !owner.session.isSpeedBoosted,
                  Date().timeIntervalSince(lastDoubleTap) > 0.08 else { return }
            if owner.panelOpen {
                owner.tappedWhilePanelOpen()
                return
            }
            if owner.locked {
                owner.tappedWhileLocked()
                return
            }
            // During active jump HUD, tapping the same side stacks another skip immediately.
            if owner.isJumpActive, owner.session.prefs.gestures,
               sender.bounds.width > 0,
               let touch = event.allTouches?.first {
                let ratio = touch.location(in: sender).x / sender.bounds.width
                if ratio < 0.35 && owner.jumpDirection < 0 {
                    performSkip(forward: false)
                    return
                }
                if ratio > 0.65 && owner.jumpDirection > 0 {
                    performSkip(forward: true)
                    return
                }
            }
            guard doubleTap.isEnabled else {
                owner.tapped()
                return
            }
            pendingSingleTap = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.pendingSingleTap = nil
                guard !self.owner.locked, !self.owner.panelOpen, !self.owner.session.isSpeedBoosted else { return }
                self.owner.tapped()
            }
        }

        @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            cancelPendingTap()
            lastDoubleTap = Date()
            guard !owner.locked, !owner.panelOpen, !owner.session.isSpeedBoosted,
                  let host = gesture.view, host.bounds.width > 0 else { return }
            let ratio = gesture.location(in: host).x / host.bounds.width
            if ratio < 0.35 {
                performSkip(forward: false)
            } else if ratio > 0.65 {
                performSkip(forward: true)
            } else {
                owner.session.toggle()
                owner.centerToggled()
                owner.bumpIfVisible()
            }
        }

        private func performSkip(forward: Bool) {
            let ms = forward ? owner.session.skipIntervalMs : -owner.session.skipIntervalMs
            owner.session.seek(owner.session.position + ms)
            owner.jumped(ms / 1000)
            // Keep hidden controls hidden; only extend timeout if already visible.
            owner.bumpIfVisible()
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                cancelPendingTap()
                guard !owner.locked, !owner.panelOpen, owner.session.playing,
                      owner.session.engine === owner.engine else { return }
                owner.session.beginSpeedBoost()
                if owner.session.isSpeedBoosted {
                    boostedByGesture = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            case .ended, .cancelled, .failed:
                guard boostedByGesture else { return }
                boostedByGesture = false
                if owner.session.engine === owner.engine {
                    owner.session.endSpeedBoost()
                }
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === doubleTap {
                guard !owner.locked, !owner.panelOpen, !owner.session.isSpeedBoosted else { return false }
                // Let same-side consecutive taps fire immediately via singleTap without waiting for double-tap timeout.
                if owner.isJumpActive, owner.session.prefs.gestures,
                   let host = gestureRecognizer.view, host.bounds.width > 0 {
                    let ratio = touch.location(in: host).x / host.bounds.width
                    if (ratio < 0.35 && owner.jumpDirection < 0) || (ratio > 0.65 && owner.jumpDirection > 0) {
                        return false
                    }
                }
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let host = gesture.view else { return true }
            if gesture === longPress {
                return !owner.locked && !owner.panelOpen && owner.session.prefs.gestures
                    && owner.session.playing && gesture.numberOfTouches == 1
            }
            if gesture === pinch {
                return !owner.locked && !owner.panelOpen && !owner.session.isSpeedBoosted && owner.session.prefs.gestures
            }
            guard gesture === pan else { return true }
            pendingPanMode = nil
            guard !owner.locked, !owner.panelOpen, !owner.session.isSpeedBoosted else { return false }
            let location = pan.location(in: host)
            let velocity = pan.velocity(in: host)
            // Keep iOS interactive back-swipe zone clear on the leading edge.
            guard location.x > 36 else { return false }
            let absX = abs(velocity.x)
            let absY = abs(velocity.y)
            if absX > absY * 1.25 {
                guard owner.session.prefs.gestures && owner.session.duration > 0 else { return false }
                pendingPanMode = .scrub
                return true
            }
            if absY > absX * 1.25 {
                if owner.session.prefs.gestures && location.x < host.bounds.midX {
                    pendingPanMode = .brightness
                    return true
                }
                if owner.immersive && velocity.y > 0 && location.x >= host.bounds.midX {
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
                cancelPendingTap()
                let mode = pendingPanMode
                pendingPanMode = nil
                switch mode {
                case .scrub:
                    panMode = .scrub
                    scrubStart = owner.session.position
                    scrubTarget = scrubStart
                    owner.scrubbing(scrubTarget, 0)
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
                    let delta = PlaybackRules.horizontalSeekDelta(
                        translationX: Double(translation.x),
                        width: Double(host.bounds.width),
                        duration: owner.session.duration
                    )
                    scrubTarget = PlaybackRules.seek(scrubStart + delta, duration: owner.session.duration)
                    owner.scrubbing(scrubTarget, scrubTarget - scrubStart)
                case .dismiss, nil:
                    break
                }
            case .ended:
                switch panMode {
                case .scrub:
                    if abs(scrubTarget - scrubStart) >= 500 {
                        owner.session.seek(scrubTarget)
                    }
                    owner.scrubbing(nil, 0)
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

        func cancelPan() {
            pendingPanMode = nil
            if panMode == .brightness { owner.adjusting(false) }
            if panMode == .scrub { owner.scrubbing(nil, 0) }
            panMode = nil
        }

        @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard !owner.locked, !owner.panelOpen, !owner.session.isSpeedBoosted else {
                pinchHandled = false
                return
            }
            switch gesture.state {
            case .began:
                cancelPendingTap()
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
        context.coordinator.install(on: host)
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.owner = self
        if !session.isSpeedBoosted { coordinator.boostedByGesture = false }
        coordinator.updateGestures()
        coordinator.captions.update(session.active, session.prefs.style, session.entry?.order ?? .automatic)
    }

    static func dismantleUIView(_ host: UIView, coordinator: Coordinator) {
        coordinator.cancelPendingTap()
        coordinator.cancelPan()
        if coordinator.boostedByGesture {
            coordinator.boostedByGesture = false
            if coordinator.owner.session.engine === coordinator.owner.engine {
                coordinator.owner.session.endSpeedBoost()
            }
        }
    }
}
