import XCTest

/// Drives the player the way a finger does and saves screenshots to build/shots. The simulator has
/// no HDR screen and no system volume, so those can only be checked on the iPad.
final class UITests: XCTestCase {
    private let app = XCUIApplication()
    private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    func testTitles() {
        func check(_ file: String, _ title: String, _ detail: String?, line: UInt = #line) {
            let name = displayTitle(file)
            XCTAssertEqual(name.title, title, line: line)
            XCTAssertEqual(name.detail, detail, line: line)
        }
        check("Some.Show.S01E02.2160p.WEB-DL.DV.HDR.mkv", "Some Show", "Season 1 · Episode 2")
        check("www.example.org    -    Some Show S06E10 FIN 2160p WEB-DL H 265.mkv", "Some Show", "Season 6 · Episode 10")
        check("Some.Long.Film.2026.2160p.WEB-DL.Hybrid.mkv", "Some Long Film", "2026")
        check("2012 (2009) 1080p.mkv", "2012", "2009")
        check("holiday_clip.mov", "holiday clip", nil)
    }

    func testPlayer() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments = ["-autoplay", root.appending(path: "Tests/sample.mkv").path, "-subtitleLanguage", "eng"]
        app.launch()
        XCTAssert(app.staticTexts["Subtitle works"].waitForExistence(timeout: 60), "no subtitle on screen")

        let pause = app.buttons["Pause"]
        if !pause.exists { point(0.5, 0.25).tap() }
        XCTAssert(pause.waitForExistence(timeout: 5))
        pause.tap()
        XCTAssert(app.buttons["Play"].waitForExistence(timeout: 5))
        try shot("1-controls")

        let start = position
        point(0.85, 0.35).doubleTap()
        try shot("2-skip")
        waitForPosition(start + 10)
        point(0.15, 0.35).doubleTap()
        waitForPosition(start)

        let brightness = level("Brightness"), volume = level("Volume")
        swipeUp(x: 0.85)
        XCTAssertGreaterThan(level("Brightness"), brightness, "right side should raise the brightness")
        XCTAssertEqual(level("Volume"), volume, "right side must leave the volume alone")

        app.buttons["Subtitle style"].tap()
        XCTAssert(app.buttons["Georgia"].waitForExistence(timeout: 5))
        let before = app.staticTexts["Subtitle works"].frame
        app.buttons["Georgia"].tap()
        app.sliders["Size"].adjust(toNormalizedSliderPosition: 0.6)
        app.sliders["Position"].adjust(toNormalizedSliderPosition: 0.6)
        try shot("3-style")
        let after = app.staticTexts["Subtitle works"].frame
        XCTAssertGreaterThan(after.height, before.height, "size slider")
        XCTAssertLessThan(after.midY, before.midY, "position slider")
        point(0.1, 0.4).tap()   // closes the panel

        app.buttons["Subtitles"].tap()
        XCTAssert(app.buttons["Off"].waitForExistence(timeout: 5))
        try shot("4-tracks")
        point(0.1, 0.4).tap()

        app.buttons["Play"].tap()
        point(0.5, 0.25).tap()
        XCTAssert(app.buttons["Pause"].waitForNonExistence(timeout: 6), "controls should hide")
        swipeUp(x: 0.85)
        try shot("5-swipe-while-playing")
    }

    // MARK: Helpers

    private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func swipeUp(x: Double) {
        point(x, 0.6).press(forDuration: 0.05, thenDragTo: point(x, 0.4))
    }

    private func value(_ label: String) -> String {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch.value as? String ?? ""
    }

    private func level(_ label: String) -> Int { Int(value(label).filter(\.isNumber)) ?? -1 }

    /// "0:01:05" is 65.
    private var position: Int { value("Position").split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) } }

    private func waitForPosition(_ expected: Int, line: UInt = #line) {
        let deadline = Date.now.addingTimeInterval(10)
        while abs(position - expected) > 1, Date.now < deadline { usleep(200_000) }
        XCTAssertEqual(Double(position), Double(expected), accuracy: 1, "position", line: line)
    }

    private func shot(_ name: String) throws {
        let folder = root.appending(path: "build/shots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appending(path: "\(name).png"))
    }
}
