import XCTest

final class LongScreenshotUITests: XCTestCase {
    @MainActor
    func testExampleRedactionShareAndSavedDraft() {
        let app = openApp()
        let example = app.buttons["home.example"]
        XCTAssertTrue(example.waitForExistence(timeout: 8))
        example.tap()

        let export = app.buttons["editor.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 12))
        XCTAssertTrue(export.isEnabled)
        XCTAssertTrue(app.staticTexts["editor.dimensions"].label.contains("1,781"))

        app.buttons["editor.cover"].tap()
        let coordinates = app.buttons["Add cover by coordinates"]
        XCTAssertTrue(coordinates.waitForExistence(timeout: 5))
        coordinates.tap()
        for (label, value) in [("Left", "25"), ("Top", "35"), ("Width", "125"), ("Height", "55")] {
            let field = app.textFields[label]
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            field.tap()
            field.typeText(value)
        }
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.buttons["Clear covers"].waitForExistence(timeout: 6))
        app.buttons["editor.cover"].tap()

        export.tap()
        XCTAssertTrue(app.buttons["Save to Photos"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Share or save to Files"].exists)
        app.buttons["Share or save to Files"].tap()
        let shareSheet = app.otherElements["ActivityListView"]
        let sharingOpened = shareSheet.waitForExistence(timeout: 7) || app.buttons["Save to Files"].exists
            || app.staticTexts["Long Screenshot"].exists
        XCTAssertTrue(sharingOpened)
        attach(app, name: "Example sharing")

        app.terminate()
        app.launch()
        let draft = app.buttons.containing(.staticText, identifier: "Example draft").firstMatch
        if draft.waitForExistence(timeout: 5) { draft.tap() }
        else { app.staticTexts["Example draft"].firstMatch.tap() }
        XCTAssertTrue(export.waitForExistence(timeout: 8))
        app.buttons["editor.cover"].tap()
        XCTAssertTrue(app.buttons["Clear covers"].exists)
        app.buttons["editor.cover"].tap()
        attach(app, name: "Restored example")
    }

    @MainActor
    func testRecordingInstructionsReachSystemPicker() {
        let app = openApp()
        app.buttons["home.recording"].tap()
        let picker = app.buttons["record.choose"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Scroll steadily"].exists)
        attach(app, name: "Screen recording instructions")
        picker.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 8)
                      || app.navigationBars["Photos"].exists || app.staticTexts["Photos"].exists)
    }

    @MainActor
    func testImportSyntheticPhotosAndRecording() throws {
        guard ProcessInfo.processInfo.environment["IPHONECAPTURE_PHOTOS_SEEDED"] == "1" else {
            throw XCTSkip("This test requires the synthetic assets in the simulator’s Photos library.")
        }
        let app = openApp()
        app.buttons["home.screenshots"].tap()
        let shots = app.images.matching(identifier: "PXGGridLayout-Info").matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Photo"))
        guard shots.firstMatch.waitForExistence(timeout: 12), shots.count >= 3 else {
            return XCTFail(app.debugDescription)
        }
        shots.element(boundBy: 2).tap()
        shots.element(boundBy: 1).tap()
        let add = app.buttons["Add"]
        guard add.waitForExistence(timeout: 6) else { return XCTFail(app.debugDescription) }
        add.tap()
        XCTAssertTrue(app.staticTexts["editor.dimensions"].waitForExistence(timeout: 15))
        attach(app, name: "Screenshot picker result")

        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["home.recording"].tap()
        app.buttons["record.choose"].tap()
        let movies = app.images.matching(identifier: "PXGGridLayout-Info").matching(NSPredicate(format: "label CONTAINS[c] %@", "Video"))
        XCTAssertTrue(movies.firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        movies.firstMatch.tap()
        let convert = app.buttons["trim.convert"]
        if !convert.waitForExistence(timeout: 3), app.buttons["Add"].exists { app.buttons["Add"].tap() }
        guard convert.waitForExistence(timeout: 12) else { return XCTFail(app.debugDescription) }
        convert.tap()
        let dimensions = app.staticTexts["editor.dimensions"]
        guard dimensions.waitForExistence(timeout: 15) else { return XCTFail(app.debugDescription) }
        XCTAssertTrue(dimensions.label.contains("752"), dimensions.label)
        XCTAssertTrue(app.buttons["editor.export"].isEnabled)
        attach(app, name: "Converted screen recording")
    }

    @MainActor
    private func openApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    @MainActor
    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
