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

    @MainActor func testRegisteredFont() throws {
        let font = try XCTUnwrap(UIFont(name: CaptionOverlay.fallback, size: 22))
        XCTAssertEqual(font.fontName, "NotoSansCJKsc-Regular")
        XCTAssertTrue(CaptionOverlay.covers(font, "中文字幕测试你忘了今天是什么日子吗？"))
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
