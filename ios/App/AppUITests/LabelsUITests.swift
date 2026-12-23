import XCTest

/// The event labels made by the app itself (#282, LabelsWork): with
/// `-casySeedPhone` the app fills a "Casy test" calendar on this simulator and
/// the fake backend lists it as this phone's, so the app's labeller reads its
/// five titles, asks the fake calendar-label for them and keeps the labels:
/// Dine data then counts five on this phone.
final class LabelsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    func testTheAppLabelsThisPhonesEvents() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "profile",
            "-casyPushPermission", "granted",
            "-casyLang", "da",
            "-casySeedPhone", "YES",
        ]
        app.launch()
        allowCalendarAccess()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 20))
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Dine data")).firstMatch
        // The row reads as one: "Mærkater på denne telefon, 5".
        let labels = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Mærkater på denne telefon")).firstMatch
        var seen = ""
        // The count is read as Dine data opens: again, if the labels weren't made yet.
        for _ in 0..<4 {
            for _ in 0..<12 where !(row.exists && row.isHittable) { app.screenList.swipeUp(velocity: .slow) }
            row.tap()
            XCTAssertTrue(app.navigationBars["Dine data"].waitForExistence(timeout: 10))
            for _ in 0..<12 where !(labels.exists && labels.isHittable) { app.screenList.swipeUp(velocity: .slow) }
            seen = labels.exists ? labels.label : "no row"
            if seen.hasSuffix(" 5") { return }
            app.navigationBars["Dine data"].buttons.firstMatch.tap()
            sleep(2)
        }
        XCTFail("Dine data never counted the five labels: \(seen)")
    }

    /// The whole way (#310): "Praktik" is all day all week in the phone's calendar, the AI says it
    /// takes the working hours, the phone sends that and not the title, and its sheet starts
    /// there. The slider is the owner's: their own choice, and back to the guess.
    func testAnAllDayEventStartsWhereWeGuess() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyNativeHome", "YES",
            "-casyPushPermission", "granted", "-casyLang", "da", "-casySeedPhone", "YES",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        allowCalendarAccess()
        let day = app.buttons["day.2026-10-14"]
        XCTAssertTrue(day.waitForExistence(timeout: 20))
        day.tap()
        XCTAssertTrue(app.buttons["day.back"].waitForExistence(timeout: 10))
        let event = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Praktik")).firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 20), app.debugDescription)
        let sheet = app.navigationBars["Onsdag 14. oktober"]
        let whose = app.descendants(matching: .any)["event.whose"].firstMatch
        // Labelled and sent a moment after the app opens: opened again until the guess is there.
        for _ in 0..<6 {
            event.tap()
            XCTAssertTrue(sheet.waitForExistence(timeout: 5))
            if whose.waitForExistence(timeout: 3), whose.label.contains("Vores gæt") { break }
            sheet.buttons["Færdig"].tap()
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        }
        XCTAssertTrue(whose.label.contains("Vores gæt"), app.debugDescription)
        let slider = app.descendants(matching: .any)["event.priority"].firstMatch
        XCTAssertEqual(slider.value as? String, "Optaget om dagen")
        shot("allday-guess")
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).press(
            forDuration: 0.15, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.5)))
        let guess = app.staticTexts["Vores gæt"]
        XCTAssertTrue(guess.waitForNonExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "Måske optaget")
        shot("allday-own")
        sheet.buttons["Færdig"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        event.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "Måske optaget", "their own choice is kept")
        XCTAssertFalse(guess.exists)
        // Back to where we guess: the guess again.
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.5)).press(
            forDuration: 0.15, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        XCTAssertTrue(guess.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "Optaget om dagen")
    }

    /// iOS's question about the calendars, the first time on this simulator: full access.
    private func allowCalendarAccess() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "fuld adgang", "Full Access")
        ).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }
}
