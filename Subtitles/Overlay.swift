import SwiftUI
import CoreText
import AVKit

extension UIColor {
    convenience init(rgb: [Double]) {
        guard rgb.count >= 3 else {
            self.init(white: 1, alpha: 1)
            return
        }
        self.init(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
    }
}

private final class OutlineLabel: UILabel {
    override func drawText(in rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return super.drawText(in: rect) }
        context.saveGState()
        context.setLineJoin(.round)
        context.setMiterLimit(1)
        super.drawText(in: rect)
        context.restoreGState()
    }
}

final class CaptionOverlay: UIView {
    private let label = UILabel()
    private let border = OutlineLabel()
    private let backdrop = UIView()
    private var values: [Cue] = []
    private var fittingArea: CGSize?
    private var renderedSize: CGFloat = 0
    private var preferredSize: CGFloat {
        min(68, UIFontMetrics.default.scaledValue(for: CGFloat(style.size), compatibleWith: traitCollection))
    }
    private var style = CaptionStyle()
    private var order = LineOrder.automatic
    private static let han = try? NSRegularExpression(pattern: #"\p{Han}+"#)
    static let fallback = "NotoSansCJKsc-Regular"
    var preview = false {
        didSet { label.accessibilityIdentifier = preview ? "captionPreview" : "caption" }
    }
    var picture: ((CaptionOverlay) -> CGRect)?
    var controlsIncludeBottomSafeArea = false
    var controls: CGFloat = 66 {
        didSet { if oldValue != controls { setNeedsLayout() } }
    }

    static func covers(_ font: UIFont, _ text: String) -> Bool {
        let units = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return !units.isEmpty && CTFontGetGlyphsForCharacters(font as CTFont, units, &glyphs, units.count)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        backdrop.layer.cornerCurve = .continuous
        backdrop.layer.cornerRadius = 7
        addSubview(backdrop)
        for line in [border, label] {
            line.numberOfLines = 0
            line.textAlignment = .center
            line.isUserInteractionEnabled = false
            line.backgroundColor = .clear
            addSubview(line)
        }
        label.accessibilityIdentifier = "caption"
        label.isAccessibilityElement = true
        border.isAccessibilityElement = false
        border.accessibilityElementsHidden = true
        border.clipsToBounds = false
        border.layer.shadowOffset = CGSize(width: 0, height: 1)
        border.layer.shadowRadius = 1.6
        border.layer.shadowOpacity = 0.6
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitAccessibilityContrast.self]) {
            (view: CaptionOverlay, _: UITraitCollection) in view.render()
        }
    }
    required init?(coder: NSCoder) { nil }

    func update(_ cues: [Cue], _ prefs: CaptionStyle, _ ordering: LineOrder) {
        guard values != cues || style != prefs || order != ordering else { return }
        values = cues
        style = prefs
        order = ordering
        render()
    }

    private func typeset(_ text: String, cue: Cue, size: CGFloat, paragraph: NSParagraphStyle) -> NSMutableAttributedString {
        let base = UIFont.systemFont(ofSize: size, weight: cue.bold ? .bold : .medium)
        let systemName = cue.bold ? "PingFangSC-Semibold" : "PingFangSC-Medium"
        let fallbackFont = UIFont(name: Self.fallback, size: size)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: base, .foregroundColor: UIColor(rgb: style.foreground), .paragraphStyle: paragraph,
            .obliqueness: cue.italic ? 0.18 : 0, .underlineStyle: cue.underline ? NSUnderlineStyle.single.rawValue : 0
        ]
        if let fallbackFont {
            let descriptor = base.fontDescriptor.addingAttributes([
                UIFontDescriptor.AttributeName.cascadeList: [UIFontDescriptor(name: systemName, size: size), fallbackFont.fontDescriptor]
            ])
            attrs[.font] = UIFont(descriptor: descriptor, size: size)
        }
        let line = NSMutableAttributedString(string: text, attributes: attrs)
        let ns = text as NSString
        let system = UIFont(name: systemName, size: size)
        for match in Self.han?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
            let part = ns.substring(with: match.range)
            if let system, Self.covers(system, part) {
                line.addAttribute(.font, value: system, range: match.range)
            } else if let fallbackFont, Self.covers(fallbackFont, part) {
                line.addAttribute(.font, value: fallbackFont, range: match.range)
            }
        }
        return line
    }

    private func render() {
        fittingArea = nil
        drawCaption(at: preferredSize)
        setNeedsLayout()
    }

    private func text(at size: CGFloat) -> NSAttributedString {
        let output = NSMutableAttributedString(string: "")
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = CGFloat(style.spacing)
        paragraph.lineBreakMode = .byWordWrapping
        for cue in values {
            let lines = cue.displayed(style.mode, order: order).components(separatedBy: "\n")
            let chinese = lines.map(Cue.isChineseLine)
            let pair = chinese.contains(true) && chinese.contains(false)
            for (i, text) in lines.enumerated() where !text.isEmpty {
                let pointSize = pair && !chinese[i] ? max(12, size * 0.84) : size
                let line = typeset(text, cue: cue, size: pointSize, paragraph: paragraph)
                if output.length > 0 {
                    let last = output.attributes(at: output.length - 1, effectiveRange: nil)
                    output.append(NSAttributedString(string: "\n", attributes: last))
                }
                output.append(line)
            }
        }
        return output
    }

    private func drawCaption(at size: CGFloat) {
        renderedSize = size
        let output = text(at: size)
        // Keep a clean foreground for thin CJK stems. Use each run's real
        // point size to give both languages the same optical stroke width.
        let stroke = NSMutableAttributedString(attributedString: output)
        let outline = UIColor(rgb: style.outline)
        output.enumerateAttribute(.font, in: NSRange(location: 0, length: output.length)) { font, range, _ in
            let points = (font as? UIFont)?.pointSize ?? size
            stroke.addAttributes([.foregroundColor: outline, .strokeColor: outline,
                                  .strokeWidth: -200 * self.style.stroke / Double(points)], range: range)
        }
        border.attributedText = stroke
        label.attributedText = output
        label.accessibilityLabel = output.string
        border.isHidden = output.length == 0 || style.stroke <= 0.01
        label.isHidden = output.length == 0
        backdrop.isHidden = output.length == 0
        let alpha = traitCollection.accessibilityContrast == .high ? max(style.opacity, 0.65) : style.opacity
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(CGFloat(alpha))
    }

    func previewHeight(for width: CGFloat) -> CGFloat {
        let textWidth = max(1, width - 44)
        let needed = label.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude))
        return ceil(needed.height) + 28
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !label.isHidden, !bounds.isEmpty else { return }
        var insets = safeAreaInsets
        let isLandscape = bounds.width > bounds.height
        var activeControls = preview ? 0 : controls
        if !preview && isLandscape {
            if controls <= 4 {
                // In landscape with hidden controls and auto-hidden Home Indicator,
                // cap bottom safe-area inset while preserving clear margin above the home bar.
                insets.bottom = min(insets.bottom, 10)
            } else {
                activeControls = CaptionLayout.effectiveLandscapeControls(
                    controls,
                    bottomSafeInset: insets.bottom,
                    includesSafeArea: controlsIncludeBottomSafeArea
                )
            }
        }
        let safe = bounds.inset(by: insets).insetBy(dx: 12, dy: 0)
        let maxWidth = max(1, safe.width - 20)
        let image = picture?(self) ?? bounds
        let constraint = CGSize(width: maxWidth, height: .greatestFiniteMagnitude)
        let space = preview || style.elevation > 0 ? 0 :
            CaptionLayout.spaceBelow(picture: image, safe: safe, controls: activeControls)
        let area = CGSize(width: maxWidth, height: space)
        if fittingArea != area {
            fittingArea = area
            let size = CaptionLayout.fittedSize(preferred: preferredSize, base: CGFloat(style.size),
                                                available: space) { pointSize in
                if pointSize == renderedSize { return ceil(label.sizeThatFits(constraint).height) + 10 }
                let probe = UILabel()
                probe.numberOfLines = 0
                probe.attributedText = text(at: pointSize)
                return ceil(probe.sizeThatFits(constraint).height) + 10
            }
            if size != renderedSize { drawCaption(at: size) }
        }
        let needed = label.sizeThatFits(constraint)
        let rect = CaptionLayout.frame(content: CGSize(width: min(maxWidth, ceil(needed.width) + 2) + 20,
                                                       height: ceil(needed.height) + 10),
                                       safe: safe, picture: image,
                                       controls: activeControls, elevation: style.elevation, preview: preview)
        backdrop.frame = rect.integral
        label.frame = rect.insetBy(dx: 10, dy: 3).integral
        border.frame = label.frame
    }
}

