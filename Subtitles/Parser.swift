import Foundation

enum CaptionParser {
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
            if body.range(of: #"(?i)\\(p[1-9]|k[fo]?\d|t\(|move\(|fad[e]?\(|i?clip\()"#, options: .regularExpression) != nil {
                limited = true
                plain = plain.replacingOccurrences(of: #"(?is)\{[^}]*\\p[1-9]\d*[^}]*\}.*?(?:\{[^}]*\\p0[^}]*\}|$)"#, with: "", options: .regularExpression)
            }
            plain = plain.replacingOccurrences(of: ass ? #"\{[^}]*\}"# : #"\{\s*\\[^}]*\}"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"</?[a-zA-Z][^>\n]*>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"<\d{1,2}:\d{2}(?::\d{2})?(?:\.\d{1,3})?>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\\[nN]"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "\\h", with: " ")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&#x27;", with: "'")
                .replacingOccurrences(of: "&#X27;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty else { skipped += 1; return }
            func styled(_ tag: String, _ key: String, _ assOn: String, _ assOff: String) -> Bool {
                if body.range(of: "(?i)<\(tag)(?:\\s[^>]*)?>", options: .regularExpression) != nil { return true }
                if body.range(of: assOn, options: .regularExpression) != nil { return true }
                if body.range(of: assOff, options: .regularExpression) != nil { return false }
                return flags.contains(key)
            }
            result.append(Cue(
                start: start,
                end: end,
                text: plain,
                bold: styled("b", "bold", #"(?i)\\b(1|[6-9]\d{2})(?![0-9])"#, #"(?i)\\b0(?![0-9])"#),
                italic: styled("i", "italic", #"(?i)\\i1(?![0-9])"#, #"(?i)\\i0(?![0-9])"#),
                underline: styled("u", "underline", #"(?i)\\u1(?![0-9])"#, #"(?i)\\u0(?![0-9])"#)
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
                    let styleFlags = Set(zip(styleFields, values).filter { ["1","-1"].contains($0.1) }.map(\.0))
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
            } else if lower == "note" || lower.hasPrefix("note ") || lower.hasPrefix("note\t") || lower == "style" || lower == "region" {
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
            } else if row.contains("-->") {
                let parts = row.components(separatedBy: "-->")
                guard parts.count >= 2 else { skipped += 1; continue }
                var body: [String] = []
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                      !lines[i].contains("-->") {
                    if i + 1 < lines.count, lines[i + 1].contains("-->"),
                       Int(lines[i].trimmingCharacters(in: .whitespaces)) != nil { i += 1; break }
                    body.append(lines[i])
                    i += 1
                }
                append(parts[0], String(parts[1].split(whereSeparator: \.isWhitespace).first ?? ""), body.joined(separator: "\n"))
            }
        }
        guard !result.isEmpty else { throw limited ? SubtitleFailure.drawing : SubtitleFailure.noText }
        return Timeline(result, limited: limited, skipped: skipped)
    }
}
