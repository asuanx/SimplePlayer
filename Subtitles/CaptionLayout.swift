import Foundation

/// Both renderers supply their actual visible picture in local coordinates.
/// The default is below a wide picture when both lines fit in the letterbox.
enum CaptionLayout {
    static let manualElevationThreshold = 0.005

    static func normalizedElevation(_ elevation: Double) -> Double {
        let clamped = min(1, max(0, elevation))
        return clamped < manualElevationThreshold ? 0 : clamped
    }

    private static func edgeInset(in safe: CGRect) -> CGFloat {
        min(4, safe.height * 0.02)
    }

    private static func bottomLimit(safe: CGRect, controls: CGFloat) -> CGFloat {
        let inset = edgeInset(in: safe)
        return safe.maxY - max(inset, min(controls, safe.height * 0.32))
    }

    static func effectiveLandscapeControls(_ controls: CGFloat, bottomSafeInset: CGFloat,
                                           includesSafeArea: Bool) -> CGFloat {
        guard includesSafeArea, controls > 4 else { return controls }
        return max(0, controls - max(0, bottomSafeInset))
    }

    private static func below(_ visible: CGRect, in safe: CGRect) -> CGFloat {
        visible.maxY + min(22, max(12, safe.height * 0.025))
    }

    static func spaceBelow(picture: CGRect, safe: CGRect, controls: CGFloat) -> CGFloat {
        let visible = picture.intersection(safe)
        guard !visible.isNull, !visible.isEmpty else { return 0 }
        return max(0, bottomLimit(safe: safe, controls: controls) - below(visible, in: safe))
    }

    // Fit only the extra Dynamic Type scaling. Keep the user's chosen font
    // size as a floor, and the full scale if the whole cue cannot fit below.
    static func fittedSize(preferred: CGFloat, base: CGFloat, available: CGFloat,
                           height: (CGFloat) -> CGFloat) -> CGFloat {
        guard available > 0, preferred > base, height(preferred) > available,
              height(base) <= available else { return preferred }
        var low = base, high = preferred
        while high - low > 0.5 {
            let mid = (high + low) / 2
            if height(mid) <= available { low = mid } else { high = mid }
        }
        return low
    }

    static func frame(content: CGSize, safe: CGRect, picture: CGRect, controls: CGFloat,
                      elevation: Double, preview: Bool = false) -> CGRect {
        guard safe.width > 0, safe.height > 0 else { return .zero }
        let inset = edgeInset(in: safe)
        let top = safe.minY + inset
        let bottom = bottomLimit(safe: safe, controls: controls)
        let height = min(ceil(content.height), max(0, bottom - top))
        let width = min(ceil(content.width), safe.width)
        let visible = picture.intersection(safe)
        var y = bottom - height
        if !preview && !visible.isNull && visible.height > 0 {
            let start = below(visible, in: safe)
            if start + height <= bottom {
                y = start
            } else {
                let margin = controls <= 12
                    ? min(6, visible.height * 0.02)
                    : min(12, visible.height * 0.04)
                let inside = visible.maxY - margin
                y = min(inside, bottom) - height
            }
        }
        let travel = max(0, y - top)
        let effectiveElevation = normalizedElevation(elevation)
        let position = top + travel * (1 - CGFloat(effectiveElevation))
        return CGRect(x: safe.midX - width / 2, y: position, width: width, height: height)
    }
}
