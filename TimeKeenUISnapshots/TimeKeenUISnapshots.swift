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
        snapshot("01ClockedOut")

        // The sample day already includes 07:15–08:15. Start a second session at 09:15.
        clockIn.tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["ClockInStartButton"].tap()
        let clockOut = app.buttons["ClockOutButton"]
        XCTAssertTrue(clockOut.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].exists)
        snapshot("02ClockedIn")

        clockOut.tap()
        app.buttons["ClockOutStopButton"].tap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 5))
        snapshot("03ClockedOut")

        app.staticTexts["OnTheClockViewButton"].tap()
        let done = app.buttons["CurrentTimeSheetDoneButton"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        snapshot("04CurrentTimeSheet")
        done.tap()

        app.buttons["TimeSheetsButton"].tap()
        snapshot("05TimeSheets")
    }
}
