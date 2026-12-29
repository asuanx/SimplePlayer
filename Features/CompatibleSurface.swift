import SwiftUI
import AVFoundation
#if DEBUG && targetEnvironment(simulator)
import OSLog
#endif

/// Attach recognizers to our own decoder host, never to an AVKit view or a
/// transparent hit target. Transport buttons and the slider are siblings.
struct CompatibleSurface: UIViewRepresentable {
    let engine: CompatibleEngine
    let session: Session
    let controls: CGFloat
    let tapped: () -> Void
    let activity: () -> Void
    let adjusting: (Bool) -> Void
    let leaveFullscreen: () -> Void
    let expanded: Bool

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let captions = CaptionOverlay(frame: .zero)
        var owner: CompatibleSurface
        private var start: Double?
        private lazy var pair = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))

        init(_ owner: CompatibleSurface) { self.owner = owner }

        func install(on host: UIControl) {
            host.addTarget(self, action: #selector(singleTap), for: .touchUpInside)
            #if DEBUG && targetEnvironment(simulator)
            host.addTarget(self, action: #selector(touchBegan), for: .touchDown)
            #endif
            pair.numberOfTapsRequired = 2
            // A recognized double tap cancels the control's pending touch-up.
            pair.delaysTouchesEnded = true
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            host.addGestureRecognizer(pair)
            host.addGestureRecognizer(pan)
            updateGestures()
        }

        func updateGestures() {
            let enhanced = owner.session.prefs.gestures
            pair.isEnabled = enhanced
            pan.isEnabled = enhanced || owner.expanded
        }

        #if DEBUG && targetEnvironment(simulator)
        private let logger = Logger(subsystem: "local.simpleplayer.ui-tests", category: "transport")
        @objc private func touchBegan() { logger.notice("Video touch began") }
        #endif

        @objc private func singleTap() {
            #if DEBUG && targetEnvironment(simulator)
            logger.notice("Video single tap")
            #endif
            owner.tapped()
        }

        @objc private func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let host = gesture.view else { return }
            #if DEBUG && targetEnvironment(simulator)
            logger.notice("Video double tap")
            #endif
            let delta = gesture.location(in: host).x < host.bounds.midX ? -10000 : 10000
            owner.session.seek(owner.session.position + delta)
            owner.activity()
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let host = gesture.view, gesture === pan else { return true }
            let location = pan.location(in: host)
            let velocity = pan.velocity(in: host)
            guard location.x > 36, abs(velocity.y) > abs(velocity.x) else { return false }
            return (owner.session.prefs.gestures && location.x < host.bounds.midX) ||
                (owner.expanded && velocity.y > 0)
        }

        @objc private func drag(_ gesture: UIPanGestureRecognizer) {
            guard let host = gesture.view else { return }
            let amount = gesture.translation(in: host).y
            switch gesture.state {
            case .began:
                if owner.session.prefs.gestures && gesture.location(in: host).x < host.bounds.midX {
                    start = owner.session.brightness
                    owner.adjusting(true)
                }
            case .changed:
                if let start { owner.session.changeBrightness(start - Double(amount) / 240) }
            case .ended, .failed, .cancelled:
                if gesture.state == .ended && start == nil && owner.expanded && amount > 80 {
                    owner.leaveFullscreen()
                }
                owner.adjusting(false)
                start = nil
            default:
                break
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let host = UIControl()
        host.isAccessibilityElement = false
        host.accessibilityIdentifier = "compatVideo"
        host.isUserInteractionEnabled = true
        host.clipsToBounds = true
        host.backgroundColor = .black
        let captions = context.coordinator.captions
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
        coordinator.updateGestures()
        coordinator.captions.controls = controls
        coordinator.captions.update(session.active, session.prefs.style, session.entry?.order ?? .automatic)
    }
}
