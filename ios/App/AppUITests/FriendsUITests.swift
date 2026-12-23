import XCTest

/// Native Venner (#198) against the fake backend: Mia, in Fredagsbar and
/// Løbeklubben, and Tilde, a friend from a group since gone.
final class FriendsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[{"profileId":"p-past","name":"Tilde"}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func openProfile(_ more: [String] = [], lang: String = "da") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "profile",
            "-casyPushPermission", "granted",
            "-casyLang", lang,
        ] + more
        app.launch()
        XCTAssertTrue(app.navigationBars[lang == "da" ? "Profil" : "Profile"].waitForExistence(timeout: 20))
        return app
    }

    private func row(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    private func openFriends() -> XCUIApplication {
        let app = openProfile()
        let friends = row(app, "Venner")
        XCTAssertTrue(friends.waitForExistence(timeout: 10))
        friends.tap()
        XCTAssertTrue(app.navigationBars["Venner"].waitForExistence(timeout: 10))
        return app
    }

    private func face(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.buttons["friends.face.\(name)"] }

    /// A friend's sheet, opened from their face.
    private func open(_ app: XCUIApplication, _ name: String) {
        XCTAssertTrue(face(app, name).waitForExistence(timeout: 10), "\(name) isn't in Venner")
        face(app, name).tap()
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// Everyone is a face; a friend from a group since gone can be removed from their sheet, and
    /// someone you still share a group with can't.
    func testEveryoneIsAFaceAndOnlyAPastFriendCanBeRemoved() {
        let app = openFriends()
        for name in ["Emil", "Freja", "Jonas", "Oliver", "Sara", "Tilde"] {
            XCTAssertTrue(face(app, name).waitForExistence(timeout: 10), name)
        }
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends")
        open(app, "Jonas")
        XCTAssertTrue(app.staticTexts["Deler kalender"].exists)
        XCTAssertTrue(app.staticTexts["Gennem jeres gruppe"].exists)
        XCTAssertFalse(app.switches["friend.sharing"].exists, "a group's members have nothing to switch")
        XCTAssertFalse(app.buttons["friend.remove"].exists, "someone from a group can be removed")
        shot("friend-group")
        app.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(app.buttons["friend.group.Fredagsbar"].waitForNonExistence(timeout: 5))
        open(app, "Tilde")
        XCTAssertTrue(app.staticTexts["Deler ikke kalender"].exists)
        shot("friend-not-sharing")
        app.buttons["friend.remove"].tap()
        let confirm = app.buttons["confirm.yes"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        shot("friend-remove")
        confirm.tap()
        XCTAssertTrue(face(app, "Tilde").waitForNonExistence(timeout: 10))
        XCTAssertTrue(face(app, "Jonas").isHittable, "back in Venner")
    }

    /// A row of the sheet leads on: the group in Venner's place, and the next thing you do
    /// together over the home page.
    func testAFriendsSheetLeadsToTheGroupAndTheNextEvent() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyNativeHome", "YES", "-casyPush", "YES", "-casyPushPermission", "granted",
            "-casyPushTap", "/profile/friends",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Venner"].waitForExistence(timeout: 30))
        open(app, "Freja")
        let next = app.buttons["friend.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(next.label.contains("Løbetur") && next.label.contains("Søndag 11. oktober"), next.label)
        app.buttons["friend.group.Løbeklubben"].tap()
        XCTAssertTrue(app.navigationBars["Løbeklubben"].waitForExistence(timeout: 10))
        app.navigationBars["Løbeklubben"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Venner"].waitForExistence(timeout: 5))
        open(app, "Freja")
        next.tap()
        XCTAssertTrue(app.staticTexts["Løbetur"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Venner"].waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        shot("friend-next-event")
    }

    /// Asked from her sheet, after being told what a yes means.
    @MainActor func testAFriendIsAskedFromTheirSheet() async throws {
        let app = openFriends()
        open(app, "Tilde")
        app.buttons["friend.ask"].tap()
        let confirm = app.buttons["confirm.yes"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["friend.asked"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 0.6)
        shot("friend-asked")
    }

    private func seed(_ friend: String) async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[{"profileId":"p-past","name":"Tilde"\#(friend)}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    /// A friend asks to share calendars (#306): counted in Profil, answered in
    /// Venner, and stopped again there.
    @MainActor func testAFriendsQuestionIsAnsweredAndSharingIsStopped() async throws {
        try await seed(#","share":"asks""#)
        let app = openProfile()
        let friends = app.buttons["profile.friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 10))
        let counted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "1"), object: friends)
        await fulfillment(of: [counted], timeout: 10)
        friends.tap()
        let asks = app.buttons["friends.asks.Tilde"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        shot("friends-asks")
        asks.tap()
        XCTAssertTrue(app.staticTexts["Tilde vil dele kalender med dig"].waitForExistence(timeout: 5))
        shot("friends-share-answer")
        app.buttons["share.yes"].tap()
        // Back in Venner, she is among the others.
        XCTAssertTrue(asks.waitForNonExistence(timeout: 10))
        open(app, "Tilde")
        let sharing = app.switches["friend.sharing"]
        XCTAssertEqual(sharing.value as? String, "1")
        XCTAssertTrue(app.staticTexts["Kun hvornår, aldrig hvad"].exists)
        shot("friend-sharing")
        // A no to stopping leaves the switch on.
        flip(sharing)
        let confirm = app.buttons["confirm.yes"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        shot("friend-stop")
        app.navigationBars["Er du sikker?"].buttons["Annuller"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertEqual(sharing.value as? String, "1")
        flip(sharing)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Deler ikke kalender"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["friend.remove"].exists)
    }

    /// A switch is pressed at its end: its middle is the empty part of the row.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    }

    private func tilde(_ now: String) async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(#"{"tilde":"\#(now)"}"#.utf8)
        _ = try await URLSession.shared.data(for: poke)
    }

    /// Her notification opens Venner, where the question waits.
    @MainActor func testTheNotificationOpensTheQuestion() async throws {
        try await seed(#","share":"asks""#)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyNativeHome", "YES", "-casyPush", "YES", "-casyPushPermission", "granted",
            "-casyPushTap", "/profile/friends",
        ]
        app.launch()
        let asks = app.buttons["friends.asks.Tilde"]
        XCTAssertTrue(asks.waitForExistence(timeout: 30))
        shot("friends-from-push")
        asks.tap()
        XCTAssertTrue(app.buttons["share.yes"].waitForExistence(timeout: 5))
    }

    /// With Venner open: she asks, says yes and stops, and each shows by itself.
    @MainActor func testWhatSheDoesShowsWhileVennerIsOpen() async throws {
        let app = openProfile(["-casyLive", "YES"])
        app.buttons["profile.friends"].tap()
        XCTAssertTrue(face(app, "Tilde").waitForExistence(timeout: 10))
        // The live updates' first look at how things stand.
        try await Task.sleep(for: .seconds(2))
        try await tilde("asks")
        XCTAssertTrue(app.buttons["friends.asks.Tilde"].waitForExistence(timeout: 15), "her question never came")
        XCTAssertFalse(face(app, "Tilde").exists, "up there while she asks")
        try await tilde("on")
        XCTAssertTrue(face(app, "Tilde").waitForExistence(timeout: 15), "her yes never came")
        open(app, "Tilde")
        XCTAssertTrue(app.switches["friend.sharing"].exists)
        try await tilde("none")
        XCTAssertTrue(app.staticTexts["Deler ikke kalender"].waitForExistence(timeout: 15), "her stop never came")
    }

    /// Dark, in English, and at the largest text size: the answer can still be given.
    @MainActor func testTheQuestionReadsInEnglishDarkAndLarge() async throws {
        try await seed(#","share":"asks""#)
        let looks: [(String, [String])] = [
            ("dark", ["-casyTheme", "dark", "-casy.appearance", "dark"]),
            ("large", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]),
        ]
        for (name, look) in looks {
            let app = openProfile(look, lang: "en")
            let friends = app.buttons["profile.friends"]
            for _ in 0..<4 where !friends.isHittable { app.swipeUp() }
            friends.tap()
            let asks = app.buttons["friends.asks.Tilde"]
            XCTAssertTrue(asks.waitForExistence(timeout: 10))
            shot("friends-asks-\(name)")
            face(app, "Freja").tap()
            XCTAssertTrue(app.buttons["friend.group.Løbeklubben"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 0.6)
            shot("friend-\(name)")
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(app.buttons["friend.group.Løbeklubben"].waitForNonExistence(timeout: 5))
            asks.tap()
            let yes = app.buttons["share.yes"]
            XCTAssertTrue(yes.waitForExistence(timeout: 5))
            shot("friends-share-answer-\(name)")
            for _ in 0..<4 where !yes.isHittable { app.swipeUp() }
            XCTAssertTrue(yes.isHittable)
            app.terminate()
        }
    }

    @MainActor func testANoLeavesThemAFriend() async throws {
        try await seed(#","share":"asks""#)
        let app = openFriends()
        let asks = app.buttons["friends.asks.Tilde"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        asks.tap()
        app.buttons["share.no"].tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 10))
        XCTAssertTrue(face(app, "Tilde").waitForExistence(timeout: 5))
    }

    func testAddingAFriendIsALinkWithoutEmailOrPeople() {
        let app = openFriends()
        row(app, "Tilføj en ven").tap()
        XCTAssertTrue(app.navigationBars["Tilføj en ven"].waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Med e-mail").exists)
        XCTAssertFalse(app.staticTexts["Folk fra dine grupper"].exists)
        Thread.sleep(forTimeInterval: 1)
        shot("friends-add")
        // Three rows: a sheet as tall as them, not one that fills the phone.
        XCTAssertGreaterThan(app.navigationBars["Tilføj en ven"].frame.minY, app.frame.height * 0.45)
        row(app, "Lav et link").tap()
        XCTAssertTrue(row(app, "https://casy.app/friend/test-friend-token").waitForExistence(timeout: 10))
    }

    /// Design rule 11: a screen pushed inside the sheet keeps its button top
    /// right, and it closes the whole sheet from any depth.
    func testFærdigClosesTheWholeSheetFromAPushedScreen() {
        let app = openFriends()
        let done = app.navigationBars["Venner"].buttons["Færdig"]
        XCTAssertTrue(done.exists)
        XCTAssertGreaterThan(done.frame.minX, app.frame.width / 2, "Færdig isn't on the right")
        done.tap()
        let closed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["Venner"])
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
    }

    /// Design rule 11: a sheet's first screen has its one button top right too.
    func testASheetsOnlyTopButtonIsOnTheRight() {
        let app = openProfile()
        let done = app.navigationBars["Profil"].buttons["Færdig"]
        XCTAssertTrue(done.exists)
        XCTAssertGreaterThan(done.frame.minX, app.frame.width / 2, "Færdig isn't on the right")
        XCTAssertEqual(app.navigationBars["Profil"].buttons.count, 1, "more than one top button")
    }
}
