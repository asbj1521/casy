import XCTest

/// Native Slet konto (#198) against the fake backend.
final class DeleteAccountUITests: XCTestCase {
    /// The world as it starts: the test before may have left it signed out or too old.
    override func setUp() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    func testTheWordMustBeTypedBeforeTheAccountGoes() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "profile",
            "-casyPushPermission", "granted",
            "-casyLang", "da",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 20))
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Slet konto")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.screenList.swipeUp(velocity: .slow) }
        row.tap()
        XCTAssertTrue(app.navigationBars["Slet konto"].waitForExistence(timeout: 10))
        // The card's button opens "Er du sikker?", as the web's ConfirmPanel on a phone.
        app.buttons["Slet min konto"].tap()
        let ask = app.staticTexts["Er du sikker?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10))

        let delete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Slet kontoen for altid"))
            .firstMatch
        XCTAssertTrue(delete.exists)
        XCTAssertFalse(delete.isEnabled, "deletable before the word is typed")
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("slet")
        // The iPhone 17e simulator's keyboard swallows the first tap after typing.
        ask.tap()
        XCTAssertTrue(delete.isEnabled, "the word typed in lower case isn't taken")
        delete.tap()
        // Gone: the sheet closes, and the page signs out.
        let closed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["Slet konto"])
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
    }
}
