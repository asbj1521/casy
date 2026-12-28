import XCTest

/// Blind date (#311) for Fredagsbar on Friday 9 October, from 17: asked about on the home page
/// (its day's ring and the pill), answered in secret, and what it becomes in Mine aftaler. The
/// fake backend has it as `/reset` says: asking, on without Mia, or with her.
final class BlindDateUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    override func tearDown() { AnimationWait.ignore(false) }

    private func launch(_ blind: String, _ extra: [String] = []) async throws -> XCUIApplication {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"blind":"\#(blind)"}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        // The ring turns and knocks: the steps don't wait for it.
        AnimationWait.ignore(true)
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyLang", "da",
                "-casyNow", "2026-10-07T08:00:00.000Z",
            ] + extra
        app.launch()
        XCTAssertTrue(app.buttons["day.2026-10-09"].waitForExistence(timeout: 20))
        return app
    }

    private func says(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func close(_ app: XCUIApplication, _ words: String) { app.navigationBars.buttons[words].firstMatch.tap() }

    /// The pill opens the question; a yes and a no leave the very same card, which can be changed;
    /// answered, the pill is gone and the day opens the card again.
    @MainActor func testItIsAnsweredInSecret() async throws {
        let app = try await launch("asking")
        let pill = app.buttons["home.blind"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        XCTAssertTrue(pill.label.contains("Skal I ses fredag?"), pill.label)
        XCTAssertTrue(app.buttons["day.2026-10-09"].label.contains("Blind date"))
        shot("blind-home")
        pill.tap()
        XCTAssertTrue(app.buttons["blind.yes"].waitForExistence(timeout: 10))
        XCTAssertTrue(says(app, "Vi har fundet en mulig dato").exists)
        XCTAssertTrue(says(app, "Fredagsbar, fra kl. 17. Alle fire kan.").exists)
        XCTAssertTrue(says(app, "Emil, Jonas, Sara, ").exists)
        shot("blind-question")
        app.buttons["blind.yes"].tap()
        XCTAssertTrue(says(app, "Dit svar er gemt væk").waitForExistence(timeout: 5))
        XCTAssertTrue(says(app, "Vi siger til, hvis Fredagsbar ses fredag.").exists)
        XCTAssertFalse(app.buttons["blind.yes"].exists)
        shot("blind-kept-yes")
        app.buttons["blind.change"].tap()
        XCTAssertTrue(app.buttons["blind.no"].waitForExistence(timeout: 5))
        app.buttons["blind.no"].tap()
        XCTAssertTrue(says(app, "Dit svar er gemt væk").waitForExistence(timeout: 5))
        shot("blind-kept-no")
        close(app, "Færdig")
        XCTAssertTrue(pill.waitForNonExistence(timeout: 5))
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(says(app, "Dit svar er gemt væk").waitForExistence(timeout: 5))
        close(app, "Færdig")
        XCTAssertTrue(app.buttons["blind.change"].waitForNonExistence(timeout: 5))
        shot("blind-home-answered")
    }

    /// Put away without an answer, the question waits.
    @MainActor func testClosedUnansweredItStays() async throws {
        let app = try await launch("asking")
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(app.buttons["blind.no"].waitForExistence(timeout: 10))
        close(app, "Luk")
        XCTAssertTrue(app.buttons["blind.no"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.blind"].exists)
    }

    /// On without Mia: Svar nu, how many but not who; a yes makes it her event, with what and
    /// where for her to write, and a way out that is asked first.
    @MainActor func testJoiningMakesItAnEvent() async throws {
        let app = try await launch("on")
        XCTAssertFalse(app.buttons["home.blind"].exists)
        app.buttons["home.events"].tap()
        let row = app.buttons["events.blind"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Er du med fredag?"), row.label)
        XCTAssertTrue(row.label.contains("Fredagsbar. 2 er på"), row.label)
        shot("blind-events-join")
        row.tap()
        XCTAssertTrue(app.buttons["blindJoin.yes"].waitForExistence(timeout: 5))
        XCTAssertTrue(says(app, "Fredag bliver til noget").exists)
        XCTAssertTrue(says(app, "Blind date fra kl. 17. To er på. Er du med?").exists)
        XCTAssertFalse(says(app, "Jonas").exists, "who they are waits for your own yes")
        shot("blind-join")
        app.buttons["blindJoin.yes"].tap()
        XCTAssertTrue(says(app, "I ses fredag").waitForExistence(timeout: 10))
        XCTAssertTrue(says(app, "Jonas").exists)
        sleep(1)
        shot("blind-event")
        // It lies under the pinned button until the page is scrolled.
        app.swipeUp()
        app.buttons["event.what"].tap()
        let field = app.textFields["eventEdit.field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Bowling")
        shot("blind-edit")
        app.buttons["eventEdit.save"].tap()
        XCTAssertTrue(app.buttons["eventEdit.save"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["event.what"].label.contains("Bowling"), app.buttons["event.what"].label)
        let out = app.buttons["dated.exit"]
        for _ in 0..<3 where !out.isHittable { app.swipeUp() }
        XCTAssertTrue(out.label.contains("Jeg kan ikke alligevel"), out.label)
        out.tap()
        let yes = app.buttons["Meld mig fra"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        shot("blind-leave")
        yes.tap()
        XCTAssertTrue(out.waitForNonExistence(timeout: 10))
    }

    /// The day opens the same question; a no goes back to a list without it.
    @MainActor func testNotThisTimeLeavesTheList() async throws {
        let app = try await launch("on")
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(app.buttons["blindJoin.no"].waitForExistence(timeout: 10))
        app.buttons["blindJoin.no"].tap()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["events.blind"].exists)
    }

    /// One Mia is on: an event of hers under Kommende, its day ringed and opening the day.
    @MainActor func testOneYouAreOnIsAnEvent() async throws {
        let app = try await launch("in")
        XCTAssertTrue(app.buttons["day.2026-10-09"].label.contains("Blind date"))
        shot("blind-home-on")
        app.buttons["home.events"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "I ses fredag")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Fredagsbar. 3 er med"), row.label)
        shot("blind-events-in")
    }

    /// Its notification opens the question.
    @MainActor func testItsNotificationOpensIt() async throws {
        let app = try await launch("asking", ["-casyPush", "YES", "-casyPushTap", "/blind/blind-1"])
        XCTAssertTrue(app.buttons["blind.yes"].waitForExistence(timeout: 15))
    }

    @MainActor func testInDarkAndEnglish() async throws {
        let app = try await launch("asking", ["-casyLang", "en", "-casyTheme", "dark", "-casy.appearance", "dark"])
        XCTAssertTrue(app.buttons["home.blind"].waitForExistence(timeout: 10))
        shot("blind-home-dark")
        app.buttons["home.blind"].tap()
        XCTAssertTrue(app.buttons["blind.yes"].waitForExistence(timeout: 10))
        shot("blind-question-dark")
        app.buttons["blind.yes"].tap()
        XCTAssertTrue(app.buttons["blind.change"].waitForExistence(timeout: 5))
        shot("blind-kept-dark")
    }

    /// At iOS's largest text everything can be reached.
    @MainActor func testTheLargestText() async throws {
        let app = try await launch(
            "asking", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["home.blind"].waitForExistence(timeout: 10))
        shot("blind-home-large")
        app.buttons["home.blind"].tap()
        let no = app.buttons["blind.no"]
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        shot("blind-question-large")
        for _ in 0..<3 where !no.isHittable { app.swipeUp() }
        no.tap()
        XCTAssertTrue(app.buttons["blind.change"].waitForExistence(timeout: 5))
    }
}
