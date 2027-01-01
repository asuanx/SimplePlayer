import Foundation
#if !os(Windows)
@testable import SimplePlayer
#else
struct FileRef: Codable {
    var bookmark: Data?
    var relative: String?
    var child: String?
    var name: String
    var key: String
}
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
        try check(!PlaybackRules.hasFirstPicture(displayed: 0, decoded: 0, mediaTime: 0))
        try check(!PlaybackRules.hasFirstPicture(displayed: 0, decoded: 5, mediaTime: 300))
        try check(PlaybackRules.hasFirstPicture(displayed: 1, decoded: 5, mediaTime: 0))
        try check(PlaybackRules.hasFirstPicture(displayed: 0, decoded: 0, mediaTime: 250))
        try check(!PlaybackRules.canShowCaptions(hasEngine: false, pendingStart: false, loading: false))
        try check(!PlaybackRules.canShowCaptions(hasEngine: true, pendingStart: true, loading: false))
        try check(!PlaybackRules.canShowCaptions(hasEngine: true, pendingStart: false, loading: true))
        try check(PlaybackRules.canShowCaptions(hasEngine: true, pendingStart: false, loading: false))
        try check(PlaybackRules.isLandscape(width: 1920, height: 1080))
        try check(!PlaybackRules.isLandscape(width: 720, height: 1280))
        try check(!PlaybackRules.isLandscape(width: 1080, height: 1080))
        try check(!PlaybackRules.isLandscape(width: 0, height: 1080))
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
        // Parser edge cases: whitespace cue numbers, whitespace-only VTT NOTE break,
        // HTML entities, math comparisons, 0/long fractional ms, ASS style negation.
        let srtEdge = "1\r\n00:00:01 --> 00:00:02.123456\r\n1 < 2 and 3 > 1 &quot;I&#39;m OK&quot;\r\n 2 \r\n00:00:03,000 --> 00:00:04,000\r\nSecond"
        let parsedEdge = try CaptionParser.parse(srtEdge)
        try check(parsedEdge.cues.count == 2)
        try check(parsedEdge.cues[0].start == 1000 && parsedEdge.cues[0].end == 2123)
        try check(parsedEdge.cues[0].text == "1 < 2 and 3 > 1 \"I'm OK\"")
        try check(parsedEdge.cues[1].text == "Second")
        try check(CaptionParser.milliseconds("-0:00:01.00") == nil)
        try check(CaptionParser.milliseconds("00:00:01.") == nil)
        let vttNote = "WEBVTT\n\nNOTE comment\n   \n00:01.000 --> 00:02.000\n<00:01.200>Kept &apos;ok&#x27;"
        let parsedVtt = try CaptionParser.parse(vttNote)
        try check(parsedVtt.cues.count == 1 && parsedVtt.cues[0].text == "Kept 'ok'")
        let assEdge = """
        [V4+ Styles]
        Format: Name,Fontname,Fontsize,Bold,Italic,Underline
        Style: *Default,Arial,20,-1,0,0
        [Events]
        Format: Start,End,Style,Text
        Dialogue: 0:00:01.00,0:00:02.00,Default,{\\b0}{comment}{ \\an8 }Plain
        Dialogue: 0:00:02.00,0:00:03.00,Other,{\\bord2\\b100\\iclip(0,0,10,10)}Thin
        Dialogue: 0:00:03.00,0:00:04.00,Other,{\\b700}Heavy
        """
        let parsedAss = try CaptionParser.parse(assEdge)
        try check(parsedAss.cues.count == 3 && parsedAss.limitedEffects)
        try check(parsedAss.cues[0].text == "Plain" && !parsedAss.cues[0].bold)
        try check(parsedAss.cues[1].text == "Thin" && !parsedAss.cues[1].bold)
        try check(parsedAss.cues[2].text == "Heavy" && parsedAss.cues[2].bold)
        // Bilingual edge cases: English words inside Chinese line, JP/KR+ZH, 3-line wrap.
        let mixedWord = Cue(start: 0, end: 1000, text: "I use an iPhone.\n我用 iPhone。")
        try check(mixedWord.displayed(.chinese, order: .automatic) == "我用 iPhone。")
        try check(mixedWord.displayed(.original, order: .automatic) == "I use an iPhone.")
        try check(mixedWord.displayed(.chineseFirst, order: .automatic) == "我用 iPhone。\nI use an iPhone.")
        let jpZh = Cue(start: 0, end: 1000, text: "日本語のテスト\n中文字幕测试")
        try check(jpZh.displayed(.chinese, order: .automatic) == "中文字幕测试")
        try check(jpZh.displayed(.original, order: .automatic) == "日本語のテスト")
        let krZh = Cue(start: 0, end: 1000, text: "한국어 테스트\n中文字幕测试")
        try check(krZh.displayed(.chinese, order: .automatic) == "中文字幕测试")
        try check(krZh.displayed(.original, order: .automatic) == "한국어 테스트")
        let multiLine = Cue(start: 0, end: 1000, text: "Do you remember\nwhat day it is?\n你忘了今天是什么日子吗？")
        try check(multiLine.displayed(.chinese, order: .automatic) == "你忘了今天是什么日子吗？")
        try check(multiLine.displayed(.original, order: .automatic) == "Do you remember\nwhat day it is?")
        try check(multiLine.displayed(.chineseFirst, order: .automatic) == "你忘了今天是什么日子吗？\nDo you remember\nwhat day it is?")
        let interleaved = Cue(start: 0, end: 1000, text: "中文一\nEnglish\n中文二")
        try check(interleaved.displayed(.chinese, order: .automatic) == interleaved.text)
        // Manual encoding inspection (allCandidates) and firstCaptionTime with negative offset.
        let utf8Candidates = try DecodedSubtitle.read(Data(srt.utf8), allCandidates: true)
        try check(utf8Candidates.contains(where: { $0.charset == .utf8 }))
        let dual = Data(header.utf8) + Data("中文".utf8)
        let dualBom = Data([239, 187, 191]) + dual
        try check(try DecodedSubtitle.read(dual).first?.charset == .utf8)
        try check(try DecodedSubtitle.read(dual, preferred: .gb).first?.charset == .gb)
        try check(try DecodedSubtitle.read(dualBom).first?.charset == .utf8)
        try check(try DecodedSubtitle.read(dualBom, preferred: .gb).first?.charset == .gb)
        let manual = try DecodedSubtitle.read(dualBom, preferred: .gb, allCandidates: true)
        try check(manual.contains { $0.charset == .utf8 } && manual.contains { $0.charset == .gb })
        let onlyUTF8 = Data(header.utf8) + Data("中".utf8)
        try check(try DecodedSubtitle.read(onlyUTF8, preferred: .gb).first?.charset == .utf8)
        let utf16Bom = Data([255, 254]) + srt.data(using: .utf16LittleEndian)!
        try check(try DecodedSubtitle.read(utf16Bom, preferred: .gb).first?.charset == .little)
        let shiftedCues = [Cue(start: 0, end: 2000, text: "A"), Cue(start: 5000, end: 8000, text: "B")]
        try check(PlaybackRules.firstCaptionTime(cues: shiftedCues, offset: 3500) == 3500)
        try check(PlaybackRules.firstCaptionTime(cues: shiftedCues, offset: -1000) == 0)
        try check(PlaybackRules.firstCaptionTime(cues: shiftedCues, offset: -3000) == 2000)
        try check(PlaybackRules.firstCaptionTime(cues: [], offset: 1000) == 0)
        try check(Set(SleepTimer.allCases.map(\.id)).count == SleepTimer.allCases.count)
        try check(SleepTimer.allCases.allSatisfy { !$0.label.isEmpty })
        // Skip intervals, long-press boost, horizontal pan seek, 3x clock interpolation.
        try check(PlaybackRules.clampSkipInterval(5) == 5)
        try check(PlaybackRules.clampSkipInterval(10) == 10)
        try check(PlaybackRules.clampSkipInterval(15) == 15)
        try check(PlaybackRules.clampSkipInterval(30) == 30)
        try check(PlaybackRules.clampSkipInterval(0) == 10)
        try check(PlaybackRules.clampSkipInterval(45) == 10)
        try check(PlaybackRules.clampLongPressSpeed(2.0) == 2.0)
        try check(PlaybackRules.clampLongPressSpeed(2.5) == 2.5)
        try check(PlaybackRules.clampLongPressSpeed(3.0) == 3.0)
        try check(PlaybackRules.clampLongPressSpeed(1.5) == 2.0)
        try check(PlaybackRules.boostedSpeed(current: 1.0, target: 2.0) == 2.0)
        try check(PlaybackRules.boostedSpeed(current: 1.5, target: 2.0) == 2.0)
        try check(PlaybackRules.boostedSpeed(current: 2.0, target: 2.0) == nil)
        try check(PlaybackRules.boostedSpeed(current: 2.0, target: 1.5) == nil)
        try check(PlaybackRules.boostedSpeed(current: 2.0, target: 3.0) == 3.0)
        try check(PlaybackRules.horizontalSeekDelta(translationX: 100, width: 0, duration: 60_000) == 0)
        try check(PlaybackRules.horizontalSeekDelta(translationX: 100, width: 400, duration: 0) == 0)
        try check(PlaybackRules.horizontalSeekDelta(translationX: 400, width: 400, duration: 10_000) == 10_000)
        try check(PlaybackRules.horizontalSeekDelta(translationX: 400, width: 400, duration: 35_000) == 15_000)
        try check(PlaybackRules.horizontalSeekDelta(translationX: 200, width: 400, duration: 120_000) == 15_000)
        try check(PlaybackRules.horizontalSeekDelta(translationX: -400, width: 400, duration: 7_200_000) == -120_000)
        var fastClock = SampledMediaPosition()
        fastClock.update(media: 10_000, host: 1_000, running: true, rate: 3.0)
        fastClock.update(media: 10_000, host: 1_100, running: true, rate: 3.0)
        try check(fastClock.position == 10_300)
        // Previous / next caption navigation (with offsets, consecutive stepping, boundaries, empty).
        let nav = Timeline([
            Cue(start: 0, end: 2000, text: "First"),
            Cue(start: 5000, end: 7000, text: "Second"),
            Cue(start: 10000, end: 12000, text: "Third")
        ])
        let empty = Timeline([])
        try check(empty.previousCue(before: 5000, offset: 0) == nil)
        try check(empty.nextCue(after: 5000, offset: 0) == nil)
        try check(nav.previousCue(before: 11500, offset: 0)?.text == "Third")
        try check(nav.previousCue(before: 10000, offset: 0)?.text == "Second")
        try check(nav.previousCue(before: 5000, offset: 0)?.text == "First")
        try check(nav.previousCue(before: 200, offset: 0)?.text == "First")
        try check(nav.nextCue(after: 0, offset: 0)?.text == "Second")
        try check(nav.nextCue(after: 5000, offset: 0)?.text == "Third")
        try check(nav.nextCue(after: 10000, offset: 0) == nil)
        try check(nav.previousCue(before: 11500, offset: 1000)?.text == "Second")
        try check(nav.nextCue(after: 5500, offset: 1000)?.text == "Second")
        try check(nav.previousCue(before: 2500, offset: -3000)?.text == "Second")
        try check(nav.nextCue(after: 2000, offset: -3000)?.text == "Third")
        let rapid = Timeline([
            Cue(start: 0, end: 250, text: "A"),
            Cue(start: 300, end: 700, text: "B"),
            Cue(start: 300, end: 730, text: "C"),
            Cue(start: 740, end: 850, text: "D")
        ])
        // Step by distinct start times. A short cue in a gap must not be skipped.
        try check(rapid.previousCue(before: 740, offset: 0)?.start == 300)
        try check(rapid.previousCue(before: 730, offset: 0)?.start == 300)
        try check(rapid.previousCue(before: 300, offset: 0)?.start == 0)
        try check(rapid.nextCue(after: 720, offset: 0)?.start == 740)
        try check(rapid.nextCue(after: 300, offset: 0)?.start == 740)
        try check(rapid.previousCue(before: 440, offset: -300)?.start == 300)
        try check(rapid.previousCue(before: 0, offset: -850) == nil)
        try check(rapid.nextCue(after: 0, offset: -730)?.start == 740)
        let group = [Cue(start: 100, end: 900, text: "A"), Cue(start: 400, end: 1300, text: "B")]
        try check(PlaybackRules.cueRepeatRange(cues: [], offset: 0, duration: 2000) == nil)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: -250, duration: 2000) == 0...1050)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: 300, duration: 1500) == 400...1500)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: 100, duration: 0) == 200...1400)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: 1400, duration: 1500) == nil)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: -1001, duration: 2000) == nil)
        try check(PlaybackRules.cueRepeatRange(cues: group, offset: -1000, duration: 2000) == 0...300)
        let repeatWindow = 1000...2100
        func repeats(_ time: Int, playing: Bool = true, seeking: Bool = false, ended: Bool = false) -> Bool {
            PlaybackRules.shouldTriggerCueRepeat(range: repeatWindow, position: time, playing: playing,
                                                  seeking: seeking, ended: ended)
        }
        try check(!repeats(2099))
        try check(repeats(2100))
        try check(!repeats(2101, playing: false))
        try check(!repeats(2110, seeking: true))
        try check(!repeats(2100, seeking: true, ended: true))
        try check(PlaybackRules.canArmCueRepeat(range: repeatWindow, actualPosition: 1000, seekSucceeded: true))
        try check(PlaybackRules.canArmCueRepeat(range: repeatWindow, actualPosition: 400, seekSucceeded: true))
        try check(!PlaybackRules.canArmCueRepeat(range: repeatWindow, actualPosition: 399, seekSucceeded: true))
        try check(!PlaybackRules.canArmCueRepeat(range: repeatWindow, actualPosition: 2100, seekSucceeded: true))
        try check(!PlaybackRules.canArmCueRepeat(range: repeatWindow, actualPosition: 1000, seekSucceeded: false))
        try check(PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 399))
        try check(!PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 400))
        try check(!PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 2700))
        try check(PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 2701))
        try check(!PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 3300, rate: 2.0))
        try check(PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 3301, rate: 2.0))
        try check(!PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 3900, rate: 3.0))
        try check(PlaybackRules.isOutsideCueRepeatWindow(range: repeatWindow, position: 3901, rate: 3.0))
        try check(!PlaybackRules.shouldSyncCompatibleRate(running: false, desired: 1, applied: 3, actual: 3))
        try check(PlaybackRules.shouldSyncCompatibleRate(running: true, desired: 1, applied: 3, actual: 3))
        try check(PlaybackRules.shouldSyncCompatibleRate(running: true, desired: 1, applied: 1, actual: 3))
        try check(!PlaybackRules.shouldSyncCompatibleRate(running: true, desired: 1, applied: 1, actual: 1))
        try check(CaptionLayout.effectiveLandscapeControls(70, bottomSafeInset: 21, includesSafeArea: true) == 49)
        try check(CaptionLayout.effectiveLandscapeControls(66, bottomSafeInset: 21, includesSafeArea: false) == 66)
        try check(CaptionLayout.effectiveLandscapeControls(0, bottomSafeInset: 21, includesSafeArea: true) == 0)
        // Landscape fullscreen caption lowest position: controls=0 sits clearly lower than controls=66.
        let wideSafe = CGRect(x: 12, y: 0, width: 828, height: 380)
        let lowFrame = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                           safe: wideSafe, picture: wideSafe, controls: 0, elevation: 0)
        let ctrlFrame = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                            safe: wideSafe, picture: wideSafe, controls: 66, elevation: 0)
        try check(wideSafe.contains(lowFrame) && wideSafe.contains(ctrlFrame))
        try check(lowFrame.maxY > ctrlFrame.maxY + 50)
        try check(wideSafe.maxY - lowFrame.maxY <= 6.5)
        // Compatible path fixes controls=0 across portrait and landscape, keeping automatic and manual elevation stable.
        let portraitSafe = CGRect(x: 12, y: 0, width: 378, height: 734)
        let portraitWidePic = CGRect(x: 0, y: 254, width: 402, height: 226)
        let compatWideAuto = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                                 safe: portraitSafe, picture: portraitWidePic, controls: 0, elevation: 0)
        let nativeWideAuto = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                                 safe: portraitSafe, picture: portraitWidePic, controls: 66, elevation: 0)
        try check(compatWideAuto == nativeWideAuto && compatWideAuto.minY > portraitWidePic.maxY)
        try check(CaptionLayout.spaceBelow(picture: portraitWidePic, safe: portraitSafe, controls: 0)
                  > CaptionLayout.spaceBelow(picture: portraitWidePic, safe: portraitSafe, controls: 66) + 50)
        var previousY = CGFloat.greatestFiniteMagnitude
        for level in [0.0, 0.25, 0.5, 1.0] {
            let portraitFrame = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                                    safe: portraitSafe, picture: portraitSafe, controls: 0, elevation: level)
            let landscapeFrame = CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                                     safe: wideSafe, picture: wideSafe, controls: 0, elevation: level)
            try check(portraitSafe.contains(portraitFrame) && wideSafe.contains(landscapeFrame))
            try check(landscapeFrame.minY < previousY)
            previousY = landscapeFrame.minY
        }
        // Compatible short-window tap classifier: zero controls change during recognized double-taps,
        // prompt 150 ms single-tap commitment, immediate paths for disabled gestures and same-side chain-skips.
        var tap = CompatibleTapMachine()
        // 1. Double-tap within 150 ms up-to-down freezes Tap 1 before controls ever change.
        try check(tap.touchDown(x: 195, y: 365, at: 1000) == .none)
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 1050, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.isWaitingForSecondTap)
        try check(tap.touchDown(x: 205, y: 370, at: 1200) == .cancelPendingSingleTap)
        try check(!tap.isWaitingForSecondTap)
        try check(tap.timerFired(at: 1201) == nil)
        try check(tap.touchUp(x: 205, y: 370, width: 390, at: 1260, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .doubleTap(ratio: 205.0 / 390.0))
        try check(tap.state == .idle)
        // 2. Single tap enforces the 150 ms lower bound (149 ms stays pending) and commits at >= 150 ms.
        try check(tap.touchDown(x: 195, y: 365, at: 2000) == .none)
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 2040, enhanced: true, controlsVisible: true, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.timerFired(at: 2189) == nil)
        try check(tap.isWaitingForSecondTap && tap.remainingWindowMs(at: 2189) == 1)
        try check(tap.timerFired(at: 2190) == false)
        try check(tap.timerFired(at: 2200) == nil)
        // 3. Second tap down past 150 ms (151 ms) commits expired Tap 1 first, then tracks new independent Tap 1.
        try check(tap.touchDown(x: 100, y: 300, at: 3000) == .none)
        try check(tap.touchUp(x: 100, y: 300, width: 390, at: 3040, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.touchDown(x: 100, y: 300, at: 3191) == .commitExpiredSingleTap(targetVisible: true))
        try check(tap.isTrackingFirst)
        try check(tap.touchUp(x: 100, y: 300, width: 390, at: 3230, enhanced: true, controlsVisible: true, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.timerFired(at: 3380) == false)
        // 4. Second tap down within 150 ms but > 45 pt away cancels Tap 1 and starts fresh Tap 1.
        try check(tap.touchDown(x: 80, y: 300, at: 4000) == .none)
        try check(tap.touchUp(x: 80, y: 300, width: 390, at: 4040, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.touchDown(x: 200, y: 300, at: 4100) == .cancelPendingSingleTap)
        try check(tap.touchUp(x: 200, y: 300, width: 390, at: 4140, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        tap.cancel()
        // 5. Drag drift (> 18 pt) or long hold (> 300 ms) or cancel does not emit tap or double-tap.
        try check(tap.touchDown(x: 195, y: 365, at: 5000) == .none)
        tap.touchMoved(x: 220, y: 365)
        try check(tap.touchUp(x: 220, y: 365, width: 390, at: 5050, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .none)
        try check(tap.touchDown(x: 195, y: 365, at: 5200) == .none)
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 5550, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .none)
        // Double-tap-and-hold/cancel freezes Tap 1 and emits nothing on cancel.
        try check(tap.touchDown(x: 195, y: 365, at: 6000) == .none)
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 6040, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .armSingleTapTimer(delayMs: 150))
        try check(tap.touchDown(x: 195, y: 365, at: 6100) == .cancelPendingSingleTap)
        tap.cancel()
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 6200, enhanced: true, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .none)
        // 6. Enhanced gestures disabled responds immediately on Tap 1 up (0 ms timer).
        try check(tap.touchDown(x: 195, y: 365, at: 7000) == .none)
        try check(tap.touchUp(x: 195, y: 365, width: 390, at: 7040, enhanced: false, controlsVisible: false, isJumpActive: false, jumpDirection: 0) == .singleTap(targetVisible: true))
        // 7. Same-side chain-skip during active jump HUD fires immediately without arming timer.
        try check(tap.touchDown(x: 340, y: 300, at: 8000) == .none)
        try check(tap.touchUp(x: 340, y: 300, width: 390, at: 8040, enhanced: true, controlsVisible: false, isJumpActive: true, jumpDirection: 10) == .sameSideSkip(forward: true))
        try check(tap.touchDown(x: 60, y: 300, at: 8200) == .none)
        try check(tap.touchUp(x: 60, y: 300, width: 390, at: 8240, enhanced: true, controlsVisible: false, isJumpActive: true, jumpDirection: -10) == .sameSideSkip(forward: false))
        // Opposite side during active jump HUD does not same-side skip.
        try check(tap.touchDown(x: 60, y: 300, at: 8400) == .none)
        try check(tap.touchUp(x: 60, y: 300, width: 390, at: 8440, enhanced: true, controlsVisible: false, isJumpActive: true, jumpDirection: 10) == .armSingleTapTimer(delayMs: 150))
        tap.cancel()

        // Subtitle edge cases: previousCue before first cue, Unicode ranges, manual 3+ lines,
        // dual-event bilingual rendering, parser literal arrows / VTT IDs / entities / ASS Bold >= 600.
        let delayed = Timeline([
            Cue(start: 22500, end: 25000, text: "First delayed"),
            Cue(start: 29000, end: 31000, text: "Second delayed")
        ])
        try check(delayed.previousCue(before: 0, offset: 0) == nil)
        try check(delayed.previousCue(before: 22499, offset: 0) == nil)
        try check(delayed.previousCue(before: 22500, offset: 0)?.start == 22500)
        try check(delayed.previousCue(before: 24000, offset: 0)?.start == 22500)
        let negativeShifted = Timeline([
            Cue(start: 0, end: 1000, text: "Hidden"),
            Cue(start: 5000, end: 7000, text: "Visible")
        ])
        try check(negativeShifted.previousCue(before: 1000, offset: -2000) == nil)
        try check(negativeShifted.previousCue(before: 2999, offset: -2000) == nil)
        try check(negativeShifted.previousCue(before: 3000, offset: -2000)?.text == "Visible")
        try check(Cue.isChineseLine("\u{20000}"))
        try check(Cue.isChineseLine("二〇二七"))
        try check(!Cue.isChineseLine("ｱｲｳ漢字"))
        try check(!Cue.isChineseLine("ㄱㄴ漢字"))
        try check(!Cue.isChineseLine("\u{1100}漢字"))
        try check(!Cue.isChineseLine("2025"))
        // 3+ line bilingual blocks with manual LineOrder and non-letter block guard.
        try check(multiLine.displayed(.chinese, order: .original) == "你忘了今天是什么日子吗？")
        try check(multiLine.displayed(.original, order: .original) == "Do you remember\nwhat day it is?")
        try check(multiLine.displayed(.translationFirst, order: .original) == "你忘了今天是什么日子吗？\nDo you remember\nwhat day it is?")
        try check(multiLine.displayed(.original, order: .translation) == "你忘了今天是什么日子吗？")
        try check(multiLine.displayed(.chinese, order: .translation) == "你忘了今天是什么日子吗？")
        try check(multiLine.displayed(.originalFirst, order: .translation) == "你忘了今天是什么日子吗？\nDo you remember\nwhat day it is?")
        let nonLetterBlock = Cue(start: 0, end: 1000, text: "中文一\n中文二\n2025")
        try check(nonLetterBlock.displayed(.chinese, order: .automatic) == nonLetterBlock.text)
        // Dual-event bilingual cue pairs preserve per-cue formatting and 84% secondary flagging.
        let enDual = Cue(start: 1000, end: 3000, text: "Hello world", italic: true)
        let zhDual = Cue(start: 1000, end: 3000, text: "你好世界", bold: true)
        let dualAuto = Cue.renderLines(for: [enDual, zhDual], mode: .originalFirst, order: .automatic)
        try check(dualAuto.map(\.text) == ["Hello world", "你好世界"])
        try check(dualAuto.map(\.isSecondary) == [true, false])
        try check(dualAuto[0].cue.italic && dualAuto[1].cue.bold)
        let dualZhFirst = Cue.renderLines(for: [enDual, zhDual], mode: .chineseFirst, order: .automatic)
        try check(dualZhFirst.map(\.text) == ["你好世界", "Hello world"])
        try check(dualZhFirst.map(\.isSecondary) == [false, true])
        let dualTransFirst = Cue.renderLines(for: [enDual, zhDual], mode: .translationFirst, order: .original)
        try check(dualTransFirst.map(\.text) == ["你好世界", "Hello world"])
        try check(dualTransFirst.map(\.isSecondary) == [false, true])
        let dualZhOnly = Cue.renderLines(for: [enDual, zhDual], mode: .chinese, order: .automatic)
        try check(dualZhOnly.map(\.text) == ["你好世界"] && dualZhOnly.map(\.isSecondary) == [false])
        let dualOrigOnly = Cue.renderLines(for: [enDual, zhDual], mode: .original, order: .automatic)
        try check(dualOrigOnly.map(\.text) == ["Hello world"] && dualOrigOnly.map(\.isSecondary) == [false])
        let dualManualSwap = Cue.renderLines(for: [enDual, zhDual], mode: .originalFirst, order: .translation)
        try check(dualManualSwap.map(\.text) == ["你好世界", "Hello world"])
        try check(dualManualSwap.map(\.isSecondary) == [false, true])
        // Same-language simultaneous cues and Chinese + non-letter symbols are not merged as bilingual.
        let zhDual2 = Cue(start: 1000, end: 3000, text: "另一句中文")
        let sameLang = Cue.renderLines(for: [zhDual, zhDual2], mode: .chinese, order: .automatic)
        try check(sameLang.map(\.text) == ["你好世界", "另一句中文"] && sameLang.allSatisfy { !$0.isSecondary })
        let musicCue = Cue(start: 1000, end: 3000, text: "♪ ♫")
        let nonLetterDual = Cue.renderLines(for: [zhDual, musicCue], mode: .chinese, order: .automatic)
        try check(nonLetterDual.map(\.text) == ["你好世界", "♪ ♫"] && nonLetterDual.allSatisfy { !$0.isSecondary })
        // Parser: literal "-->" inside dialogue, WebVTT "Style"/"Region" cue IDs, extended entities, ASS Bold >= 600.
        let literalArrows = """
        1
        00:00:01,000 --> 00:00:04,000
        From 10:00 --> 12:00
        2
        x --> y

        2
        00:00:05,000 --> 00:00:06,000
        Next line
        """
        let parsedArrows = try CaptionParser.parse(literalArrows)
        try check(parsedArrows.cues.count == 2 && parsedArrows.skipped == 0)
        try check(parsedArrows.cues[0].text == "From 10:00 --> 12:00\n2\nx --> y")
        try check(parsedArrows.cues[1].text == "Next line")
        let vttBlocksAndIds = """
        WEBVTT

        STYLE
        ::cue { color: white; }

        REGION
        id:top

        Style
        00:01.000 --> 00:02.000
        Cue named Style

        Region
        00:03.000 --> 00:04.000
        Cue named Region
        """
        let parsedVttIds = try CaptionParser.parse(vttBlocksAndIds)
        try check(parsedVttIds.cues.map(\.text) == ["Cue named Style", "Cue named Region"])
        let entitiesSrt = """
        1
        00:00:01,000 --> 00:00:02,000
        &mdash;&ndash;&hellip;&lsquo;a&rsquo;&ldquo;b&rdquo; &#x4E2D;&#25991; &amp;lt; &#0; &#xD800; &#x7F;
        """
        let parsedEntities = try CaptionParser.parse(entitiesSrt)
        try check(parsedEntities.cues.count == 1)
        try check(parsedEntities.cues[0].text == "\u{2014}\u{2013}\u{2026}\u{2018}a\u{2019}\u{201C}b\u{201D} 中文 &lt; &#0; &#xD800; &#x7F;")
        let assWeights = """
        [V4+ Styles]
        Format: Name,Fontname,Fontsize,Bold,Italic,Underline
        Style: Semi,Arial,20,600,0,0
        Style: Heavy,Arial,20,700,0,0
        Style: Regular,Arial,20,400,0,0
        [Events]
        Format: Start,End,Style,Text
        Dialogue: 0:00:01.00,0:00:02.00,Semi,Bold600
        Dialogue: 0:00:02.00,0:00:03.00,Heavy,Bold700
        Dialogue: 0:00:03.00,0:00:04.00,Heavy,{\\b0}ResetBold
        Dialogue: 0:00:04.00,0:00:05.00,Regular,Normal400
        """
        let parsedWeights = try CaptionParser.parse(assWeights)
        try check(parsedWeights.cues.map(\.bold) == [true, true, false, false])
        // CaptionLayout normalizedElevation & iPhone SE AX-large controls=0 geometry.
        try check(CaptionLayout.normalizedElevation(-0.5) == 0)
        try check(CaptionLayout.normalizedElevation(0.004) == 0)
        try check(CaptionLayout.normalizedElevation(0.005) == 0.005)
        try check(CaptionLayout.normalizedElevation(1.5) == 1.0)
        let seSafe = CGRect(x: 12, y: 0, width: 351, height: 603)
        let seWidePic = CGRect(x: 0, y: 196, width: 375, height: 211)
        let seSpace = CaptionLayout.spaceBelow(picture: seWidePic, safe: seSafe, controls: 0)
        try check(seSpace > 165 && seSpace < 185)
        let seFitted = CaptionLayout.fittedSize(preferred: 40, base: 20, available: seSpace) { $0 * 4.8 }
        try check(seFitted > 20 && seFitted < 40 && seFitted * 4.8 <= seSpace && (seFitted + 0.5) * 4.8 > seSpace)
        let seFrame = CaptionLayout.frame(content: CGSize(width: 320, height: 170),
                                          safe: seSafe, picture: seWidePic, controls: 0, elevation: 0)
        try check(seSafe.contains(seFrame) && seFrame.minY > seWidePic.maxY
                  && seFrame.maxY > seSafe.maxY - 42 && seFrame.maxY <= seSafe.maxY)
        try check(CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                      safe: seSafe, picture: seWidePic, controls: 0, elevation: 0.004)
                  == CaptionLayout.frame(content: CGSize(width: 260, height: 52),
                                         safe: seSafe, picture: seWidePic, controls: 0, elevation: 0))

        // PlaybackRules: rate clamp, A-B loop, subtitle alignment, per-video memory, chapters,
        // horizontal scrub cancel, codec/channel formatting, search, compatible container extensions.
        try check(PlaybackRules.clampPlaybackRate(0.2) == 0.5)
        try check(PlaybackRules.clampPlaybackRate(1.25) == 1.25)
        try check(PlaybackRules.clampPlaybackRate(3.5) == 2.0)
        try check(PlaybackRules.clampPlaybackRate(.nan) == 1.0)
        try check(PlaybackRules.clampPlaybackRate(.infinity) == 1.0)
        let abOff = ABLoopState.off
        try check(!abOff.isActive && abOff.pointA == nil && abOff.range == nil)
        let abClampedLow = PlaybackRules.setABPointA(at: -200, durationMs: 60_000)
        try check(abClampedLow == .pointA(0) && abClampedLow.pointA == 0 && !abClampedLow.isActive && abClampedLow.range == nil)
        try check(PlaybackRules.setABPointA(at: 75_000, durationMs: 60_000) == .pointA(60_000))
        try check(PlaybackRules.setABPointB(from: .off, at: 5000, durationMs: 60_000) == nil)
        let abA = PlaybackRules.setABPointA(at: 5000, durationMs: 60_000)
        try check(PlaybackRules.setABPointB(from: abA, at: 5499, durationMs: 60_000) == nil)
        let abExact = PlaybackRules.setABPointB(from: abA, at: 5500, durationMs: 60_000)
        try check(abExact == .active(5000...5500) && abExact?.isActive == true && abExact?.pointA == 5000 && abExact?.range == 5000...5500)
        let abSwapped = PlaybackRules.setABPointB(from: .pointA(10_000), at: 4000, durationMs: 60_000)
        try check(abSwapped == .active(4000...10_000))
        try check(PlaybackRules.setABPointB(from: .pointA(10_000), at: 9600, durationMs: 60_000) == nil)
        try check(PlaybackRules.setABPointB(from: .pointA(58_000), at: 70_000, durationMs: 60_000) == .active(58_000...60_000))
        try check(PlaybackRules.setABPointB(from: abExact!, at: 20_000, durationMs: 60_000) == nil)
        try check(PlaybackRules.alignedSubtitleOffset(cueStart: 29_000, playbackPosition: 30_000) == 1000)
        try check(PlaybackRules.alignedSubtitleOffset(cueStart: 30_000, playbackPosition: 28_500) == -1500)
        try check(PlaybackRules.alignedSubtitleOffset(cueStart: 0, playbackPosition: 100_000_000) == 86_400_000)
        try check(PlaybackRules.alignedSubtitleOffset(cueStart: 100_000_000, playbackPosition: 0) == -86_400_000)
        try check(PlaybackRules.resolvedPlaybackRate(saved: 1.5, defaultRate: 1.0, remember: true) == 1.5)
        try check(PlaybackRules.resolvedPlaybackRate(saved: 1.5, defaultRate: 1.25, remember: false) == 1.25)
        try check(PlaybackRules.resolvedPlaybackRate(saved: nil, defaultRate: 1.25, remember: true) == 1.25)
        try check(PlaybackRules.resolvedPlaybackRate(saved: 3.0, defaultRate: 1.0, remember: true) == 2.0)
        try check(PlaybackRules.resolvedPlaybackRate(saved: .nan, defaultRate: 1.5, remember: true) == 1.5)
        try check(PlaybackRules.resolvedPlaybackRate(saved: nil, defaultRate: 0.1, remember: false) == 0.5)
        let audioTracks = [(id: 1, name: "中文"), (id: 2, name: "English"), (id: 3, name: "English")]
        try check(PlaybackRules.matchAudioTrack(tracks: [], savedID: 1, savedName: "中文") == nil)
        try check(PlaybackRules.matchAudioTrack(tracks: audioTracks, savedID: 3, savedName: "English") == 3)
        try check(PlaybackRules.matchAudioTrack(tracks: audioTracks, savedID: 1, savedName: "English") == 2)
        try check(PlaybackRules.matchAudioTrack(tracks: audioTracks, savedID: 1, savedName: "OldName") == 1)
        try check(PlaybackRules.matchAudioTrack(tracks: audioTracks, savedID: 2, savedName: nil) == 2)
        try check(PlaybackRules.matchAudioTrack(tracks: audioTracks, savedID: 9, savedName: "French") == nil)
        try check(PlaybackRules.chapterIndex(at: 0, starts: []) == nil)
        try check(PlaybackRules.chapterIndex(at: 500, starts: [1000, 5000]) == nil)
        try check(PlaybackRules.chapterIndex(at: 0, starts: [0, 10_000, 25_000]) == 0)
        try check(PlaybackRules.chapterIndex(at: 9_999, starts: [0, 10_000, 25_000]) == 0)
        try check(PlaybackRules.chapterIndex(at: 10_000, starts: [0, 10_000, 25_000]) == 1)
        try check(PlaybackRules.chapterIndex(at: 25_000, starts: [0, 10_000, 25_000]) == 2)
        try check(PlaybackRules.shouldCancelHorizontalScrub(translationX: 100, translationY: -60))
        try check(!PlaybackRules.shouldCancelHorizontalScrub(translationX: 100, translationY: -59))
        try check(!PlaybackRules.shouldCancelHorizontalScrub(translationX: 200, translationY: -70))
        try check(PlaybackRules.shouldCancelHorizontalScrub(translationX: -20, translationY: -80))
        try check(!PlaybackRules.shouldCancelHorizontalScrub(translationX: 0, translationY: 80))
        try check(!PlaybackRules.shouldCancelHorizontalScrub(translationX: .nan, translationY: -100))
        try check(PlaybackRules.codecDisplayName(fourCC: "avc1") == "H.264")
        try check(PlaybackRules.codecDisplayName(fourCC: "hvc1") == "HEVC")
        try check(PlaybackRules.codecDisplayName(fourCC: "vp09") == "VP9")
        try check(PlaybackRules.codecDisplayName(fourCC: "av01") == "AV1")
        try check(PlaybackRules.codecDisplayName(fourCC: "mp4a") == "AAC")
        try check(PlaybackRules.codecDisplayName(fourCC: "ec-3") == "E-AC-3")
        try check(PlaybackRules.codecDisplayName(fourCC: "opus") == "Opus")
        try check(PlaybackRules.codecDisplayName(fourCC: "flac") == "FLAC")
        try check(PlaybackRules.codecDisplayName(fourCC: ".mp3") == "MP3")
        try check(PlaybackRules.codecDisplayName(fourCC: "wmv3") == "WMV / VC-1")
        try check(PlaybackRules.codecDisplayName(fourCC: "abcd") == "ABCD")
        try check(PlaybackRules.codecDisplayName(fourCC: "   ") == "")
        try check(PlaybackRules.codecDisplayName(fourCC: "\u{0001}\u{0002}") == "")
        try check(PlaybackRules.channelLayoutLabel(0) == "")
        try check(PlaybackRules.channelLayoutLabel(1) == "单声道")
        try check(PlaybackRules.channelLayoutLabel(2) == "立体声")
        try check(PlaybackRules.channelLayoutLabel(6) == "5.1 声道")
        try check(PlaybackRules.channelLayoutLabel(8) == "7.1 声道")
        try check(PlaybackRules.channelLayoutLabel(4) == "4 声道")
        try check(PlaybackRules.matchesSearch(name: "First Light.mp4", query: "  "))
        try check(PlaybackRules.matchesSearch(name: "First Light.mp4", query: "light"))
        try check(PlaybackRules.matchesSearch(name: "测试影片.mkv", query: "影片"))
        try check(!PlaybackRules.matchesSearch(name: "First Light.mp4", query: "Night"))
        for ext in ["mkv", "MKV", "avi", "webm", "flv", "wmv", "ts", "m2ts", "mpg", "mpeg"] {
            try check(PlaybackRules.isCompatiblePreferredExtension(ext))
        }
        for ext in ["mp4", "mov", "m4v", "3gp", "srt", ""] {
            try check(!PlaybackRules.isCompatiblePreferredExtension(ext))
        }
        let mediaDetails = MediaDetails(width: 1920, height: 1080, fps: 24, videoCodec: "H.264", audioCodec: "AAC", audioChannels: 2, fileSizeBytes: 1024)
        try check(mediaDetails == MediaDetails(width: 1920, height: 1080, fps: 24, videoCodec: "H.264", audioCodec: "AAC", audioChannels: 2, fileSizeBytes: 1024))

        // Storage/Library: legacy Entry backward-compatible decode, full round-trip, CaptionStylePreset.
        let legacyJSON = """
        {"id":"11111111-1111-1111-1111-111111111111","video":{"name":"clip.mp4","key":"/a/clip.mp4"},"position":42000,"duration":120000,"updated":1000,"finished":false,"disabled":false,"offset":-500,"order":"自动判断"}
        """
        let decodedLegacy = try JSONDecoder().decode(Entry.self, from: Data(legacyJSON.utf8))
        try check(decodedLegacy.video.name == "clip.mp4" && decodedLegacy.position == 42000 && decodedLegacy.continuing)
        try check(decodedLegacy.offset == -500 && decodedLegacy.order == .automatic)
        try check(decodedLegacy.playbackRate == nil && decodedLegacy.audioTrackID == nil && decodedLegacy.audioTrackName == nil)
        try check(decodedLegacy.fillScreen == nil && decodedLegacy.audioDelayMs == nil)
        var richEntry = Entry(
            video: FileRef(bookmark: nil, relative: "copy.mkv", child: nil, name: "movie.mkv", key: "copy/copy.mkv"),
            position: 15_000,
            duration: 90_000,
            finished: false,
            subtitle: FileRef(bookmark: nil, relative: nil, child: "movie.srt", name: "movie.srt", key: "/subs/movie.srt"),
            charset: .gb,
            disabled: false,
            offset: 250,
            order: .translation,
            playbackRate: 1.5,
            audioTrackID: 2,
            audioTrackName: "English",
            fillScreen: true,
            audioDelayMs: -150
        )
        let roundTrip = try JSONDecoder().decode(Entry.self, from: try JSONEncoder().encode(richEntry))
        try check(roundTrip.id == richEntry.id && roundTrip.video.relative == "copy.mkv")
        try check(roundTrip.subtitle?.child == "movie.srt" && roundTrip.charset == .gb && roundTrip.order == .translation)
        try check(roundTrip.playbackRate == 1.5 && roundTrip.audioTrackID == 2 && roundTrip.audioTrackName == "English")
        try check(roundTrip.fillScreen == true && roundTrip.audioDelayMs == -150)
        richEntry.finished = true
        try check(!richEntry.continuing)
        try check(Set(CaptionStylePreset.allCases.map(\.id)).count == 4)
        try check(CaptionStylePreset.allCases.allSatisfy { !$0.title.isEmpty })
        try check(CaptionStylePreset.matching(CaptionStyle()) == .standard)
        for preset in CaptionStylePreset.allCases {
            var style = CaptionStyle(size: 26, foreground: [0.2, 0.3, 0.4], stroke: 2.5, outline: [0.5, 0.5, 0.5],
                                     opacity: 0.9, elevation: 0.35, spacing: 6.0, mode: .chineseFirst)
            preset.apply(to: &style)
            try check(style.size == 26 && style.elevation == 0.35 && style.spacing == 6.0 && style.mode == .chineseFirst)
            try check(CaptionStylePreset.matching(style) == preset)
        }
        var nudged = CaptionStyle()
        CaptionStylePreset.softBackdrop.apply(to: &nudged)
        nudged.opacity += 0.015
        try check(CaptionStylePreset.matching(nudged) == .softBackdrop)
        nudged.opacity += 0.05
        try check(CaptionStylePreset.matching(nudged) == nil)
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
    func testRegression() throws { XCTAssertGreaterThan(try Regression.run(), 1850) }
}
#endif
