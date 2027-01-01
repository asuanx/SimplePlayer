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

struct StyledCaptionLine: Equatable {
    let text: String
    let cue: Cue
    let isSecondary: Bool
}

extension Cue {
    static func isHanScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3007,
             0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xF900...0xFAFF,
             0x20000...0x2A6DF,
             0x2A700...0x2B73F,
             0x2B740...0x2B81F,
             0x2B820...0x2CEAF,
             0x2CEB0...0x2EBEF,
             0x2EBF0...0x2EE5F,
             0x2F800...0x2FA1F,
             0x30000...0x3134F,
             0x31350...0x323AF:
            return true
        default:
            return false
        }
    }

    private static func isJapaneseOrKoreanScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF,
             0x3040...0x309F,
             0x30A0...0x30FF,
             0x3130...0x318F,
             0x31F0...0x31FF,
             0xA960...0xA97F,
             0xAC00...0xD7A3,
             0xD7B0...0xD7FF,
             0xFF66...0xFF9D:
            return true
        default:
            return false
        }
    }

    private static func containsLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter:
                return true
            default:
                return false
            }
        }
    }

    static func isChineseLine(_ line: String) -> Bool {
        var hasHan = false
        for scalar in line.unicodeScalars {
            if isJapaneseOrKoreanScalar(scalar) { return false }
            if !hasHan && isHanScalar(scalar) { hasHan = true }
        }
        return hasHan
    }

    private static func formatBilingual(first: String, second: String,
                                        firstIsChinese: Bool, secondIsChinese: Bool,
                                        mode: Reading, order: LineOrder) -> String {
        let blocks = [first, second]
        let original: Int
        switch order {
        case .original: original = 0
        case .translation: original = 1
        case .automatic:
            guard firstIsChinese != secondIsChinese,
                  containsLetter(blocks[firstIsChinese ? 1 : 0])
            else { return blocks.joined(separator: "\n") }
            original = firstIsChinese ? 1 : 0
        }
        let translation = 1 - original
        let chinese = firstIsChinese != secondIsChinese ? (firstIsChinese ? 0 : 1) : translation
        switch mode {
        case .chinese: return blocks[chinese]
        case .original: return blocks[original]
        case .originalFirst: return blocks[original] + "\n" + blocks[translation]
        case .translationFirst: return blocks[translation] + "\n" + blocks[original]
        case .chineseFirst: return blocks[chinese] + "\n" + blocks[1 - chinese]
        }
    }

    func displayed(_ mode: Reading, order: LineOrder) -> String {
        let lines = text.components(separatedBy: "\n")
        guard lines.count >= 2 else { return text }
        let han = lines.map(Self.isChineseLine)
        if lines.count == 2 {
            return Self.formatBilingual(first: lines[0], second: lines[1],
                                        firstIsChinese: han[0], secondIsChinese: han[1],
                                        mode: mode, order: order)
        }
        var transitions = 0
        var splitIndex = 0
        for index in 1..<han.count where han[index] != han[index - 1] {
            transitions += 1
            splitIndex = index
        }
        guard transitions == 1 else { return text }
        let first = lines[..<splitIndex].joined(separator: "\n")
        let second = lines[splitIndex...].joined(separator: "\n")
        let nonChinese = han[0] ? second : first
        guard Self.containsLetter(nonChinese) else { return text }
        return Self.formatBilingual(first: first, second: second,
                                    firstIsChinese: han[0], secondIsChinese: !han[0],
                                    mode: mode, order: order)
    }

    /// Resolve active cues into display lines, handling both multi-line cues
    /// and dual-event bilingual pairs (two simultaneous cues, one Chinese and
    /// one non-Chinese) with consistent mode filtering and 84% secondary sizing.
    static func renderLines(for cues: [Cue], mode: Reading, order: LineOrder) -> [StyledCaptionLine] {
        if cues.count == 2 {
            let firstLines = cues[0].text.components(separatedBy: "\n").filter { !$0.isEmpty }
            let secondLines = cues[1].text.components(separatedBy: "\n").filter { !$0.isEmpty }
            if !firstLines.isEmpty && !secondLines.isEmpty {
                let firstHan = firstLines.map(isChineseLine)
                let secondHan = secondLines.map(isChineseLine)
                let firstUniform = firstHan.allSatisfy { $0 == firstHan[0] }
                let secondUniform = secondHan.allSatisfy { $0 == secondHan[0] }
                if firstUniform && secondUniform && firstHan[0] != secondHan[0] {
                    let firstIsChinese = firstHan[0]
                    let otherText = firstIsChinese ? cues[1].text : cues[0].text
                    if containsLetter(otherText) {
                        let original: Int
                        switch order {
                        case .original: original = 0
                        case .translation: original = 1
                        case .automatic: original = firstIsChinese ? 1 : 0
                        }
                        let translation = 1 - original
                        let chinese = firstIsChinese ? 0 : 1
                        let chosen: [Int]
                        switch mode {
                        case .chinese: chosen = [chinese]
                        case .original: chosen = [original]
                        case .originalFirst: chosen = [original, translation]
                        case .translationFirst: chosen = [translation, original]
                        case .chineseFirst: chosen = [chinese, 1 - chinese]
                        }
                        let pairVisible = chosen.count == 2
                        var result: [StyledCaptionLine] = []
                        for idx in chosen {
                            let isChineseBlock = (idx == chinese)
                            let blockLines = idx == 0 ? firstLines : secondLines
                            for line in blockLines {
                                result.append(StyledCaptionLine(
                                    text: line,
                                    cue: cues[idx],
                                    isSecondary: pairVisible && !isChineseBlock
                                ))
                            }
                        }
                        return result
                    }
                }
            }
        }
        var output: [StyledCaptionLine] = []
        for cue in cues {
            let lines = cue.displayed(mode, order: order).components(separatedBy: "\n").filter { !$0.isEmpty }
            let chinese = lines.map(isChineseLine)
            let pair = chinese.contains(true) && chinese.contains(false)
            for (index, line) in lines.enumerated() {
                output.append(StyledCaptionLine(text: line, cue: cue, isSecondary: pair && !chinese[index]))
            }
        }
        return output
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
        guard let first = cues.first(where: { $0.end + offset > 0 }), first.start <= t else { return nil }
        return first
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
