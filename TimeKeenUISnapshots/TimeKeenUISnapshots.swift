import XCTest

final class TimeKeenUISnapshots: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTakeSnapshots() throws {
        let app = XCUIApplication()
        setupSnapshot(app)
        if !app.launchArguments.contains("enable-testing") {
            app.launchArguments.append("enable-testing")
        }
        app.launch()

        let clockIn = app.buttons["ClockInButton"]
        XCTAssertTrue(clockIn.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["OnTheClockViewButton"].exists)
        // Siri's language follows the simulator and may differ from the app.
        let dismissTip = app.buttons["xmark"]
        if dismissTip.exists { dismissTip.tap() }
        snapshot("01ClockedOut")

        // The sample day already includes 07:15–08:15. Start a second session at 09:15.
        clockIn.tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["ConfirmClockButton"].tap()
        let clockOut = app.buttons["ClockOutButton"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].exists)
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].label.contains("26"))
        snapshot("02ClockedIn")

        clockOut.tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["EditEndButton"].exists)
        snapshot("03ClockedOut")

        app.buttons["OnTheClockViewButton"].tap()
        let done = app.buttons["CurrentTimeSheetDoneButton"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        // 17 hours on Monday and Tuesday, plus 1:00 and a rounded 0:30 today.
        let total = Snapshot.deviceLanguage == "fr" ? "18,50" : "18.50"
        XCTAssertTrue(app.staticTexts[total].waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(app.buttons.matching(identifier: "TimeEntryLink").count, 2)
        snapshot("04CurrentTimeSheet")
        done.tap()

        app.buttons["TimeSheetsButton"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "PayPeriodLink").firstMatch.waitForExistence(timeout: 5))
        snapshot("05TimeSheets")
    }
}
