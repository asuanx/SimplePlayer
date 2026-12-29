import Foundation
#if !os(Windows)
@testable import SimplePlayer
#endif

struct Regression {
    struct Mismatch: Error { let line: Int }

    static func run() throws -> Int {
        var checks = 0
        func check(_ value: @autoclosure () throws -> Bool, line: Int = #line) throws {
            guard try value() else { throw Mismatch(line: line) }
            checks += 1
        }
        let header = "1\r\n00:00:00,000 --> 00:00:15,000\r\n"
        let srt = header + "<font face=\"Missing\">TEST 123</font>\r\n中文字幕测试\r\n\r\n2\r\n00:00:29,000 --> 00:00:31,180\r\n你忘了今天是什么日子吗？"
        for (encoding, mark) in [(String.Encoding.utf8, [UInt8]()), (.utf8, [239,187,191]), (.utf16LittleEndian, [255,254]), (.utf16BigEndian, [254,255]), (.utf16LittleEndian, [])] {
            let decoded = try DecodedSubtitle.read(Data(mark) + srt.data(using: encoding)!)[0].timeline
            try check(decoded.cues.count == 2)
            try check(decoded.active(at: 0, offset: 0)[0].text == "TEST 123\n中文字幕测试")
            try check(decoded.active(at: 15000, offset: 0).isEmpty)
            try check(decoded.active(at: 29999, offset: 1000).isEmpty)
            try check(decoded.active(at: 30000, offset: 1000).first?.text == "你忘了今天是什么日子吗？")
            try check(decoded.active(at: 28000, offset: -1000).count == 1)
            try check(decoded.active(at: 31180, offset: 0).isEmpty)
        }
        let gb = Data(header.utf8) + Data([214,208,206,196,215,214,196,187,178,226,202,212])
        let big = Data(header.utf8) + Data([164,164,164,229,166,114,185,245,180,250,184,213])
        try check(try DecodedSubtitle.read(gb, preferred: .gb)[0].timeline.cues.first?.text == "中文字幕测试")
        try check(try DecodedSubtitle.read(big, preferred: .big5)[0].timeline.cues.first?.text == "中文字幕測試")
        try check(try DecodedSubtitle.read(gb).count >= 1)
        let vtt = try CaptionParser.parse("WEBVTT\n\nNOTE ignore\nabc\n\n00:02.300 --> 00:03.000 align:start\n<i>hello</i><script>bad</script>\n\n00:00.000 --> 00:05.123\nlong\n\nwrong --> 03:04.12\nbroken")
        try check(vtt.active(at: 2300, offset: 0).map(\.text) == ["long","hello"])
        try check(vtt.active(at: 3000, offset: 0).count == 1 && vtt.skipped == 1)
        try check(vtt.cues.last?.italic == true)
        let vector = #"Dialogue: 0,0:00:00.00,0:00:02.00,Default,,0,0,0,,{\p1}m 5 0 l 2 2{\p0}"#
        let ass = try CaptionParser.parse(vector + "\n[Events]\nFormat: Start,End,Text\nDialogue: 0:00:03.01,0:00:04.00,{\\b1}hello, world\\N你好")
        try check(ass.limitedEffects && ass.cues.count == 1 && ass.cues[0].bold)
        let cue = ass.cues[0]
        try check(cue.start == 3010 && cue.text == "hello, world\n你好")
        try check(cue.displayed(.chinese, order: .automatic) == "你好")
        try check(cue.displayed(.original, order: .automatic) == "hello, world")
        try check(cue.displayed(.chineseFirst, order: .automatic) == "你好\nhello, world")
        try check(cue.displayed(.originalFirst, order: .translation) == "你好\nhello, world")
        try check(Cue(start: 1, end: 2, text: "A 中文").displayed(.chinese, order: .automatic) == "A 中文")
        do { _ = try CaptionParser.parse(vector); try check(false) } catch SubtitleFailure.drawing { checks += 1 }
        do { _ = try DecodedSubtitle.read(Data([239,187,191,255])); try check(false) } catch SubtitleFailure.unreadable { checks += 1 }
        do { _ = try CaptionParser.parse("bad"); try check(false) } catch SubtitleFailure.noText { checks += 1 }
        let synthetic = (0..<462).map { i -> String in
            let time = i == 0 ? 22500 : (i == 1 ? 25000 : 29000 + (i - 2) * 3000)
            return "\(i + 1)\n\(timestamp(time, precise: true)) --> \(timestamp(time + 2000, precise: true))\nLine \(i)\n测试 \(i)"
        }.joined(separator: "\n\n")
        let sample = try CaptionParser.parse(synthetic)
        try check(sample.cues.count == 462 && sample.cues[0].start == 22500 && sample.cues[2].start == 29000)
        for t in stride(from: 1400000, through: 0, by: -1261) {
            try check(sample.active(at: t, offset: 100) == sample.cues.filter { $0.start <= t - 100 && t - 100 < $0.end })
        }
        let video = URL(fileURLWithPath: "/a/clip.mp4")
        let other = URL(fileURLWithPath: "/b/clip.mp4")
        try check(PlaybackRules.key(video) != PlaybackRules.key(other))
        try check(PlaybackRules.resume(8000, finished: true) == 0)
        try check(PlaybackRules.resume(8000, finished: false) == 8000)
        try check(PlaybackRules.seek(-3, duration: 100) == 0 && PlaybackRules.seek(101, duration: 100) == 100)
        try check(PlaybackRules.canSwitch(.format, used: false))
        try check(!PlaybackRules.canSwitch(.format, used: true))
        for failure in [Failure.permission, .cloud, .corrupt, .drm, .noAudio] {
            try check(!PlaybackRules.canSwitch(failure, used: false))
        }
        let files = ["clip.zh-Hans.ASS","clip.SRT","clip.document.srt"].map { URL(fileURLWithPath: "/a/" + $0) }
        try check(PlaybackRules.match(files, video: video) == files[1])
        try check(PlaybackRules.match([files[0], files[2]], video: video) == files[0])
        return checks
    }
}

#if os(Windows)
@main struct Runner {
    static func main() throws {
        print("Swift core assertions passed:", try Regression.run())
    }
}
#else
import XCTest
final class CoreTests: XCTestCase {
    func testRegression() throws { XCTAssertGreaterThan(try Regression.run(), 1100) }
}
#endif
