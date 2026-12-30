import Foundation

/// Read the decoded video PTS from ffprobe. Keep the entire movie out of
/// the Swift process, exactly as the app's caption pipeline expects.
@main struct LongPlayback {
    private static func fail(_ text: String) -> Never {
        FileHandle.standardError.write(Data((text + "\n").utf8))
        exit(1)
    }

    static func main() {
        let url = URL(fileURLWithPath: "out/stress/clock-31min.srt")
        guard let file = try? Data(contentsOf: url),
              let timeline = try? DecodedSubtitle.read(file).first?.timeline,
              timeline.cues.count == 62, timeline.skipped == 0 else {
            fail("Expected the 62-cue stress fixture")
        }
        var count = 0
        let offsets = [-1000, 0, 1000]
        while let line = readLine() {
            if line.isEmpty { continue }
            guard let seconds = Double(line.prefix { $0 != "," }),
                  seconds.isFinite, seconds >= 0, seconds < 1860 else {
                fail("Invalid media timestamp at frame \(count)")
            }
            let time = Int((seconds * 1000).rounded())
            let expected = Int((Double(count) * 1000 / 60).rounded())
            if time != expected { fail("Unexpected timestamp at frame \(count)") }
            for offset in offsets {
                let t = time - offset
                let phase = t % 60000
                let expectedText: [String]
                if t < 0 || t >= 1860000 { expectedText = [] }
                else if phase < 15000 { expectedText = ["TEST 123\n中文字幕测试"] }
                else if (29000..<31180).contains(phase) { expectedText = ["你忘了今天是什么日子吗？"] }
                else { expectedText = [] }
                if timeline.active(at: time, offset: offset).map(\.text) != expectedText {
                    fail("Caption mismatch at \(time) ms with \(offset) ms offset")
                }
            }
            count += 1
        }
        guard count == 1860 * 60 else { fail("Missing media frames, got \(count)") }
        print("Decoded video timestamps checked:", count)
        print("Swift timeline checks at -1000, 0 and +1000 ms:", count * offsets.count)
    }
}
