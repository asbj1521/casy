import XCTest

/// More people on an agreed event (#342), and something new at the same time as one (#343), on
/// the fake backend: a dinner Mia is asked to, Emil not on her Julefrokost, and a clash with it.
final class JoiningUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ seed: String, _ extra: [String] = [], screen: String = "events") async throws -> XCUIApplication {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(seed.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyOpenScreen", screen, "-casyPushPermission", "granted",
            "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
        ] + extra
        app.launch()
        return app
    }

    private func says(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func open(_ app: XCUIApplication, _ title: String, screen: String = "dated.screen") {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        XCTAssertTrue(app.scrollViews[screen].waitForExistence(timeout: 10))
    }

    /// Clear of the bar along the bottom, which softens and covers what is under it.
    private func reach(_ app: XCUIApplication, _ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10))
        for _ in 0..<5 where element.frame.maxY > app.frame.height - 190 { app.swipeUp(velocity: .slow) }
    }

    /// Asked to a dinner: in Svar nu, its own screen with the question, and a yes makes it mine there.
    @MainActor func testAYesToAnAskMakesItMine() async throws {
        let app = try await launch(#"{"asked":true}"#)
        let row = app.buttons["events.asked"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertTrue(row.label.contains("Middag") && row.label.contains("Fredagsbar. Er du med?"), row.label)
        shot("asked-list")
        open(app, "Middag")
        XCTAssertTrue(app.staticTexts["Sara spørger, om du er med."].exists)
        XCTAssertFalse(app.buttons["dated.exit"].exists)
        XCTAssertFalse(app.buttons["event.saveShortcut"].exists)
        shot("asked")
        app.buttons["ask.yes"].tap()
        XCTAssertTrue(app.buttons["dated.exit"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["ask.yes"].exists)
        // A no of mine moves nothing for those who agreed on it: I leave it instead.
        XCTAssertFalse(app.buttons["Kan ikke alligevel"].exists)
        shot("asked-yes")
    }

    /// A no goes back to the list, where it no longer is.
    @MainActor func testANoTakesItOffTheList() async throws {
        let app = try await launch(#"{"asked":true}"#)
        open(app, "Middag")
        app.buttons["ask.no"].tap()
        XCTAssertTrue(app.staticTexts["Kommende"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["events.asked"].exists)
    }

    /// Emil isn't on the Julefrokost: he is asked, and stands apart until he says yes.
    @MainActor func testSomebodyLeftOutIsAsked() async throws {
        let app = try await launch(#"{"missing":true}"#)
        open(app, "Julefrokost")
        let missing = app.buttons["dated.missing"]
        reach(app, missing)
        XCTAssertTrue(missing.label.contains("1 i gruppen er ikke med"), missing.label)
        shot("missing")
        missing.tap()
        let ask = app.buttons["dated.ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Hvem skal med?"].exists)
        shot("missing-pick")
        ask.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 10))
        XCTAssertTrue(missing.waitForNonExistence(timeout: 5))
        app.swipeDown()
        XCTAssertTrue(says(app, "Emil: ").waitForExistence(timeout: 5))
        shot("missing-asked")
    }

    /// Something new at the same time: said on the event, with one way to say no, until I still come.
    @MainActor func testAClashIsSaidUntilIStillCome() async throws {
        let app = try await launch(#"{"clash":true}"#)
        open(app, "Julefrokost")
        XCTAssertTrue(says(app, "Du har fået noget andet på samme tid").waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Kan ikke alligevel")).count, 1)
        shot("clash")
        let keep = app.buttons["dated.keep"]
        reach(app, keep)
        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 10))
        XCTAssertFalse(says(app, "Du har fået noget andet på samme tid").exists)
    }

    /// And "Kan ikke alligevel" there asks first, as ever.
    @MainActor func testAClashIsAskedAboutBeforeItMovesTheDate() async throws {
        let app = try await launch(#"{"clash":true}"#)
        open(app, "Julefrokost")
        let cant = app.buttons["dated.cant"]
        reach(app, cant)
        cant.tap()
        XCTAssertTrue(app.staticTexts["Er du sikker?"].waitForExistence(timeout: 5))
        shot("clash-cant")
    }

    /// Dark and in English, and at the largest text size: looked at by hand.
    @MainActor func testTheyLookRightInEveryLook() async throws {
        let looks: [(String, [String])] = [
            ("dark-en", ["-casyTheme", "dark", "-casyLang", "en"]),
            ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        for (name, extra) in looks {
            var app = try await launch(#"{"asked":true}"#, extra)
            XCTAssertTrue(app.buttons["events.asked"].waitForExistence(timeout: 20))
            shot("asked-list-\(name)")
            app.buttons["events.asked"].tap()
            XCTAssertTrue(app.buttons["ask.yes"].waitForExistence(timeout: 10))
            shot("asked-\(name)")
            app = try await launch(#"{"clash":true,"missing":true}"#, extra)
            open(app, "Julefrokost")
            let clash = app.buttons["dated.keep"]
            reach(app, clash)
            shot("clash-\(name)")
            let missing = app.buttons["dated.missing"]
            reach(app, missing)
            missing.tap()
            XCTAssertTrue(app.buttons["dated.ask"].waitForExistence(timeout: 5))
            shot("missing-pick-\(name)")
        }
    }

    /// A long value goes under its label at the large text sizes, never through a word (#346):
    /// Planlæg's rows, and a vote's deadline.
    @MainActor func testLongValuesGoUnderTheirLabels() async throws {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for (lang, deadline, days) in [("da", "Svarfrist", "3 dage"), ("en", "Deadline", "3 days")] {
            var app = try await launch("{}", large + ["-casyLang", lang], screen: "plan")
            reach(app, app.buttons["plan.row.time"])
            shot("values-plan-\(lang)")
            app = try await launch("{}", large + ["-casyLang", lang])
            open(app, "Biograf", screen: "vote.screen")
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", deadline)).firstMatch
            reach(app, row)
            row.tap()
            app.buttons[days].tap()
            let set = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", deadline, ":"))
                .firstMatch
            XCTAssertTrue(set.waitForExistence(timeout: 10))
            shot("values-deadline-\(lang)")
        }
    }
}
