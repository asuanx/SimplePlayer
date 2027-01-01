import XCTest
import SwiftData
import UIKit
@testable import SimplePlayer

/// Uses isolated stores and real, locally decoded fixtures only.
final class PlaybackContinuity: XCTestCase {
    private func fixture(_ name: String) -> URL {
        Bundle.main.bundleURL.appendingPathComponent("Generated").appendingPathComponent(name)
    }

    private func scratchDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    @MainActor private func preferences() throws -> Preferences {
        let name = "SimplePlayer.Tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: name)))
    }

    @MainActor private func waitFor(_ condition: () -> Bool,
                                    file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<320 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("Player state did not settle", file: file, line: line)
    }

    @MainActor func testOpenTenTimesAndReleasePreviousObservers() async throws {
        let idle = UIApplication.shared.isIdleTimerDisabled
        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        weak var old: (any PlaybackEngine)?
        for index in 0..<10 {
            let movie = fixture(index.isMultiple(of: 2) ? "av.mp4" : "hevc.mov")
            session.open(movie)
            try await waitFor { session.playing && session.position > 0 && old == nil }
            XCTAssertTrue(session.engine is NativeEngine)
            XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
            XCTAssertNil(old)
            XCTAssertEqual(session.entry?.video.name, movie.lastPathComponent)
            old = session.engine
            session.loadText(url: fixture("captions.srt"))
            try await waitFor { session.enabled && !session.active.isEmpty }
        }
        session.interruption()
        XCTAssertFalse(session.playing)
        XCTAssertEqual(UIApplication.shared.isIdleTimerDisabled, idle)
        session.toggle()
        try await waitFor { session.playing }
        session.close()
        try await waitFor { old == nil }
        XCTAssertEqual(UIApplication.shared.isIdleTimerDisabled, idle)
        XCTAssertTrue(session.active.isEmpty)
        XCTAssertEqual(session.library.entries.count, 2)
    }

    @MainActor func testEndMarksFinishedAndReopenStartsOver() async throws {
        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(fixture("av.mp4"))
        try await waitFor { session.playing && session.duration > 34000 }
        session.seek(session.duration - 800)
        try await waitFor { session.phase == .ended }
        let finished = try XCTUnwrap(session.library.entries.first)
        XCTAssertTrue(finished.finished)
        XCTAssertFalse(finished.continuing)
        session.open(restore: finished)
        try await waitFor { session.playing && session.position > 0 }
        XCTAssertLessThan(session.position, 4000)
        XCTAssertEqual(session.entry?.id, finished.id)
        session.pause()
        XCTAssertEqual(session.library.entries.first?.finished, false)
    }

    @MainActor func testMoveReauthorizeAndReopenLocalStore() async throws {
        let dir = try scratchDirectory()
        let store = dir.appendingPathComponent("history.store")
        let original = dir.appendingPathComponent("before.mp4")
        let replacement = dir.appendingPathComponent("after.mp4")
        let manager = FileManager.default
        try manager.copyItem(at: fixture("av.mp4"), to: original)
        try manager.copyItem(at: fixture("av.mp4"), to: replacement)
        let prefs = try preferences()
        var savedID: UUID?
        do {
            let db = Library(config: ModelConfiguration(url: store, cloudKitDatabase: .none))
            let session = Session(prefs, db)
            defer { session.close() }
            session.open(original)
            try await waitFor { session.playing }
            session.pause()
            session.seek(8000)
            try await waitFor { db.entries.first?.position == 8000 }
            session.loadText(url: fixture("captions.srt"))
            try await waitFor { session.enabled }
            session.setOffset(700)
            session.toggleSubtitle()
            savedID = db.entries.first?.id
            XCTAssertNotNil(savedID)
            XCTAssertFalse(db.failed)
        }
        try manager.removeItem(at: original)
        let restored = Library(config: ModelConfiguration(url: store, cloudKitDatabase: .none))
        XCTAssertFalse(restored.failed)
        let previous = try XCTUnwrap(restored.entries.first)
        XCTAssertEqual(previous.id, savedID)
        XCTAssertEqual(previous.position, 8000, accuracy: 30)
        XCTAssertTrue(previous.disabled)
        XCTAssertEqual(previous.offset, 700)
        let session = Session(prefs, restored)
        defer { session.close() }
        session.open(restore: previous)
        try await waitFor { session.phase == .failed }
        XCTAssertNotNil(session.issue)
        XCTAssertEqual(session.source?.id, savedID)
        session.open(replacement, restore: session.source)
        try await waitFor { session.playing && (session.engine?.milliseconds ?? 0) >= 7900 }
        session.pause()
        XCTAssertLessThan(session.position, 11000)
        XCTAssertEqual(session.entry?.id, savedID)
        XCTAssertEqual(session.entry?.video.name, "after.mp4")
        XCTAssertFalse(session.enabled)
        session.toggleSubtitle()
        try await waitFor { session.enabled && !session.active.isEmpty }
        XCTAssertEqual(session.offset, 700)
        XCTAssertEqual(restored.entries.count, 1)
        XCTAssertEqual(restored.entries.first?.subtitle?.name, "captions.srt")
    }

