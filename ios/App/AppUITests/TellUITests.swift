import XCTest

/// Native Tilføj til kalender (#200) against the fake backend, whose AI always
/// reads a first description as a week away in October and more details as a
/// course one evening; "bare noget vrøvl" it can't read.
final class TellUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    /// `keepTarget`: where an earlier run chose to save (#283) is kept; otherwise
    /// every test starts saving in the app (an empty id is no calendar).
    func launch(_ extra: [String] = [], keepTarget: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend,
                "-casyOpenScreen", "tell",
                "-casyLang", "da",
                "-casyNow", "2026-10-07T08:00:00.000Z",
            ] + (keepTarget ? [] : ["-casy.tell.target", ""]) + extra
        app.launch()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForExistence(timeout: 20))
        return app
    }

    func write(_ app: XCUIApplication, _ text: String) {
        let box = app.textViews["tell.box"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.tap()
        box.typeText(text)
        // The iPhone 17e simulator's on-screen keyboard swallows the first tap
        // after typing (a second always works; a real phone sends on the first,
        // checked 19 Nov 2026): the title takes it, where a tap does nothing.
        app.navigationBars["Tilføj til kalender"].staticTexts.firstMatch.tap()
        app.buttons["tell.send"].tap()
    }

    func text(_ app: XCUIApplication, containing words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Pulled up, the sheet stops at the web's 85 %, never whole, where iOS
    /// would draw it solid: it stays Apple's glass, as Profil (#281).
    func neverWhole(_ theme: String) {
        let app = launch(["-casy.appearance", theme])
        let bar = app.navigationBars["Tilføj til kalender"]
        let half = settled(bar)
        shot("tell-half-\(theme)")
        let screen = app.windows.firstMatch.frame.height
        // Under load a quick flick can be lost on the way in (the sheet never
        // moves): a slow press-and-drag from the bar towards the top instead,
        // again a few times, each time once the sheet has stopped moving.
        for _ in 0..<4 where settled(bar) >= half {
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let to = from.withOffset(CGVector(dx: 0, dy: -(half - screen * 0.05)))
            from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        _ = settled(bar)
        shot("tell-full-\(theme)")
        XCTAssertLessThan(bar.frame.minY, half, "it grows")
        XCTAssertGreaterThan(bar.frame.minY, screen * 0.12, "and stops short of the whole screen")
    }

    /// Where the element's top rests once it holds still for half a second (max 8 s).
    func settled(_ element: XCUIElement) -> CGFloat {
        var last = element.frame.minY
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            usleep(500_000)
            let now = element.frame.minY
            if abs(now - last) < 0.5 { return now }
            last = now
        }
        return last
    }

    func testTheSheetStaysGlassInLight() { neverWhole("light") }

    func testTheSheetStaysGlass() { neverWhole("dark") }

    /// The microphone pressed, and iOS's questions about it (and then about
    /// speech, the first time on a simulator) answered, until it listens or says why not.
    func speak(allowing: Bool) -> (app: XCUIApplication, mic: XCUIElement) {
        // Asked afresh, whatever an earlier test answered.
        XCUIApplication().resetAuthorizationStatus(for: .microphone)
        let app = launch(["-casyRealMic", "YES"])
        let mic = app.buttons["tell.mic"]
        XCTAssertTrue(mic.waitForExistence(timeout: 10))
        mic.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let denied = text(app, containing: "mikrofon")
        let failed = text(app, containing: "Talegenkendelsen virkede ikke")
        let end = Date().addingTimeInterval(60)
        while Date() < end, app.state == .runningForeground, !mic.isSelected, !denied.exists, !failed.exists {
            let buttons = springboard.alerts.firstMatch.buttons
            let count = buttons.count
            // iOS puts no first and yes last.
            if count > 0 { buttons.element(boundBy: allowing ? count - 1 : 0).tap() }
            usleep(300_000)
        }
        XCTAssertEqual(app.state, .runningForeground, "the app is still there after iOS's answers")
        return (app, mic)
    }

    /// Speaking never takes the app down (#290): iOS answers the permission
    /// questions, and hands over the sound, away from the main thread.
    func testTheMicrophoneStartsWithoutACrash() {
        let (app, mic) = speak(allowing: true)
        // Long enough for the first sound to arrive, or for the recognizer to give up.
        let failed = text(app, containing: "Talegenkendelsen virkede ikke")
        let gaveUp = failed.waitForExistence(timeout: 2)
        XCTAssertEqual(app.state, .runningForeground, "and after the first sound")
        // The simulators' Danish speech model may not load (20 Dec 2026), and the app says so
        // in words. Hearing what is said is checked on a real phone.
        if gaveUp {
            XCTAssertFalse(mic.isSelected, "it doesn't look as if it listens")
            return
        }
        XCTAssertTrue(mic.isSelected, "it listens")
        mic.tap()
        XCTAssertTrue(mic.wait(for: \.isSelected, toEqual: false, timeout: 10), "pressed again, it stops")
    }

    /// A no to the microphone is said in words (#290).
    func testANoToTheMicrophoneIsSaid() {
        let (app, mic) = speak(allowing: false)
        XCTAssertTrue(text(app, containing: "mikrofon").exists, "why it doesn't listen")
        XCTAssertFalse(mic.isSelected)
    }

    /// Said, checked and kept: the sheet closes on it.
    func testADescriptionIsReadCheckedAndKept() {
        let app = launch()
        write(app, "Jeg rejser fra den 12. til den 19. oktober")
        XCTAssertTrue(app.staticTexts["Sådan forstod vi det"].waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, containing: "Væk").exists)
        // Plenty left: not said (only from ten down, #283).
        XCTAssertFalse(text(app, containing: "AI-svar tilbage i dag").exists)
        shot("tell-proposal")
        let save = app.buttons["tell.save"]
        XCTAssertTrue(save.label.contains("Gem 1 post"), save.label)
        save.tap()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForNonExistence(timeout: 10))
    }

    /// More details change the proposal; one can be left out before keeping.
    func testMoreDetailsAndLeavingOneOut() {
        let app = launch()
        write(app, "Jeg rejser")
        XCTAssertTrue(app.staticTexts["Sådan forstod vi det"].waitForExistence(timeout: 10))
        app.buttons["Tilføj detaljer"].tap()
        write(app, "og har kursus torsdag aften")
        XCTAssertTrue(text(app, containing: "Kursus").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["tell.save"].label.contains("Gem 2 poster"))
        app.buttons["Drop Rejse"].tap()
        XCTAssertTrue(app.buttons["tell.save"].label.contains("Gem 1 post"))
        app.buttons["Start forfra"].tap()
        XCTAssertTrue(app.textViews["tell.box"].waitForExistence(timeout: 5))
    }

    /// What couldn't be read says so, and what was written is back to fix.
    func testWhatCantBeReadComesBack() {
        let app = launch()
        write(app, "bare noget vrøvl")
        XCTAssertTrue(text(app, containing: "Vi kunne ikke få en kalenderpost").waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["tell.box"].value as? String, "bare noget vrøvl")
    }

    /// Kept, it is listed the next time, and deleted from there.
    func testWhatIsKeptIsListedAndDeleted() {
        let app = launch()
        write(app, "Jeg rejser")
        let save = app.buttons["tell.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        save.tap()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForNonExistence(timeout: 10))
        let again = launch()
        XCTAssertTrue(again.staticTexts["Det har du tilføjet"].waitForExistence(timeout: 10))
        let delete = again.buttons["Slet Rejse"]
        XCTAssertTrue(delete.exists)
        delete.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: 10))
    }
}

