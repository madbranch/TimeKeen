import XCTest

@MainActor
final class TimeKeenUITests: XCTestCase {
    func testSiriTipFollowsClockAndStaysDismissedAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["enable-testing"]
        app.launch()
        let phrase = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Time Keen")).firstMatch
        XCTAssertTrue(phrase.waitForExistence(timeout: 5))
        let clockInPhrase = phrase.label
        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.buttons["ClockOutButton"].isHittable)
        XCTAssertTrue(phrase.waitForExistence(timeout: 5))
        XCTAssertNotEqual(phrase.label, clockInPhrase)
        app.buttons["xmark"].tap()
        XCTAssertTrue(phrase.waitForNonExistence(timeout: 5))
        app.buttons["ClockOutButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.buttons["ClockInButton"].isHittable)
        XCTAssertFalse(phrase.exists)
        app.terminate()
        app.launchArguments.append("keep-siri-tip-preference")
        app.launch()
        XCTAssertTrue(app.buttons["ClockInButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["xmark"].exists)
    }

    func testClockAndTimesheetAtLargestTextSize() {
        continueAfterFailure = false
        for (language, locale) in [("en", "en_US"), ("fr", "fr_CA")] {
            let french = language == "fr"
            let app = XCUIApplication()
            app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", locale,
                                    "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                                    "enable-testing"]
            app.launch()
            let start = app.buttons["ClockInButton"]
            let stop = app.buttons["ClockOutButton"]
            XCTAssertEqual(start.label, french ? "Commencer" : "Clock In")
            XCTAssertTrue(start.isHittable)
            let position = start.frame.midY
            start.tap()
            app.buttons["ConfirmClockButton"].tap()
            XCTAssertEqual(stop.label, french ? "Arrêter" : "Clock Out")
            XCTAssertTrue(stop.isHittable)
            XCTAssertEqual(stop.frame.midY, position, accuracy: 1)
            let session = app.staticTexts["ClockInDurationText"].label
            XCTAssertEqual(session, french ? "Session en cours · 0\u{a0}minute" : "Current session · 0 minutes")
            app.buttons["EditStartButton"].tap()
            app.buttons[french ? "Annuler" : "Cancel"].tap()
            stop.tap()
            app.buttons["ConfirmClockButton"].tap()
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["EditEndButton"].exists)
            app.buttons["OnTheClockViewButton"].tap()
            let title = app.staticTexts["InlineTimesheetTitle"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertEqual(title.label, french ? "9 sept. – 15 sept." : "Sep 9 – Sep 15")
            XCTAssertTrue(app.staticTexts[french ? "18,25 heures décimales" : "18.25 decimal hours"].exists)
            app.terminate()
        }
    }

    func testResizingKeepsRunningSessionNotesAndUnsavedStartTime() {
        continueAfterFailure = false
        let device = XCUIDevice.shared
        device.orientation = .portrait
        defer { device.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        let notes = app.textFields["Notes"]
        notes.tap()
        notes.typeText("Planning\n")
        app.buttons["EditStartButton"].tap()
        let minutes = app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2)
        minutes.adjust(toPickerWheelValue: "15")
        device.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["SaveStartButton"].isEnabled)
        app.buttons["SaveStartButton"].tap()

        let clockOut = app.buttons["ClockOutButton"]
        XCTAssertTrue(clockOut.isHittable)
        let timesheet = app.staticTexts["InlineTimesheetTitle"]
        // The outer Duo display can remain in portrait after a device rotation.
        if app.windows.firstMatch.frame.width >= 640 {
            XCTAssertTrue(timesheet.waitForExistence(timeout: 5))
            XCTAssertEqual(timesheet.label, "Sep 9 – Sep 15")
            XCTAssertLessThan(clockOut.frame.maxX, timesheet.frame.minX)
            XCTAssertTrue(app.staticTexts["18.43"].exists)
        } else {
            XCTAssertFalse(timesheet.exists)
            XCTAssertTrue(app.buttons["OnTheClockViewButton"].label.contains("18 hours, 26 minutes of 40 hours"))
        }
        XCTAssertEqual(notes.value as? String, "Planning")

        device.orientation = .portrait
        XCTAssertTrue(app.buttons["EditStartButton"].label.contains("9:15"))
        XCTAssertEqual(notes.value as? String, "Planning")
        clockOut.tap()
        app.buttons["ConfirmClockButton"].tap()
        app.buttons["OnTheClockViewButton"].tap()
        XCTAssertTrue(app.staticTexts["18.50"].waitForExistence(timeout: 5))
        app.buttons.matching(identifier: "TimeEntryLink").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Planning"].waitForExistence(timeout: 5))
    }

    func testDailyTotalsMatchClockAndShowBothFormats() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()
        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertTrue(week.label.contains("18 hours of 40 hours"), week.label)
        week.tap()
        XCTAssertTrue(app.buttons["CurrentTimeSheetDoneButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Sep 9 – Sep 15"].exists)
        for value in ["Mon, Sep 9", "7:30", "7.50", "Tue, Sep 10", "9:30", "9.50",
                      "Wed, Sep 11", "1:00", "1.00", "Sun, Sep 15", "0:00", "0.00", "18:00", "18.00"] {
            XCTAssertTrue(app.staticTexts[value].exists, value)
        }
        app.buttons["CurrentTimeSheetDoneButton"].tap()
        app.buttons["TimeSheetsButton"].tap()
        app.buttons.matching(identifier: "PayPeriodLink").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["18.00"].waitForExistence(timeout: 5))
    }

    func testFirstLaunchShowsEmptyWeekAndLetsYouSetTarget() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing", "empty-timesheet"]
        app.launch()

        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        XCTAssertTrue(week.label.contains("0 minutes of 40 hours"), week.label)
        XCTAssertTrue(week.label.contains("40 hours left"), week.label)
        XCTAssertEqual(app.descendants(matching: .any)["TodayTotal"].value as? String, "0 minutes")
        XCTAssertTrue(app.buttons["ClockInButton"].isHittable)
        app.buttons["SetWeeklyTargetButton"].tap()
        XCTAssertTrue(app.staticTexts["Your timesheet covers Monday through Sunday."].waitForExistence(timeout: 5))
        XCTAssertEqual(app.datePickers.count, 0)
        app.steppers["WeeklyTargetStepper"].buttons["WeeklyTargetStepper-Decrement"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(week.label.contains("39 hours, 45 minutes left"), week.label)
        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.buttons["ClockOutButton"].isHittable)
        XCTAssertFalse(app.buttons["SetWeeklyTargetButton"].exists)
        XCTAssertTrue(week.label.contains("0 minutes of 39 hours, 45 minutes"), week.label)
    }

    func testTargetReachedThenExceededByRunningSession() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing",
                                "-WeeklyTargetMinutes", "1080"]
        app.launch()
        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertTrue(week.label.contains("Target reached"), week.label)
        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(week.label.contains("18 hours of 18 hours"), week.label)

        // At 09:41 the rounded start is still in the future. Correct it to
        // 09:30, then verify both the live 11 minutes and the saved quarter hour.
        app.buttons["EditStartButton"].tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "30")
        app.buttons["SaveStartButton"].tap()
        XCTAssertTrue(week.label.contains("11 minutes over target"), week.label)
        app.buttons["ClockOutButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.buttons["ClockInButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(week.label.contains("15 minutes over target"), week.label)
    }

    func testWeekdayAndTargetSurviveTimesheetFrequencyChange() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // The sample date is Wednesday. A Tuesday period end excludes the 17 hours
        // worked on Monday and Tuesday, even on a Sunday-first device.
        let tuesday = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2024, month: 7, day: 23)))
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing",
                                "-EndOfLastPayPeriod", tuesday.timeIntervalSinceReferenceDate.description]
        app.launch()

        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertTrue(week.label.contains("1 hour of 40 hours"), week.label)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Your timesheet covers Wednesday through Tuesday."].waitForExistence(timeout: 5))
        app.buttons["Week starts on, Wednesday"].tap()
        app.buttons["Monday"].tap()
        XCTAssertTrue(app.staticTexts["Your timesheet covers Monday through Sunday."].exists)
        let target = app.steppers["WeeklyTargetStepper"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.value as? String, "40 hr")
        target.buttons["WeeklyTargetStepper-Decrement"].tap()
        XCTAssertEqual(target.value as? String, "39 hr, 45 min")
        app.buttons["Timesheet frequency, Weekly"].tap()
        app.buttons["Monthly"].tap()
        XCTAssertTrue(app.buttons["Timesheet ends on, Last day"].exists)
        app.buttons["Done"].tap()

        XCTAssertTrue(week.label.contains("18 hours of 39 hours, 45 minutes"), week.label)
        XCTAssertTrue(week.label.contains("21 hours, 45 minutes left"), week.label)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Timesheet frequency, Monthly"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Week starts on, Monday"].exists)
        XCTAssertEqual(target.value as? String, "39 hr, 45 min")
        app.buttons["Done"].tap()
        week.tap()
        XCTAssertTrue(app.staticTexts["18.00"].waitForExistence(timeout: 5))
        app.buttons["Week, Sep 9 – Sep 15"].tap()
        app.buttons["Sep 2 – Sep 8"].tap()
        XCTAssertTrue(app.staticTexts["Mon, Sep 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Sun, Sep 8"].exists)
    }

    func testTimesheetFrequencyShowsOnlyRelevantControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()
        app.buttons["Settings"].tap()
        app.buttons["Timesheet frequency, Weekly"].tap()
        app.buttons["Every two weeks"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Choose the first day of any timesheet. Your week starts on Monday."].exists)
        app.buttons["Timesheet frequency, Every two weeks"].tap()
        app.buttons["Every four weeks"].tap()
        XCTAssertEqual(app.datePickers.count, 1)
        app.buttons["Timesheet frequency, Every four weeks"].tap()
        app.buttons["Twice monthly"].tap()
        XCTAssertTrue(app.staticTexts["Timesheets cover the 1st through the 15th and the 16th through the end of the month."].exists)
        XCTAssertEqual(app.datePickers.count, 0)
        XCTAssertTrue(app.buttons["Week starts on, Monday"].exists)
    }

    func testFrenchClockActionsAndEntryLabels() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_CA", "enable-testing"]
        app.launch()

        let clockIn = app.buttons["ClockInButton"]
        XCTAssertEqual(clockIn.label, "Commencer")
        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertTrue(week.label.contains("Cette semaine"), week.label)
        XCTAssertTrue(week.label.contains("Il reste 22\u{a0}heures"), week.label)
        app.buttons["Paramètres"].tap()
        XCTAssertTrue(app.staticTexts["Ta feuille de temps couvre la période du lundi au dimanche."].waitForExistence(timeout: 5))
        app.buttons["Terminer"].tap()
        clockIn.tap()
        XCTAssertTrue(app.buttons["ConfirmClockButton"].label.contains("Commencer à"))
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertEqual(app.buttons["ClockOutButton"].label, "Arrêter")
        app.buttons["EditStartButton"].tap()
        XCTAssertTrue(app.navigationBars["Modifier l’heure de début"].exists)
        app.buttons["Annuler"].tap()
        app.buttons["ClockOutButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        let editEnd = app.buttons["EditEndButton"]
        XCTAssertTrue(editEnd.waitForExistence(timeout: 5))
        XCTAssertTrue(editEnd.label.contains("Arrêté à"))
        editEnd.tap()
        XCTAssertTrue(app.navigationBars["Modifier l’heure de fin"].exists)
        app.buttons["Annuler"].tap()

        app.buttons["OnTheClockViewButton"].tap()
        XCTAssertTrue(app.staticTexts["Heures décimales"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["18,25"].exists)
        app.buttons.matching(identifier: "TimeEntryLink").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Début"].waitForExistence(timeout: 5))
        app.buttons["Modifier"].tap()
        XCTAssertTrue(app.staticTexts["Début"].exists)
    }

    func testChooseEarlierTimesBeforeSavingAndCancelWithoutChangingTheClock() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()
        let confirm = app.buttons["ConfirmClockButton"]
        let clockIn = app.buttons["ClockInButton"]
        let clockOut = app.buttons["ClockOutButton"]
        clockIn.tap()
        XCTAssertTrue(confirm.label.contains("9:45"))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(clockIn.isHittable)
        clockIn.tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        XCTAssertTrue(confirm.label.contains("9:15"))
        confirm.tap()
        XCTAssertTrue(app.buttons["EditStartButton"].label.contains("9:15"))
        clockOut.tap()
        XCTAssertTrue(confirm.label.contains("9:45"))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(clockOut.isHittable)
        clockOut.tap()
        app.datePickers["ClockOutDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "30")
        XCTAssertTrue(confirm.label.contains("9:30"))
        confirm.tap()
        XCTAssertTrue(app.buttons["EditEndButton"].label.contains("9:30"))
        XCTAssertEqual(app.descendants(matching: .any)["TodayTotal"].value as? String, "1 hour, 15 minutes")
    }

    func testConfirmRoundedFutureStartAndShortSession() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        let clockIn = app.buttons["ClockInButton"]
        clockIn.tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.datePickers["ClockInDatePicker"].exists)
        XCTAssertFalse(app.buttons["StartBreakButton"].exists)
        XCTAssertFalse(app.buttons["EndBreakButton"].exists)

        // At 09:41 the 09:45 start already counts as clocked in.
        XCTAssertTrue(app.buttons["EditStartButton"].label.contains("9:45"))
        app.buttons["ClockOutButton"].tap()
        let confirm = app.buttons["ConfirmClockButton"]
        XCTAssertTrue(confirm.label.contains("10:00"))
        confirm.doubleTap()
        XCTAssertTrue(clockIn.waitForExistence(timeout: 5))
        app.buttons["OnTheClockViewButton"].tap()
        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(entries.firstMatch.label.contains("9:45"))
        XCTAssertTrue(entries.firstMatch.label.contains("10:00"))
        XCTAssertTrue(app.staticTexts["18.25"].exists)
        app.swipeUp()
        XCTAssertEqual(entries.count, 7)
    }

    func testCorrectBothTimesFromClockWithoutOpeningTimesheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        let today = app.descendants(matching: .any)["TodayTotal"]
        let week = app.buttons["OnTheClockViewButton"]
        XCTAssertEqual(today.value as? String, "1 hour")
        let clockInY = app.buttons["ClockInButton"].frame.midY
        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertEqual(app.buttons["ClockOutButton"].frame.midY, clockInY, accuracy: 1)
        app.buttons["EditStartButton"].tap()
        app.datePickers["ClockInDatePicker"].pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["SaveStartButton"].tap()
        XCTAssertEqual(today.value as? String, "1 hour, 26 minutes")
        XCTAssertTrue(week.label.contains("18 hours, 26 minutes of 40 hours"), week.label)
        XCTAssertTrue(week.label.contains("21 hours, 34 minutes left"), week.label)
        XCTAssertTrue(app.staticTexts["ClockInDurationText"].label.contains("26 minutes"))
        app.buttons["ClockOutButton"].tap()
        app.buttons["ConfirmClockButton"].tap()

        let editEnd = app.buttons["EditEndButton"]
        XCTAssertTrue(editEnd.waitForExistence(timeout: 5))
        XCTAssertTrue(editEnd.label.contains("9:45"))
        XCTAssertEqual(today.value as? String, "1 hour, 30 minutes")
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
        XCTAssertEqual(today.value as? String, "1 hour, 15 minutes")
        XCTAssertTrue(week.label.contains("18 hours, 15 minutes of 40 hours"), week.label)

        app.buttons["OnTheClockViewButton"].tap()
        let entries = app.buttons.matching(identifier: "TimeEntryLink")
        XCTAssertTrue(entries.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(entries.firstMatch.label.contains("9:15"))
        XCTAssertTrue(entries.firstMatch.label.contains("9:30"))
        XCTAssertTrue(app.staticTexts["1:15"].exists)
        XCTAssertTrue(app.staticTexts["1.25"].exists)
        XCTAssertTrue(app.staticTexts["18:15"].exists)
        XCTAssertTrue(app.staticTexts["18.25"].exists)
        app.swipeUp()
        XCTAssertEqual(entries.count, 7)
    }

    func testCorrectStartAndClockOutFromTimesheet() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "enable-testing"]
        app.launch()

        app.buttons["ClockInButton"].tap()
        app.buttons["ConfirmClockButton"].tap()
        app.buttons["EditStartButton"].tap()
        let picker = app.datePickers["ClockInDatePicker"]
        picker.pickerWheels.element(boundBy: 2).adjust(toPickerWheelValue: "15")
        app.buttons["SaveStartButton"].tap()
        XCTAssertTrue(app.buttons["EditStartButton"].label.contains("9:15"))

        app.buttons["OnTheClockViewButton"].tap()
        XCTAssertTrue(app.staticTexts["18:26"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["18.43"].exists)
        app.buttons["CurrentClockedInRow"].tap()
        app.buttons["ConfirmClockButton"].tap()
        XCTAssertTrue(app.staticTexts["18.50"].waitForExistence(timeout: 5))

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
