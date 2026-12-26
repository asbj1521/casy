import XCTest

/// "Indsæt link" natively (#282): the welcome's way back to an invite, as the
/// web's InvitePasteSheet. A link typed in, or found in what is copied (a test
/// hands it over with `-casyCopied`, never the real pasteboard), opens the
/// invite's page; copied text with no invite in it says so.
final class InviteUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    /// Signed out, as a friend who just installed the app: the page asks for the welcome.
    private func launch(copied: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyPageAuth", "YES",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        if let copied { app.launchArguments += ["-casyCopied", copied] }
        app.launch()
        return app
    }

    /// The welcome's "Indsæt link", and the sheet it opens over the welcome.
    private func openSheet(_ app: XCUIApplication) -> XCUIElement {
        let paste = app.buttons["welcome.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 45), "the welcome's Indsæt link")
        paste.tap()
        let go = app.buttons["invitePaste.go"]
        XCTAssertTrue(go.waitForExistence(timeout: 10), "the paste sheet")
        XCTAssertTrue(app.descendants(matching: .any)["welcome.screen"].exists, "over the welcome, not instead of it")
        return go
    }

    /// The invite's page, whoever draws it: the group the fake backend's link leads to.
    private func invitePage(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Sommerhuset")).firstMatch
    }

    func testALinkTypedInOpensTheInvite() {
        let app = launch()
        let go = openSheet(app)
        XCTAssertEqual(go.label, "Indsæt link", "nothing typed: the button reads what is copied")
        let field = app.textFields["invitePaste.field"]
        field.tap()
        field.typeText("https://casy.app/join/abc123")
        XCTAssertTrue(app.buttons["Åbn invitation"].waitForExistence(timeout: 5), "a link: the button opens it")
        app.buttons["invitePaste.go"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["welcome.screen"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(invitePage(app).waitForExistence(timeout: 20), "the invite's page")
    }

    func testTheButtonFindsTheInviteInWhatIsCopied() {
        let app = launch(copied: "Kom med i gruppen: https://casy.app/join/abc123!")
        openSheet(app).tap()
        XCTAssertTrue(invitePage(app).waitForExistence(timeout: 20), "the invite's page")
    }

    func testCopiedTextWithoutAnInviteSaysSo() {
        let app = launch(copied: "Ses på fredag")
        openSheet(app).tap()
        let note = app.staticTexts["invitePaste.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertTrue(note.label.hasPrefix("Intet invitationslink fundet"))
        XCTAssertTrue(app.textFields["invitePaste.field"].exists, "the field, to paste it in by hand")
        app.buttons["Annuller"].tap()
        XCTAssertTrue(app.buttons["invitePaste.go"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["welcome.paste"].exists, "back on the welcome")
    }

    /// Signed in, the invite's page natively: Bliv medlem joins, and the page closes for home.
    func testJoiningFromTheInvitesPage() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "join:abc123",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        XCTAssertTrue(invitePage(app).waitForExistence(timeout: 20), "the group the link leads to")
        XCTAssertTrue(app.staticTexts["Sara har inviteret dig til"].exists, "who asked")
        let answer = app.buttons["join.answer"]
        XCTAssertEqual(answer.label, "Bliv medlem")
        answer.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["join.screen"].waitForNonExistence(timeout: 15), "joined, it closes")
    }

    /// A link that no longer works says why, and leads home.
    func testABrokenLinkSaysWhy() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "join:expired-token",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["Invitationen virker ikke"].waitForExistence(timeout: 20))
        app.buttons["join.home"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["join.screen"].waitForNonExistence(timeout: 10))
    }

    private func openFriendLink(_ token: String, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-casyBackend", testBackend, "-casyOpenScreen", "friend:\(token)", "-casyNow", "2026-10-07T08:00:00.000Z"]
            + (more.contains("-casyLang") ? more : ["-casyLang", "da"] + more)
        app.launch()
        return app
    }

    private func picture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private let promise = "I ser, hvornår hinanden er optaget, men aldrig med hvad. I kan begge stoppe når som helst."

    /// A friend link (#226, #334): who asks, what a yes shows, and on to Venner, friends.
    func testAFriendLinkMakesFriends() {
        let app = openFriendLink("abc123")
        XCTAssertTrue(app.staticTexts["Sara vil være venner"].waitForExistence(timeout: 20), "who asked")
        XCTAssertTrue(app.staticTexts[promise].exists, "what it shows, before the yes")
        picture(app, "friend-link")
        let answer = app.buttons["friendLink.answer"]
        XCTAssertEqual(answer.label, "Bliv venner")
        answer.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["friendLink.screen"].waitForNonExistence(timeout: 15), "friends, it closes")
        XCTAssertTrue(app.buttons["friends.friend.Sara Ny"].waitForExistence(timeout: 15), "on Venner, a friend")
    }

    /// Somebody used it before you, or it is from before it said what a yes means: she is asked.
    func testAUsedOrOlderFriendLinkAsksWhoeverMadeIt() {
        for token in ["used-token", "older-token"] {
            let app = openFriendLink(token)
            let answer = app.buttons["friendLink.answer"]
            XCTAssertTrue(answer.waitForExistence(timeout: 20))
            answer.tap()
            let sara = app.buttons["person.Sara Ny"]
            XCTAssertTrue(sara.waitForExistence(timeout: 15), "on Venner, waiting for her")
            XCTAssertTrue(sara.label.contains("Spurgt"), sara.label)
            XCTAssertFalse(app.buttons["friends.friend.Sara Ny"].exists)
            app.terminate()
        }
    }

    func testTheFriendLinkReadsInEnglishDarkAndLarge() {
        let app = openFriendLink(
            "abc123",
            [
                "-casyLang", "en", "-casyTheme", "dark", "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXL",
            ])
        XCTAssertTrue(app.staticTexts["Sara wants to be friends"].waitForExistence(timeout: 20))
        picture(app, "friend-link-large")
        app.swipeUp()
        XCTAssertTrue(app.buttons["friendLink.answer"].isHittable, "it scrolls to the answer")
    }
}
