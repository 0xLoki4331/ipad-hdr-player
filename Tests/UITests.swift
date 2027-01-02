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

        // Skipping, with the controls hidden and then with them up.
        let start = position
        point(0.5, 0.25).tap()
        XCTAssert(app.buttons["Play"].waitForNonExistence(timeout: 5), "a tap should hide the controls, paused or not")
        point(0.85, 0.35).doubleTap()
        try shot("2-skip")
        sleep(2)   // a single tap right after a double tap skips again
        point(0.5, 0.25).tap()
        XCTAssert(app.buttons["Play"].waitForExistence(timeout: 5))
        waitForPosition(start + 10)
        point(0.15, 0.35).doubleTap()
        waitForPosition(start)

        for (x, label) in [(0.85, "Brightness"), (0.15, "Volume")] {
            swipe(x: x, from: 0.6, to: 0.45)
            let up = level(label)
            swipe(x: x, from: 0.45, to: 0.6)
            XCTAssertGreaterThan(up, level(label), "\(label) should follow the finger")
        }

        // Settings: each change has to show on the real subtitle.
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Speed up"].waitForExistence(timeout: 5))
        try shot("3-playback")
        app.buttons["Speed up"].tap()
        XCTAssert(app.staticTexts["1.25 ×"].waitForExistence(timeout: 3))
        app.buttons["30 seconds"].tap()
        app.buttons["Subtitles"].tap()
        XCTAssert(app.buttons["Rounded"].waitForExistence(timeout: 5))
        let before = app.staticTexts["Subtitle works"].frame
        app.sliders["Size"].adjust(toNormalizedSliderPosition: 0.6)
        app.buttons["Rounded"].tap()
        app.sliders["Position"].adjust(toNormalizedSliderPosition: 0.6)
        try shot("4-subtitles")
        let after = app.staticTexts["Subtitle works"].frame
        XCTAssertGreaterThan(after.height, before.height, "size slider")
        XCTAssertLessThan(after.midY, before.midY, "position slider")
        point(0.1, 0.4).tap()
        XCTAssert(app.buttons["Forward 30 seconds"].waitForExistence(timeout: 5), "skip interval")

        app.buttons["Audio and subtitles"].tap()
        XCTAssert(app.buttons["Subtitles off"].waitForExistence(timeout: 5))
        try shot("6-tracks")
        point(0.1, 0.4).tap()

        app.buttons["Now playing"].tap()
        XCTAssert(app.staticTexts["NOW PLAYING"].waitForExistence(timeout: 5))
        sleep(4)   // the thumbnail is decoded from the file
        try shot("7-queue")
        XCTAssertFalse(app.buttons["Chapters"].exists, "this film has none")
        point(0.1, 0.4).tap()

        app.buttons["Play"].tap()
        XCTAssert(app.buttons["Pause"].waitForNonExistence(timeout: 9), "controls should hide by themselves")
        swipe(x: 0.85, from: 0.6, to: 0.45)
        try shot("8-swipe-while-playing")

        point(0.5, 0.5).tap()
        XCTAssertFalse(app.buttons["Play"].waitForExistence(timeout: 2), "a middle tap should not bring up the controls")
        try shot("9-paused-by-middle-tap")
        point(0.5, 0.2).tap()
        XCTAssert(app.buttons["Play"].waitForExistence(timeout: 5), "a middle tap should pause")
    }

    /// One picture for each look Apple's glass can be given, over the same still frames. Run by the "Glass pictures" workflow.
    func testGlass() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GLASS"] != nil, "only for the glass pictures")
        continueAfterFailure = false   // one broken launch is enough to know
        XCUIDevice.shared.orientation = .landscapeLeft
        let looks = ["clear", "clear-black15", "clear-black30", "clear-black45", "clear-white15", "regular", "regular-black30"]
        var takes = looks.map { (look: $0, dim: "0.12", name: $0) }
        takes.append((look: "clear", dim: "0.35", name: "clear-dimmed-picture"))
        for (scene, film) in [("bright", 1), ("dim", 2), ("bars", 3)] {
            for take in takes {
                app.terminate()
                app.launchArguments = ["-demoFolder", root.appending(path: "build/glass").path,
                                       "-demoFilm", "Tears of Steel S01E0\(film).mkv", "-glass", take.look, "-dim", take.dim]
                app.launch()
                let pause = app.buttons["Pause"]
                if !pause.waitForExistence(timeout: 60) { point(0.5, 0.25).tap() }   // a cold simulator is slow
                if !pause.waitForExistence(timeout: 20) {
                    try shot("failed-\(scene)-\(take.name)")
                    XCTFail("\(scene) \(take.name): no Pause button\n\(app.debugDescription)")
                }
                pause.tap()
                XCTAssert(app.buttons["Play"].waitForExistence(timeout: 5))
                sleep(2)
                try shot("\(scene)-\(take.name)")
            }
        }
    }

    // MARK: Helpers

    private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func swipe(x: Double, from: Double, to: Double) {
        point(x, from).press(forDuration: 0.05, thenDragTo: point(x, to))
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
