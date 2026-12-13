import XCTest

/// Dine regler (#66) against the fake backend: a rule added, changed and
/// deleted, each kept by the account function (read again on the way back in).
final class RulesUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    private func openRules() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "profile",
            "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyPushPermission", "granted",
            "-casyLang", "da",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 20))
        let rules = app.buttons["profile.rules"]
        XCTAssertTrue(rules.waitForExistence(timeout: 10))
        rules.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        return app
    }

    private func row(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    /// Back to Profil and in again: the list as the server keeps it.
    private func reopen(_ app: XCUIApplication) {
        app.navigationBars["Dine regler"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 10))
        app.buttons["profile.rules"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
    }

    func testARuleIsAddedChangedAndDeleted() {
        let app = openRules()
        XCTAssertTrue(app.staticTexts["Vi finder kun datoer, der passer med dine regler. Dine grupper ser aldrig reglerne, kun at du ikke kan."].exists)

        // Added: not before 10:00 at weekends, as a new one starts.
        app.buttons["rules.add"].tap()
        XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
        app.buttons["rules.kind.notBefore"].tap()
        XCTAssertTrue(app.navigationBars["Ikke før et klokkeslæt"].waitForExistence(timeout: 10))
        shot("rules-editor")
        XCTAssertFalse(app.buttons["rules.delete"].exists, "a new rule has nothing to delete")
        app.buttons["rules.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Ikke før 10:00").waitForExistence(timeout: 10))
        shot("rules-list")

        // Changed: Helst ikke, and Sunday off its days.
        reopen(app)
        row(app, "Ikke før 10:00").tap()
        XCTAssertTrue(app.buttons["rules.delete"].waitForExistence(timeout: 10))
        app.buttons["rules.strength.rather"].tap()
        app.buttons["rules.day.7"].tap()
        app.buttons["rules.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        reopen(app)
        let changed = row(app, "Ikke før 10:00")
        XCTAssertTrue(changed.waitForExistence(timeout: 10))
        XCTAssertTrue(changed.label.contains("Lørdag"), changed.label)
        XCTAssertTrue(changed.label.contains("Helst ikke"), changed.label)

        // Deleted, asked first.
        changed.tap()
        app.buttons["rules.delete"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Slet")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        reopen(app)
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Ikke før").exists)
    }

    func testEveryKindOpensItsSettings() {
        let app = openRules()
        app.buttons["rules.add"].tap()
        XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
        shot("rules-kinds")
        for (kind, shows) in [
            ("buffer", "rules.minutes.30"), ("perWeek", "rules.max"), ("quiet", "rules.from"),
            ("earlyStart", "rules.preview"), ("restAfterLate", "rules.preview"),
        ] {
            app.buttons["rules.kind.\(kind)"].tap()
            sleep(1)
            shot("rules-\(kind)")
            XCTAssertTrue(app.descendants(matching: .any)[shows].firstMatch.waitForExistence(timeout: 5), kind)
            let preview = app.descendants(matching: .any)["rules.preview"]
            if kind == "quiet" {
                XCTAssertTrue(preview.label.contains("eksamenslæsning"), preview.label)
                app.switches["rules.evenings"].tap()
                XCTAssertTrue(preview.label.contains("Dagene er stadig åbne"), preview.label)
                shot("rules-evenings")
            } else if kind == "perWeek" {
                XCTAssertTrue(preview.label.contains("2 / 2"), preview.label)
                app.steppers["rules.max"].buttons.element(boundBy: 1).tap()
                XCTAssertTrue(preview.label.contains("3 / 3"), preview.label)
            } else if kind == "earlyStart" {
                XCTAssertTrue(preview.label.contains("22:00") && preview.label.contains("08:00"), preview.label)
            } else if kind == "restAfterLate" {
                XCTAssertTrue(preview.label.contains("23:30") && preview.label.contains("17:00"), preview.label)
            } else if kind == "buffer" {
                XCTAssertTrue(preview.label.contains("13:30"), preview.label)
                app.buttons["rules.minutes.45"].tap()
                XCTAssertTrue(preview.label.contains("13:15"), preview.label)
                XCTAssertTrue(preview.label.contains("15:45"), preview.label)
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
        }
        // A quiet period, saved, says its dates.
        app.buttons["rules.kind.quiet"].tap()
        XCTAssertTrue(app.staticTexts["7. okt. 2026"].waitForExistence(timeout: 5), "the first day, today")
        app.buttons["rules.save"].tap()
        XCTAssertTrue(row(app, "Rolig fra 7. okt. til 20. okt.").waitForExistence(timeout: 10))
        app.buttons["rules.add"].tap()
        XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
        // A rule with nothing to set says what it does.
        app.buttons["rules.kind.restAfterLate"].tap()
        XCTAssertTrue(app.staticTexts["Aftenen efter en aftale, der slutter kl. 23 eller senere, holdes fri"].waitForExistence(timeout: 5))
        app.buttons["rules.save"].tap()
        XCTAssertTrue(row(app, "Hvil efter en sen aften").waitForExistence(timeout: 10))
    }
}