struct CaptionPreview: UIViewRepresentable {
    let cues: [Cue]
    let style: CaptionStyle
    let order: LineOrder
    func makeUIView(context: Context) -> CaptionOverlay {
        let view = CaptionOverlay(frame: .zero)
        view.preview = true
        // A black backdrop is invisible against black. A native neutral midtone
        // makes opacity, outline and light/dark text changes discernible.
        view.backgroundColor = .systemGray2
        return view
    }
    func updateUIView(_ view: CaptionOverlay, context: Context) { view.update(cues, style, order) }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CaptionOverlay, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: uiView.previewHeight(for: width))
    }
}

fileprivate final class SpeedBoostPill: UIVisualEffectView {
    private let icon = UIImageView()
    private let label = UILabel()
    private var wasActive = false

    init() {
        super.init(effect: UIBlurEffect(style: .systemMaterialDark))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        clipsToBounds = true
        layer.cornerCurve = .continuous
        isHidden = true

        let symbolConfig = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .small)
        icon.image = UIImage(systemName: "forward.fill", withConfiguration: symbolConfig)
        icon.tintColor = .white
        icon.isAccessibilityElement = false
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let baseFont = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        label.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: baseFont, maximumPointSize: 22)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .white
        label.textAlignment = .center
        label.isAccessibilityElement = true
        label.accessibilityTraits = .staticText
        label.accessibilityIdentifier = "speedBoostBadge"

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func update(active: Bool, rate: Double) {
        if active {
            let text = String(localized: "\(speedLabel(rate)) 倍速播放中")
            label.text = text
            label.accessibilityLabel = text
            if !wasActive && UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: text)
            }
        }
        wasActive = active
        isHidden = !active
    }
}

