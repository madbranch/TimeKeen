import XCTest

@MainActor
final class TimeKeenUITests: XCTestCase {
    func testFrenchStartLabelAndClockInAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_CA", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        let start = app.buttons["ClockInStartButton"]
        XCTAssertEqual(start.label, "Débuter")
        start.tap()

        app.staticTexts["OnTheClockViewButton"].tap()
        app.buttons.matching(identifier: "TimeEntryLink").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Début"].waitForExistence(timeout: 5))
        app.buttons["Modifier"].tap()
        XCTAssertTrue(app.staticTexts["Début"].exists)
    }

    func testClockAndTimesheetUseSeparateSessions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        let picker = app.datePickers["ClockInDatePicker"]
        picker.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["ClockInStartButton"].tap()

        XCTAssertTrue(app.staticTexts["ClockInDurationText"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["ClockOutButton"].exists)
        XCTAssertFalse(app.buttons["StartBreakButton"].exists)
        XCTAssertFalse(app.buttons["EndBreakButton"].exists)

        app.staticTexts["OnTheClockViewButton"].tap()
        app.buttons["CurrentClockedInRow"].tap()
        app.buttons["ClockOutStopButton"].tap()

        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["CurrentClockedInRow"].exists)
        entries.firstMatch.tap()
        XCTAssertFalse(app.staticTexts["Breaks"].exists)
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Delete Time Entry"].exists)
        XCTAssertFalse(app.buttons["Add Break"].exists)
    }
}
