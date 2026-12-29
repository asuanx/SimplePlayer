import Foundation

enum CaptionParser {
    static func milliseconds(_ raw: String) -> Int? {
        let tokens = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            .components(separatedBy: ":")
        guard (2...3).contains(tokens.count) else { return nil }
        let second = tokens.last!.components(separatedBy: ".")
        guard second.count == 2, (1...3).contains(second[1].count),
              let h = Int(tokens.count == 3 ? tokens[0] : "0"), (0...9999).contains(h),
              let m = Int(tokens[tokens.count - 2]), (0...59).contains(m),
              let s = Int(second[0]), (0...59).contains(s),
              second[1].allSatisfy(\.isNumber),
              let f = Int((second[1] + "00").prefix(3)) else { return nil }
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
        func append(_ a: String, _ b: String, _ body: String, _ flags: Set<String> = []) {
            guard let start = milliseconds(a), let end = milliseconds(b), start < end else {
                skipped += 1
                return
            }
            var plain = body
            if body.range(of: #"(?i)\\(p[1-9]|k[fo]?\d|t\(|move\(|fad[e]?\(|clip\()"#, options: .regularExpression) != nil {
                limited = true
                plain = plain.replacingOccurrences(of: #"(?is)\{[^}]*\\p[1-9]\d*[^}]*\}.*?(?:\{[^}]*\\p0[^}]*\}|$)"#, with: "", options: .regularExpression)
            }
            plain = plain.replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"<[^>\n]+>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\\[nN]"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "\\h", with: " ")
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty else { skipped += 1; return }
            func styled(_ tag: String, _ key: String) -> Bool {
                body.lowercased().contains("<\(tag)>") || body.contains("\\\(tag)1") || flags.contains(key)
            }
            result.append(Cue(start: start, end: end, text: plain, bold: styled("b","bold"),
                              italic: styled("i","italic"), underline: styled("u","underline")))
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
                    styles[name] = Set(zip(styleFields, values).filter { ["1","-1"].contains($0.1) }.map(\.0))
                }
            } else if lower.hasPrefix("dialogue:") {
                let values = row.dropFirst(9).split(separator: ",", maxSplits: max(1, fields.count - 1), omittingEmptySubsequences: false)
                func field(_ key: String) -> String {
                    guard let n = fields.firstIndex(of: key), n < values.count else { return "" }
                    return String(values[n]).trimmingCharacters(in: .whitespaces)
                }
                append(field("start"), field("end"), field("text"), styles[field("style").lowercased()] ?? [])
            } else if lower == "note" || lower.hasPrefix("note ") || lower == "style" || lower == "region" {
                while i < lines.count && !lines[i].isEmpty { i += 1 }
            } else if row.contains("-->") {
                let parts = row.components(separatedBy: "-->")
                var body: [String] = []
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                      !lines[i].contains("-->") {
                    if i + 1 < lines.count, lines[i + 1].contains("-->"), Int(lines[i]) != nil { i += 1; break }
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
