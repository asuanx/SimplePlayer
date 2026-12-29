import Foundation

/// Both renderers supply their actual visible picture in local coordinates.
/// The default is below a wide picture when both lines fit in the letterbox.
enum CaptionLayout {
    static func frame(content: CGSize, safe: CGRect, picture: CGRect, controls: CGFloat,
                      elevation: Double, preview: Bool = false) -> CGRect {
        guard safe.width > 0, safe.height > 0 else { return .zero }
        let inset = min(8, safe.height * 0.05)
        let top = safe.minY + inset
        let bottom = safe.maxY - max(inset, min(controls, safe.height * 0.32))
        let height = min(ceil(content.height), max(0, bottom - top))
        let width = min(ceil(content.width), safe.width)
        let visible = picture.intersection(safe)
        var y = bottom - height
        if !preview && !visible.isNull && visible.height > 0 {
            let gap = min(22, max(12, safe.height * 0.025))
            if visible.maxY + gap + height <= bottom {
                y = visible.maxY + gap
            } else {
                let inside = visible.maxY - min(22, visible.height * 0.06)
                y = min(inside, bottom) - height
            }
        }
        let travel = max(0, y - top)
        let position = top + travel * (1 - CGFloat(min(1, max(0, elevation))))
        return CGRect(x: safe.midX - width / 2, y: position, width: width, height: height)
    }
}