    @MainActor func testRetryUsesReselectedFileWhenOldCopyIsGone() async throws {
        let replacement = try scratchDirectory().appendingPathComponent("replacement.mp4")
        let missing = LocalFiles.copies.appendingPathComponent(UUID().uuidString + "-missing.mp4")
        var old = Entry(video: try FileRef.make(missing, copied: true))
        old.position = 6000
        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(replacement, restore: old)
        try await waitFor { session.phase == .failed }
        try FileManager.default.copyItem(at: fixture("av.mp4"), to: replacement)
        session.retry()
        try await waitFor { session.playing && session.position >= 6000 }
        session.pause()
        XCTAssertEqual(session.entry?.id, old.id)
        XCTAssertNil(session.entry?.video.relative)
        XCTAssertEqual(session.entry?.video.key, PlaybackRules.key(replacement))
    }

    @MainActor func testAutomaticMatchHonorsSavedEncoding() async throws {
        let directory = try scratchDirectory()
        let subtitle = directory.appendingPathComponent("av.srt")
        let data = Data("1\n00:00:00,000 --> 00:00:10,000\n中文".utf8)
        try data.write(to: subtitle)
        let prefs = try preferences()
        let folder = try LocalFiles.folder(directory)
        let matched = try XCTUnwrap(LocalFiles.auto(folder, video: "av.mp4"))
        prefs.folder = folder
        let library = Library(inMemory: true)
        library.rememberCharset(.gb, for: matched.key)
        let session = Session(prefs, library)
        defer { session.close() }
        session.open(fixture("av.mp4"))
        try await waitFor { session.enabled }
        XCTAssertEqual(session.entry?.charset, .gb)
        XCTAssertEqual(library.charset(for: matched.key), .gb)
        XCTAssertNil(session.pending)
    }

    @MainActor func testRapidSeeksAndPlaybackOffsets() async throws {
        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(fixture("av.mp4"))
        try await waitFor { session.playing && session.position > 0 }
        session.pause()
        session.loadText(url: fixture("captions.srt"))
        try await waitFor { session.enabled }
        for target in [31500, 2400, 19000, 29000, 200, 16500, 28500, 26000, 28500] {
            session.seek(target)
        }
        try await waitFor { session.engine?.milliseconds == 28500 }
        XCTAssertTrue(session.active.isEmpty)
        session.setOffset(-1000)
        XCTAssertEqual(session.active.first?.start, 29000)
        session.setOffset(1000)
        XCTAssertTrue(session.active.isEmpty)
        session.seek(30000)
        try await waitFor { session.engine?.milliseconds == 30000 }
        XCTAssertEqual(session.active.first?.start, 29000)
        session.setSpeed(0.5)
        session.toggle()
        try await waitFor { session.playing && session.position >= 30100 }
        XCTAssertEqual(session.engine?.speed, 0.5)
        session.setSpeed(2)
        try await waitFor { session.position >= 32180 }
        XCTAssertTrue(session.active.isEmpty)
        session.pause()
        session.setOffset(0)
        session.seek(9000)
        try await waitFor { session.engine?.milliseconds == 9000 }
        XCTAssertEqual(session.active.first?.start, 0)
        XCTAssertFalse(session.playing)
    }

