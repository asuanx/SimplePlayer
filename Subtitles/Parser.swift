import Foundation

enum CaptionParser {
    private static func compile(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static let limitedEffectsRegex = compile(#"(?i)\\(p[1-9]|k[fo]?\d|t\(|move\(|fad[e]?\(|i?clip\()"#)
    private static let assDrawingRegex = compile(#"(?is)\{[^}]*\\p[1-9]\d*[^}]*\}.*?(?:\{[^}]*\\p0[^}]*\}|$)"#)
    private static let assBracesRegex = compile(#"\{[^}]*\}"#)
    private static let srtBracesRegex = compile(#"\{\s*\\[^}]*\}"#)
    private static let scriptOrStyleRegex = compile(#"(?is)<(script|style)\b[^>]*>.*?</\1>"#)
    private static let htmlBreakRegex = compile(#"(?i)<br\s*/?>"#)
    private static let htmlTagRegex = compile(#"</?[a-zA-Z][^>\n]*>"#)
    private static let vttTimestampRegex = compile(#"<\d{1,2}:\d{2}(?::\d{2})?(?:\.\d{1,3})?>"#)
    private static let assNewlineRegex = compile(#"\\[nN]"#)
    private static let htmlBoldRegex = compile(#"(?i)<b(?:\s[^>]*)?>"#)
    private static let htmlItalicRegex = compile(#"(?i)<i(?:\s[^>]*)?>"#)
    private static let htmlUnderlineRegex = compile(#"(?i)<u(?:\s[^>]*)?>"#)
    private static let assBoldOnRegex = compile(#"(?i)\\b(1|[6-9]\d{2})(?![0-9])"#)
    private static let assBoldOffRegex = compile(#"(?i)\\b0(?![0-9])"#)
    private static let assItalicOnRegex = compile(#"(?i)\\i1(?![0-9])"#)
    private static let assItalicOffRegex = compile(#"(?i)\\i0(?![0-9])"#)
    private static let assUnderlineOnRegex = compile(#"(?i)\\u1(?![0-9])"#)
    private static let assUnderlineOffRegex = compile(#"(?i)\\u0(?![0-9])"#)

    private static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func decodeEntityToken(_ token: Substring) -> String? {
        switch token {
        case "quot": return "\""
        case "apos": return "'"
        case "lt": return "<"
        case "gt": return ">"
        case "nbsp": return " "
        case "amp": return "&"
        case "mdash": return "\u{2014}"
        case "ndash": return "\u{2013}"
        case "hellip": return "\u{2026}"
        case "lsquo": return "\u{2018}"
        case "rsquo": return "\u{2019}"
        case "ldquo": return "\u{201C}"
        case "rdquo": return "\u{201D}"
        default: break
        }
        guard token.hasPrefix("#") else { return nil }
        let body = token.dropFirst()
        let code: UInt32
        if body.hasPrefix("x") || body.hasPrefix("X") {
            let hex = body.dropFirst()
            guard (1...6).contains(hex.count),
                  hex.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                  let parsed = UInt32(hex, radix: 16) else { return nil }
            code = parsed
        } else {
            guard (1...7).contains(body.count),
                  body.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let parsed = UInt32(body, radix: 10) else { return nil }
            code = parsed
        }
        guard (code >= 0x20 && code != 0x7F && !(0x80...0x9F).contains(code)) || code == 0x09 || code == 0x0A,
              let scalar = Unicode.Scalar(code) else { return nil }
        return String(scalar)
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        result.reserveCapacity(text.count)
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "&" {
                let afterAmp = text.index(after: index)
                if let semi = text[afterAmp...].prefix(12).firstIndex(of: ";") {
                    if let decoded = decodeEntityToken(text[afterAmp..<semi]) {
                        result.append(decoded)
                        index = text.index(after: semi)
                        continue
                    }
                }
            }
            result.append(text[index])
            index = text.index(after: index)
        }
        return result
    }

    private static func timingParts(_ line: String) -> (start: String, end: String, bothValid: Bool)? {
        guard line.contains("-->") else { return nil }
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        let start = parts[0]
        let end = String(parts[1].split(whereSeparator: \.isWhitespace).first ?? "")
        let startValid = milliseconds(start) != nil
        let endValid = milliseconds(end) != nil
        guard startValid || endValid else { return nil }
        return (start, end, startValid && endValid)
    }

    private static func isValidTimingLine(_ line: String) -> Bool {
        timingParts(line)?.bothValid == true
    }

    static func milliseconds(_ raw: String) -> Int? {
        let tokens = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            .components(separatedBy: ":")
        guard (2...3).contains(tokens.count) else { return nil }
        let hourToken = tokens.count == 3 ? tokens[0] : "0"
        let minuteToken = tokens[tokens.count - 2]
        let second = tokens.last!.components(separatedBy: ".")
        guard (1...2).contains(second.count),
              !hourToken.isEmpty, hourToken.allSatisfy(\.isNumber),
              !minuteToken.isEmpty, minuteToken.allSatisfy(\.isNumber),
              !second[0].isEmpty, second[0].allSatisfy(\.isNumber),
              let h = Int(hourToken), (0...9999).contains(h),
              let m = Int(minuteToken), (0...59).contains(m),
              let s = Int(second[0]), (0...59).contains(s) else { return nil }
        let f: Int
        if second.count == 2 {
            guard !second[1].isEmpty, second[1].allSatisfy(\.isNumber),
                  let parsed = Int((second[1] + "00").prefix(3)) else { return nil }
            f = parsed
        } else {
            f = 0
        }
        return ((h * 60 + m) * 60 + s) * 1000 + f
    }

    static func parse(_ raw: String) throws -> Timeline {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var result: [Cue] = []
        var limited = false, skipped = 0
        var fields = ["layer","start","end","style","name","marginl","marginr","marginv","effect","text"]
        var events = false, i = 0
        var styleFields: [String] = []
        var styles: [String: Set<String>] = [:]
        func csv(_ line: String) -> [String] {
            line.drop(while: { $0 != ":" }).dropFirst().lowercased()
                .components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        func normalizedStyleName(_ name: String) -> String {
            name.hasPrefix("*") ? String(name.dropFirst()) : name
        }
        func append(_ a: String, _ b: String, _ body: String, _ flags: Set<String> = [], ass: Bool = false) {
            guard let start = milliseconds(a), let end = milliseconds(b), start < end else {
                skipped += 1
                return
            }
            var plain = body
            let hasBackslash = body.contains("\\")
            let hasAngle = body.contains("<")
            if hasBackslash && matches(limitedEffectsRegex, in: body) {
                limited = true
                if plain.contains("{") {
                    plain = replacing(assDrawingRegex, in: plain, with: "")
                }
            }
            if plain.contains("{") {
                plain = replacing(ass ? assBracesRegex : srtBracesRegex, in: plain, with: "")
            }
            if plain.contains("<") {
                plain = replacing(scriptOrStyleRegex, in: plain, with: "")
                if plain.contains("<") {
                    plain = replacing(htmlBreakRegex, in: plain, with: "\n")
                    plain = replacing(htmlTagRegex, in: plain, with: "")
                    plain = replacing(vttTimestampRegex, in: plain, with: "")
                }
            }
            if plain.contains("\\") {
                plain = replacing(assNewlineRegex, in: plain, with: "\n")
                if plain.contains("\\h") {
                    plain = plain.replacingOccurrences(of: "\\h", with: " ")
                }
            }
            if plain.contains("&") {
                plain = decodeEntities(plain)
            }
            plain = plain.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty else { skipped += 1; return }
            func styled(_ htmlOn: NSRegularExpression, _ key: String,
                        _ assOn: NSRegularExpression, _ assOff: NSRegularExpression) -> Bool {
                if hasAngle && matches(htmlOn, in: body) { return true }
                if hasBackslash && matches(assOn, in: body) { return true }
                if hasBackslash && matches(assOff, in: body) { return false }
                return flags.contains(key)
            }
            result.append(Cue(
                start: start,
                end: end,
                text: plain,
                bold: styled(htmlBoldRegex, "bold", assBoldOnRegex, assBoldOffRegex),
                italic: styled(htmlItalicRegex, "italic", assItalicOnRegex, assItalicOffRegex),
                underline: styled(htmlUnderlineRegex, "underline", assUnderlineOnRegex, assUnderlineOffRegex)
            ))
        }
        while i < lines.count {
            try Task.checkCancellation()
            let row = lines[i].trimmingCharacters(in: .whitespaces)
            let lower = row.lowercased()
            i += 1
            if lower.hasPrefix("[") { events = lower == "[events]" }
            if lower.hasPrefix("format:") {
                let keys = csv(row)
                if events || keys.contains("text") { fields = keys } else { styleFields = keys }
            } else if lower.hasPrefix("style:") {
                let values = csv(row)
                if let name = values.first {
                    let styleFlags = Set(zip(styleFields, values).compactMap { key, value -> String? in
                        if value == "1" || value == "-1" { return key }
                        if key == "bold", let weight = Int(value), weight >= 600 { return key }
                        return nil
                    })
                    styles[normalizedStyleName(name)] = styleFlags
                }
            } else if lower.hasPrefix("dialogue:") {
                let values = row.dropFirst(9).split(separator: ",", maxSplits: max(1, fields.count - 1), omittingEmptySubsequences: false)
                func field(_ key: String) -> String {
                    guard let n = fields.firstIndex(of: key), n < values.count else { return "" }
                    return String(values[n]).trimmingCharacters(in: .whitespaces)
                }
                let styleKey = normalizedStyleName(field("style").lowercased())
                append(field("start"), field("end"), field("text"), styles[styleKey] ?? [], ass: true)
            } else if lower == "note" || lower.hasPrefix("note ") || lower.hasPrefix("note\t")
                        || ((lower == "style" || lower == "region") && !(i < lines.count && timingParts(lines[i]) != nil)) {
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
            } else if let timing = timingParts(row) {
                var body: [String] = []
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                      !isValidTimingLine(lines[i]) {
                    if i + 1 < lines.count, isValidTimingLine(lines[i + 1]),
                       Int(lines[i].trimmingCharacters(in: .whitespaces)) != nil { i += 1; break }
                    body.append(lines[i])
                    i += 1
                }
                append(timing.start, timing.end, body.joined(separator: "\n"))
            }
        }
        guard !result.isEmpty else { throw limited ? SubtitleFailure.drawing : SubtitleFailure.noText }
        return Timeline(result, limited: limited, skipped: skipped)
    }
}
