import XCTest

final class PlayerFlow: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func setPortrait() {
        if XCUIDevice.shared.orientation != .portrait {
            XCUIDevice.shared.orientation = .portrait
        }
    }

    @MainActor func launch(_ name: String? = nil, force: Bool = false) -> XCUIApplication {
        setPortrait()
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

    @MainActor func testNative() { exercise("av.mp4", captureReference: true) }
    @MainActor func testCompatible() { exercise("av.mkv", force: true) }
    @MainActor func testHEVC() { exercise("hevc.mov") }
    @MainActor func testAVI() { exercise("legacy.avi") }

    @MainActor private func exercise(_ name: String, force: Bool = false, captureReference: Bool = false) {
        let app = launch(name, force: force)
        let caption = app.staticTexts["caption"]
        let intro = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@", "caption", "中文字幕测试", "TEST 123")
        ).firstMatch
        let later = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "caption", "你忘了今天是什么日子吗？")
        ).firstMatch
        XCTAssertTrue(intro.waitForExistence(timeout: 30))
        capture(name + "-intro")
        if captureReference {
            waitForReceiptToClear(app)
            waitForControlsToHide(app)
            XCTAssertTrue(intro.exists)
            capture("ui.reference")
        }
        // Let all four fixtures play through the entire blank interval (15.0–29.0 s).
        // When we observe cue 1 actually end (~15.0–16.0 s), sleep cleanly until just before
        // cue 2 (29.000–31.180 s) so waitForExistence hits on its first poll without
        // repeated failed-poll debug-description stalls.
        let blankWaitStart = Date()
        XCTAssertTrue(caption.waitForNonExistence(timeout: 28))
        if Date().timeIntervalSince(blankWaitStart) >= 1.5 {
            Thread.sleep(forTimeInterval: 12.8)
        }
        XCTAssertTrue(later.waitForExistence(timeout: 36))
        capture(name + "-29")
        XCTAssertTrue(caption.waitForNonExistence(timeout: 7))
    }

    @MainActor private func ensureCompatibleControls(_ app: XCUIApplication) -> XCUIElement {
        let timeline = app.sliders["compatTimeline"]
        if !timeline.exists {
            tapPicture(app)
            XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        }
        return timeline
    }

    @MainActor private func revealFreshCompatibleControls(_ app: XCUIApplication) -> XCUIElement {
        let timeline = app.sliders["compatTimeline"]
        if timeline.exists {
            // Let existing controls auto-hide instead of tapping to hide, which can race
            // with auto-hide and double-toggle the freshly revealed controls off.
            _ = timeline.waitForNonExistence(timeout: 6)
        }
        if !timeline.exists {
            tapPicture(app)
            XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        }
        return timeline
    }

    @MainActor func testPausedAVIAdjustmentJumps() async throws {
        // Use the automatic fallback path and pause before seeking.
        // Assert the real media position, independently of the caption timer.
        let app = launch("legacy.avi")
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 18))
        _ = pauseCompatible(app)
        let timeline = ensureCompatibleControls(app)
        // Read the same elapsed time that the slider reports to VoiceOver.
        @MainActor func elapsed() throws -> Int {
            let activeTimeline = ensureCompatibleControls(app)
            let value = try XCTUnwrap(activeTimeline.value as? String)
            let time = try XCTUnwrap(value.components(separatedBy: "，").first)
            let parts = time.split(separator: ":").compactMap { Int($0) }
            XCTAssertEqual(parts.count, 2)
            return parts.reduce(0) { $0 * 60 + $1 }
        }
        var initial = try elapsed()
        if initial >= 15 {
            // On slow CI runners, launch and initial pause can cross 15 s; scrub back into cue 1 before measuring.
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.18)
            XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 5))
            initial = try elapsed()
        }
        // Controls now auto-hide even while paused; wait past idle and confirm hiding.
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 8))
        XCTAssertEqual(try elapsed(), initial, accuracy: 1)
        XCTAssertTrue((0..<15).contains(initial))
        XCTAssertTrue(app.staticTexts["caption"].exists)
        capture("ui.avi-paused")
        for (action, target) in [("forward10", initial + 10), ("back10", initial)] {
            tapControlButton(app, identifier: action, fresh: true)
            try await Task.sleep(for: .milliseconds(600))
            let actual = try elapsed()
            capture(action == "forward10" ? "ui.avi-forward" : "ui.avi-back")
            XCTAssertEqual(actual, target, accuracy: 1)
            XCTAssertEqual(app.staticTexts["caption"].exists, actual < 15)
        }
        XCTAssertTrue(app.staticTexts["caption"].exists)
        // XCTest performs a physical drag, which is not an exact time seek.
        // Verify that dragging to the middle lands in the 15–29 s quiet gap.
        ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.50)
        XCTAssertTrue(app.staticTexts["caption"].waitForNonExistence(timeout: 5))
        let middle = try elapsed()
        XCTAssertTrue((15..<29).contains(middle), "Unexpected AVI time \(middle)")
        try await Task.sleep(for: .seconds(4))
        _ = ensureCompatibleControls(app)
        capture("ui.avi-scrub")
        XCTAssertEqual(try elapsed(), middle, accuracy: 1)
        XCTAssertFalse(app.staticTexts["caption"].exists)
        // Wait past the running seek deadline, then read the decoder's
        // advancing position and preserve its burned-in clock for comparison.
        tapControlButton(app, identifier: "compatPlay", fresh: true)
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
        // Center-upper neutral target avoids the left/right 35% double-tap skip zones and transport bars.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.36)).tap()
    }

    @MainActor private func waitForReceiptToClear(_ app: XCUIApplication) {
        let receipt = app.descendants(matching: .any)["captionReceipt"]
        _ = receipt.waitForExistence(timeout: 1.5)
        XCTAssertTrue(receipt.waitForNonExistence(timeout: 6))
    }

    @MainActor private func waitForControlsToHide(_ app: XCUIApplication) {
        let timeline = app.sliders["compatTimeline"]
        if timeline.exists {
            XCTAssertTrue(timeline.waitForNonExistence(timeout: 7))
        }
    }

    @MainActor private func tapNavigationBack(_ app: XCUIApplication) {
        let navBar = app.navigationBars.firstMatch
        let namedBack = navBar.buttons.matching(
            NSPredicate(format: "label IN %@", ["播放器", "返回", "Back"])
        ).firstMatch
        if namedBack.waitForExistence(timeout: 3) {
            namedBack.tap()
            return
        }
        let fallback = navBar.buttons.matching(
            NSPredicate(format: "NOT (identifier IN %@)", ["captionsMenu", "playbackMenu"])
        ).firstMatch
        XCTAssertTrue(fallback.waitForExistence(timeout: 3))
        fallback.tap()
    }

    @MainActor private func waitForOrientation(_ app: XCUIApplication, landscape: Bool) async throws {
        for _ in 0..<20 {
            let wide = app.frame.width > app.frame.height
            if wide == landscape { return }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    @MainActor @discardableResult private func tapControlButton(_ app: XCUIApplication,
                                                                identifier: String,
                                                                fresh: Bool = false) -> Bool {
        let button = app.buttons[identifier]
        for _ in 0..<3 {
            if fresh && button.exists {
                _ = button.waitForNonExistence(timeout: 6)
            }
            if !button.exists {
                tapPicture(app)
                guard button.waitForExistence(timeout: 5) else { continue }
            }
            let frame = button.frame
            guard !frame.isEmpty else { continue }
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
                .tap()
            return true
        }
        XCTFail("Failed to tap auto-hiding control \(identifier)")
        return false
    }

    @MainActor @discardableResult private func pauseCompatible(_ app: XCUIApplication) -> XCUIElement {
        let toggle = app.buttons["compatPlay"]
        let paused = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "compatPlay", "播放")).firstMatch
        for attempt in 0..<3 {
            if attempt == 0 && toggle.exists {
                // If controls are already up near the end of their 4 s window, let them auto-hide
                // once so we reveal a fresh 4 s window directly on compatPlay.
                _ = toggle.waitForNonExistence(timeout: 6)
            }
            if !toggle.exists {
                tapPicture(app)
                guard toggle.waitForExistence(timeout: 5) else { continue }
            }
            if attempt > 0 && paused.exists { return toggle }
            let frame = toggle.frame
            guard !frame.isEmpty else { continue }
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
                .tap()
            if paused.waitForExistence(timeout: 3) { return toggle }
            if !toggle.exists {
                // Controls may have auto-hidden during tap's post-event idle wait even though pause succeeded.
                tapPicture(app)
                if paused.waitForExistence(timeout: 4) { return toggle }
            }
        }
        XCTFail("Failed to pause compatible player")
        return toggle
    }

    @MainActor private func assertSameFrame(_ actual: CGRect, _ expected: CGRect,
                                            tolerance: CGFloat = 1.5,
                                            _ message: String = "",
                                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: tolerance, "\(message) minX", file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: tolerance, "\(message) minY", file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: tolerance, "\(message) width", file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: tolerance, "\(message) height", file: file, line: line)
    }

    @MainActor private func scrollDrawer(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.78))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.91, dy: 0.24)))
    }

    @MainActor func testNativeScenery() async throws {
        let app = scene("First Light.mp4")
        defer { setPortrait() }
        waitForReceiptToClear(app)
        XCTAssertFalse(app.sliders["brightness"].exists)
        let stage = app.otherElements["playerStage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 4))
        waitForControlsToHide(app)
        let caption = app.staticTexts["caption"]
        XCTAssertTrue(caption.exists)
        let textFrame = caption.frame
        let portraitStageFrame = stage.frame
        let portraitCueLabel = caption.label
        XCTAssertGreaterThan(textFrame.minY, app.frame.midY + app.frame.width * 9 / 32)
        XCTAssertLessThanOrEqual(textFrame.maxY, app.frame.maxY)
        XCTAssertLessThanOrEqual(textFrame.maxY, portraitStageFrame.maxY)
        capture("ui.wide")
        _ = ensureCompatibleControls(app)
        try await Task.sleep(for: .milliseconds(350))
        capture("ui.native-controls")
        XCTAssertTrue(app.buttons["compatFullscreen"].exists)
        if caption.exists && caption.label == portraitCueLabel {
            assertSameFrame(stage.frame, portraitStageFrame, "native portrait stage with controls")
            assertSameFrame(caption.frame, textFrame, "native portrait caption with controls")
        }
        // Pause before landscape rotation and drawer checks so slow CI cannot drift
        // past cue 1 (0–22.5 s) into the 22.5–25.0 s blank gap or clip end.
        _ = pauseCompatible(app)
        if !caption.exists {
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
            XCTAssertTrue(caption.waitForExistence(timeout: 6))
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        try await waitForOrientation(app, landscape: true)
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        waitForControlsToHide(app)
        XCTAssertTrue(caption.exists)
        capture("ui.native-landscape")
        // Opening the trailing overlay drawer in unified landscape must keep full stage geometry
        // and active subtitle frame unchanged.
        var verifiedSameCue = false
        for _ in 0..<2 where !verifiedSameCue {
            XCTAssertTrue(caption.waitForExistence(timeout: 6))
            let cueBefore = caption.label
            let captionBefore = caption.frame
            let stageBefore = stage.frame
            tapControlButton(app, identifier: "captionsMenu", fresh: true)
            let syncItem = app.buttons["同步和样式"]
            XCTAssertTrue(syncItem.waitForExistence(timeout: 4))
            syncItem.tap()
            let collapse = app.buttons["collapseSideDrawer"]
            XCTAssertTrue(collapse.waitForExistence(timeout: 5))
            assertSameFrame(stage.frame, stageBefore, "native landscape stage while drawer open")
            let sameDuring = caption.exists && caption.label == cueBefore
            if sameDuring {
                assertSameFrame(caption.frame, captionBefore, "native landscape caption while drawer open")
            }
            collapse.tap()
            XCTAssertTrue(collapse.waitForNonExistence(timeout: 4))
            assertSameFrame(stage.frame, stageBefore, "native landscape stage after drawer closed")
            if sameDuring && caption.exists && caption.label == cueBefore {
                assertSameFrame(caption.frame, captionBefore, "native landscape caption after drawer closed")
                verifiedSameCue = true
            }
        }
        XCTAssertTrue(verifiedSameCue)
    }

    @MainActor func testNativeInteractions() async throws {
        let app = scene("First Light.mp4")
        defer { setPortrait() }
        // 1. Unified fullscreen enter on native AVPlayer decoder, verify captions stay live
        //    across cue transitions inside fullscreen, capture clean & revealed states, then exit.
        tapControlButton(app, identifier: "compatFullscreen", fresh: true)
        try await waitForOrientation(app, landscape: true)
        if app.frame.width <= app.frame.height {
            XCUIDevice.shared.orientation = .landscapeLeft
            try await waitForOrientation(app, landscape: true)
        }
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        let earlier = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "caption", "天亮时")
        ).firstMatch
        let later = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "caption", "第一缕阳光")
        ).firstMatch
        XCTAssertTrue(earlier.waitForExistence(timeout: 5))
        waitForControlsToHide(app)
        capture("ui.native-fullscreen")
        XCTAssertTrue(app.staticTexts["caption"].exists)
        _ = ensureCompatibleControls(app)
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["compatBack"].exists)
        try await Task.sleep(for: .milliseconds(350))
        capture("ui.native-full-controls")
        // Verify subtitles keep updating live inside native-decoded fullscreen both forward and backward.
        revealFreshCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.72)
        XCTAssertTrue(later.waitForExistence(timeout: 6))
        XCTAssertFalse(earlier.exists)
        revealFreshCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
        XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        tapControlButton(app, identifier: "compatFullscreen", fresh: true)
        try await waitForOrientation(app, landscape: false)
        if app.frame.width >= app.frame.height {
            setPortrait()
            try await waitForOrientation(app, landscape: false)
        }
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 4))
        // 2. Picture fill toggle on and off.
        // Pause on cue 1 before menu interaction so slow CI cannot advance the 40 s clip
        // past cue 2 (38 s) or to ended (40 s) while waiting for the menu animation.
        _ = pauseCompatible(app)
        if !earlier.exists {
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
            XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        }
        waitForControlsToHide(app)
        app.buttons["playbackMenu"].tap()
        let fill = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "填充画面")).firstMatch
        XCTAssertTrue(fill.waitForExistence(timeout: 4))
        capture("ui.playback-menu")
        fill.tap()
        try await Task.sleep(for: .milliseconds(500))
        capture("ui.fill")
        XCTAssertTrue(app.buttons["captionsMenu"].exists)
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 4))
        app.buttons["playbackMenu"].tap()
        XCTAssertTrue(fill.waitForExistence(timeout: 4))
        fill.tap()
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 5))
        // 3. Return to library, resume from history, then remove entry.
        tapNavigationBack(app)
        XCTAssertTrue(app.navigationBars["播放器"].waitForExistence(timeout: 6))
        let history = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "First Light.mp4")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        capture("ui.history")
        history.tap()
        XCTAssertTrue(app.staticTexts["caption"].waitForExistence(timeout: 12))
        tapNavigationBack(app)
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.swipeLeft()
        XCTAssertTrue(app.buttons["移除"].waitForExistence(timeout: 3))
        app.buttons["移除"].tap()
        XCTAssertTrue(app.buttons["chooseVideo"].waitForExistence(timeout: 4))
    }

    @MainActor private func openCaptionSettings(_ app: XCUIApplication, photos: Bool, waitForReceipt: Bool = true) {
        if waitForReceipt { waitForReceiptToClear(app) }
        if photos {
            waitForControlsToHide(app)
            capture("ui.portrait")
        }
        app.buttons["captionsMenu"].tap()
        let edit = app.buttons["同步和样式"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        if photos { capture("ui.caption-menu") }
        edit.tap()
        XCTAssertTrue(app.navigationBars["同步和样式"].waitForExistence(timeout: 5))
    }

    @MainActor func testPortraitScenery() {
        let app = scene("Daybreak.mp4")
        openCaptionSettings(app, photos: true)
        capture("ui.caption-settings")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["同步和样式"].waitForNonExistence(timeout: 4))
        openAdjustments(app)
        capture("ui.adjustments")
        for action in ["adjustForward10", "adjustBack10"] {
            let button = app.buttons[action]
            XCTAssertTrue(button.waitForExistence(timeout: 3))
            button.tap()
        }
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["playbackMenu"].waitForExistence(timeout: 5))
    }

    @MainActor func testCaptionFlows() {
        let app = scene("Daybreak.mp4")
        let menu = app.buttons["captionsMenu"]
        let text = app.staticTexts["caption"]
        // 1. Open the real system subtitle picker and cancel without losing the current captions.
        menu.tap()
        XCTAssertTrue(app.buttons["更换字幕"].waitForExistence(timeout: 3))
        app.buttons["更换字幕"].tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@",
            ["取消", "关闭", "Cancel", "Close"])).firstMatch
        let grabber = app.buttons.matching(NSPredicate(format: "label IN %@",
            ["表单控制柄", "Sheet Grabber"])).firstMatch
        let tabs = app.tabBars.firstMatch
        if cancel.waitForExistence(timeout: 4) {
            cancel.tap()
        } else {
            // Files can omit a cancel button or delay attaching its remote view;
            // dismiss the presented sheet by dragging down from its top grabber.
            XCTAssertTrue(tabs.exists || grabber.waitForExistence(timeout: 12))
            for _ in 0..<2 {
                if cancel.exists {
                    cancel.tap()
                } else {
                    let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
                    top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90)))
                }
                if grabber.waitForNonExistence(timeout: 4) && !tabs.exists { break }
            }
        }
        XCTAssertTrue(grabber.waitForNonExistence(timeout: 6))
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 4))
        XCTAssertTrue(menu.waitForExistence(timeout: 4))
        if !text.waitForExistence(timeout: 4) {
            // If dismissing the remote Files sheet outlasted the 40 s fixture,
            // restart playback without reloading subtitles to confirm they remain active.
            app.buttons["playbackMenu"].tap()
            let restart = app.buttons["从头播放"]
            XCTAssertTrue(restart.waitForExistence(timeout: 4))
            restart.tap()
        }
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        XCTAssertTrue(text.label.contains("天亮时") || text.label.contains("第一缕阳光"))
        // 2. Toggle subtitles off and restore.
        // Restart to 0 s so the 22.5 s first cue stays active across both menu interactions.
        app.buttons["playbackMenu"].tap()
        let restartForToggle = app.buttons["从头播放"]
        XCTAssertTrue(restartForToggle.waitForExistence(timeout: 4))
        restartForToggle.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 6))
        menu.tap()
        XCTAssertTrue(app.buttons["关闭字幕"].waitForExistence(timeout: 3))
        app.buttons["关闭字幕"].tap()
        XCTAssertTrue(text.waitForNonExistence(timeout: 4))
        menu.tap()
        XCTAssertTrue(app.buttons["启用字幕"].waitForExistence(timeout: 3))
        app.buttons["启用字幕"].tap()
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        // 3. Edit offset and subtitle style in the caption settings sheet.
        // Pause while cue 1 is active so Daybreak.mp4 cannot cross the 22.5 s blank gap or
        // 40 s end mid-tap (which would dynamically insert "跳到首条" and shift offsetInput).
        _ = pauseCompatible(app)
        openCaptionSettings(app, photos: false, waitForReceipt: false)
        let input = app.textFields["offsetInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let keyboard = app.keyboards.firstMatch
        input.tap()
        if !keyboard.waitForExistence(timeout: 3) {
            for _ in 0..<2 {
                input.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
                if keyboard.waitForExistence(timeout: 3) { break }
            }
        }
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
        for _ in 0..<3 where !opacity.exists || !opacity.isHittable { app.swipeUp() }
        XCTAssertTrue(opacity.waitForExistence(timeout: 5))
        let original = opacity.normalizedSliderPosition
        opacity.adjust(toNormalizedSliderPosition: 0.55)
        let adjusted = opacity.normalizedSliderPosition
        XCTAssertEqual(adjusted, 0.55, accuracy: 0.15)
        XCTAssertGreaterThan(abs(adjusted - original), 0.05)
        capture("ui.caption-style")
        opacity.adjust(toNormalizedSliderPosition: original)
        XCTAssertEqual(opacity.normalizedSliderPosition, original, accuracy: 0.15)
    }

    @MainActor func testCompatibleScenery() async throws {
        let app = scene("First Light.mkv", force: true)
        defer { setPortrait() }
        let stage = app.otherElements["playerStage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 4))
        let toggle = pauseCompatible(app)
        let timeline = app.sliders["compatTimeline"]
        let caption = app.staticTexts["caption"]
        let earlier = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "caption", "天亮时")
        ).firstMatch
        let later = app.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "caption", "第一缕阳光")
        ).firstMatch
        // On slow CI, initial launch + pause can drift past 22.5 s into cue 2; rewind cleanly
        // into cue 1 (~3 s) so portrait captures and the subsequent cue-2 scrub start predictably.
        if !earlier.exists {
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.08)
            XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        }
        // Paused controls auto-hide so users can view frames cleanly.
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 8))
        XCTAssertTrue(caption.exists)
        let portraitCue = caption.label
        let portraitHiddenCaption = caption.frame
        let portraitHiddenStage = stage.frame
        _ = ensureCompatibleControls(app)
        XCTAssertTrue(caption.exists)
        XCTAssertEqual(caption.label, portraitCue)
        assertSameFrame(stage.frame, portraitHiddenStage, "compatible portrait stage with controls")
        assertSameFrame(caption.frame, portraitHiddenCaption, "compatible portrait caption with controls")
        capture("ui.compat-controls")
        // Scrub to second cue (centered in 25–38 s so drag overshoot stays inside cue 2),
        // hide controls, then confirm double-tap ±10 s does NOT reveal controls.
        ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.70)
        if !later.waitForExistence(timeout: 5) {
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.68)
            XCTAssertTrue(later.waitForExistence(timeout: 6))
        }
        if timeline.exists {
            tapPicture(app)
            try await Task.sleep(for: .milliseconds(400))
        }
        if timeline.exists {
            XCTAssertTrue(timeline.waitForNonExistence(timeout: 5))
        }
        for _ in 0..<2 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.30)).doubleTap()
            if earlier.waitForExistence(timeout: 5) { break }
        }
        XCTAssertTrue(earlier.exists)
        XCTAssertFalse(later.exists)
        XCTAssertFalse(timeline.exists)
        for _ in 0..<2 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.30)).doubleTap()
            if later.waitForExistence(timeout: 5) { break }
        }
        XCTAssertTrue(later.exists)
        XCTAssertFalse(timeline.exists)
        // Rewind near the start while still paused, then hide controls before the center double-tap
        // play/pause test so the 40 s clip has ~38 s of runway and cannot reach 0:40 (.ended, where
        // controls intentionally remain visible for replay).
        ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
        XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        if timeline.exists {
            tapPicture(app)
            try await Task.sleep(for: .milliseconds(400))
        }
        if timeline.exists {
            XCTAssertTrue(timeline.waitForNonExistence(timeout: 5))
        }
        // Center double-tap while hidden must not be swallowed by the newly appeared play button:
        // verify it actually transitions paused -> playing (controls stay hidden), then playing -> paused.
        let playingPlayButton = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "compatPlay", "暂停")).firstMatch
        let pausedPlayButton = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "compatPlay", "播放")).firstMatch
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50)).doubleTap()
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 2))
        tapPicture(app)
        XCTAssertTrue(timeline.waitForExistence(timeout: 2))
        XCTAssertTrue(playingPlayButton.waitForExistence(timeout: 3))
        tapPicture(app)
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 2))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50)).doubleTap()
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 2))
        // Single-tap reveals controls promptly, confirming playback paused, and visible double-tap keeps controls visible.
        tapPicture(app)
        XCTAssertTrue(timeline.waitForExistence(timeout: 2))
        XCTAssertTrue(pausedPlayButton.waitForExistence(timeout: 3))
        ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.72)
        XCTAssertTrue(later.waitForExistence(timeout: 6))
        _ = revealFreshCompatibleControls(app)
        for _ in 0..<2 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.30)).doubleTap()
            XCTAssertTrue(timeline.exists)
            if earlier.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(earlier.exists)
        XCTAssertTrue(timeline.exists)
        // Return near the start so fullscreen playback remains inside the first cue.
        ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
        XCTAssertTrue(earlier.waitForExistence(timeout: 6))
        tapControlButton(app, identifier: "compatFullscreen", fresh: true)
        try await waitForOrientation(app, landscape: true)
        if app.frame.width <= app.frame.height {
            XCUIDevice.shared.orientation = .landscapeRight
            try await waitForOrientation(app, landscape: true)
        }
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        // Unified landscape fullscreen exposes top bar menus with controls and hides them together.
        _ = revealFreshCompatibleControls(app)
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["compatBack"].exists)
        capture("ui.compat-fullscreen")
        // Still paused on the first cue: controls hide/show must not shift caption or stage geometry.
        XCTAssertTrue(earlier.exists)
        let landscapeCue = earlier.label
        let landscapeControlsCaption = earlier.frame
        let landscapeControlsStage = stage.frame
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 8))
        XCTAssertTrue(earlier.exists)
        XCTAssertEqual(earlier.label, landscapeCue)
        assertSameFrame(stage.frame, landscapeControlsStage, "compatible landscape stage when controls hide")
        assertSameFrame(earlier.frame, landscapeControlsCaption, "compatible landscape caption when controls hide")
        XCTAssertGreaterThan(earlier.frame.maxY, app.frame.maxY - 28)
        // Verify landscape settings overlay the trailing edge without squeezing video stage or shifting captions.
        _ = ensureCompatibleControls(app)
        assertSameFrame(stage.frame, landscapeControlsStage, "compatible landscape stage when controls reappear")
        assertSameFrame(earlier.frame, landscapeControlsCaption, "compatible landscape caption when controls reappear")
        tapControlButton(app, identifier: "captionsMenu", fresh: true)
        let syncItem = app.buttons["同步和样式"]
        if !syncItem.exists { XCTAssertTrue(syncItem.waitForExistence(timeout: 4)) }
        syncItem.tap()
        let collapse = app.buttons["collapseSideDrawer"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        let drawerTitle = app.staticTexts["drawerTitle"]
        XCTAssertTrue(drawerTitle.waitForExistence(timeout: 3))
        XCTAssertEqual(drawerTitle.label, "同步和样式")
        XCTAssertGreaterThan(collapse.frame.minX, app.frame.width * 0.35)
        XCTAssertTrue(earlier.exists)
        XCTAssertEqual(earlier.label, landscapeCue)
        assertSameFrame(stage.frame, landscapeControlsStage, "compatible landscape stage while drawer open")
        assertSameFrame(earlier.frame, landscapeControlsCaption, "compatible landscape caption while drawer open")
        // Direct tap on the leading video pane dismisses the drawer without a transparent overlay.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.45)).tap()
        XCTAssertTrue(collapse.waitForNonExistence(timeout: 4))
        XCTAssertTrue(earlier.exists)
        XCTAssertEqual(earlier.label, landscapeCue)
        assertSameFrame(stage.frame, landscapeControlsStage, "compatible landscape stage after drawer closed")
        assertSameFrame(earlier.frame, landscapeControlsCaption, "compatible landscape caption after drawer closed")
        // Verify fullscreen lock hides controls and unlocks cleanly.
        tapControlButton(app, identifier: "lockScreen", fresh: true)
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["captionsMenu"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(timeline.exists)
        // Tapping while locked always refreshes the 2.5 s unlock hint window immediately.
        tapPicture(app)
        let unlockButton = app.buttons["unlockScreen"]
        if !unlockButton.exists { XCTAssertTrue(unlockButton.waitForExistence(timeout: 4)) }
        let unlockFrame = unlockButton.frame
        if !unlockFrame.isEmpty {
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: unlockFrame.midX, dy: unlockFrame.midY))
                .tap()
        } else {
            unlockButton.tap()
        }
        if !timeline.exists { XCTAssertTrue(timeline.waitForExistence(timeout: 4)) }
        // Resume playback and confirm both top bar and bottom bar auto-hide cleanly.
        tapControlButton(app, identifier: "compatPlay", fresh: true)
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["captionsMenu"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["caption"].exists)
        capture("ui.compat-clean")
        tapPicture(app)
        if !app.buttons["captionsMenu"].exists {
            XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 4))
        }
        try await Task.sleep(for: .milliseconds(350))
        capture("ui.compat-revealed")
        // Pause and verify manual vertical elevation adjusted in the overlay drawer stays exact
        // after closing the drawer and toggling controls.
        _ = pauseCompatible(app)
        if !caption.exists {
            ensureCompatibleControls(app).adjust(toNormalizedSliderPosition: 0.05)
            XCTAssertTrue(caption.waitForExistence(timeout: 6))
        }
        let manualCue = caption.label
        let manualAutoFrame = caption.frame
        let manualStageFrame = stage.frame
        tapControlButton(app, identifier: "captionsMenu", fresh: true)
        if !syncItem.exists { XCTAssertTrue(syncItem.waitForExistence(timeout: 4)) }
        syncItem.tap()
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        let openStyle = app.buttons["openCaptionStyle"]
        for _ in 0..<4 where !openStyle.exists || !openStyle.isHittable { scrollDrawer(app) }
        XCTAssertTrue(openStyle.waitForExistence(timeout: 4))
        openStyle.tap()
        let elevationSlider = app.sliders["captionElevation"]
        for _ in 0..<6 where !elevationSlider.exists || !elevationSlider.isHittable { scrollDrawer(app) }
        XCTAssertTrue(elevationSlider.waitForExistence(timeout: 5))
        elevationSlider.adjust(toNormalizedSliderPosition: 0.35)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(caption.exists)
        XCTAssertEqual(caption.label, manualCue)
        let raisedFrame = caption.frame
        XCTAssertLessThan(raisedFrame.minY, manualAutoFrame.minY - 20)
        assertSameFrame(stage.frame, manualStageFrame, "compatible landscape stage during manual elevation")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.45)).tap()
        XCTAssertTrue(collapse.waitForNonExistence(timeout: 4))
        assertSameFrame(stage.frame, manualStageFrame, "compatible landscape stage after manual elevation drawer closed")
        assertSameFrame(caption.frame, raisedFrame, "manual elevation caption after drawer closed")
        _ = ensureCompatibleControls(app)
        assertSameFrame(caption.frame, raisedFrame, "manual elevation caption with controls shown")
        XCTAssertTrue(timeline.waitForNonExistence(timeout: 8))
        assertSameFrame(caption.frame, raisedFrame, "manual elevation caption after controls hide")
        tapControlButton(app, identifier: "compatFullscreen", fresh: true)
        try await waitForOrientation(app, landscape: false)
        XCTAssertTrue(app.buttons["captionsMenu"].waitForExistence(timeout: 5))
        // Re-enter landscape fullscreen, return directly to Home, and verify the app restores portrait on its own.
        tapControlButton(app, identifier: "compatFullscreen", fresh: true)
        try await waitForOrientation(app, landscape: true)
        if app.frame.width <= app.frame.height {
            XCUIDevice.shared.orientation = .landscapeRight
            try await waitForOrientation(app, landscape: true)
        }
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        tapControlButton(app, identifier: "compatBack", fresh: true)
        XCTAssertTrue(app.navigationBars["播放器"].waitForExistence(timeout: 6))
        try await waitForOrientation(app, landscape: false)
        XCTAssertGreaterThan(app.frame.height, app.frame.width)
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
