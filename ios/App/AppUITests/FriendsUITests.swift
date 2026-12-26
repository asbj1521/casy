import XCTest

/// Native Venner (#198, #334) against the fake backend: Mia, whose friends are those in
/// Fredagsbar and Løbeklubben, and who a test adds: Tilde or Alma, in none of her groups.
final class FriendsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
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

    private func friend(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.buttons["friends.friend.\(name)"] }

    /// A friend's sheet, opened from their face.
    private func open(_ app: XCUIApplication, _ name: String) {
        XCTAssertTrue(friend(app, name).waitForExistence(timeout: 10), "\(name) isn't in Venner")
        friend(app, name).tap()
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func person(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.buttons["person.\(name)"] }

    /// Your friends are faces; someone from a group you aren't friends with is under them, and
    /// anyone can be removed, also one you share a group with (#334).
    @MainActor func testFriendsAreListedAndAnyOfThemCanBeRemoved() async throws {
        try await seed(
            #"{"profileId":"p-past","name":"Tilde","share":"on"},{"profileId":"p-sara","name":"Sara"},"#
                + #"{"profileId":"p-viggo","name":"Viggo","share":"asked"}"#)
        let app = openFriends()
        for name in ["Emil", "Freja", "Jonas", "Oliver", "Tilde"] {
            XCTAssertTrue(friend(app, name).waitForExistence(timeout: 10), name)
        }
        XCTAssertFalse(friend(app, "Sara").exists, "in your group, but not a friend")
        XCTAssertTrue(person(app, "Sara").label.contains("Tilføj"), person(app, "Sara").label)
        XCTAssertTrue(person(app, "Viggo").label.contains("Spurgt"), person(app, "Viggo").label)
        XCTAssertTrue(person(app, "Viggo").label.contains("Spurgt"), person(app, "Viggo").label)
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends")
        open(app, "Jonas")
        XCTAssertTrue(app.descendants(matching: .any)["friend.sharing"].exists)
        shot("friend")
        app.buttons["friend.remove"].tap()
        let confirm = app.buttons["confirm.yes"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        shot("friend-remove")
        confirm.tap()
        XCTAssertTrue(friend(app, "Jonas").waitForNonExistence(timeout: 10))
        // Still in Fredagsbar with you, so he can be asked again.
        XCTAssertTrue(person(app, "Jonas").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["friend.remove"].waitForNonExistence(timeout: 5), "back in Venner")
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

    private func seed(_ friends: String, more: String = "") async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[\#(friends)]\#(more)}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func write(_ app: XCUIApplication, _ words: String) {
        let field = app.textFields["people.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(words)
    }

    /// Anyone is found by name and asked, with a group along, in one go (#334).
    func testSomeoneIsFoundByNameAndAskedWithAGroupAlong() {
        let app = openFriends()
        write(app, "Fred")
        let frederik = person(app, "Frederik Bak")
        XCTAssertTrue(frederik.waitForExistence(timeout: 10))
        XCTAssertTrue(frederik.label.contains("2 fælles venner"), frederik.label)
        XCTAssertTrue(person(app, "Freddie Juul").exists)
        shot("friends-search")
        frederik.tap()
        let send = app.buttons["ask.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertEqual(send.label, "Spørg Frederik")
        app.buttons["ask.group.Fredagsbar"].tap()
        XCTAssertTrue(app.buttons["ask.group.Fredagsbar"].isSelected)
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends-ask")
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 10))
        XCTAssertTrue(frederik.label.contains("Spurgt"), frederik.label)
        app.buttons["people.clear"].tap()
        XCTAssertTrue(friend(app, "Freja").waitForExistence(timeout: 5), "the search cleared")
        XCTAssertTrue(frederik.exists, "among those you wait for")
    }

    /// The wrong person was asked: taken back, asked first, and gone from those you wait for.
    @MainActor func testARequestIsTakenBack() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asked"}"#)
        let app = openFriends()
        let tilde = person(app, "Tilde")
        XCTAssertTrue(tilde.waitForExistence(timeout: 10))
        XCTAssertTrue(tilde.label.contains("Spurgt"), tilde.label)
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends-asked")
        tilde.tap()
        let yes = app.buttons["confirm.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        XCTAssertEqual(yes.label, "Træk tilbage")
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends-take-back")
        app.buttons["Annuller"].tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tilde.exists, "Annuller keeps it")
        tilde.tap()
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        yes.tap()
        XCTAssertTrue(tilde.waitForNonExistence(timeout: 10))
    }

    /// Someone you know is there from the first letter, and a name nobody has says so.
    func testThoseYouKnowAreFoundAtOnceAndNobodyIsSaid() {
        let app = openFriends()
        XCTAssertTrue(friend(app, "Jonas").waitForExistence(timeout: 10))
        write(app, "J")
        XCTAssertTrue(person(app, "Jonas").waitForExistence(timeout: 2))
        XCTAssertTrue(person(app, "Jonas").label.contains("Ven"), person(app, "Jonas").label)
        app.textFields["people.search"].typeText("xqz")
        XCTAssertTrue(app.staticTexts["people.none"].waitForExistence(timeout: 10))
        shot("friends-search-none")
    }

    /// A stranger is asked by a name, never by the start of an email address.
    @MainActor func testWithoutANameYouGiveOneFirst() async throws {
        try await seed("", more: #","unnamed":true"#)
        let app = openFriends()
        write(app, "Fred")
        XCTAssertTrue(person(app, "Frederik Bak").waitForExistence(timeout: 10))
        person(app, "Frederik Bak").tap()
        let name = app.textFields["ask.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let send = app.buttons["ask.send"]
        XCTAssertFalse(send.isEnabled, "asked without a name")
        name.tap()
        name.typeText("Mia Jensen")
        shot("friends-ask-name")
        send.tap()
        // The keyboard can swallow the first tap after typing (TellUITests).
        if !send.waitForNonExistence(timeout: 5), send.exists { send.tap() }
        XCTAssertTrue(send.waitForNonExistence(timeout: 10))
    }

    /// A friend is put in a group at once: nobody has to say yes.
    func testAFriendIsPutInAGroupFromTheirSheet() {
        let app = openFriends()
        open(app, "Jonas")
        XCTAssertFalse(app.buttons["friend.group.Løbeklubben"].exists)
        app.buttons["friend.addToGroup"].tap()
        let send = app.buttons["ask.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertFalse(send.isEnabled, "no group picked")
        XCTAssertFalse(app.buttons["ask.group.Fredagsbar"].exists, "he is in it")
        app.buttons["ask.group.Løbeklubben"].tap()
        Thread.sleep(forTimeInterval: 0.6)
        shot("friend-add-to-group")
        XCTAssertEqual(send.label, "Tilføj Jonas")
        send.tap()
        XCTAssertTrue(app.buttons["friend.group.Løbeklubben"].waitForExistence(timeout: 10), "in it at once")
        XCTAssertFalse(app.buttons["friend.addToGroup"].exists, "in all of yours")
    }

    /// Alma wants to be friends and have you in her group: a yes does both, and opens the group.
    @MainActor func testARequestWithAGroupIsAnsweredAndOpensIt() async throws {
        try await seed(
            #"{"profileId":"p-alma","name":"Alma Holst","share":"asks","#
                + #""group":{"id":"g-board","name":"Brætspil","memberCount":6,"friends":2}}"#)
        let app = openProfile()
        let friends = app.buttons["profile.friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 10))
        let counted = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "1"), object: friends)
        await fulfillment(of: [counted], timeout: 10)
        friends.tap()
        let asks = app.buttons["friends.asks.Alma Holst"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        XCTAssertTrue(asks.label.contains("Alma Holst vil være venner"), asks.label)
        XCTAssertTrue(asks.label.contains("Og have dig med i Brætspil"), asks.label)
        XCTAssertFalse(friend(app, "Alma Holst").exists, "up there while she asks")
        shot("friends-asks")
        asks.tap()
        XCTAssertTrue(app.staticTexts["Alma Holst vil være venner"].waitForExistence(timeout: 5))
        let group = app.descendants(matching: .any)["answer.group"]
        XCTAssertTrue(group.label.contains("Du kommer med i Brætspil"), group.label)
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends-answer")
        app.buttons["share.yes"].tap()
        XCTAssertTrue(app.navigationBars["Brætspil"].waitForExistence(timeout: 15), "the group, opened")
        app.navigationBars["Brætspil"].buttons.firstMatch.tap()
        XCTAssertTrue(friend(app, "Alma Holst").waitForExistence(timeout: 10), "a friend now")
    }

    /// The group has filled up since she asked: friends all the same, and it says why you aren't in it.
    @MainActor func testAYesToAFullGroupSaysYouAreNotInIt() async throws {
        try await seed(
            #"{"profileId":"p-alma","name":"Alma Holst","share":"asks","#
                + #""group":{"id":"g-board","name":"Brætspil","memberCount":20,"friends":2}}"#)
        let app = openProfile()
        let friends = app.buttons["profile.friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 10))
        friends.tap()
        let asks = app.buttons["friends.asks.Alma Holst"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        asks.tap()
        XCTAssertTrue(app.buttons["share.yes"].waitForExistence(timeout: 5))
        app.buttons["share.yes"].tap()
        XCTAssertTrue(app.staticTexts["I er venner nu"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["share.yes"].exists)
        let group = app.descendants(matching: .any)["answer.group"]
        XCTAssertTrue(group.label.contains("Brætspil er fuld, så du kom ikke med"), group.label)
        Thread.sleep(forTimeInterval: 0.6)
        shot("friends-answer-full")
        app.navigationBars["Venneanmodning"].buttons["Luk"].tap()
        XCTAssertTrue(friend(app, "Alma Holst").waitForExistence(timeout: 10), "a friend now")
    }

    /// Whoever asks can be reported and blocked from the question itself.
    @MainActor func testWhoeverAsksCanBeBlocked() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asks"}"#)
        let app = openFriends()
        let asks = app.buttons["friends.asks.Tilde"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        asks.tap()
        app.buttons["answer.report"].tap()
        XCTAssertTrue(app.navigationBars["Rapportér"].waitForExistence(timeout: 10))
        app.buttons["Spam eller reklame"].tap()
        shot("friends-report")
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Tak. Vi kigger på det."].waitForExistence(timeout: 10))
        app.navigationBars["Rapportér"].buttons["Luk"].tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["share.yes"].waitForNonExistence(timeout: 5), "nothing left to answer")
        XCTAssertFalse(person(app, "Tilde").exists)
    }

    private func tilde(_ now: String) async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(#"{"tilde":"\#(now)"}"#.utf8)
        _ = try await URLSession.shared.data(for: poke)
    }

    /// Her notification opens her question, over Venner.
    @MainActor func testTheNotificationOpensTheQuestion() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asks"}"#)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyNativeHome", "YES", "-casyPush", "YES", "-casyPushPermission", "granted",
            "-casyPushTap", "/profile/friends?from=p-past",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["share.yes"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Tilde vil være venner"].exists)
        app.navigationBars["Venneanmodning"].buttons["Luk"].tap()
        XCTAssertTrue(app.buttons["share.yes"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["friends.asks.Tilde"].exists, "still waiting in Venner")
    }

    /// With Venner open: she asks, becomes a friend and is one no longer, and each shows by itself.
    @MainActor func testWhatSheDoesShowsWhileVennerIsOpen() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asked"}"#)
        let app = openProfile(["-casyLive", "YES"])
        app.buttons["profile.friends"].tap()
        XCTAssertTrue(person(app, "Tilde").waitForExistence(timeout: 10))
        // The live updates' first look at how things stand.
        try await Task.sleep(for: .seconds(2))
        try await tilde("asks")
        XCTAssertTrue(app.buttons["friends.asks.Tilde"].waitForExistence(timeout: 15), "her question never came")
        try await tilde("on")
        XCTAssertTrue(friend(app, "Tilde").waitForExistence(timeout: 15), "her yes never came")
        open(app, "Tilde")
        XCTAssertTrue(app.buttons["friend.remove"].exists)
        try await tilde("none")
        XCTAssertTrue(app.buttons["friend.remove"].waitForNonExistence(timeout: 15), "her sheet stayed open")
        XCTAssertFalse(friend(app, "Tilde").exists)
    }

    /// Dark, in English, and at the largest text size: the answer can still be given.
    @MainActor func testTheQuestionReadsInEnglishDarkAndLarge() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asks"}"#)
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
            friend(app, "Freja").tap()
            XCTAssertTrue(app.descendants(matching: .any)["friend.sheet"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 0.6)
            shot("friend-\(name)")
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.8)
            for _ in 0..<4 where !asks.isHittable { app.swipeDown() }
            asks.tap()
            let yes = app.buttons["share.yes"]
            XCTAssertTrue(yes.waitForExistence(timeout: 5))
            shot("friends-answer-\(name)")
            for _ in 0..<4 where !yes.isHittable { app.swipeUp() }
            XCTAssertTrue(yes.isHittable)
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(yes.waitForNonExistence(timeout: 5))
            write(app, "Fred")
            let frederik = person(app, "Frederik Bak")
            XCTAssertTrue(frederik.waitForExistence(timeout: 10))
            shot("friends-search-\(name)")
            frederik.tap()
            let send = app.buttons["ask.send"]
            XCTAssertTrue(send.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
            shot("friends-ask-\(name)")
            XCTAssertTrue(send.isHittable)
            app.terminate()
        }
    }

    /// A no takes the question away, and nothing else happens.
    @MainActor func testANoOnlyTakesTheQuestionAway() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"asks"}"#)
        let app = openFriends()
        let asks = app.buttons["friends.asks.Tilde"]
        XCTAssertTrue(asks.waitForExistence(timeout: 10))
        asks.tap()
        app.buttons["share.no"].tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 10))
        XCTAssertFalse(friend(app, "Tilde").exists)
        XCTAssertTrue(friend(app, "Freja").isHittable, "back in Venner")
    }

    func testWhoeverIsNotHereIsSentALink() {
        let app = openFriends()
        app.buttons["friends.add"].tap()
        XCTAssertTrue(app.navigationBars["Send et link til appen"].waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Med e-mail").exists)
        XCTAssertFalse(app.textFields["people.search"].isHittable)
        Thread.sleep(forTimeInterval: 1)
        shot("friends-add")
        // Three rows: a sheet as tall as them, not one that fills the phone.
        XCTAssertGreaterThan(app.navigationBars["Send et link til appen"].frame.minY, app.frame.height * 0.45)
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
