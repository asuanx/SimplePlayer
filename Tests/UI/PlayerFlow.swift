import XCTest

final class PlayerFlow: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func launch(_ name: String? = nil, force: Bool = false) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SYNTHETIC_UI"] = "1"
        app.launchEnvironment["SYNTHETIC_VIDEO"] = name
        app.launchEnvironment["FORCE_VLC"] = force ? "1" : "0"
        app.launch()
        if name != nil {
            // Start the timed fixture only after XCTest has attached to the app.
            let open = app.buttons["openFixture"]
            XCTAssertTrue(open.waitForExistence(timeout: 12))
            open.tap()
        }
        return app
    }

    @MainActor func testSettings() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chooseVideo"].exists)
        capture("ui.home")
        try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .textClipped])
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        capture("ui.settings")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["播放器"].waitForExistence(timeout: 5))
    }

    @MainActor func testNative() { exercise("av.mp4") }
    @MainActor func testCompatible() { exercise("av.mkv", force: true) }
    @MainActor func testHEVC() { exercise("hevc.mov") }
    @MainActor func testAVI() { exercise("legacy.avi") }

    @MainActor private func exercise(_ name: String, force: Bool = false) {
        let app = launch(name, force: force)
        let first = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "中文字幕测试")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.contains("TEST 123"))
        capture(name + "-intro")
        // Let all four fixtures play through the entire blank interval.
        // A slow XCTest wait for a menu must not skip the short second cue.
        XCTAssertTrue(first.waitForNonExistence(timeout: 21))
        XCTAssertFalse(app.staticTexts["caption"].exists)
        let later = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "你忘了今天是什么日子吗？")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 33))
        capture(name + "-29")
        XCTAssertTrue(later.waitForNonExistence(timeout: 7))
        XCTAssertFalse(app.staticTexts["caption"].exists)
    }

    @MainActor func testPausedAVIAdjustmentJumps() async throws {
        // Use the automatic fallback path and pause before invoking a menu.
        // Assert the real media position, independently of the caption timer.
        let app = launch("legacy.avi")
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 18))
        let toggle = pauseCompatible(app)
        let timeline = app.sliders["compatTimeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        // Read the same elapsed time that the slider reports to VoiceOver.
        @MainActor func elapsed() throws -> Int {
            let value = try XCTUnwrap(timeline.value as? String)
            let time = try XCTUnwrap(value.components(separatedBy: "，").first)
            let parts = time.split(separator: ":").compactMap { Int($0) }
            XCTAssertEqual(parts.count, 2)
            return parts.reduce(0) { $0 * 60 + $1 }
        }
        let initial = try elapsed()
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(try elapsed(), initial, accuracy: 1)
        XCTAssertTrue((0..<15).contains(initial))
        XCTAssertTrue(app.staticTexts["caption"].exists)
        capture("ui.avi-paused")
        for (action, target) in [("adjustForward10", initial + 10), ("adjustBack10", initial)] {
            openAdjustments(app)
            let button = app.buttons[action]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            app.buttons["完成"].tap()
            XCTAssertTrue(app.navigationBars["播放调节"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(timeline.waitForExistence(timeout: 5))
            let actual = try elapsed()
            capture(action == "adjustForward10" ? "ui.avi-forward" : "ui.avi-back")
            XCTAssertEqual(actual, target, accuracy: 1)
            XCTAssertEqual(app.staticTexts["caption"].exists, actual < 15)
        }
        XCTAssertTrue(app.staticTexts["caption"].exists)
        // XCTest performs a physical drag, which is not an exact time seek.
        // Verify that dragging to the middle lands in the 15–29 s quiet gap.
        timeline.adjust(toNormalizedSliderPosition: 0.50)
        XCTAssertTrue(app.staticTexts["caption"].waitForNonExistence(timeout: 5))
        let middle = try elapsed()
        XCTAssertTrue((15..<29).contains(middle), "Unexpected AVI time \(middle)")
        try await Task.sleep(for: .seconds(4))
        capture("ui.avi-scrub")
        XCTAssertEqual(try elapsed(), middle, accuracy: 1)
        XCTAssertFalse(app.staticTexts["caption"].exists)
        // Wait past the running seek deadline, then read the decoder's
        // advancing position and preserve its burned-in clock for comparison.
        toggle.tap()
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 9))
        tapPicture(app)
        XCTAssertTrue(timeline.waitForExistence(timeout: 4))
        capture("ui.avi-resumed")
        let advanced = try elapsed()
        XCTAssertGreaterThanOrEqual(advanced, middle + 2)
        XCTAssertLessThanOrEqual(advanced, middle + 11)
    }

    @MainActor private func openAdjustments(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["playbackMenu"].waitForExistence(timeout: 4))
        app.buttons["playbackMenu"].tap()
        XCTAssertTrue(app.buttons["播放调节"].waitForExistence(timeout: 4))
        app.buttons["播放调节"].tap()
        XCTAssertTrue(app.navigationBars["播放调节"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["brightness"].waitForExistence(timeout: 5))
    }

    @MainActor private func scene(_ name: String, force: Bool = false) -> XCUIApplication {
        let app = launch(name, force: force)
        let caption = app.staticTexts["caption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 18))
        XCTAssertTrue(caption.label.contains("天亮时"))
        return app
    }

    @MainActor private func tapPicture(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.27, dy: 0.44)).tap()
    }

    @MainActor @discardableResult private func pauseCompatible(_ app: XCUIApplication) -> XCUIElement {
        let toggle = app.buttons["compatPlay"]
        // Reveal a fresh set of controls instead of racing the original four-second deadline.
        if toggle.waitForNonExistence(timeout: 6) {
            tapPicture(app)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 4))
        toggle.tap()
        let paused = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "compatPlay", "播放")).firstMatch
        XCTAssertTrue(paused.waitForExistence(timeout: 5))
        return toggle
    }

    @MainActor func testReference() async throws {
        let app = launch("av.mp4")
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 15))
        try await Task.sleep(for: .seconds(4))
        XCTAssertTrue(app.staticTexts["caption"].label.contains("TEST 123"))
        capture("ui.reference")
    }

    @MainActor func testPictureFill() async throws {
        let app = scene("First Light.mp4")
        try await Task.sleep(for: .seconds(4))
        app.buttons["playbackMenu"].tap()
        let fill = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "填充画面")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 4))
        capture("ui.playback-menu")
        fill.tap()
        try await Task.sleep(for: .milliseconds(600))
        capture("ui.fill")
        XCTAssertTrue(app.buttons["captionsMenu"].exists)
        XCTAssertTrue(app.staticTexts["caption"].exists)
        app.buttons["playbackMenu"].tap()
        XCTAssertTrue(fill.waitForExistence(timeout: 4))
        fill.tap()
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 5))
    }

    @MainActor func testReturnToLibrary() {
        let app = scene("First Light.mp4")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["播放器"].waitForExistence(timeout: 6))
        let history = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "First Light.mp4")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        capture("ui.history")
        history.tap()
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 12))
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.swipeLeft()
        XCTAssertTrue(app.buttons["移除"].waitForExistence(timeout: 3))
        app.buttons["移除"].tap()
        XCTAssertTrue(app.buttons["chooseVideo"].waitForExistence(timeout: 4))
    }

    @MainActor func testNativeScenery() async throws {
        let app = scene("First Light.mp4")
        defer { XCUIDevice.shared.orientation = .portrait }
        try await Task.sleep(for: .seconds(4))
        XCTAssertFalse(app.otherElements["captionReceipt"].exists)
        XCTAssertFalse(app.sliders["brightness"].exists)
        let textFrame = app.staticTexts["caption"].frame
        XCTAssertGreaterThan(textFrame.minY, app.frame.midY + app.frame.width * 9 / 32)
        XCTAssertLessThan(textFrame.maxY, app.frame.maxY - 42)
        capture("ui.wide")
        tapPicture(app)
        try await Task.sleep(for: .milliseconds(600))
        capture("ui.native-controls")
        XCTAssertTrue(app.buttons["进入全屏幕"].exists)
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .seconds(4))
        XCTAssertTrue(app.staticTexts["caption"].exists)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("ui.native-landscape")
    }

    @MainActor func testNativeFullscreen() async throws {
        let app = scene("First Light.mp4")
        defer { XCUIDevice.shared.orientation = .portrait }
        let enter = app.buttons["进入全屏幕"]
        if !enter.exists { tapPicture(app) }
        XCTAssertTrue(enter.waitForExistence(timeout: 3))
        enter.tap()
        try await Task.sleep(for: .seconds(1))
        XCUIDevice.shared.orientation = .landscapeLeft
        try await Task.sleep(for: .seconds(4))
        capture("ui.native-fullscreen")
        XCTAssertTrue(app.staticTexts["caption"].exists)
        let exit = app.buttons.matching(NSPredicate(format: "label IN %@",
            ["退出全屏幕", "退出全屏", "完成", "关闭", "关闭全屏幕", "Exit Full Screen"])).firstMatch
        if !exit.exists { tapPicture(app) }
        try await Task.sleep(for: .milliseconds(550))
        capture("ui.native-full-controls")
        let names = app.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(exit.exists, "AVKit controls \(names)")
        exit.tap()
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["caption"].exists)
    }

    @MainActor private func openCaptionSettings(_ app: XCUIApplication, photos: Bool) async throws {
        // Wait for the 3.5 s import receipt, then tap the settled menu item.
        try await Task.sleep(for: .seconds(4))
        if photos { capture("ui.portrait") }
        app.buttons["captionsMenu"].tap()
        let edit = app.buttons["同步和样式"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        if photos { capture("ui.caption-menu") }
        edit.tap()
        XCTAssertTrue(app.navigationBars["同步和样式"].waitForExistence(timeout: 5))
    }

    @MainActor func testPortraitScenery() async throws {
        let app = scene("Daybreak.mp4")
        try await openCaptionSettings(app, photos: true)
        capture("ui.caption-settings")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["同步和样式"].waitForNonExistence(timeout: 4))
        openAdjustments(app)
        capture("ui.adjustments")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["playbackMenu"].waitForExistence(timeout: 5))
    }

    @MainActor func testCaptionEditor() async throws {
        let app = scene("Daybreak.mp4")
        try await openCaptionSettings(app, photos: false)
        let input = app.textFields["offsetInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("-1000")
        app.buttons["应用偏移"].tap()
        XCTAssertEqual(input.value as? String, "-1000")
        app.buttons["归零"].tap()
        XCTAssertEqual(input.value as? String, "0")
        let edit = app.buttons["openCaptionStyle"]
        if !edit.isHittable { app.swipeUp() }
        XCTAssertTrue(edit.waitForExistence(timeout: 4))
        edit.tap()
        XCTAssertTrue(app.navigationBars["字幕样式"].waitForExistence(timeout: 5))
        let opacity = app.sliders["captionOpacity"]
        if !opacity.isHittable { app.swipeUp() }
        XCTAssertTrue(opacity.waitForExistence(timeout: 5))
        let original = opacity.normalizedSliderPosition
        opacity.adjust(toNormalizedSliderPosition: 0.55)
        XCTAssertEqual(opacity.normalizedSliderPosition, 0.55, accuracy: 0.08)
        capture("ui.caption-style")
        opacity.adjust(toNormalizedSliderPosition: original)
        XCTAssertEqual(opacity.normalizedSliderPosition, original, accuracy: 0.08)
    }

    @MainActor func testCompatibleScenery() async throws {
        let app = scene("First Light.mkv", force: true)
        defer { XCUIDevice.shared.orientation = .portrait }
        let toggle = pauseCompatible(app)
        try await Task.sleep(for: .seconds(4))
        XCTAssertTrue(app.sliders["compatTimeline"].exists)
        capture("ui.compat-controls")
        app.buttons["compatFullscreen"].tap()
        XCUIDevice.shared.orientation = .landscapeRight
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(app.buttons["captionsMenu"].exists)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        capture("ui.compat-fullscreen")
        toggle.tap()
        try await Task.sleep(for: .seconds(5))
        XCTAssertFalse(toggle.exists)
        XCTAssertTrue(app.staticTexts["caption"].exists)
        capture("ui.compat-clean")
        tapPicture(app)
        try await Task.sleep(for: .milliseconds(600))
        capture("ui.compat-revealed")
        XCTAssertTrue(app.buttons["compatFullscreen"].waitForExistence(timeout: 3))
        app.buttons["compatFullscreen"].tap()
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
    }

    @MainActor func testCompatibleScrubAndGesture() {
        let app = scene("First Light.mkv", force: true)
        pauseCompatible(app)
        let timeline = app.sliders["compatTimeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 4))
        timeline.adjust(toNormalizedSliderPosition: 0.75)
        let later = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "第一缕阳光")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 6))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.48)).doubleTap()
        let earlier = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "天亮时")).firstMatch
        XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        XCTAssertFalse(later.exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.48)).doubleTap()
        XCTAssertTrue(later.waitForExistence(timeout: 6))
    }

    @MainActor func testSubtitlePickerCancellation() {
        let app = scene("Daybreak.mp4")
        // Exercise two real menu actions. Never choose or copy a personal file.
        app.buttons["captionsMenu"].tap()
        XCTAssertTrue(app.buttons["更换字幕"].waitForExistence(timeout: 3))
        app.buttons["更换字幕"].tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@",
            ["取消", "关闭", "Cancel", "Close"])).firstMatch
        if cancel.waitForExistence(timeout: 3) {
            cancel.tap()
        } else {
            // Files can present a sheet with only a drag indicator.
            let tabs = app.tabBars.firstMatch
            XCTAssertTrue(tabs.waitForExistence(timeout: 6))
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
            top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)))
            XCTAssertTrue(tabs.waitForNonExistence(timeout: 6))
        }
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
        let text = app.staticTexts["caption"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(text.label.contains("天亮时"))
    }

    @MainActor func testCaptionToggleAndRestore() {
        let app = scene("Daybreak.mp4")
        let menu = app.buttons["captionsMenu"]
        let text = app.staticTexts["caption"]
        menu.tap()
        app.buttons["关闭字幕"].tap()
        XCTAssertTrue(text.waitForNonExistence(timeout: 4))
        menu.tap()
        XCTAssertTrue(app.buttons["启用字幕"].waitForExistence(timeout: 3))
        app.buttons["启用字幕"].tap()
        XCTAssertTrue(text.waitForExistence(timeout: 4))
    }

    @MainActor func testDamaged() {
        let app = launch("broken.mp4")
        XCTAssertTrue(app.alerts["无法播放"].waitForExistence(timeout: 12))
        app.alerts.buttons["取消"].tap()
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