/// Where it is kept and what it is (#283): with a calendar on this phone
/// (`-casySeedPhone`'s "Casy test"), "Gem i" offers it beside the app; kept in
/// the app, each entry has a category and priority to change before saving.
final class TellWhereUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    /// The Tell sheet with "Gem i" open, once the seeded calendar is there to be offered
    /// (a new simulator has a calendar of its own, so "Gem i" alone does not say it is).
    private func launchWithPhone() -> XCUIApplication {
        let tell = TellUITests()
        for _ in 0..<2 {
            let app = tell.launch(["-casySeedPhone", "YES"])
            tell.write(app, "Jeg rejser")
            let saveIn = app.buttons["tell.saveIn"]
            if saveIn.waitForExistence(timeout: 10) {
                saveIn.tap()
                if app.buttons["Casy test"].waitForExistence(timeout: 5) { return app }
            }
            // The calendar was made as this launch began: offered from the next.
            app.terminate()
        }
        XCTFail("Casy test was never offered in Gem i")
        return XCUIApplication()
    }

    func testAnEntryGetsItsCategoryAndPriorityChanged() {
        let tell = TellUITests()
        let app = tell.launch()
        tell.write(app, "Jeg rejser")
        // Away is never planned over: high priority, as the AI says for every stretch away.
        let row = tell.text(app, containing: "Høj prioritet")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tell.entry"].waitForExistence(timeout: 5))
        app.buttons["Privat"].tap()
        app.buttons["Lav prioritet"].tap()
        shot("tell-entry-tags")
        app.navigationBars.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(tell.text(app, containing: "Privat · Lav prioritet").waitForExistence(timeout: 5))
    }

    func testSavedInAPhoneCalendarNothingIsKeptInTheApp() {
        let app = launchWithPhone()
        let saveIn = app.buttons["tell.saveIn"]
        shot("tell-save-in")
        app.buttons["Casy test"].tap()
        XCTAssertTrue(saveIn.waitForExistence(timeout: 5))
        XCTAssertTrue(saveIn.label.contains("Casy test"), saveIn.label)
        // The calendar's own category and priority count: none shown on the row.
        XCTAssertFalse(TellUITests().text(app, containing: "Høj prioritet").exists)
        app.buttons["tell.save"].tap()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForNonExistence(timeout: 10))
        // Nothing kept in the app: no list of what was added.
        let again = TellUITests().launch(keepTarget: true)
        XCTAssertFalse(again.staticTexts["Det har du tilføjet"].waitForExistence(timeout: 4))
        // And picked again next time.
        TellUITests().write(again, "Jeg rejser")
        let next = again.buttons["tell.saveIn"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(next.label.contains("Casy test"), next.label)
    }
}

