import XCTest

@MainActor
final class TimeKeenUITests: XCTestCase {
    func testWeeklyTargetPersistsIndependentlyOfPaySchedule() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["Settings"].tap()
        let target = app.steppers["WeeklyTargetStepper"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.value as? String, "40 hr")
        target.buttons["WeeklyTargetStepper-Decrement"].tap()
        XCTAssertEqual(target.value as? String, "39 hr, 45 min")
        app.buttons["Schedule, Weekly"].tap()
        app.buttons["Monthly"].tap()
        app.buttons["Done"].tap()

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Schedule, Monthly"].waitForExistence(timeout: 5))
        XCTAssertEqual(target.value as? String, "39 hr, 45 min")
    }

    func testFrenchClockActionsAndEntryLabels() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_CA", "enable-testing"]
        app.launch()

        let clockIn = app.buttons["ClockInButton"]
        XCTAssertEqual(clockIn.label, "Commencer")
        clockIn.tap()
        XCTAssertEqual(app.buttons["ClockOutButton"].label, "Arrêter")
        app.buttons["EditStartButton"].tap()
        XCTAssertTrue(app.navigationBars["Modifier l’heure de début"].exists)
        app.buttons["Annuler"].tap()
        app.buttons["ClockOutButton"].tap()
        let editEnd = app.buttons["EditEndButton"]
        XCTAssertTrue(editEnd.waitForExistence(timeout: 5))
        XCTAssertTrue(editEnd.label.contains("Arrêté à"))
        editEnd.tap()
        XCTAssertTrue(app.navigationBars["Modifier l’heure de fin"].exists)
        app.buttons["Annuler"].tap()

        app.staticTexts["OnTheClockViewButton"].tap()
        app.buttons.matching(identifier: "TimeEntryLink").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Début"].waitForExistence(timeout: 5))
        app.buttons["Modifier"].tap()
        XCTAssertTrue(app.staticTexts["Début"].exists)
    }

    func testOneTapClockingAndShortSession() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        let clockIn = app.buttons["ClockInButton"]
        clockIn.tap()
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.datePickers["ClockInDatePicker"].exists)
        XCTAssertFalse(app.buttons["StartBreakButton"].exists)
        XCTAssertFalse(app.buttons["EndBreakButton"].exists)

        // The test clock stays at 09:41. Both taps round to 09:45.
        app.buttons["ClockOutButton"].doubleTap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 5))
        app.staticTexts["OnTheClockViewButton"].tap()
        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(entries.count, 7)
        XCTAssertTrue(entries.firstMatch.label.contains("9:45"))
        XCTAssertTrue(entries.firstMatch.label.contains("10:00"))
    }

    func testCorrectBothTimesFromClockWithoutOpeningTimesheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        app.buttons["EditStartButton"].tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["SaveStartButton"].tap()
        app.buttons["ClockOutButton"].tap()

        let editEnd = app.buttons["EditEndButton"]
        XCTAssertTrue(editEnd.waitForExistence(timeout: 5))
        XCTAssertTrue(editEnd.label.contains("9:45"))
        editEnd.tap()
        let minutes = app.datePickers["ClockOutDatePicker"].pickerWheels.element(boundBy: 2)
        minutes.adjust(toPickerWheelValue: "30")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(editEnd.label.contains("9:45"))

        editEnd.tap()
        minutes.adjust(toPickerWheelValue: "30")
        app.buttons["SaveEndButton"].tap()
        XCTAssertTrue(editEnd.label.contains("9:30"))
        XCTAssertTrue(app.buttons["ClockInButton"].exists)

        app.staticTexts["OnTheClockViewButton"].tap()
        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(entries.count, 7)
        XCTAssertTrue(entries.firstMatch.label.contains("9:15"))
        XCTAssertTrue(entries.firstMatch.label.contains("9:30"))
    }

    func testCorrectStartAndClockOutFromTimesheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        app.buttons["EditStartButton"].tap()
        let picker = app.datePickers["ClockInDatePicker"]
        picker.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["SaveStartButton"].tap()
        XCTAssertTrue(app.buttons["EditStartButton"].label.contains("9:15"))

        app.staticTexts["OnTheClockViewButton"].tap()
        app.buttons["CurrentClockedInRow"].tap()

        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["CurrentClockedInRow"].exists)
        XCTAssertTrue(entries.firstMatch.label.contains("9:15"))
        XCTAssertTrue(entries.firstMatch.label.contains("9:45"))
        entries.firstMatch.tap()
        XCTAssertFalse(app.staticTexts["Breaks"].exists)
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Delete Time Entry"].exists)
        XCTAssertFalse(app.buttons["Add Break"].exists)
    }
}
