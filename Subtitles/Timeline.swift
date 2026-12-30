import Foundation

struct Cue: Equatable {
    let start: Int
    let end: Int
    let text: String
    var bold = false
    var italic = false
    var underline = false
}

enum Reading: String, Codable, CaseIterable {
    case originalFirst = "原文在上"
    case translationFirst = "译文在上"
    case chineseFirst = "中文在上"
    case chinese = "只看中文"
    case original = "只看原文"
}

enum LineOrder: String, Codable, CaseIterable {
    case automatic = "自动判断"
    case original = "首行是原文"
    case translation = "首行是译文"
}

extension Cue {
    static func isChineseLine(_ line: String) -> Bool {
        line.range(of: #"\p{Han}"#, options: .regularExpression) != nil
            && line.range(of: #"[ぁ-ヿ가-힣]"#, options: .regularExpression) == nil
    }

    func displayed(_ mode: Reading, order: LineOrder) -> String {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2 else { return text }
        let han = lines.map(Self.isChineseLine)
        if lines.count == 2 {
            let original: Int
            switch order {
            case .original: original = 0
            case .translation: original = 1
            case .automatic:
                guard han[0] != han[1],
                      lines[han[0] ? 1 : 0].range(of: #"\p{L}"#, options: .regularExpression) != nil
                else { return text }
                original = han[0] ? 1 : 0
            }
            let translation = 1 - original
            let chinese = han[0] != han[1] ? (han[0] ? 0 : 1) : translation
            switch mode {
            case .chinese: return lines[chinese]
            case .original: return lines[original]
            case .originalFirst: return [lines[original], lines[translation]].joined(separator: "\n")
            case .translationFirst: return [lines[translation], lines[original]].joined(separator: "\n")
            case .chineseFirst: return [lines[chinese], lines[1 - chinese]].joined(separator: "\n")
            }
        }
        guard order == .automatic else { return text }
        let transitions = zip(han, han.dropFirst()).filter { $0 != $1 }.count
        guard transitions == 1 else { return text }
        let chineseLines = zip(lines, han).filter(\.1).map(\.0)
        let otherLines = zip(lines, han).filter { !$0.1 }.map(\.0)
        let otherText = otherLines.joined(separator: "\n")
        guard otherText.range(of: #"\p{L}"#, options: .regularExpression) != nil else { return text }
        let chineseText = chineseLines.joined(separator: "\n")
        switch mode {
        case .chinese: return chineseText
        case .original: return otherText
        case .originalFirst: return [otherText, chineseText].joined(separator: "\n")
        case .translationFirst, .chineseFirst: return [chineseText, otherText].joined(separator: "\n")
        }
    }
}

struct Timeline {
    let cues: [Cue]
    let limitedEffects: Bool
    let skipped: Int
    private let ends: [Int]
    let boundaries: [Int]

    init(_ input: [Cue], limited: Bool = false, skipped: Int = 0) {
        let sorted = input.sorted { $0.start < $1.start }
        cues = sorted
        var latest = 0
        ends = sorted.map { latest = max(latest, $0.end); return latest }
        boundaries = Array(Set(sorted.flatMap { [$0.start, $0.end] })).sorted()
        limitedEffects = limited
        self.skipped = skipped
    }

    private func firstStart(after t: Int) -> Int {
        var lo = 0, hi = cues.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func active(at time: Int, offset: Int) -> [Cue] {
        let t = time - offset
        var lo = firstStart(after: t)
        var result: [Cue] = []
        while lo > 0 && ends[lo - 1] > t {
            lo -= 1
            if cues[lo].end > t { result.append(cues[lo]) }
        }
        return result.reversed()
    }

    func previousCue(before time: Int, offset: Int) -> Cue? {
        let t = time - offset
        var index = firstStart(after: t)
        // During the first second of the current group go back one start,
        // even if the preceding line was shorter than one second.
        if index > 0 {
            let start = cues[index - 1].start
            if t - start <= 1000 {
                var first = index - 1
                while first > 0 && cues[first - 1].start == start { first -= 1 }
                if cues[first..<index].contains(where: { $0.end > t }) { index = first }
            }
        }
        while index > 0 && ends[index - 1] + offset > 0 {
            index -= 1
            if cues[index].end + offset > 0 { return cues[index] }
        }
        return cues.first(where: { $0.end + offset > 0 })
    }

    func nextCue(after time: Int, offset: Int) -> Cue? {
        let index = firstStart(after: time - offset)
        return index < cues.count ? cues[index] : nil
    }
}

func captionOffset(from text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = (trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed)
        .replacingOccurrences(of: "−", with: "-")
    guard let value = Int(normalized), (-86400000...86400000).contains(value) else { return nil }
    return value
}

func playbackTime(_ ms: Int) -> String {
    let seconds = max(0, ms) / 1000
    if seconds >= 3600 { return timestamp(ms) }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

func timestamp(_ ms: Int, precise: Bool = false) -> String {
    let t = max(0, ms)
    let base = String(format: "%02d:%02d:%02d", t / 3600000, t / 60000 % 60, t / 1000 % 60)
    return precise ? base + String(format: ".%03d", t % 1000) : base
}
