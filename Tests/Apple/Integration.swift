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
}
