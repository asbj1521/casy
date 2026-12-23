import XCTest

/// The small asks (#200): the AI's question on its own, what is said before
/// iOS's question about notifications, and an app too old to go on.
final class AsksUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"aiConsent":false}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func launch(_ screen: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend,
                "-casyOpenScreen", screen,
                "-casyLang", "da",
            ] + extra
        app.launch()
        return app
    }

    /// Four pages, then Tillad: the sheet closes on the yes.
    func testTheAiQuestionOnItsOwn() {
        let app = launch("aiConsent")
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 20))
        let next = app.buttons["aiConsent.next"]
        for _ in 0..<3 { next.tap() }
        next.tap()
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForNonExistence(timeout: 10))
    }

    /// The home page asks it by itself once nothing lies over the month (#310), and an answer is
    /// final there: a sheet opened and closed again brings no second question.
    func testTheHomePageAsksForTheAiOnce() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyAsks", "YES",
            "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let question = app.navigationBars["Slå AI til?"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        app.buttons["Ikke nu"].firstMatch.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10))
        app.buttons["home.profile"].tap()
        let profile = app.navigationBars["Profil"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.buttons["Færdig"].tap()
        XCTAssertTrue(profile.waitForNonExistence(timeout: 10))
        XCTAssertFalse(question.waitForExistence(timeout: 4))
    }

    /// Somebody who had the AI on before the guesses about all-day events came (#310) is asked
    /// about those alone: one page, and their yes is to the wording they read.
    func testOnlyWhatIsNewIsAskedOfSomebodyWithTheAiOn() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"aiConsent":"old"}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyAsks", "YES",
            "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let question = app.navigationBars["Gæt på heldagsaftaler?"]
        XCTAssertTrue(question.waitForExistence(timeout: 20))
        let allow = app.buttons["aiConsent.next"]
        XCTAssertTrue(allow.label.contains("Tillad"), allow.label)
        shot("consent-new")
        allow.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10))
        // The server's word on it, on the next launch: nothing left to ask.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 20))
        XCTAssertFalse(question.waitForExistence(timeout: 5))
    }

    /// Ikke nu closes it too, with nothing changed.
    func testTheAiQuestionNotNow() {
        let app = launch("aiConsent")
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 20))
        app.buttons["Ikke nu"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForNonExistence(timeout: 10))
    }

    /// Nothing to put away: Fortsæt goes to iOS, and the sheet goes with its answer.
    func testThePushAskLeadsOnlyToIos() {
        let app = launch("push", ["-casyPushAnswer", "granted"])
        XCTAssertTrue(app.staticTexts["Få besked, når de andre har svaret"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Ikke nu"].exists)
        shot("push-ask")
        app.buttons["push.enable"].tap()
        XCTAssertTrue(app.buttons["push.enable"].waitForNonExistence(timeout: 10))
    }

    /// If turning them on failed, it says so and can then be put away.
    func testThePushAskAfterAFailure() {
        let app = launch("push", ["-casyPushAnswer", "failed"])
        let enable = app.buttons["push.enable"]
        XCTAssertTrue(enable.waitForExistence(timeout: 20))
        enable.tap()
        XCTAssertTrue(
            app.staticTexts["Notifikationer kunne ikke slås til. Prøv igen."].waitForExistence(timeout: 10))
        app.buttons["Ikke nu"].firstMatch.tap()
        XCTAssertTrue(enable.waitForNonExistence(timeout: 10))
    }

    /// Too old: over everything, with nothing but the way to update.
    func testAnAppTooOld() {
        let app = launch("update")
        XCTAssertTrue(app.staticTexts["Opdater appen"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Færdig"].exists)
        shot("update")
    }
}
