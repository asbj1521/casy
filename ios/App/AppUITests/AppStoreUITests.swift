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
    }

    /// The world the pictures are of (scripts/native/store-world.ts): `find`, or the date `agreed`.
    private func world(_ scene: String) async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"store":"\#(english ? "en" : "da")","scene":"\#(scene)"}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    private func launch(_ extra: [String] = [], scene: String = "find") async throws -> XCUIApplication {
        try await world(scene)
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

    /// The screen at rest: glass, faces and the calendars' landing done with.
    private func keep(_ name: String, after seconds: TimeInterval = 3) {
        _ = XCTWaiter.wait(for: [expectation(description: "settle")], timeout: seconds)
        let picture = XCUIScreen.main.screenshot().pngRepresentation
        XCTAssertNoThrow(try picture.write(to: URL(fileURLWithPath: path(name))))
    }

    private func path(_ name: String) -> String { "\(folder)/\(english ? "en" : "da")-\(name).png" }

    private func words(_ da: String, _ en: String) -> String { english ? en : da }

    private func press(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element)")
        element.tap()
    }

    /// Everyone's month, then the Friday they all have, side by side.
    func testTogether() async throws {
        let app = try await launch()
        press(app.buttons["home.together"])
        XCTAssertTrue(app.buttons["together.first"].waitForExistence(timeout: 15))
        keep("month")
        app.buttons["day.2026-10-16"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["together.column.Jonas"].waitForExistence(timeout: 5))
        keep("day")
    }

    /// The card on its way to a yes, still under the thumb. Nothing can be done here while a finger
    /// is held down, so appstore-shots.sh takes the picture when it finds the file saying where.
    /// Without the KAN stamp, which lies over the date the picture is about.
    func testVote() async throws {
        let app = try await launch(["-casyNoStamp", "YES"])
        press(app.buttons["home.pill"])
        let card = app.descendants(matching: .any)["vote.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        _ = XCTWaiter.wait(for: [expectation(description: "settle")], timeout: 2)
        try path("vote").write(toFile: "\(folder)/hold", atomically: true, encoding: .utf8)
        let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6))
        from.press(
            forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 122, dy: -14)), withVelocity: .fast,
            thenHoldForDuration: 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path("vote")), "taken while it was held")
    }

    /// The date everyone said yes to, in its day: once it has flown there and the app's own
    /// confetti and shadow are gone, so the slide has only its own.
    func testAgreed() async throws {
        let app = try await launch(["-casyAgreed", "ev-party"], scene: "agreed")
        let show = app.buttons["agreed.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 15))
        show.tap()
        keep("landed", after: 7)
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
