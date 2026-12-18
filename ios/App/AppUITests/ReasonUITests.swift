import XCTest

/// Why you can't (#66, part 4) against the fake backend: asked once a vote's
/// last date is answered and one was a no, read by whoever suggested it alone.
/// Its AI always makes the same line of it, with a quiet period to keep; "bare
/// noget vrøvl" can't be read.
final class ReasonUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        try await reset()
    }

    private func reset(_ body: String? = nil) async throws {
        _ = try await post("reset", body ?? "")
    }

    @discardableResult
    private func post(_ path: String, _ body: String) async throws -> String {
        var request = URLRequest(url: URL(string: "\(testBackend)/\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        return String(decoding: try await URLSession.shared.data(for: request).0, as: UTF8.self)
    }

    @MainActor
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend, "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
                "-casyPushPermission", "granted",
            ] + extra
        app.launch()
        return app
    }

    /// The home page's vote (Jonas' Brætspilsaften), a no to all three dates.
    @MainActor
    private func sayNo() -> XCUIApplication {
        let app = launch(["-casyNativeHome", "YES"])
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 20))
        pill.tap()
        for _ in 0..<3 {
            let no = app.buttons["vote.declined"]
            XCTAssertTrue(no.waitForExistence(timeout: 5))
            no.tap()
        }
        XCTAssertTrue(app.staticTexts["Vil du sige hvorfor?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Kun Jonas ser det."].exists)
        return app
    }

    @MainActor
    private func write(_ app: XCUIApplication, _ text: String) {
        let box = app.textViews["tell.box"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.tap()
        box.typeText(text)
        // As in TellUITests: the simulator's keyboard swallows the first tap.
        app.navigationBars["Sig hvorfor"].staticTexts.firstMatch.tap()
        app.buttons["tell.send"].tap()
    }

    @MainActor
    private func text(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    @MainActor
    private func thanked(_ app: XCUIApplication, _ words: String) {
        let thanks = app.descendants(matching: .any)["vote.thanks"]
        XCTAssertTrue(thanks.waitForExistence(timeout: 10))
        XCTAssertTrue(thanks.label.contains(words), thanks.label)
        XCTAssertTrue(app.descendants(matching: .any)["vote.panel"].waitForNonExistence(timeout: 10))
    }

    /// One press says it, with no AI; then thanks, and back to the month.
    @MainActor
    func testAQuickReasonIsOnePress() async throws {
        let app = sayNo()
        shot("reason-ask")
        app.buttons["reason.family"].tap()
        thanked(app, "Tak, nu kan Jonas se hvorfor")
        let events = try await post("functions/v1/events", #"{"action":"list"}"#)
        XCTAssertTrue(events.contains(#""kind":"family","line":null"#), events)
    }

    /// Left unsaid: the answers stand, and nothing is told.
    @MainActor
    func testItCanBeLeftUnsaid() async throws {
        let app = sayNo()
        app.buttons["reason.skip"].tap()
        thanked(app, "Tak, du har svaret")
        let events = try await post("functions/v1/events", #"{"action":"list"}"#)
        XCTAssertFalse(events.contains("reasons"), events)
    }

    /// A no to none of them is never asked about.
    @MainActor
    func testAYesToAllIsNotAsked() {
        let app = launch(["-casyNativeHome", "YES"])
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 20))
        pill.tap()
        for _ in 0..<3 {
            let yes = app.buttons["vote.accepted"]
            XCTAssertTrue(yes.waitForExistence(timeout: 5))
            yes.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["vote.thanks"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["reason.ask"].exists)
    }

    /// In your own words: what can't be read stays in the box, the line is read
    /// before it is sent, and the rule is kept only once switched on.
    @MainActor
    func testYourOwnWordsBecomeALineAndARule() async throws {
        let app = sayNo()
        app.buttons["reason.own"].tap()
        XCTAssertTrue(app.navigationBars["Sig hvorfor"].waitForExistence(timeout: 10))
        write(app, "bare noget vrøvl")
        XCTAssertTrue(text(app, "Vi kunne ikke få noget ud af det").waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["tell.box"].value as? String, "bare noget vrøvl")
        write(app, " jeg har eksamen")
        XCTAssertTrue(text(app, "Jeg har eksamen de næste to uger").waitForExistence(timeout: 10))
        let rule = app.switches["reason.rule.0"]
        XCTAssertTrue(rule.waitForExistence(timeout: 10))
        XCTAssertEqual(rule.value as? String, "0", "off until switched on")
        let before = try await post("functions/v1/events", #"{"action":"list"}"#)
        XCTAssertFalse(before.contains("reasons"), "nothing is sent by writing it")
        rule.switches.firstMatch.tap()
        let on = expectation(for: NSPredicate(format: "value == %@", "1"), evaluatedWith: rule)
        await fulfillment(of: [on], timeout: 5)
        shot("reason-line")
        app.buttons["reason.send"].tap()
        thanked(app, "Tak, nu kan Jonas se hvorfor")
        let events = try await post("functions/v1/events", #"{"action":"list"}"#)
        XCTAssertTrue(events.contains("Jeg har eksamen de næste to uger"), events)
        let rules = try await post("functions/v1/account", #"{"action":"rules"}"#)
        XCTAssertTrue(rules.contains(#""kind":"quiet""#), rules)
    }

    /// The suggester sees who can't and why, on the vote.
    @MainActor
    func testTheSuggesterSeesWhy() async throws {
        try await reset(#"{"reasons":true}"#)
        let app = launch(["-casyOpenScreen", "events"])
        open(app, "Biograf", group: "Løbeklubben")
        let freja = app.descendants(matching: .any)["vote.reason.p-freja"]
        XCTAssertTrue(freja.waitForExistence(timeout: 10))
        XCTAssertTrue(freja.label.contains("Jeg har eksamen de næste to uger"), freja.label)
        XCTAssertTrue(app.descendants(matching: .any)["vote.reason.p-oliver"].label.contains("For sent"))
        shot("reason-suggester")
    }

    /// Yours is on the vote with a cross, and Dine data lists and deletes them.
    @MainActor
    func testYoursIsTakenBack() async throws {
        try await giveOne()
        var app = launch(["-casyOpenScreen", "events"])
        open(app, "Brætspilsaften", group: "Fredagsbar")
        XCTAssertTrue(text(app, "Vi flytter den dag").waitForExistence(timeout: 10))
        shot("reason-yours")
        app.buttons["vote.reason.remove"].tap()
        XCTAssertTrue(text(app, "Vi flytter den dag").waitForNonExistence(timeout: 10))
        app.terminate()

        try await giveOne()
        app = launch(["-casyOpenScreen", "profile"])
        let data = app.buttons["Dine data"]
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 20))
        for _ in 0..<6 where !(data.exists && data.isHittable) { app.screenList.swipeUp() }
        data.tap()
        XCTAssertTrue(app.navigationBars["Dine data"].waitForExistence(timeout: 10))
        let delete = app.buttons["myData.reasonsDelete"]
        for _ in 0..<12 where !(delete.exists && delete.isHittable) { app.screenList.swipeUp() }
        shot("reason-mydata")
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 10))
    }

    /// A no to all three dates, so the vote opens as a screen, not its cards, and a reason.
    private func giveOne() async throws {
        for n in 1...3 {
            try await post(
                "functions/v1/events",
                #"{"action":"answer","proposalId":"ev-boardgames","dateId":"d-bg-\#(n)","response":"declined"}"#)
        }
        try await post(
            "functions/v1/events",
            #"{"action":"reason","proposalId":"ev-boardgames","kind":"other","line":"Vi flytter den dag"}"#)
    }

    @MainActor
    private func open(_ app: XCUIApplication, _ title: String, group: String) {
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 20))
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.navigationBars[group].waitForExistence(timeout: 10))
    }
}