struct NativeSurface: UIViewControllerRepresentable {
    let engine: NativeEngine
    let session: Session

    @MainActor final class Coordinator: NSObject, @MainActor AVPlayerViewControllerDelegate, UIGestureRecognizerDelegate {
        let overlay = CaptionOverlay(frame: .zero)
        fileprivate let speedBadge = SpeedBoostPill()
        weak var session: Session?
        weak var engine: NativeEngine?
        weak var controller: AVPlayerViewController?
        var boundsObservation: NSKeyValueObservation?
        var longPress: UILongPressGestureRecognizer?
        var appliedFill: Bool?
        var boostedByGesture = false
        private var autoLandscape = false

        func installLongPress(on controller: AVPlayerViewController) {
            self.controller = controller
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            recognizer.minimumPressDuration = 0.45
            recognizer.allowableMovement = 14
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            controller.view.addGestureRecognizer(recognizer)
            longPress = recognizer
        }

        private func isInSafeGestureZone(_ point: CGPoint, in view: UIView) -> Bool {
            let bounds = view.bounds
            guard bounds.width > 120, bounds.height > 160 else { return false }
            let insets = view.safeAreaInsets
            let sideMargin = max(36, max(insets.left, insets.right) + 12)
            let topMargin = insets.top + 68
            let bottomMargin = insets.bottom + 92
            guard point.x > sideMargin, point.x < bounds.width - sideMargin else { return false }
            guard point.y > topMargin, point.y < bounds.height - bottomMargin else { return false }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let session, session.prefs.gestures, session.playing,
                  let root = controller?.view, !UIAccessibility.isVoiceOverRunning else { return false }
            guard isInSafeGestureZone(touch.location(in: root), in: root) else { return false }
            var current: UIView? = touch.view
            while let view = current, view !== root {
                if view is UIControl { return false }
                current = view.superview
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view, let session,
                  session.prefs.gestures, session.playing,
                  gestureRecognizer.numberOfTouches == 1 else { return false }
            return isInSafeGestureZone(gestureRecognizer.location(in: view), in: view)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let session, let engine, session.engine === engine else { return }
            switch gesture.state {
            case .began:
                guard session.playing else { return }
                session.beginSpeedBoost()
                if session.isSpeedBoosted {
                    boostedByGesture = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    speedBadge.update(active: true, rate: session.boostedRate)
                }
            case .ended, .cancelled, .failed:
                guard boostedByGesture else { return }
                boostedByGesture = false
                session.endSpeedBoost()
                speedBadge.update(active: false, rate: session.boostedRate)
            default:
                break
            }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willBeginFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            overlay.controls = 70
            let shouldRotate = session?.isLandscapeVideo == true && !ScreenOrientation.isLandscape
            if shouldRotate {
                autoLandscape = true
                ScreenOrientation.enterLandscape()
            }
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard let self else { return }
                if context.isCancelled {
                    self.overlay.controls = 66
                    if self.autoLandscape {
                        self.autoLandscape = false
                        ScreenOrientation.exitLandscapeToPortrait()
                    }
                } else if self.autoLandscape && !ScreenOrientation.isLandscape {
                    ScreenOrientation.enterLandscape()
                }
            }
        }