    @MainActor func testCopyAndDisableHistory() async throws {
        let url = fixture("av.mp4")
        let copied = try await readOffMain { try LocalFiles.video(url, copy: true) }
        let target = copied.access.url
        XCTAssertNotEqual(url, target)
        let relative = try XCTUnwrap(copied.ref.relative)
        XCTAssertEqual(target, LocalFiles.copies.appendingPathComponent(relative))
        defer { try? FileManager.default.removeItem(at: target) }
        XCTAssertEqual(try Data(contentsOf: url), try Data(contentsOf: target))
        XCTAssertTrue(try LocalFiles.localCopies().contains { $0.lastPathComponent == relative })
        XCTAssertEqual(try LocalFiles.copies.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        let prefs = try preferences()
        prefs.history = false
        let db = Library(inMemory: true)
        let session = Session(prefs, db)
        defer { session.close() }
        session.open(try copied.ref.resolve())
        try await waitFor { session.playing && session.position > 0 }
        XCTAssertEqual(session.entry?.video.name, url.lastPathComponent)
        session.pause()
        session.close()
        XCTAssertTrue(db.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor func testCueRepeatLoopAndNativeEndRestart() async throws {
        let dir = try scratchDirectory()
        let srt = dir.appendingPathComponent("short-cues.srt")
        let content = """
        1
        00:00:01,000 --> 00:00:02,200
        第一句复读测试

        2
        00:00:04,000 --> 00:00:08,000
        第二句不应进入
        """
        try Data(content.utf8).write(to: srt)

        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(fixture("av.mp4"))
        try await waitFor { session.playing && session.duration > 34_000 }
        session.pause()
        session.loadText(url: srt)
        try await waitFor { session.enabled && session.timeline?.cues.count == 2 }
        let firstCue = try XCTUnwrap(session.timeline?.cues.first)

        session.seek(1200)
        try await waitFor { abs((session.engine?.milliseconds ?? -1) - 1200) <= 250 && session.active.contains(firstCue) }

        session.toggleCueRepeat()
        XCTAssertTrue(session.isRepeatingCue)
        // Paused state keeps cue repeat without auto-playing.
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(session.playing)
        XCTAssertTrue(session.isRepeatingCue)

        session.toggle()
        try await waitFor { session.playing }
        // Play well past the 2.2s boundary; media time must loop back inside the first cue.
        try await Task.sleep(for: .milliseconds(2200))
        XCTAssertTrue(session.isRepeatingCue)
        XCTAssertTrue(session.playing)
        XCTAssertLessThan(session.engine?.milliseconds ?? 99_999, 3200)

        session.toggleCueRepeat()
        XCTAssertFalse(session.isRepeatingCue)

        // Whole-video looping restarts cleanly at end of native playback.
        session.looping = true
        session.seek(session.duration - 700)
        try await waitFor { (session.engine?.milliseconds ?? 0) >= session.duration - 1000 }
        try await waitFor { session.playing && (session.engine?.milliseconds ?? 99_999) < 4000 }
        XCTAssertEqual(session.phase, .playing)

        // Sleep timer .endOfVideo takes precedence over looping.
        session.setSleepTimer(.endOfVideo)
        session.seek(session.duration - 700)
        try await waitFor { session.phase == .ended }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(session.phase, .ended)
        XCTAssertEqual(session.sleepTimer, .off)
        XCTAssertFalse(session.playing)
    }

    func testAutoMatchNoMatchReturnsNilWithoutError() throws {
        let dir = try scratchDirectory()
        let folder = try LocalFiles.folder(dir)
        let result = try LocalFiles.autoMatch(folder, video: "unmatched.mp4")
        XCTAssertNil(result.match)
        XCTAssertNil(result.refreshedFolder)
    }

    @MainActor func testBackgroundDeactivatesAndForegroundResumesCleanly() async throws {
        let session = Session(try preferences(), Library(inMemory: true))
        defer { session.close() }
        session.open(fixture("av.mp4"))
        try await waitFor { session.playing && session.position > 0 }
        session.suspendForBackground()
        XCTAssertFalse(session.playing)
        session.resumeFromForeground()
        XCTAssertFalse(session.playing)
        session.toggle()
        try await waitFor { session.playing }
    }
}