/// It does what was said (#348): the calendar named, what to remember, and
/// anything changed by hand before it is saved.
final class TellSaidUITests: XCTestCase {
    private let tell = TellUITests()

    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    /// Said with the "Casy test" calendar on the phone: made as the first launch begins,
    /// so offered at the latest from the second.
    private func say(_ words: String, until there: (XCUIApplication) -> Bool) -> XCUIApplication {
        for _ in 0..<2 {
            let app = tell.launch(["-casySeedPhone", "YES"])
            tell.write(app, words)
            XCTAssertTrue(app.staticTexts["Sådan forstod vi det"].waitForExistence(timeout: 10))
            if there(app) { return app }
            app.terminate()
        }
        XCTFail("the calendar was never picked")
        return XCUIApplication()
    }

    private func savesInTest(_ app: XCUIApplication) -> Bool {
        let saveIn = app.buttons["tell.saveIn"]
        return saveIn.waitForExistence(timeout: 5) && saveIn.label.contains("Casy test")
    }

    func testTheCalendarSaidIsPickedAndTheNameRemembered() {
        let app = say("arbejde torsdag 18 til 22, kald det MÅNEN fremover", until: savesInTest)
        XCTAssertTrue(app.staticTexts["Det husker vi til næste gang"].exists)
        XCTAssertTrue(tell.text(app, containing: "MÅNEN · Casy test").exists)
        shot("tell-said")
        app.buttons["tell.save"].tap()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForNonExistence(timeout: 10))

        // The next time the name and the calendar are there by themselves.
        let again = tell.launch(["-casyKeepTold", "YES"])
        XCTAssertTrue(again.staticTexts["Det husker vi"].waitForExistence(timeout: 10))
        shot("tell-remembered")
        tell.write(again, "arbejde igen")
        XCTAssertTrue(tell.text(again, containing: "MÅNEN").waitForExistence(timeout: 10))
        XCTAssertTrue(savesInTest(again))
        again.buttons["Start forfra"].tap()
        again.buttons["Glem arbejde"].tap()
        XCTAssertTrue(again.staticTexts["Det husker vi"].waitForNonExistence(timeout: 5))
    }

    func testARepeatIsOneEntryWithItsPlaceAndReminder() {
        let app = say("fodbold hver torsdag 18 til 22", until: savesInTest)
        XCTAssertTrue(tell.text(app, containing: "Hver torsdag").exists)
        XCTAssertTrue(tell.text(app, containing: "Hallen · 1 time før").exists)
        XCTAssertTrue(app.buttons["tell.save"].label.contains("Gem 1 post"))
        app.buttons["tell.edit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["tell.entry"].waitForExistence(timeout: 5))
        shot("tell-entry-calendar")
        app.navigationBars.buttons["Færdig"].firstMatch.tap()
        app.buttons["tell.save"].tap()
        XCTAssertTrue(app.navigationBars["Tilføj til kalender"].waitForNonExistence(timeout: 10))
    }

    func testAnEntryIsChangedByHand() {
        let app = tell.launch()
        tell.write(app, "Jeg rejser")
        let edit = app.buttons["tell.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let name = app.textFields["tell.entry.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(" til Rom\n")
        let whole = app.switches["tell.entry.allDay"]
        whole.tap()
        shot("tell-entry-app")
        app.navigationBars.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Rejse til Rom"].waitForExistence(timeout: 5))
        XCTAssertTrue(tell.text(app, containing: "09:00-10:00").exists)
    }

    func testACalendarThatIsNotThereIsSaid() {
        let app = say("kursus i kalenderen Ukendt") {
            self.tell.text($0, containing: "der passer til").waitForExistence(timeout: 5)
        }
        shot("tell-no-calendar")
        XCTAssertTrue(app.buttons["tell.save"].exists, "it can still be saved where it says")
    }
}

/// Without the yes to the AI, the first description asks for it, and goes on once given.
final class TellConsentUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"aiConsent":false}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    func testTheAiIsAskedForFirst() {
        let tell = TellUITests()
        let app = tell.launch()
        tell.write(app, "Jeg rejser")
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 10))
        shot("ai-consent")
        let next = app.buttons["aiConsent.next"]
        for _ in 0..<3 { next.tap() }
        XCTAssertTrue(next.label.contains("Tillad"), next.label)
        next.tap()
        XCTAssertTrue(app.staticTexts["Sådan forstod vi det"].waitForExistence(timeout: 10))
    }

    func testNotNowLeavesItAsItWas() {
        let tell = TellUITests()
        let app = tell.launch()
        tell.write(app, "Jeg rejser")
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForExistence(timeout: 10))
        app.buttons["Ikke nu"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Slå AI til?"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Sådan forstod vi det"].exists)
        XCTAssertEqual(app.textViews["tell.box"].value as? String, "Jeg rejser")
    }
}