        func playerViewController(_ playerViewController: AVPlayerViewController,
                                  willEndFullScreenPresentationWithAnimationCoordinator coordinator: UIViewControllerTransitionCoordinator) {
            let restore = autoLandscape
            coordinator.animate(alongsideTransition: nil) { [weak self] context in
                guard let self else { return }
                if !context.isCancelled {
                    self.overlay.controls = 66
                    if restore {
                        self.autoLandscape = false
                        ScreenOrientation.exitLandscapeToPortrait()
                    }
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        context.coordinator.session = session
        context.coordinator.engine = engine
        context.coordinator.overlay.controlsIncludeBottomSafeArea = true
        controller.overrideUserInterfaceStyle = .dark
        controller.delegate = context.coordinator
        controller.player = engine.player
        controller.showsPlaybackControls = true
        controller.updatesNowPlayingInfoCenter = false
        controller.speeds = speeds.map { AVPlaybackSpeed(rate: Float($0), localizedName: speedLabel($0)) }
        controller.allowsPictureInPicturePlayback = false
        controller.loadViewIfNeeded()
        context.coordinator.installLongPress(on: controller)
        if let container = controller.contentOverlayView {
            let overlay = context.coordinator.overlay
            overlay.frame = container.bounds
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.picture = { [weak controller] view in
                guard let controller, !controller.videoBounds.isEmpty else { return view.bounds }
                return view.convert(controller.videoBounds, from: controller.view)
            }
            container.addSubview(overlay)

            let badge = context.coordinator.speedBadge
            badge.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(badge)
            NSLayoutConstraint.activate([
                badge.centerXAnchor.constraint(equalTo: container.safeAreaLayoutGuide.centerXAnchor),
                badge.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor, constant: 16)
            ])

            let coordinator = context.coordinator
            coordinator.boundsObservation = controller.observe(\.videoBounds, options: [.new]) {
                [weak coordinator, weak controller, weak session, weak engine] _, _ in
                DispatchQueue.main.async {
                    guard let coordinator, let controller, let session, let engine,
                          session.engine === engine else { return }
                    coordinator.overlay.setNeedsLayout()
                    // Mirror a system pinch/zoom only when no newer menu
                    // request is waiting to be applied by SwiftUI.
                    let actual = controller.videoGravity == .resizeAspectFill
                    if coordinator.appliedFill == session.fill && actual != session.fill {
                        coordinator.appliedFill = actual
                        session.fill = actual
                    }
                }
            }
        }
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        context.coordinator.session = session
        context.coordinator.engine = engine
        if context.coordinator.appliedFill != session.fill {
            context.coordinator.appliedFill = session.fill
            controller.videoGravity = session.fill ? .resizeAspectFill : .resizeAspect
        }
        context.coordinator.overlay.update(session.active, session.prefs.style, session.entry?.order ?? .automatic)
        if !session.isSpeedBoosted {
            context.coordinator.boostedByGesture = false
        }
        context.coordinator.speedBadge.update(active: session.isSpeedBoosted, rate: session.boostedRate)
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        if coordinator.boostedByGesture,
           let session = coordinator.session,
           let engine = coordinator.engine,
           session.engine === engine {
            coordinator.boostedByGesture = false
            session.endSpeedBoost()
        }
        if let longPress = coordinator.longPress {
            controller.view.removeGestureRecognizer(longPress)
            coordinator.longPress = nil
        }
        coordinator.boundsObservation?.invalidate()
        coordinator.speedBadge.removeFromSuperview()
        coordinator.overlay.removeFromSuperview()
        controller.delegate = nil
        controller.player = nil
    }
}
