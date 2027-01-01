import Foundation
#if os(Windows)
import WinSDK
#else
import CoreFoundation
#endif

enum SubtitleFailure: LocalizedError, Equatable {
    case unreadable, noText, drawing, oversized
    var errorDescription: String? {
        switch self {
        case .unreadable: return "无法解码字幕。请检查编码，或另存为 UTF-8 后重选。"
        case .noText: return "未找到有效对白。请检查时间码和字幕格式。"
        case .drawing: return "字幕只有矢量绘图或效果，请选择含文字对白的文件。"
        case .oversized: return "字幕超过 32 MB，请分段后重新选择。"
        }
    }
}

enum Charset: String, CaseIterable, Codable {
    case utf8 = "UTF-8", little = "UTF-16 LE", big = "UTF-16 BE"
    case gb = "GB18030 / GBK", big5 = "Big5"

    func decode(_ data: Data) -> String? {
        let value: String?
        switch self {
        case .utf8: value = String(data: data, encoding: .utf8)
        case .little, .big:
            guard data.count % 2 == 0 else { return nil }
            value = String(data: data, encoding: self == .little ? .utf16LittleEndian : .utf16BigEndian)
        case .gb, .big5:
            #if os(Windows)
            let code: UINT = self == .gb ? 54936 : 950
            value = data.withUnsafeBytes { bytes -> String? in
                guard let ptr = bytes.bindMemory(to: CChar.self).baseAddress else { return nil }
                let count = Int32(bytes.count)
                let n = MultiByteToWideChar(code, 8, ptr, count, nil, 0)
                guard n > 0 else { return nil }
                var units = [WCHAR](repeating: 0, count: Int(n))
                guard MultiByteToWideChar(code, 8, ptr, count, &units, n) == n else { return nil }
                return String(decoding: units, as: UTF16.self)
            }
            #else
            let candidates: [CFStringEncoding] = self == .gb
                ? [0x0632] // kCFStringEncodingGB_18030_2000
                : [0x0A03, 0x0A06, 0x0423] // Big5, Big5_HKSCS_1999, DOSChineseTrad (CP950)
            var decoded: String?
            for cf in candidates where CFStringIsEncodingAvailable(cf) {
                let ns = CFStringConvertEncodingToNSStringEncoding(cf)
                if let text = String(data: data, encoding: String.Encoding(rawValue: ns)),
                   !text.contains("\u{FFFD}"), !text.contains("\0") {
                    decoded = text
                    break
                }
            }
            value = decoded
            #endif
        }
        guard let text = value, !text.contains("\u{FFFD}"), !text.contains("\0") else { return nil }
        return text
    }
}

struct DecodedSubtitle {
    let charset: Charset
    let timeline: Timeline

    static func read(_ data: Data, preferred: Charset? = nil, allCandidates: Bool = false) throws -> [Self] {
        guard data.count <= 32 * 1024 * 1024 else { throw SubtitleFailure.oversized }
        let marks: [([UInt8], Charset)] = [([239,187,191], .utf8), ([255,254], .little), ([254,255], .big)]
        let mark = marks.first { data.starts(with: $0.0) }
        let payload = Data(data.dropFirst(mark?.0.count ?? 0))
        if !allCandidates, let preferred, preferred != .utf8, mark?.1 != .little, mark?.1 != .big {
            try Task.checkCancellation()
            if let text = preferred.decode(payload), let timeline = try? CaptionParser.parse(text) {
                return [Self(charset: preferred, timeline: timeline)]
            }
        }
        let choices: [Charset]
        if let mark {
            choices = allCandidates && mark.1 == .utf8 ? [.utf8, .gb, .big5] : [mark.1]
        } else if payload.prefix(256).contains(0) {
            choices = [.little, .big]
        } else {
            choices = [.utf8, .gb, .big5]
        }
        var candidates: [Self] = []
        var failure = SubtitleFailure.unreadable
        for encoding in choices {
            try Task.checkCancellation()
            guard let text = encoding.decode(payload) else { continue }
            do {
                let timeline = try CaptionParser.parse(text)
                if !candidates.contains(where: { $0.timeline.cues == timeline.cues }) {
                    candidates.append(Self(charset: encoding, timeline: timeline))
                }
                if !allCandidates && encoding == .utf8 { break }
            } catch let error as SubtitleFailure {
                if failure != .drawing { failure = error }
            }
        }
        guard !candidates.isEmpty else { throw failure }
        if !allCandidates, let preferred, let chosen = candidates.first(where: { $0.charset == preferred }) { return [chosen] }
        return candidates
    }
}
