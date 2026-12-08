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
