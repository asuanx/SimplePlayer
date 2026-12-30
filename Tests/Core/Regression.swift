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
        let ssa = try CaptionParser.parse("""
        [V4 Styles]
        Format: Name,Fontname,Fontsize,Bold,Italic,Underline
        Style: Sub,Unknown,20,-1,-1,-1
        [Events]
        Format: Marked, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: Marked=0,0:00:29.00,0:00:31.18,Sub,,0,0,0,,{\\k30}可读\\n文字, 和逗号
        """)
        try check(ssa.cues.first?.text == "可读\n文字, 和逗号")
        try check(ssa.cues[0].italic && ssa.cues[0].bold && ssa.cues[0].underline && ssa.limitedEffects)
        try check(ssa.active(at: 31179, offset: 0).count == 1 && ssa.active(at: 31180, offset: 0).isEmpty)
        let unordered = Timeline([Cue(start: 40, end: 200, text: "C"), Cue(start: 10, end: 10000, text: "A"),
                                  Cue(start: 30, end: 31, text: "B"), Cue(start: 40, end: 41, text: "D")])
        try check(unordered.active(at: 40, offset: 0).map(\.text) == ["A","C","D"])
        try check(unordered.active(at: 9999, offset: 0).map(\.text) == ["A"])
        try check(unordered.active(at: 10, offset: 1).isEmpty)
        try check(unordered.boundaries == [10,30,31,40,41,200,10000])
        try check(try DecodedSubtitle.read(big).contains(where: { $0.charset == .big5 }))
        let nonLanguage = Cue(start: 0, end: 40, text: "Hola\nBonjour")
        try check(nonLanguage.displayed(.chinese, order: .automatic) == nonLanguage.text)
        try check(nonLanguage.displayed(.translationFirst, order: .original) == "Bonjour\nHola")
        try check(CaptionParser.milliseconds("00:59:59,999") == 3599999)
        try check(CaptionParser.milliseconds("01:60:02.123") == nil)
        try check(CaptionParser.milliseconds("888888888888888:00:00.0") == nil)
        try check(PlaybackRules.match([files[2]], video: video) == nil)
        for (width, height) in [(320, 460), (375, 667), (402, 734), (430, 790), (790, 294), (900, 404)] {
            let safe = CGRect(x: 12, y: 6, width: width, height: height)
            for ratio in [9.0 / 16, 1.0, 4.0 / 3, 16.0 / 9, 2.39] {
                let h = min(safe.width / CGFloat(ratio), safe.height)
                let picture = CGRect(x: safe.minX, y: safe.midY - h / 2, width: safe.width, height: h)
                for lines in [26, 58, 96] {
                    let size = CGSize(width: 260, height: lines)
                    let frame = CaptionLayout.frame(content: size, safe: safe, picture: picture,
                                                    controls: 60, elevation: 0)
                    try check(safe.contains(frame))
                    try check(frame.minY >= picture.maxY || frame.maxY <= picture.maxY)
                    try check(abs(safe.midX - frame.midX) < 0.01 && frame.maxY <= safe.maxY - 59.99)
                    let raised = CaptionLayout.frame(content: size, safe: safe, picture: picture,
                                                     controls: 60, elevation: 1)
                    try check(raised.minY <= frame.minY && safe.contains(raised))
                }
            }
        }
        try check(CaptionLayout.frame(content: .zero, safe: .zero, picture: .zero, controls: 0, elevation: 0) == .zero)
        let small = CGRect(x: 12, y: 0, width: 351, height: 593)
        let box = CGRect(x: 0, y: 191, width: 375, height: 211)
        let room = CaptionLayout.spaceBelow(picture: box, safe: small, controls: 66)
        try check(room > 105 && room < 111)
        try check(CaptionLayout.spaceBelow(picture: small, safe: small, controls: 66) == 0)
        try check(CaptionLayout.spaceBelow(picture: .zero, safe: small, controls: 0) == 0)
        let fit = CaptionLayout.fittedSize(preferred: 36, base: 20, available: room) { $0 > 28 ? 180 : 82 }
        try check(fit <= 28 && fit >= 27.5)
        try check(CaptionLayout.fittedSize(preferred: 36, base: 20, available: 0) { _ in 190 } == 36)
        try check(CaptionLayout.fittedSize(preferred: 36, base: 20, available: room) { _ in 190 } == 36)
        try check(CaptionLayout.fittedSize(preferred: 24, base: 20, available: room) { _ in 80 } == 24)
        try check(CaptionLayout.fittedSize(preferred: 22, base: 24, available: room) { _ in 80 } == 22)
        var clock = SampledMediaPosition()
        clock.update(media: 0, host: 1000, running: true, rate: 1)
        clock.update(media: 0, host: 1180, running: true, rate: 1)
        try check(clock.position == 0)
        clock.update(media: 28800, host: 1200, running: true, rate: 1)
        clock.update(media: 28800, host: 1400, running: true, rate: 1)
        try check(clock.position == 29000)
        clock.update(media: 28800, host: 5200, running: true, rate: 1)
        try check(clock.position == 29100)
        clock.update(media: 29030, host: 5300, running: true, rate: 1)
        try check(clock.position == 29030)
        clock.update(media: 29030, host: 5400, running: false, rate: 1)
        clock.update(media: 29030, host: 9999, running: true, rate: 1)
        try check(clock.position == 29030)
        clock.update(media: 4000, host: 10000, running: true, rate: 2)
        clock.update(media: 4000, host: 10150, running: true, rate: 2)
        try check(clock.position == 4300)
        clock.update(media: 4000, host: 10200, running: true, rate: 0.5)
        try check(clock.position == 4300)
        clock.update(media: 4400, host: 10220, running: true, rate: 0.5)
        clock.update(media: 4400, host: 10320, running: true, rate: 0.5)
        try check(clock.position == 4450)
        clock.hold()
        clock.update(media: 4400, host: 10380, running: true, rate: 0.5)
        try check(clock.position == 4450)
        clock.update(media: 31000, host: 10400, running: false, rate: 1)
        try check(clock.position == 31000)
        var forward = SeekConfirmation(target: 12000, previous: 2000)
        try check(!forward.resolved(media: 2000, host: 1000, running: false))
        try check(!forward.resolved(media: 2000, host: 31000, running: false))
        try check(!forward.resolved(media: 2000, host: 32000, running: true))
        try check(forward.resolved(media: 12220, host: 32220, running: true))
        var backward = SeekConfirmation(target: 2000, previous: 2000)
        try check(!backward.resolved(media: 2000, host: 100, running: false))
        try check(!backward.resolved(media: 2000, host: 10100, running: true))
        try check(!backward.resolved(media: 12000, host: 10300, running: true))
        try check(backward.resolved(media: 2300, host: 10400, running: true))
        var rejected = SeekConfirmation(target: 17000, previous: 2000)
        try check(!rejected.resolved(media: 2000, host: 100, running: true))
        try check(!rejected.resolved(media: 2100, host: 2100, running: false))
        try check(!rejected.resolved(media: 2100, host: 12100, running: true))
        try check(!rejected.resolved(media: 3100, host: 15099, running: true))
        try check(rejected.resolved(media: 3200, host: 15100, running: true))
        try check(captionOffset(from: "-1000") == -1000)
        try check(captionOffset(from: "−1000") == -1000)
        try check(captionOffset(from: "－１０００") == -1000)
        try check(captionOffset(from: "＋１０００") == 1000)
        try check(captionOffset(from: "+1000") == 1000)
        try check(captionOffset(from: " 0 ") == 0)
        try check(captionOffset(from: "86400000") == 86400000)
        try check(captionOffset(from: "-86400000") == -86400000)
        try check(captionOffset(from: "86400001") == nil)
        try check(captionOffset(from: "-86400001") == nil)
        try check(captionOffset(from: "10.5") == nil)
        try check(captionOffset(from: "") == nil)
        try check(captionOffset(from: "12s") == nil)
        try check(playbackTime(-50) == "0:00")
        try check(playbackTime(61999) == "1:01")
        try check(playbackTime(3600000) == "01:00:00")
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
