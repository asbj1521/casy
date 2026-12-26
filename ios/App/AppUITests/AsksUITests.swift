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

/// Being told that people find each other by name (#334): what is new for an account from
/// before friends, the name to be found by for a new one, before anything else is asked.
final class FriendsNewsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func seed(_ json: String) async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(json.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func home(_ more: [String] = [], lang: String = "da") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyAsks", "YES",
                "-casyLang", lang, "-casyNow", "2026-10-07T08:00:00.000Z",
            ] + more
        app.launch()
        return app
    }

    /// Told once, with one way on; the AI's question waits for the next launch.
    @MainActor func testAnAccountFromBeforeIsToldWhatIsNew() async throws {
        try await seed(#"{"untold":"before","aiConsent":false}"#)
        let app = home()
        let next = app.buttons["friendsNews.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Nyt: venner"].exists)
        XCTAssertTrue(app.staticTexts["Emil, Freja og 3 andre er nu dine venner"].exists)
        XCTAssertTrue(app.staticTexts["Søg efter dine venner"].exists)
        XCTAssertFalse(app.buttons["Ikke nu"].exists)
        Thread.sleep(forTimeInterval: 0.6)
        shot("news-before")
        app.staticTexts["Nyt: venner"].swipeDown(velocity: .fast)
        XCTAssertFalse(next.waitForNonExistence(timeout: 2), "no swipe puts it away")
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 4), "one question at a time")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 20))
        XCTAssertFalse(next.exists)
    }

    /// A new account sees the name it is found by, and nothing about what was before.
    @MainActor func testANewAccountGivesItsName() async throws {
        try await seed(#"{"untold":"new"}"#)
        let app = home()
        let name = app.textFields["friendsNews.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        XCTAssertEqual(name.value as? String, "Mia Jensen")
        XCTAssertFalse(app.staticTexts["Søg efter dine venner"].exists)
        Thread.sleep(forTimeInterval: 0.6)
        shot("news-new")
        name.tap()
        name.typeText(" Holm")
        Thread.sleep(forTimeInterval: 0.6)
        shot("news-typing")
        app.buttons["friendsNews.next"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 10))
        app.buttons["home.profile"].tap()
        XCTAssertTrue(app.staticTexts["Mia Jensen Holm"].waitForExistence(timeout: 10))
    }

    /// Nobody is found by no name: it is asked for, and there is no going on without it.
    @MainActor func testAMissingNameIsAskedFor() async throws {
        try await seed(#"{"untold":"before","unnamed":true}"#)
        let app = home()
        let name = app.textFields["friendsNews.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        let next = app.buttons["friendsNews.next"]
        XCTAssertFalse(next.isEnabled)
        shot("news-unnamed")
        name.tap()
        name.typeText("Mia")
        XCTAssertTrue(next.isEnabled)
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 10))
    }

    /// Dark, English and the largest text: everything there, the button in reach.
    @MainActor func testInTheDarkAndLarge() async throws {
        for (kind, what) in [("before", "news-before"), ("new", "news-new")] {
            try await seed(#"{"untold":"\#(kind)"}"#)
            for (look, more, lang) in [
                ("dark", ["-casyTheme", "dark", "-casy.appearance", "dark"], "en"),
                ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "da"),
            ] {
                let app = home(more, lang: lang)
                XCTAssertTrue(app.buttons["friendsNews.next"].waitForExistence(timeout: 20))
                Thread.sleep(forTimeInterval: 0.6)
                XCTAssertTrue(app.buttons["friendsNews.next"].isHittable)
                shot("\(what)-\(look)")
                app.terminate()
            }
        }
    }
}
