import XCTest
import UIKit
@testable import SimplePlayer

final class Integration: XCTestCase {
    @MainActor func testHistory() throws {
        let db = Library(inMemory: true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".srt")
        try Data("1\n00:00:00,000 --> 00:00:01,000\n字幕".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let ref = try FileRef.make(url)
        var a = Entry(video: ref)
        a.position = 9000
        a.subtitle = ref
        a.offset = -700
        db.save(a)
        a.position = 10000
        db.save(a)
        XCTAssertFalse(db.failed)
        XCTAssertEqual(db.entries.count, 1)
        XCTAssertEqual(db.entries.first?.offset, -700)
        XCTAssertEqual(db.entries.first?.position, 10000)
        XCTAssertEqual(try LocalFiles.subtitle(nil, ref: ref, preferred: nil).choices[0].timeline.cues[0].text, "字幕")
        let b = Entry(video: ref)
        db.save(b)
        db.remove(a.id)
        XCTAssertEqual(db.entries.map(\.id), [b.id])
        db.rememberCharset(.gb, for: "A")
        db.rememberCharset(.big5, for: "B")
        XCTAssertEqual(db.charset(for: "A"), .gb)
        XCTAssertEqual(db.charset(for: "B"), .big5)
        db.remove()
        XCTAssertNil(db.charset(for: "A"))
        XCTAssertTrue(db.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testFolderSelectionAndValidation() throws {
        let manager = FileManager.default
        let dir = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        let language = dir.appendingPathComponent("movie.zh.SRT")
        let exact = dir.appendingPathComponent("movie.VTT")
        let invalid = dir.appendingPathComponent("bad.MKV")
        let body = Data("00:00:00.000 --> 00:00:02.000\n中文字幕测试".utf8)
        try body.write(to: language)
        try body.write(to: invalid)
        let folder = try LocalFiles.folder(dir)
        XCTAssertEqual(try LocalFiles.auto(folder, video: "movie.AVI")?.name, language.lastPathComponent)
        try body.write(to: exact)
        let choice = try XCTUnwrap(LocalFiles.auto(folder, video: "movie.MKV"))
        XCTAssertEqual(choice.name, exact.lastPathComponent)
        XCTAssertEqual(try LocalFiles.subtitle(nil, ref: choice, preferred: nil).choices[0].timeline.cues.count, 1)
        XCTAssertThrowsError(try LocalFiles.video(invalid, copy: false))
        XCTAssertThrowsError(try LocalFiles.video(exact, copy: false))
        XCTAssertThrowsError(try LocalFiles.subtitle(invalid, ref: nil, preferred: nil))
    }

    @MainActor func testRegisteredFont() throws {
        let font = try XCTUnwrap(UIFont(name: CaptionOverlay.fallback, size: 22))
        XCTAssertEqual(font.fontName, "NotoSansCJKsc-Regular")
        XCTAssertTrue(CaptionOverlay.covers(font, "中文字幕测试你忘了今天是什么日子吗？"))
    }

    @MainActor func testRealPlaybackAndCleanup() async throws {
        let sample = Bundle.main.bundleURL.appendingPathComponent("Generated/av.mp4")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sample.path), "Use Scripts/test.sh to include synthetic fixtures")
        let db = Library(inMemory: true)
        let player = Session(Preferences(), db)
        defer { player.close() }
        player.open(sample)
        for _ in 0..<300 where player.position < 300 && player.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(player.engine is NativeEngine)
        XCTAssertGreaterThan(player.position, 0)
        XCTAssertGreaterThan(player.duration, 34000)
        player.pause()
        XCTAssertFalse(player.playing)
        player.setSpeed(0.5)
        XCTAssertEqual(player.engine?.speed, 0.5)
        player.seek(29000)
        for _ in 0..<100 where db.entries.first?.position != 29000 {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(db.entries.first?.position ?? -1, 29000, accuracy: 25)
        player.setSpeed(2)
        player.toggle()
        for _ in 0..<100 where player.position < 30000 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThanOrEqual(player.position, 30000)
        player.pause()
        player.setOffset(-1000)
        let released = { [weak engine = player.engine] in engine == nil }
        player.close()
        XCTAssertTrue(released())
        XCTAssertEqual(db.entries.first?.offset, -1000)
        XCTAssertNil(player.engine)
        XCTAssertEqual(player.phase, .idle)
    }

    @MainActor func testFailedImportKeepsPrevious() async throws {
        let session = Session(Preferences(), Library(inMemory: true))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".srt")
        try Data("00:00:01,000 --> 00:00:02,000\n旧字幕".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        session.loadText(url: url)
        for _ in 0..<200 where session.reading { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(session.timeline?.cues.first?.text, "旧字幕")
        try Data("invalid".utf8).write(to: url)
        session.loadText(url: url)
        for _ in 0..<200 where session.reading { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(session.issue)
        XCTAssertEqual(session.timeline?.cues.first?.text, "旧字幕")
    }

    @MainActor func testCaptionOverlayOnRotationAndFill() throws {
        let overlay = CaptionOverlay(frame: CGRect(x: 0, y: 0, width: 402, height: 730))
        let caption = try XCTUnwrap(overlay.subviews.compactMap { $0 as? UILabel }
            .first { $0.accessibilityIdentifier == "caption" })
        XCTAssertFalse(overlay.isUserInteractionEnabled)
        let words = "Morning found us on the lake.\n天亮时，我们已在湖心。"
        let scene = Cue(start: 0, end: 22500, text: words)
        overlay.picture = { _ in CGRect(x: 0, y: 252, width: 402, height: 226) }
        overlay.update([scene], CaptionStyle(), .automatic)
        overlay.layoutIfNeeded()
        XCTAssertEqual(caption.accessibilityLabel, words)
        XCTAssertFalse(caption.isHidden)
        XCTAssertGreaterThan(caption.frame.minY, 478)
        XCTAssertTrue(overlay.bounds.contains(caption.frame))
        XCTAssertEqual(caption.frame.midX, overlay.bounds.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(caption.bounds.height,
                                    caption.sizeThatFits(CGSize(width: caption.bounds.width, height: 1000)).height)
        overlay.frame = CGRect(x: 0, y: 0, width: 812, height: 320)
        overlay.picture = { $0.bounds }
        overlay.layoutIfNeeded()
        XCTAssertTrue(overlay.bounds.contains(caption.frame))
        XCTAssertLessThan(caption.frame.maxY, overlay.bounds.maxY - 60)
        var style = CaptionStyle()
        style.mode = .chinese
        style.elevation = 1
        overlay.update([scene], style, .automatic)
        overlay.layoutIfNeeded()
        XCTAssertEqual(caption.accessibilityLabel, "天亮时，我们已在湖心。")
        XCTAssertLessThan(caption.frame.minY, 20)
        overlay.update([], style, .automatic)
        XCTAssertTrue(caption.isHidden)
    }

    @MainActor func testCaptionSelectionAndJump() async throws {
        let folder = Bundle.main.bundleURL.appendingPathComponent("Generated")
        let session = Session(Preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(folder.appendingPathComponent("First Light.mp4"))
        for _ in 0..<160 where session.position == 0 && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        session.pause()
        XCTAssertTrue(session.engine is NativeEngine)
        session.loadText(url: folder.appendingPathComponent("Lake.srt"))
        for _ in 0..<160 where session.reading { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(session.enabled)
        XCTAssertNotNil(session.captionEvent)
        XCTAssertEqual(session.timeline?.cues.count, 2)
        XCTAssertTrue(session.active.first?.text.contains("湖心") == true)
        session.setOffset(3500)
        XCTAssertTrue(session.active.isEmpty)
        session.toggleSubtitle()
        XCTAssertFalse(session.enabled)
        session.jumpToFirstCaption()
        for _ in 0..<100 where session.engine?.milliseconds != 3500 {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(session.enabled)
        XCTAssertEqual(session.position, 3500, accuracy: 30)
        XCTAssertEqual(session.active.first?.start, 0)
        session.toggleSubtitle()
        XCTAssertTrue(session.active.isEmpty)
        session.close()
        XCTAssertNil(session.captionEvent)
    }

    @MainActor func testCopyManagementAndLibraryStatus() throws {
        let sample = Bundle.main.bundleURL.appendingPathComponent("Generated/av.mp4")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sample.path), "Use Scripts/test.sh to include synthetic fixtures")
        let copied = try LocalFiles.video(sample, copy: true)
        let target = copied.access.url
        defer { try? FileManager.default.removeItem(at: target) }
        XCTAssertEqual(LocalFiles.copyDisplayName(target), "av.mp4")
        XCTAssertEqual(LocalFiles.copyDisplayName(URL(fileURLWithPath: "/tmp/short.mp4")), "short.mp4")
        let items = try LocalFiles.localCopyItems()
        let found = try XCTUnwrap(items.first(where: { $0.url == target }))
        XCTAssertEqual(found.name, "av.mp4")
        XCTAssertGreaterThan(found.size, 0)
        XCTAssertThrowsError(try LocalFiles.deleteCopy(sample))
        let db = Library(inMemory: true)
        var entry = Entry(video: copied.ref)
        entry.position = 4000
        entry.duration = 35000
        db.save(entry)
        db.setFinished(entry.id, finished: true)
        XCTAssertEqual(db.entries.first?.finished, true)
        db.setFinished(entry.id, finished: false)
        XCTAssertEqual(db.entries.first?.finished, false)
        XCTAssertEqual(db.entries.first?.position, 0)
        try LocalFiles.deleteCopy(target)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        db.removeByVideoKey("copy/" + target.lastPathComponent)
        XCTAssertTrue(db.entries.isEmpty)
    }

    @MainActor func testChooseEncodingOpensPickerAndSafeColorFallback() async throws {
        let fallback = UIColor(rgb: [])
        XCTAssertEqual(fallback, UIColor(white: 1, alpha: 1))
        let session = Session(Preferences(), Library(inMemory: true))
        defer { session.close() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".srt")
        try Data("1\n00:00:01,000 --> 00:00:03,000\n中文字幕".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        session.loadText(url: url, choose: true)
        for _ in 0..<200 where session.reading { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(session.pending)
        XCTAssertTrue(session.pending?.choices.contains(where: { $0.charset == .utf8 }) == true)
        session.setSleepTimer(.minutes15)
        XCTAssertEqual(session.sleepTimer, .minutes15)
        XCTAssertNotNil(session.sleepDeadline)
        session.setSleepTimer(.off)
        XCTAssertNil(session.sleepDeadline)
    }
}
