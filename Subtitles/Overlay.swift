import SwiftUI
import CoreText
import AVKit

extension UIColor {
    convenience init(rgb: [Double]) {
        self.init(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
    }
}

final class CaptionOverlay: UIView {
    private let label = UILabel()
    private let border = UILabel()
    private var values: [Cue] = []
    private var style = CaptionStyle()
    private var order = LineOrder.automatic
    var preview = false
    static let fallback = "NotoSansCJKsc-Regular"

    static func covers(_ font: UIFont, _ text: String) -> Bool {
        let units = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return !units.isEmpty && CTFontGetGlyphsForCharacters(font as CTFont, units, &glyphs, units.count)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        label.numberOfLines = 0
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.accessibilityIdentifier = "caption"
        label.isAccessibilityElement = true
        border.numberOfLines = 0
        border.textAlignment = .center
        border.isUserInteractionEnabled = false
        border.isAccessibilityElement = false
        addSubview(border)
        addSubview(label)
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

    private func render() {
        let output = NSMutableAttributedString(string: "")
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = CGFloat(style.spacing)
        paragraph.lineBreakMode = .byWordWrapping
        let size = min(CGFloat(68), UIFontMetrics.default.scaledValue(for: CGFloat(style.size)))
        let fallbackFont = UIFont(name: Self.fallback, size: size)
        for cue in values {
            let text = cue.displayed(style.mode, order: order)
            let base = UIFont.systemFont(ofSize: size, weight: cue.bold ? .bold : .medium)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: base, .foregroundColor: UIColor(rgb: style.foreground),
                .paragraphStyle: paragraph,
                .obliqueness: cue.italic ? 0.18 : 0,
                .underlineStyle: cue.underline ? NSUnderlineStyle.single.rawValue : 0
            ]
            if let fallbackFont {
                let descriptor = base.fontDescriptor.addingAttributes([
                    UIFontDescriptor.AttributeName.cascadeList: [UIFontDescriptor(name: "PingFangSC-Regular", size: size), fallbackFont.fontDescriptor]
                ])
                attrs[.font] = UIFont(descriptor: descriptor, size: size)
            }
            let line = NSMutableAttributedString(string: text, attributes: attrs)
            if let fallbackFont {
                let ns = text as NSString
                let han = try? NSRegularExpression(pattern: #"\p{Han}+"#)
                for match in han?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [] {
                    let part = ns.substring(with: match.range)
                    if let system = UIFont(name: "PingFangSC-Regular", size: size), Self.covers(system, part) { continue }
                    if Self.covers(fallbackFont, part) { line.addAttribute(.font, value: fallbackFont, range: match.range) }
                }
            }
            if output.length > 0 { output.append(NSAttributedString(string: "\n", attributes: attrs)) }
            output.append(line)
        }
        // Draw the outline behind a clean fill. A single stroked glyph can
        // obscure thin CJK stems when UIKit centers the stroke on their edges.
        let stroke = NSMutableAttributedString(attributedString: output)
        stroke.addAttributes([.foregroundColor: UIColor(rgb: style.outline),
                              .strokeColor: UIColor(rgb: style.outline),
                              .strokeWidth: -200 * style.stroke / Double(size)],
                             range: NSRange(location: 0, length: stroke.length))
        border.attributedText = stroke
        border.isHidden = output.length == 0
        label.attributedText = output
        label.accessibilityLabel = output.string
        label.isHidden = output.length == 0
        let alpha = traitCollection.accessibilityContrast == .high ? max(style.opacity, 0.65) : style.opacity
        border.backgroundColor = UIColor.black.withAlphaComponent(CGFloat(alpha))
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safe = bounds.inset(by: safeAreaInsets)
        let width = max(1, safe.width - 24)
        let needed = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let bottom = preview ? 6 : min(82, safe.height * 0.22)
        let available = max(1, safe.height - bottom - 6)
        let h = min(needed.height + 6, available)
        let w = min(width, needed.width + 14)
        let y = safe.maxY - bottom - h - (available - h) * CGFloat(style.elevation)
        label.frame = CGRect(x: safe.midX - w / 2, y: y, width: w, height: h).integral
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
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ view: CaptionOverlay, context: Context) { view.update(cues, style, order) }
}

struct NativeSurface: UIViewControllerRepresentable {
    let engine: NativeEngine
    let session: Session
    final class Coordinator {
        let overlay = CaptionOverlay(frame: .zero)
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = engine.player
        controller.showsPlaybackControls = true
        controller.allowsPictureInPicturePlayback = false
        controller.loadViewIfNeeded()
        if let container = controller.contentOverlayView {
            let overlay = context.coordinator.overlay
            overlay.frame = container.bounds
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(overlay)
        }
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.videoGravity = session.fill ? .resizeAspectFill : .resizeAspect
        context.coordinator.overlay.update(session.active, session.prefs.style, session.entry?.order ?? .automatic)
    }
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        controller.player = nil
    }
}

struct CompatibleSurface: UIViewRepresentable {
    let engine: CompatibleEngine
    let session: Session
    func makeCoordinator() -> CaptionOverlay { CaptionOverlay(frame: .zero) }
    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.clipsToBounds = true
        for view in [engine.surface, context.coordinator] {
            view.frame = host.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(view)
        }
        return host
    }
    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.update(session.active, session.prefs.style, session.entry?.order ?? .automatic)
    }
}
