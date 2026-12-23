import XCTest

/// The App Store's pictures (#202), taken rather than tested: only through
/// `npm run appstore:shots` (scripts/native/appstore-shots.sh), which hands over the
/// folder and the language. The app on its own data as in real use, over the fake
/// backend's made-up people; e2e/appstore.spec.ts sets each on its slide.
@MainActor
final class AppStoreUITests: XCTestCase {
    private let folder = ProcessInfo.processInfo.environment["CASY_STORE_SHOTS"] ?? ""
    private let english = ProcessInfo.processInfo.environment["CASY_STORE_LANG"] == "en"

    override func setUp() async throws {
        continueAfterFailure = false
        try XCTSkipIf(folder.isEmpty, "made on demand: npm run appstore:shots")
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        // Emil with a calendar too, so the group is whole.
        let emil = [("08", "15", "19"), ("10", "08", "20"), ("13", "14", "20"), ("22", "14", "19"), ("24", "07", "12")]
            .map { day, from, to in
                #"{"profileId":"p-emil","start":"2026-10-\#(day)T\#(from):00:00.000Z","end":"2026-10-\#(day)T\#(to):00:00.000Z"}"#
            }.joined(separator: ",")
        reset.httpBody = Data(#"{"store":"\#(english ? "en" : "da")","busy":[\#(emil)]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func launch(_ extra: [String] = []) async throws -> XCUIApplication {
        let session = try await URLSession.shared.data(from: URL(string: "\(testBackend)/parity/session")!).0
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend,
                "-casyLang", english ? "en" : "da",
                "-casyNow", "2026-10-07T08:00:00.000Z",
                "-casyTheme", "light", "-casy.appearance", "light",
                "-casyWebSession", session.base64EncodedString(), "-casyWebPath", "/",
                "-casy.nativeHome", "YES", "-casy.together.thrown", "9",
                "-casyPushPermission", "granted",
            ] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 30))
        return app
    }

    private func keep(_ name: String) {
        // Glass, faces and the calendars' landing at rest.
        _ = XCTWaiter.wait(for: [expectation(description: "settle")], timeout: 3)
        let file = URL(fileURLWithPath: "\(folder)/\(english ? "en" : "da")-\(name).png")
        XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: file))
    }

    private func words(_ da: String, _ en: String) -> String { english ? en : da }

    private func press(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element)")
        element.tap()
    }

    func testTogether() async throws {
        let app = try await launch()
        press(app.buttons["home.together"])
        XCTAssertTrue(app.buttons["together.first"].waitForExistence(timeout: 15))
        keep("together")
    }

    func testDates() async throws {
        let app = try await launch()
        press(app.buttons["home.plan"])
        XCTAssertTrue(app.buttons["plan.find"].waitForExistence(timeout: 15))
        app.buttons["plan.find"].swipeAcross()
        XCTAssertTrue(app.buttons["pile.change"].waitForExistence(timeout: 40))
        keep("dates")
    }

    func testVote() async throws {
        let app = try await launch()
        press(app.buttons["home.pill"])
        XCTAssertTrue(app.descendants(matching: .any)["vote.card"].waitForExistence(timeout: 10))
        keep("vote")
    }

    /// The moment on the home page: the date everyone said yes to.
    func testAgreed() async throws {
        let app = try await launch(["-casyAgreed", "ev-party"])
        XCTAssertTrue(app.buttons["agreed.show"].waitForExistence(timeout: 15))
        keep("agreed")
    }

    func testRules() async throws {
        let app = try await launch()
        press(app.buttons["home.profile"])
        press(app.buttons["profile.rules"])
        let box = app.textViews["tell.box"]
        press(box)
        box.typeText(words("Ikke før kl. 10 i weekenden", "Not before 10 on weekends"))
        app.navigationBars.staticTexts.firstMatch.tap()
        press(app.buttons["tell.send"])
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 40))
        // Two rules say it; the third the fake AI makes is about a month nobody mentioned.
        press(app.buttons["rules.tell.window.0.drop"])
        keep("rules")
    }
}
