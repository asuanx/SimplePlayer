import XCTest

final class PlayerFlow: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func launch(_ name: String? = nil, force: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["SYNTHETIC_VIDEO"] = name
        app.launchEnvironment["FORCE_VLC"] = force ? "1" : "0"
        app.launch()
        return app
    }

    @MainActor func testSettings() {
        let app = launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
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
        let forward = app.buttons["forward10"]
        XCTAssertTrue(forward.waitForExistence(timeout: 5))
        forward.tap()
        forward.tap()
        let later = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "你忘了今天是什么日子吗？")).firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 33))
        capture(name + "-29")
        app.buttons["captionsMenu"].tap()
        app.buttons["关闭字幕"].tap()
        XCTAssertFalse(later.exists)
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
