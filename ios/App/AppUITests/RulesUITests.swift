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

    /// Tilføj regel, ready once the rules are read.
    private func add(_ app: XCUIApplication) {
        let add = app.buttons["rules.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: add)
        waitForExpectations(timeout: 10)
        add.tap()
        XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
    }

    /// From looking at a rule to changing it.
    private func change(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["rules.edit"].waitForExistence(timeout: 10))
        app.buttons["rules.edit"].tap()
        XCTAssertTrue(app.buttons["rules.edit"].waitForNonExistence(timeout: 10))
    }

    /// Kept: back on the rule, then on the list of them.
    private func toTheList(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["rules.edit"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
    }

    private func marked(_ app: XCUIApplication, _ day: String) -> Bool {
        app.descendants(matching: .any)["rules.marked.\(day)"].exists
    }

    /// Back to Profil and in again: the rules as the server keeps them.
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
        add(app)
        app.buttons["rules.kind.notBefore"].tap()
        XCTAssertTrue(app.navigationBars["Ikke før et klokkeslæt"].waitForExistence(timeout: 10))
        shot("rules-editor")
        XCTAssertFalse(app.buttons["rules.delete"].exists, "a new rule has nothing to delete")
        app.buttons["rules.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Aldrig før kl. 10:00 i weekenden").waitForExistence(timeout: 10))
        shot("rules-list")

        // Changed: Helst ikke, and Sunday off its days.
        reopen(app)
        row(app, "Aldrig før kl. 10:00 i weekenden").tap()
        // Looked at first, with its weekends marked.
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["rules.delete"].exists)
        XCTAssertTrue(marked(app, "2026-10-10"))
        XCTAssertTrue(marked(app, "2026-10-11"))
        XCTAssertFalse(marked(app, "2026-10-12"), "a Monday")
        shot("rules-look")
        change(app)
        XCTAssertFalse(app.buttons["rules.save"].isEnabled, "nothing changed yet")
        app.buttons["rules.built.effect.rather"].tap()
        app.buttons["rules.day.7"].tap()
        shot("rules-change")
        app.buttons["rules.save"].tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Helst ikke før kl. 10:00 lørdag"].waitForExistence(timeout: 10))
        XCTAssertFalse(marked(app, "2026-10-11"), "Sunday is off")
        toTheList(app)
        reopen(app)
        let changed = row(app, "Helst ikke før kl. 10:00 lørdag")
        XCTAssertTrue(changed.waitForExistence(timeout: 10))

        // Deleted, asked first.
        changed.tap()
        app.buttons["rules.delete"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Slet")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        reopen(app)
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Helst ikke").exists)
    }

    /// What was read stays on screen while it is read again (#303): when the screen
    /// is left before the answer, and when there is none.
    @MainActor
    func testAKeptRuleStaysWhileItIsReadAgain() async throws {
        let app = openRules()
        add(app)
        app.buttons["rules.kind.window"].tap()
        app.buttons["rules.windows.save"].tap()
        let window = app.buttons["rules.window.0"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))

        for reads in ["slow", "failing"] {
            var request = URLRequest(url: URL(string: "\(testBackend)/rules-reads")!)
            request.httpMethod = "POST"
            request.httpBody = Data(#"{"as":"\#(reads)"}"#.utf8)
            _ = try await URLSession.shared.data(for: request)
            reopen(app)
            // Left at once for the screen before, and back.
            reopen(app)
            XCTAssertFalse(window.waitForNonExistence(timeout: 5), reads)
        }
    }

    func testEveryKindOpensItsSettings() {
        let app = openRules()
        add(app)
        shot("rules-kinds")
        for (kind, shows) in [
            ("buffer", "rules.minutes.30"), ("perWeek", "rules.max"), ("quiet", "rules.date.2026-10-07"),
            ("earlyStart", "rules.morning"), ("restAfterLate", "rules.morning"),
        ] {
            app.buttons["rules.kind.\(kind)"].tap()
            sleep(1)
            shot("rules-\(kind)")
            XCTAssertTrue(app.descendants(matching: .any)[shows].firstMatch.waitForExistence(timeout: 5), kind)
            let preview = app.descendants(matching: .any)["rules.preview"]
            if kind == "quiet" {
                app.buttons["rules.date.2026-10-12"].tap()
                app.buttons["rules.date.2026-10-14"].tap()
                XCTAssertTrue(app.staticTexts["3 dage"].waitForExistence(timeout: 3))
                // For up to a minute, some two minutes after simulators start, iOS's segmented
                // control answers every press with the choice already made, on all of them at
                // once, then works again (logged 18 Dec 2026; the app is idle meanwhile, the
                // cause not found). Pressed until it takes; one that never does still fails.
                let evenings = app.staticTexts["Fra kl. 17 til kl. 05 næste morgen"]
                let giveUp = Date(timeIntervalSinceNow: 75)
                repeat {
                    app.buttons["Kun aftener"].tap()
                } while !evenings.waitForExistence(timeout: 3) && Date() < giveUp
                XCTAssertTrue(evenings.exists, "only the evenings")
                shot("rules-evenings")
            } else if kind == "perWeek" {
                app.buttons["rules.plus"].tap()
                XCTAssertEqual(app.staticTexts["rules.max"].label, "3")
                app.buttons["rules.minus"].tap()
                XCTAssertEqual(app.staticTexts["rules.max"].label, "2")
            } else if kind == "earlyStart" || kind == "restAfterLate" {
                app.buttons["rules.morning"].tap()
                XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
                app.buttons["rules.evening"].tap()
                XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 3))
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
        app.buttons["rules.date.2026-10-30"].tap()
        app.buttons["rules.next"].tap()
        app.buttons["rules.date.2026-11-02"].tap()
        XCTAssertTrue(app.staticTexts["4 dage"].waitForExistence(timeout: 3))
        app.buttons["rules.save"].tap()
        XCTAssertTrue(row(app, "Aldrig fra 30. okt. til 2. nov.").waitForExistence(timeout: 10))
        add(app)
        // A late plan protects the following morning, including on reopening.
        app.buttons["rules.kind.restAfterLate"].tap()
        app.buttons["rules.morning"].tap()
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "12")
        app.buttons["rules.save"].tap()
        XCTAssertTrue(row(app, "Aldrig før kl. 12:00 morgenen efter en aftale").waitForExistence(timeout: 10))
        reopen(app)
        row(app, "Aldrig før kl. 12:00 morgenen efter en aftale").tap()
        change(app)
        XCTAssertTrue(app.buttons["rules.morning"].label.contains("12:00"), app.buttons["rules.morning"].label)
    }

    /// Available windows: a time added with its hours, the note when an Aldrig
    /// rule covers some of it, made whole days, then deleted; each read back.
    func testAWindowIsAddedChangedAndDeleted() {
        let app = openRules()
        // An Aldrig rule to meet: not before 10:00 at weekends, as a new one starts.
        add(app)
        app.buttons["rules.kind.notBefore"].tap()
        app.buttons["rules.save"].tap()
        XCTAssertTrue(row(app, "Aldrig før kl. 10:00 i weekenden").waitForExistence(timeout: 10))

        // Added among the kinds: Fridays from 17:00, the end moved to 21:00.
        add(app)
        let window = app.buttons["rules.kind.window"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.tap()
        XCTAssertTrue(app.navigationBars["Tid du kan"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["rules.windows.delete"].exists, "a new time has nothing to delete")
        XCTAssertFalse(app.descendants(matching: .any)["rules.windows.clash"].exists)
        app.buttons["rules.windows.end"].tap()
        app.pickerWheels.element(boundBy: 0).adjust(toPickerWheelValue: "21")
        XCTAssertTrue(app.buttons["rules.windows.end"].label.contains("21:00"), app.buttons["rules.windows.end"].label)
        shot("rules-window")
        app.buttons["rules.windows.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Du kan fredag fra 17:00 til 21:00").waitForExistence(timeout: 10))

        // Changed: Saturday too, which the rule covers before 10:00; then whole days.
        reopen(app)
        row(app, "Du kan fredag fra 17:00 til 21:00").tap()
        XCTAssertTrue(app.buttons["rules.windows.delete"].waitForExistence(timeout: 10))
        XCTAssertTrue(marked(app, "2026-10-09"), "a Friday")
        shot("rules-window-look")
        change(app)
        app.buttons["rules.day.6"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["rules.windows.clash"].exists, "17:00 is after 10:00")
        app.switches["rules.windows.wholeDay"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["rules.windows.clash"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["rules.windows.end"].exists)
        app.buttons["rules.windows.save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["rules.windows.clash"].waitForExistence(timeout: 10))
        XCTAssertTrue(marked(app, "2026-10-10"), "Saturday too")
        toTheList(app)
        reopen(app)
        let changed = row(app, "Du kan fredag og lørdag hele dagen")
        XCTAssertTrue(changed.waitForExistence(timeout: 10))

        // Deleted, asked first.
        changed.tap()
        app.buttons["rules.windows.delete"].tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@", "Slet")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        reopen(app)
        XCTAssertTrue(row(app, "Aldrig før kl. 10:00 i weekenden").waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Du kan").exists)
    }
}
