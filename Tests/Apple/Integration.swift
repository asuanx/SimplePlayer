import XCTest
import AVFoundation
import UIKit
import MediaPlayer
import SwiftData
@testable import SimplePlayer

final class Integration: XCTestCase {
    @MainActor private func isolatedPreferences() throws -> Preferences {
        let domain = "SimplePlayer.Tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: domain) }
        return Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))
    }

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
        let player = Session(try isolatedPreferences(), db)
        defer { player.close() }
        let firstOpen = player.openEvent
        player.open(sample)
        XCTAssertNotEqual(player.openEvent, firstOpen)
        for _ in 0..<300 where player.position < 300 && player.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        weak var detachedLayer: AVPlayerLayer?
        do {
            let native = try XCTUnwrap(player.engine as? NativeEngine)
            let surfaceLayer = try XCTUnwrap(native.surface.layer as? AVPlayerLayer)
            detachedLayer = surfaceLayer
            XCTAssertTrue(surfaceLayer.player === native.player)
            XCTAssertEqual(surfaceLayer.videoGravity, .resizeAspect)
            let initialFit = try XCTUnwrap(native.fittedSize)
            XCTAssertGreaterThan(initialFit.width, 0)
            XCTAssertGreaterThan(initialFit.height, 0)
            var geometryCalls = 0
            let priorGeometry = native.onGeometryChange
            native.onGeometryChange = {
                geometryCalls += 1
                priorGeometry?()
            }
            player.fill = true
            XCTAssertEqual(surfaceLayer.videoGravity, .resizeAspectFill)
            XCTAssertNil(native.fittedSize)
            XCTAssertGreaterThanOrEqual(geometryCalls, 1)
            player.fill = false
            XCTAssertEqual(surfaceLayer.videoGravity, .resizeAspect)
            let restoredFit = try XCTUnwrap(native.fittedSize)
            XCTAssertGreaterThan(restoredFit.width, 0)
            XCTAssertGreaterThan(restoredFit.height, 0)
            native.onGeometryChange = priorGeometry
        }
        XCTAssertNotNil(player.mediaDetails)
        XCTAssertGreaterThan(player.mediaDetails?.width ?? 0, 0)
        XCTAssertGreaterThan(player.mediaDetails?.height ?? 0, 0)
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
        XCTAssertNil(detachedLayer?.player)
        XCTAssertTrue(released())
        XCTAssertEqual(db.entries.first?.offset, -1000)
        XCTAssertNil(player.engine)
        XCTAssertEqual(player.phase, .idle)
    }

    @MainActor func testFailedImportKeepsPrevious() async throws {
        let session = Session(try isolatedPreferences(), Library(inMemory: true))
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
        let withControlsMaxY = caption.frame.maxY
        overlay.controls = 0
        overlay.layoutIfNeeded()
        XCTAssertTrue(overlay.bounds.contains(caption.frame))
        XCTAssertGreaterThan(caption.frame.maxY, withControlsMaxY + 40)
        XCTAssertGreaterThan(caption.frame.maxY, overlay.bounds.maxY - 22)
        let landscapeAutoNoControls = caption.frame
        var manualStyle = CaptionStyle()
        manualStyle.elevation = 0.35
        overlay.update([scene], manualStyle, .automatic)
        overlay.layoutIfNeeded()
        let landscapeManualNoControls = caption.frame
        XCTAssertTrue(overlay.bounds.contains(landscapeManualNoControls))
        XCTAssertLessThan(landscapeManualNoControls.minY, landscapeAutoNoControls.minY - 40)
        overlay.setNeedsLayout()
        overlay.layoutIfNeeded()
        XCTAssertEqual(caption.frame, landscapeManualNoControls)
        overlay.frame = CGRect(x: 0, y: 0, width: 402, height: 730)
        overlay.picture = { _ in CGRect(x: 0, y: 252, width: 402, height: 226) }
        overlay.update([scene], CaptionStyle(), .automatic)
        overlay.layoutIfNeeded()
        XCTAssertGreaterThan(caption.frame.minY, 478)
        XCTAssertTrue(overlay.bounds.contains(caption.frame))
        overlay.frame = CGRect(x: 0, y: 0, width: 812, height: 320)
        overlay.picture = { $0.bounds }
        overlay.controls = 66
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
        let session = Session(try isolatedPreferences(), Library(inMemory: true))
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
        let session = Session(try isolatedPreferences(), Library(inMemory: true))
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
        XCTAssertEqual(session.sleepRemainingMinutes, 15)
        session.setSleepTimer(.off)
        XCTAssertNil(session.sleepDeadline)
        XCTAssertNil(session.sleepRemainingMinutes)
    }

    @MainActor func testSpeedBoostCueNavigationAndPreferences() async throws {
        let domain = "SimplePlayer.Tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let prefs = Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))
        prefs.skipInterval = 15
        XCTAssertEqual(prefs.skipInterval, 15)
        prefs.skipInterval = 99
        XCTAssertEqual(prefs.skipInterval, 10)
        prefs.skipInterval = 15
        XCTAssertEqual(prefs.skipInterval, 15)
        prefs.longPressSpeed = 2.5
        XCTAssertEqual(prefs.longPressSpeed, 2.5)
        prefs.showRemainingTime = true
        XCTAssertTrue(prefs.showRemainingTime)

        let folder = Bundle.main.bundleURL.appendingPathComponent("Generated")
        let session = Session(prefs, Library(inMemory: true))
        defer { session.close() }
        session.open(folder.appendingPathComponent("First Light.mp4"))
        for _ in 0..<200 where (!session.playing || session.position == 0) && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(session.playing)
        XCTAssertEqual(session.skipIntervalMs, 15000)
        XCTAssertNotNil(session.mediaInfoSummary)

        session.setSpeed(1.25)
        session.beginSpeedBoost()
        XCTAssertTrue(session.isSpeedBoosted)
        XCTAssertEqual(session.boostedRate, 2.5)
        XCTAssertEqual(session.engine?.speed ?? 0, 2.5, accuracy: 0.01)
        session.endSpeedBoost()
        XCTAssertFalse(session.isSpeedBoosted)
        XCTAssertEqual(session.rate, 1.25, accuracy: 0.01)
        XCTAssertEqual(session.engine?.speed ?? 0, 1.25, accuracy: 0.01)

        // Pausing during boost must automatically restore the previous speed.
        session.beginSpeedBoost()
        XCTAssertTrue(session.isSpeedBoosted)
        session.pause()
        XCTAssertFalse(session.isSpeedBoosted)
        XCTAssertEqual(session.rate, 1.25, accuracy: 0.01)

        session.loadText(url: folder.appendingPathComponent("Lake.srt"))
        for _ in 0..<160 where session.reading { try await Task.sleep(for: .milliseconds(25)) }
        let cues = try XCTUnwrap(session.timeline?.cues)
        XCTAssertEqual(cues.count, 2)
        let firstCue = try XCTUnwrap(cues.first)
        let secondCue = try XCTUnwrap(cues.dropFirst().first)

        session.seek(500)
        for _ in 0..<120 where abs((session.engine?.milliseconds ?? -1) - 500) > 250 || !session.active.contains(firstCue) {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(session.engine?.milliseconds ?? -1, 500, accuracy: 250)
        XCTAssertEqual(session.displayPosition, 500, accuracy: 250)
        XCTAssertTrue(session.active.contains(firstCue))
        XCTAssertTrue(session.hasNextCue)

        session.jumpToNextCaption()
        for _ in 0..<120 where abs((session.engine?.milliseconds ?? -1) - secondCue.start) > 250 || !session.active.contains(secondCue) {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(session.engine?.milliseconds ?? -1, secondCue.start, accuracy: 250)
        XCTAssertEqual(session.displayPosition, secondCue.start, accuracy: 250)
        XCTAssertTrue(session.active.contains(secondCue))
        XCTAssertTrue(session.hasPreviousCue)
        XCTAssertFalse(session.hasNextCue)

        session.jumpToPreviousCaption()
        for _ in 0..<120 where abs((session.engine?.milliseconds ?? -1) - firstCue.start) > 250 || !session.active.contains(firstCue) {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(session.engine?.milliseconds ?? -1, firstCue.start, accuracy: 250)
        XCTAssertEqual(session.displayPosition, firstCue.start, accuracy: 250)
        XCTAssertTrue(session.active.contains(firstCue))
        XCTAssertTrue(session.hasNextCue)

        // Cue repeat lifecycle: preserved while paused, cancelled by offset/subtitle/seek changes.
        session.toggleCueRepeat()
        XCTAssertTrue(session.isRepeatingCue)
        session.pause()
        XCTAssertTrue(session.isRepeatingCue)
        XCTAssertFalse(session.playing)
        session.setOffset(100)
        XCTAssertFalse(session.isRepeatingCue)
        session.setOffset(0)
        for _ in 0..<80 where !session.active.contains(firstCue) {
            try await Task.sleep(for: .milliseconds(25))
        }
        session.toggleCueRepeat()
        XCTAssertTrue(session.isRepeatingCue)
        session.toggleSubtitle()
        XCTAssertFalse(session.isRepeatingCue)
        session.toggleSubtitle()
        for _ in 0..<80 where !session.active.contains(firstCue) {
            try await Task.sleep(for: .milliseconds(25))
        }
        session.toggleCueRepeat()
        XCTAssertTrue(session.isRepeatingCue)
        session.seek(1000)
        XCTAssertFalse(session.isRepeatingCue)
    }

    @MainActor func testHistorySortOrderAndLoadingMetadataSafety() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("order.store")

        let aURL = dir.appendingPathComponent("a.mp4")
        let bURL = dir.appendingPathComponent("b.mp4")
        try Data("stub-a".utf8).write(to: aURL)
        try Data("stub-b".utf8).write(to: bURL)

        let db = Library(config: ModelConfiguration(url: store, cloudKitDatabase: .none))
        var older = Entry(video: try FileRef.make(aURL))
        older.position = 12_000
        older.duration = 40_000
        older.updated = Date(timeIntervalSince1970: 1_000)
        var newer = Entry(video: try FileRef.make(bURL))
        newer.position = 5_000
        newer.duration = 40_000
        newer.updated = Date(timeIntervalSince1970: 2_000)
        db.save(older)
        db.save(newer)
        XCTAssertEqual(db.entries.map(\.id), [newer.id, older.id])

        // setFinished must preserve updated ordering in memory and after disk reload.
        db.setFinished(older.id, finished: true)
        XCTAssertEqual(db.entries.map(\.id), [newer.id, older.id])
        let reloaded = Library(config: ModelConfiguration(url: store, cloudKitDatabase: .none))
        XCTAssertEqual(reloaded.entries.map(\.id), [newer.id, older.id])
        XCTAssertEqual(reloaded.entries.first(where: { $0.id == older.id })?.finished, true)

        // Opening a broken/failed video with fromStart must not wipe prior progress
        // or insert a brand-new broken item into history.
        let broken = Bundle.main.bundleURL.appendingPathComponent("Generated/broken.mp4")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: broken.path), "Use Scripts/test.sh to include synthetic fixtures")
        let domain = "SimplePlayer.Tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let prefs = Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))

        let session = Session(prefs, reloaded)
        defer { session.close() }
        let preserved = try XCTUnwrap(reloaded.entries.first(where: { $0.id == newer.id }))
        session.open(broken, restore: preserved, fromStart: true)
        for _ in 0..<120 where session.phase != .failed {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(session.phase, .failed)
        let afterFail = try XCTUnwrap(reloaded.entries.first(where: { $0.id == newer.id }))
        XCTAssertEqual(afterFail.position, 5_000)
        XCTAssertFalse(afterFail.finished)

        let countBefore = reloaded.entries.count
        session.open(broken)
        for _ in 0..<120 where session.phase != .failed {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(reloaded.entries.count, countBefore)
    }

    @MainActor func testBackgroundSuspendsRemoteControlAndBlocksAutoplay() async throws {
        let sample = Bundle.main.bundleURL.appendingPathComponent("Generated/First Light.mp4")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sample.path), "Use Scripts/test.sh to include synthetic fixtures")
        let domain = "SimplePlayer.Tests." + UUID().uuidString
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let prefs = Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))
        let session = Session(prefs, Library(inMemory: true))
        defer { session.close() }

        session.open(sample)
        for _ in 0..<200 where (!session.playing || session.position == 0) && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(session.playing)

        session.suspendForBackground()
        XCTAssertFalse(session.playing)
        XCTAssertNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)

        // While suspended/locked, playback commands must not start playback.
        session.toggle()
        XCTAssertFalse(session.playing)

        // Returning to foreground restores eligibility without auto-playing.
        session.resumeFromForeground()
        XCTAssertFalse(session.playing)
        XCTAssertNotNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)
    }

    @MainActor func testMKVAutoFallbackWithoutForceVLC() async throws {
        let sample = Bundle.main.bundleURL.appendingPathComponent("Generated/av.mkv")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sample.path), "Use Scripts/test.sh to include synthetic fixtures")
        let prefs = try isolatedPreferences()
        let session = Session(prefs, Library(inMemory: true))
        defer { session.close() }
        session.open(sample, forceVLC: false)
        for _ in 0..<200 where session.engine == nil && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(session.engine is CompatibleEngine)
        XCTAssertNotEqual(session.phase, .failed)
        XCTAssertTrue(session.supportsAudioDelay)
        session.setAudioDelay(9999)
        XCTAssertEqual(session.audioDelayMs, 5000)
        session.setAudioDelay(-9999)
        XCTAssertEqual(session.audioDelayMs, -5000)
        session.setAudioDelay(0)
        session.fill = true
        XCTAssertNil(session.engine?.fittedSize)
        session.fill = false
        XCTAssertNotNil(session.engine?.fittedSize)
        let released = { [weak engine = session.engine] in engine == nil }
        session.close()
        XCTAssertTrue(released())
    }

    @MainActor func testCorruptWatchRowPreservesValidEntriesAndPerVideoSettings() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("resilient.store")
        let video = dir.appendingPathComponent("clip.mp4")
        try Data("stub".utf8).write(to: video)

        let config = ModelConfiguration(url: store, cloudKitDatabase: .none)
        let container = try ModelContainer(for: Watch.self, EncodingChoice.self, configurations: config)
        let rawContext = ModelContext(container)
        let valid = Entry(video: try FileRef.make(video))
        rawContext.insert(Watch(id: valid.id, data: try JSONEncoder().encode(valid)))
        rawContext.insert(Watch(id: UUID(), data: Data("not-json".utf8)))
        try rawContext.save()

        let db = Library(config: config)
        XCTAssertFalse(db.failed)
        XCTAssertEqual(db.entries.map(\.id), [valid.id])

        // Style presets preserve non-color/stroke fields and round-trip via matching(_:).
        var style = CaptionStyle()
        style.size = 28
        style.spacing = 6
        style.elevation = 0.25
        style.mode = .chineseFirst
        XCTAssertEqual(CaptionStylePreset.matching(style), .standard)
        CaptionStylePreset.cinemaYellow.apply(to: &style)
        XCTAssertEqual(CaptionStylePreset.matching(style), .cinemaYellow)
        XCTAssertEqual(style.size, 28)
        XCTAssertEqual(style.spacing, 6)
        XCTAssertEqual(style.elevation, 0.25)
        XCTAssertEqual(style.mode, .chineseFirst)

        // Per-video settings, subtitle alignment, and A-B loop lifecycle.
        let sample = Bundle.main.bundleURL.appendingPathComponent("Generated/First Light.mp4")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: sample.path), "Use Scripts/test.sh to include synthetic fixtures")
        let prefs = try isolatedPreferences()
        prefs.rate = 0.0
        XCTAssertEqual(prefs.rate, 0.5)
        prefs.rate = 1.0
        let memDB = Library(inMemory: true)
        let session = Session(prefs, memDB)
        defer { session.close() }
        session.open(sample)
        for _ in 0..<200 where (!session.playing || session.position == 0) && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        session.pause()
        session.setSpeed(1.5)
        session.fill = true
        XCTAssertTrue(session.canBoostSpeed)

        // A-B loop & cue alignment (manual seek preserves pending Point A, cancels active loop).
        session.seek(2000)
        for _ in 0..<100 where abs((session.engine?.milliseconds ?? -1) - 2000) > 250 {
            try await Task.sleep(for: .milliseconds(25))
        }
        session.setABPointA()
        let pointA = session.position
        XCTAssertEqual(session.abLoop, .pointA(pointA))
        session.seek(4000)
        XCTAssertEqual(session.abLoop, .pointA(pointA))
        for _ in 0..<100 where abs((session.engine?.milliseconds ?? -1) - 4000) > 250 {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(session.setABPointB())
        XCTAssertTrue(session.abLoop.isActive)
        session.seek(6000)
        XCTAssertEqual(session.abLoop, .off)
        for _ in 0..<100 where abs((session.engine?.milliseconds ?? -1) - 6000) > 250 {
            try await Task.sleep(for: .milliseconds(25))
        }
        session.setABPointA()
        XCTAssertTrue(session.abLoop.pointA != nil)
        session.clearABLoop()
        XCTAssertEqual(session.abLoop, .off)

        let srt = Bundle.main.bundleURL.appendingPathComponent("Generated/Lake.srt")
        session.loadText(url: srt)
        for _ in 0..<160 where session.reading { try await Task.sleep(for: .milliseconds(25)) }
        let cue = try XCTUnwrap(session.timeline?.cues.first)
        session.alignSubtitle(to: cue)
        XCTAssertEqual(session.offset, PlaybackRules.alignedSubtitleOffset(cueStart: cue.start, playbackPosition: session.position))
        session.setOffset(0)
        XCTAssertTrue(session.repeatCue(cue))
        XCTAssertTrue(session.isRepeatingCue)

        session.close()
        let saved = try XCTUnwrap(memDB.entries.first)
        XCTAssertEqual(saved.playbackRate, 1.5)
        XCTAssertEqual(saved.fillScreen, true)

        // Reopen honors saved playbackRate & fillScreen when rememberVideoSettings is true.
        session.open(restore: saved)
        for _ in 0..<200 where (!session.playing || session.position == 0) && session.phase != .failed {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(session.rate, 1.5, accuracy: 0.01)
        XCTAssertTrue(session.fill)
    }
}
