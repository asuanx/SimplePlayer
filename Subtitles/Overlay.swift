import SwiftUI
import CoreText
import UIKit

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
    private let probe = UILabel()
    private var values: [Cue] = []
    private var fittingArea: CGSize?
    private var renderedSize: CGFloat = 0
    private var preferredSize: CGFloat {
        min(68, UIFontMetrics.default.scaledValue(for: CGFloat(style.size), compatibleWith: traitCollection))
    }
    private var strokePadding: CGFloat {
        style.stroke > 0.01 ? ceil(CGFloat(style.stroke)) : 0
    }
    private var horizontalPadding: CGFloat {
        max(10, 8 + strokePadding)
    }
    private var verticalPadding: CGFloat {
        max(3, 2 + strokePadding)
    }
    private var backdropExtraHeight: CGFloat {
        verticalPadding * 2 + 4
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
        probe.numberOfLines = 0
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
        if text.unicodeScalars.contains(where: Cue.isHanScalar) {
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
        for item in Cue.renderLines(for: values, mode: style.mode, order: order) {
            let pointSize = item.isSecondary ? max(12, size * 0.84) : size
            let line = typeset(item.text, cue: item.cue, size: pointSize, paragraph: paragraph)
            if output.length > 0 {
                let last = output.attributes(at: output.length - 1, effectiveRange: nil)
                output.append(NSAttributedString(string: "\n", attributes: last))
            }
            output.append(line)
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
        if output.length == 0 { probe.attributedText = nil }
        border.isHidden = output.length == 0 || style.stroke <= 0.01
        label.isHidden = output.length == 0
        backdrop.isHidden = output.length == 0
        let alpha = traitCollection.accessibilityContrast == .high ? max(style.opacity, 0.65) : style.opacity
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(CGFloat(alpha))
    }

    func previewHeight(for width: CGFloat) -> CGFloat {
        let padX = horizontalPadding
        let textWidth = max(1, width - padX * 2 - 24)
        let needed = label.sizeThatFits(CGSize(width: textWidth, height: .greatestFiniteMagnitude))
        return ceil(needed.height) + max(28, backdropExtraHeight + 18)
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
                // Keep a compact, consistent bottom inset in landscape when no control
                // reservation is applied so subtitles stay steady above the home bar.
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
        let padX = horizontalPadding
        let padY = verticalPadding
        let extraHeight = backdropExtraHeight
        let maxWidth = max(1, safe.width - padX * 2)
        let image = picture?(self) ?? bounds
        let constraint = CGSize(width: maxWidth, height: .greatestFiniteMagnitude)
        let effectiveElevation = CaptionLayout.normalizedElevation(style.elevation)
        let space = preview || effectiveElevation > 0 ? 0 :
            CaptionLayout.spaceBelow(picture: image, safe: safe, controls: activeControls)
        let area = CGSize(width: maxWidth, height: space)
        if fittingArea != area {
            fittingArea = area
            let size = CaptionLayout.fittedSize(preferred: preferredSize, base: CGFloat(style.size),
                                                available: space) { pointSize in
                if pointSize == renderedSize { return ceil(label.sizeThatFits(constraint).height) + extraHeight }
                probe.attributedText = text(at: pointSize)
                return ceil(probe.sizeThatFits(constraint).height) + extraHeight
            }
            if size != renderedSize { drawCaption(at: size) }
        }
        let needed = label.sizeThatFits(constraint)
        let rect = CaptionLayout.frame(content: CGSize(width: min(maxWidth, ceil(needed.width) + 2) + padX * 2,
                                                       height: ceil(needed.height) + extraHeight),
                                       safe: safe, picture: image,
                                       controls: activeControls, elevation: effectiveElevation, preview: preview)
        backdrop.frame = rect.integral
        let insetX = min(padX, rect.width / 2)
        let insetY = min(padY, rect.height / 2)
        label.frame = rect.insetBy(dx: insetX, dy: insetY).integral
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
