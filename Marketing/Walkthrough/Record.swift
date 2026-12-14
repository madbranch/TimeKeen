import XCTest

/// Run only by recordWalkthrough, against the installed app with real persistence and sync.
@MainActor
final class Record: XCTestCase {
    // The output timeline is in seconds. Each cue pairs it with a real event in
    // the recording and the corresponding accessibility frame, in screen points.
    private func cue(
        _ range: ClosedRange<Double>, _ frame: CGRect, radius: Double = 20,
        tap: Bool = false, clock: String? = nil
    ) throws {
        let marker: [String: Any] = [
            "source": Date().timeIntervalSince1970, "from": range.lowerBound, "to": range.upperBound,
            "x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height,
            "radius": radius, "tap": tap, "clock": clock ?? "",
        ]
        let data = try JSONSerialization.data(withJSONObject: marker)
        print("WALKTHROUGH " + String(decoding: data, as: UTF8.self))
    }

    private func tap(_ button: XCUIElement, _ range: ClosedRange<Double>, radius: Double = 28) throws {
        XCTAssertTrue(button.isHittable)
        try cue(range, button.frame.insetBy(dx: -4, dy: -4), radius: radius, tap: true)
        button.tap()
    }

    private func clock(_ element: XCUIElement) throws -> String {
        let label = element.label
        let range = try XCTUnwrap(label.range(of: #"[0-9]{1,2}:[0-9]{2}"#, options: .regularExpression))
        return String(label[range])
    }

    #if os(watchOS)
        func testStart() throws {
            continueAfterFailure = false
            let app = XCUIApplication(bundleIdentifier: "com.timekeen.TimeKeen.watchkitapp")
            app.activate()
            // The weekly goal arrives from iPhone. Don't start with an offline placeholder.
            XCTAssertTrue(app.staticTexts["Week"].waitForExistence(timeout: 30))
            sleep(3)
            try tap(app.buttons["Clock In"], 0.4...3.2, radius: 30)
            XCTAssertTrue(app.buttons["Clock Out"].waitForExistence(timeout: 15))
            XCTAssertTrue(app.buttons["1 pending"].waitForNonExistence(timeout: 30))
            sleep(2)
            let start = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Clocked in at'"))
                .firstMatch
            try cue(6.35...8.25, start.frame.insetBy(dx: -9, dy: -3), radius: 10, clock: clock(start))
            sleep(2)
        }
    #else
        private let app = XCUIApplication(bundleIdentifier: "com.timekeen.TimeKeen")

        func testFinish() throws {
            continueAfterFailure = false
            app.activate()
            XCTAssertTrue(app.buttons["ClockOutButton"].waitForExistence(timeout: 30))
            sleep(2)
            let start = app.buttons["EditStartButton"]
            try cue(8.25...9.9, start.frame.insetBy(dx: -12, dy: 2), clock: clock(start))
            sleep(2)
            try finish(solo: false)
        }

        func testSolo() throws {
            continueAfterFailure = false
            app.activate()
            XCTAssertTrue(app.buttons["ClockInButton"].waitForExistence(timeout: 15))
            sleep(4)
            try tap(app.buttons["ClockInButton"], 26.6...29.45, radius: 36)
            sleep(3)
            let start = app.buttons["EditStartButton"]
            let parts = try clock(start).split(separator: ":").compactMap { Int($0) }
            XCTAssertEqual(parts.count, 2)
            let earlier = parts[0] * 60 + parts[1] - 30
            XCTAssertGreaterThanOrEqual(
                earlier, 0, "Record away from midnight to keep both taps on the same day.")
            try tap(start, 30.2...32.85, radius: 24)
            let wheels = app.datePickers["ClockInDatePicker"].pickerWheels
            let minutes = wheels.element(boundBy: 2)
            sleep(2)
            let frame = wheels.element(boundBy: 0).frame.union(minutes.frame)
            try cue(
                33.6...36.4,
                CGRect(
                    x: frame.minX - 6, y: frame.midY - 23,
                    width: frame.width + 12, height: 46), radius: 15)
            if earlier / 60 != parts[0] {
                wheels.element(boundBy: 1).adjust(toPickerWheelValue: String(earlier / 60))
            }
            minutes.adjust(toPickerWheelValue: String(format: "%02d", earlier % 60))
            sleep(2)
            try tap(app.buttons["SaveStartButton"], 36.48...37.74, radius: 22)
            sleep(1)
            let total = app.descendants(matching: .any)["TodayTotal"]
            try cue(38.4...39.9, total.frame.insetBy(dx: -16, dy: -10), radius: 26)
            sleep(2)
            try finish(solo: true)
        }

        private func finish(solo: Bool) throws {
            let start = try clock(app.buttons["EditStartButton"])
            try tap(app.buttons["ClockOutButton"], solo ? 40...41.5 : 10...11.44, radius: 36)
            sleep(2)
            let end = app.buttons["EditEndButton"]
            let endTime = try clock(end)
            if !solo { try cue(12.25...13.9, end.frame.insetBy(dx: -12, dy: 0)) }
            sleep(2)
            try tap(app.buttons["OnTheClockViewButton"], solo ? 42.2...45.86 : 14...15.95)
            sleep(2)
            let entries = app.buttons.matching(identifier: "TimeEntryLink")
            XCTAssertEqual(entries.count, 1)
            let entry = entries.firstMatch
            XCTAssertTrue(entry.label.contains(start + " - " + endTime), entry.label)
            // A quarter-hour boundary can pass while the picker is open.
            let duration = String(entry.label.suffix(5))
            XCTAssertTrue((solo ? ["00:30", "00:45"] : ["00:15"]).contains(duration), entry.label)
            let decimal = duration == "00:15" ? "0.25" : (duration == "00:30" ? "0.50" : "0.75")
            let amount = app.staticTexts.matching(identifier: decimal).firstMatch
            let day = app.staticTexts.matching(identifier: String(duration.dropFirst())).firstMatch
            XCTAssertEqual(day.frame.midY, amount.frame.midY, accuracy: 2)
            let row = CGRect(
                x: entry.frame.minX + 8, y: day.frame.midY - 20,
                width: entry.frame.width - 16, height: 40)
            try cue(solo ? 46.8...49.05 : 16.8...18.9, row, radius: 13)
            sleep(2)
            try tap(entry, solo ? 49.12...51 : 19...21)
            sleep(2)
            let details = app.staticTexts["Duration"].frame.union(app.staticTexts["End"].frame)
            // SwiftUI exposes each LabeledContent value with its label.
            XCTAssertTrue(app.staticTexts["Duration, " + duration].exists)
            try cue(
                solo ? 51.9...55 : 21.95...25.9,
                CGRect(
                    x: row.minX - 12, y: details.minY - 20, width: row.width + 24,
                    height: details.height + 40), radius: 29)
            sleep(3)
        }
    #endif
}
