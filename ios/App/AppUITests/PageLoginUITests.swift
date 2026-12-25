import XCTest

/// The app without its page (#202). The page's login carried over: someone
/// signed in on the page before the app owned its login stays signed in once
/// the page is gone, and the page's copy is removed as it is taken, so the two
/// never refresh it both. And the app asks itself whether it is too old.
final class PageLoginUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    @MainActor private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-casyBackend", testBackend, "-casyLang", "da"] + arguments
        app.launch()
        return app
    }

    @MainActor func testThePagesLoginIsTakenOverOnce() async throws {
        // 1. Mia's login in the page's storage, as auth-js kept it, and her phone's connection:
        // the page's storage read at the first launch without a login of the app's own.
        let session = try await URLSession.shared.data(from: URL(string: "\(testBackend)/parity/session")!).0
        var app = launch([
            "-casyPageAuth", "YES", "-casyReadPage", "YES",
            // Base64: iOS reads a launch argument starting with "{" as a dictionary.
            "-casySeedPage", session.base64EncodedString(),
        ])
        let welcome = app.descendants(matching: .any)["welcome.screen"]
        XCTAssertFalse(welcome.waitForExistence(timeout: 8), "signed in with the page's login")
        // And what the page kept with it: this phone's calendar connection, not asked for again.
        let carried = app.staticTexts["home.lastAction"]
        XCTAssertTrue(carried.waitForExistence(timeout: 10))
        XCTAssertEqual(carried.label, "carried phone conn-apple")
        app.terminate()

        // 2. The app's login forgotten again: the page's was removed as it was taken.
        app = launch(["-casyPageAuth", "YES", "-casyReadPage", "YES"])
        XCTAssertTrue(welcome.waitForExistence(timeout: 15), "nothing left in the page to take")
        app.terminate()
    }

    /// Too old, with no page to say so: "Opdater appen" over everything.
    @MainActor func testWithoutThePageTheAppSaysWhenItIsTooOld() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"outdated":true}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch(["-casyPageAuth", "YES"])
        XCTAssertTrue(app.descendants(matching: .any)["update.screen"].waitForExistence(timeout: 20))
        app.terminate()
    }

    /// Signed out, an invite said yes to before there is an account (the web's
    /// `?join=1`): the account first, then the invite joins by itself.
    @MainActor func testAnInviteSaidYesToBeforeTheAccountJoinsAfterSigningIn() {
        let app = launch([
            "-casyPageAuth", "YES",
            "-casyCopied", "Kom med: https://casy.app/join/abc123",
        ])
        let paste = app.buttons["welcome.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 45), "signed out: the welcome")
        paste.tap()
        let go = app.buttons["invitePaste.go"]
        XCTAssertTrue(go.waitForExistence(timeout: 10))
        go.tap()
        let answer = app.buttons["join.answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 20), "the invite, signed out")
        XCTAssertTrue(app.staticTexts["Sommerhuset"].exists || app.descendants(matching: .any)["join.screen"].exists)
        answer.tap()
        XCTAssertTrue(app.descendants(matching: .any)["signin.screen"].waitForExistence(timeout: 10), "an account first")
        app.buttons["signin.tab.signIn"].tap()
        for (id, text) in [("signin.email", "mia@eksempel.dk"), ("signin.password", "hemmelig12")] {
            let field = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), id)
            field.tap()
            field.typeText(text)
        }
        app.buttons["signin.submit"].tap()
        // Back on the invite, joining by itself (too quick to catch under test), then home (the fake backend's join adds no group to look for).
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 20), "home, signed in")
        XCTAssertFalse(app.descendants(matching: .any)["join.screen"].exists, "joined, the invite gone")
        XCTAssertFalse(app.descendants(matching: .any)["welcome.screen"].exists)
    }

    // MARK: Someone else on the same phone (#312)

    /// Mia signs out and Oda, who is new, signs in: nothing of Mia's is left, not her votes, not
    /// her group in Planlæg. And Mia back again has it all.
    @MainActor func testTheNextPersonSeesNothingOfTheLast() {
        // `-casySeedPhone`: the app finds its votes and stars itself, as in real use.
        let app = launch(["-casyPageAuth", "YES", "-casySeedPhone", "YES", "-casyNow", "2026-10-07T08:00:00.000Z"])
        logIn(app, "mia@eksempel.dk")
        XCTAssertTrue(app.buttons["home.pill"].waitForExistence(timeout: 20), "Mia's vote")
        XCTAssertTrue(planShows(app, "Fredagsbar"), "Mia's group")
        signOut(app)

        logIn(app, "oda@eksempel.dk")
        // Long enough for an answer of Mia's still on its way to have landed.
        XCTAssertFalse(app.buttons["home.pill"].waitForExistence(timeout: 5), "Mia's vote is gone")
        XCTAssertFalse(planShows(app, "Fredagsbar"), "and her group")
        signOut(app)

        // The made-up world is Mia's again the moment she signs in.
        logIn(app, "mia@eksempel.dk")
        XCTAssertTrue(app.buttons["home.pill"].waitForExistence(timeout: 20), "Mia's vote is back")
    }

    @MainActor private func logIn(_ app: XCUIApplication, _ email: String) {
        let start = app.buttons["welcome.signIn"]
        XCTAssertTrue(start.waitForExistence(timeout: 45), "the welcome")
        start.tap()
        for (id, text) in [("signin.email", email), ("signin.password", "hemmelig12")] {
            let field = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10), id)
            field.tap()
            field.typeText(text)
        }
        app.buttons["signin.submit"].tap()
        XCTAssertTrue(app.buttons["signin.apple"].waitForNonExistence(timeout: 20), "signed in, it closes")
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 20), "home")
    }

    /// Whether Planlæg would plan with `group`, given a moment to read the groups.
    @MainActor private func planShows(_ app: XCUIApplication, _ group: String) -> Bool {
        app.buttons["home.plan"].tap()
        let bar = app.navigationBars["Planlæg"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        let row = app.buttons.matching(
            NSPredicate(format: "identifier == 'plan.group' AND label CONTAINS %@", group)).firstMatch
        let said = row.waitForExistence(timeout: 5)
        bar.buttons["Annuller"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10))
        return said
    }

    @MainActor private func signOut(_ app: XCUIApplication) {
        app.buttons["home.profile"].tap()
        let out = app.buttons["Log ud"]
        for _ in 0..<6 where !(out.exists && out.isHittable) { app.screenList.swipeUp(velocity: .fast) }
        out.tap()
    }

    // MARK: An auth email's link (#202)

    /// Signed out, the sign-in link from the email: signed in, the welcome gone.
    @MainActor func testAnEmailsLinkSignsIn() {
        let app = launch(["-casyPageAuth", "YES", "-casyOpenLink", "/sign-in?lang=da&token_hash=t1&type=magiclink"])
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 20), "home, signed in")
        XCTAssertFalse(app.descendants(matching: .any)["welcome.screen"].exists)
    }

    /// A password reset's link: signed in, and on to the new password's form.
    @MainActor func testAResetLinkOpensTheNewPasswordForm() {
        let app = launch(["-casyPageAuth", "YES", "-casyOpenLink", "/sign-in?token_hash=t2&type=recovery"])
        XCTAssertTrue(app.secureTextFields["security.newPassword"].waitForExistence(timeout: 20))
    }

    /// A link used already says so, in our words.
    @MainActor func testAnExpiredLinkSaysSo() {
        let app = launch(["-casyPageAuth", "YES", "-casyOpenLink", "/sign-in?token_hash=expired&type=magiclink"])
        XCTAssertTrue(app.staticTexts["Linket er brugt eller udløbet. Bed om et nyt."].waitForExistence(timeout: 20))
    }
}
