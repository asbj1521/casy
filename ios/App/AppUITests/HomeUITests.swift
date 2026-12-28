import XCTest

/// The native home page (#201) on Mia's calendar from the fake backend, the
/// home page's votes and trips played by the test launch (`-casyNativeHome`): a vote's
/// pencilled date on Wednesday 14 October, and the vote pill. A vote is answered here (#282); every other press is written down
/// (`home.lastAction`) for the test to read.
final class HomeUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend,
                "-casyNativeHome", "YES",
                "-casyLang", "da",
                "-casyNow", "2026-10-07T08:00:00.000Z",
            ] + extra
        app.launch()
        XCTAssertTrue(title(app).waitForExistence(timeout: 20))
        // The month's days come a moment after its title.
        let days = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day.2026-'"))
        XCTAssertTrue(days.firstMatch.waitForExistence(timeout: 10), "the month's days")
        return app
    }


    private func offline(_ on: Bool) async throws {
        var ask = URLRequest(url: URL(string: "\(testBackend)/offline")!)
        ask.httpMethod = "POST"
        ask.httpBody = Data(#"{"on":\#(on)}"#.utf8)
        _ = try await URLSession.shared.data(for: ask)
    }

    private func title(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["home.title"] }

    private func pressed(_ app: XCUIApplication) -> String {
        app.staticTexts["home.lastAction"].label
    }

    private func text(_ app: XCUIApplication, containing words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// October, with Mia's calendars as chips, the vote's date pencilled in and the holidays.
    func testTheMonthShowsTheCalendar() {
        let app = launch()
        XCTAssertEqual(title(app).label, "Oktober")
        XCTAssertTrue(text(app, containing: "Fredagsbar").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["day.2026-10-14"].exists)
        shot("home")
    }

    /// Without internet on the 1st of the next month (#313): the calendar kept in the last one shows.
    @MainActor func testTheKeptCalendarShowsInANewMonth() async throws {
        let session = try await URLSession.shared.data(from: URL(string: "\(testBackend)/parity/session")!).0
        // A calendar is only kept for a real id, which the made-up world's "p-mia" isn't.
        let real = String(decoding: session, as: UTF8.self)
            .replacingOccurrences(of: "p-mia", with: "00000000-0000-4000-8000-000000000313")
        let mia = ["-casyWebSession", Data(real.utf8).base64EncodedString(), "-casyKeepHome", "YES"]
        var app = launch(mia)
        XCTAssertTrue(app.buttons["day.2026-11-04"].waitForExistence(timeout: 10))
        // Kept in the background, once it is drawn.
        try await Task.sleep(for: .seconds(1))
        app.terminate()

        try await offline(true)
        app = launch(mia + ["-casyNow", "2026-11-01T08:00:00.000Z"])
        XCTAssertEqual(title(app).label, "November")
        shot("home-kept-new-month")
    }

    /// Opened without internet with nothing kept (#313): read again on coming back once there is some.
    @MainActor func testComingBackReadsAgainAfterNoInternet() async throws {
        try await offline(true)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        XCTAssertTrue(text(app, containing: "Vi kan ikke finde internettet").waitForExistence(timeout: 30))
        try await offline(false)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.buttons["day.2026-10-14"].waitForExistence(timeout: 15))
        XCTAssertFalse(text(app, containing: "Vi kan ikke finde internettet").exists)
    }

    /// The vote's card says when a date no longer fits your own rule about who comes (#293).
    @MainActor func testTheVoteCardSaysWhenARuleNoLongerFits() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"ruleNotes":true}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch()
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.card"].waitForExistence(timeout: 5))
        XCTAssertTrue(text(app, containing: "Freja kommer ikke, og du har reglen").waitForExistence(timeout: 5))
        shot("vote-rule-note")
    }

    /// Somebody new is led on, one step at a time (#339): the calendar, which can wait, a group,
    /// friends in it.
    @MainActor func testSomebodyNewIsLedOnOneStepAtATime() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"calendars":"none","groups":"none"}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch()
        let step = app.buttons["home.step"]
        XCTAssertTrue(step.waitForExistence(timeout: 15))
        XCTAssertEqual(step.label, "Forbind din kalender")
        shot("home-step-calendar")
        step.tap()
        let done = app.navigationBars.buttons["Færdig"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        shot("home-step-connect")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 10))
        XCTAssertEqual(step.label, "Lav en gruppe med dine venner")
        step.tap()
        XCTAssertTrue(app.descendants(matching: .any)["newGroup.screen"].firstMatch.waitForExistence(timeout: 10))
        let name = app.textFields.firstMatch
        name.tap()
        name.typeText("Padelholdet")
        app.buttons["Næste"].tap()
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 10))
        XCTAssertEqual(step.label, "Inviter venner til Padelholdet")
        shot("home-step-invite")
    }

    /// The days of the vote have something all day that nobody can tell about (#310): the card asks
    /// calmly instead of warning; one that only takes the working hours says nothing of an evening.
    @MainActor func testTheVoteCardAsksAboutAnAllDayEventNobodyCanTell() async throws {
        for (guess, asks) in [("maybe", true), ("day", false)] {
            var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
            reset.httpMethod = "POST"
            reset.httpBody = Data(
                #"{"guessed":[{"calendarId":"cal-private","start":"2026-10-11T22:00:00.000Z","end":"2026-10-16T22:00:00.000Z","guess":"\#(guess)"}]}"#
                    .utf8)
            _ = try await URLSession.shared.data(for: reset)
            let app = launch()
            let pill = app.buttons["home.pill"]
            XCTAssertTrue(pill.waitForExistence(timeout: 10))
            pill.tap()
            XCTAssertTrue(app.descendants(matching: .any)["vote.card"].waitForExistence(timeout: 5))
            let maybe = app.descendants(matching: .any)["vote.unsure"].firstMatch
            XCTAssertEqual(maybe.waitForExistence(timeout: 5), asks, app.debugDescription)
            XCTAssertFalse(app.descendants(matching: .any)["vote.clash"].exists)
            if asks {
                XCTAssertTrue(maybe.label.contains("Du har Privat"), maybe.label)
                shot("vote-maybe")
            }
            app.terminate()
        }
    }

    /// A question in a rule of your own on the vote card (#296): answered, and taken back.
    @MainActor func testTheVoteCardAsksWhatOnlyYouCanAnswer() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"ruleAsks":true}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch()
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(text(app, containing: "Du ville vide det: dagen før en eksamen").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Har du fået løn?"].exists)
        shot("vote-rule-ask")
        let yes = app.buttons["event.ruleQuestion.yes"].firstMatch
        yes.tap()
        let picked = NSPredicate(format: "isSelected == true AND isEnabled == true")
        expectation(for: picked, evaluatedWith: yes)
        waitForExpectations(timeout: 10)
        shot("vote-rule-ask-yes")
        app.buttons["event.ruleQuestion.no"].firstMatch.tap()
        expectation(for: picked, evaluatedWith: app.buttons["event.ruleQuestion.no"].firstMatch)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(yes.isSelected)
    }

    /// A yes a rule has ready (#299): one date taken out and put back, sent with one
    /// tap, and the date it isn't ready for answered as always.
    @MainActor func testAYesThatIsReadyIsSentWithOneTap() async throws {
        let app = try await openReadyVote()
        let send = app.buttons["vote.ready.send"]
        XCTAssertEqual(send.label, "Send ja til 2 datoer")
        XCTAssertFalse(app.buttons["vote.accepted"].exists, "nothing to answer one by one yet")
        shot("vote-ready")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vote.ready.d'")).firstMatch
        first.tap()
        XCTAssertEqual(send.label, "Send ja til 1 dato")
        XCTAssertFalse(first.isSelected)
        shot("vote-ready-one-out")
        first.tap()
        send.tap()
        let card = app.descendants(matching: .any)["vote.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(card.label.contains("Dato 3 af 3"), card.label)
        shot("vote-ready-rest")
        app.buttons["vote.back"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Du svarede: Kan"), evaluatedWith: card)
        waitForExpectations(timeout: 5)
        app.buttons["vote.accepted"].tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Dato 3 af 3"), evaluatedWith: card)
        waitForExpectations(timeout: 5)
        app.buttons["vote.accepted"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.thanks"].waitForExistence(timeout: 5))
    }

    /// Svar selv (#299): every date is answered as always, and nothing has been sent.
    @MainActor func testAReadyYesCanBeLeftForYourOwnAnswers() async throws {
        let app = try await openReadyVote(["-casyTheme", "dark", "-casy.appearance", "dark"])
        shot("vote-ready-dark")
        app.buttons["vote.ready.self"].tap()
        let card = app.descendants(matching: .any)["vote.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Dato 1 af 3"), card.label)
        XCTAssertFalse(card.label.contains("Du svarede"), card.label)
    }

    /// The largest text (#331): the page is never wider than the screen, on the month and on a
    /// day, in English, whose words are the longest, and nothing in the toolbar lies over the rest.
    func testTheLargestTextFitsTheScreen() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyNativeHome", "YES", "-casyLang", "en",
            "-casyNow", "2026-10-07T08:00:00.000Z",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        let today = app.buttons["home.today"]
        XCTAssertTrue(today.waitForExistence(timeout: 20))
        let day = app.buttons["day.2026-10-15"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        let screen = app.frame.width
        XCTAssertLessThanOrEqual(today.frame.maxX, screen - 8)
        XCTAssertLessThanOrEqual(app.buttons["home.calendars"].frame.maxX, app.buttons["home.tell"].frame.minX)
        shot("home-largest")
        day.tap()
        let back = app.buttons["day.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["day.span"].waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(app.buttons["day.today"].frame.maxX, screen - 8)
        XCTAssertLessThanOrEqual(back.frame.maxX, app.buttons["day.span"].frame.minX)
        shot("day-largest")
    }

    /// Five dates at the largest text: every date and every button can be reached.
    @MainActor func testAReadyYesFitsTheLargestText() async throws {
        let app = try await openReadyVote(
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], yes: #""five""#)
        shot("vote-ready-largest")
        for id in ["vote.done", "vote.ready.send", "vote.ready.self"] {
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'vote.ready.d'"))
        XCTAssertGreaterThanOrEqual(rows.element(boundBy: 1).frame.minY, rows.element(boundBy: 0).frame.maxY - 1)
        let dates = app.descendants(matching: .any)["vote.panel"].scrollViews.firstMatch
        // A list only where they don't all fit (ViewThatFits).
        if dates.exists { for _ in 0..<4 { dates.swipeUp() } }
        XCTAssertTrue(rows.element(boundBy: rows.count - 1).isHittable, "the last date can be reached")
        shot("vote-ready-largest-end")
    }

    /// A rule has a yes, but a calendar is out of date: it says so, and is answered as always.
    @MainActor func testWhyNoYesIsReadyIsSaid() async throws {
        let app = try await openReadyVote(yes: #""outdated""#, waitFor: "vote.accepted")
        let note = text(app, containing: "en af dine kalendere er ikke opdateret")
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["vote.ready.send"].exists)
        shot("vote-ready-off")
        app.buttons["vote.accepted"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    }

    @MainActor private func openReadyVote(
        _ more: [String] = [], yes: String = "true", waitFor: String = "vote.ready.send"
    ) async throws -> XCUIApplication {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"ruleYes":\#(yes)}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch(more)
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(app.buttons[waitFor].waitForExistence(timeout: 10))
        return app
    }

    /// In dark, as the page's own dark month.
    func testTheMonthInDark() {
        let app = launch(["-casyTheme", "dark", "-casy.appearance", "dark"])
        XCTAssertTrue(text(app, containing: "Fredagsbar").waitForExistence(timeout: 10))
        shot("home-dark")
    }

    /// A vote's date is answered here (#282).
    func testAVotesDateIsAnsweredHere() {
        let app = launch()
        XCTAssertTrue(app.buttons["day.2026-10-14"].waitForExistence(timeout: 10))
        app.buttons["day.2026-10-14"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.panel"].waitForExistence(timeout: 5))
    }

    /// The pill answers the soonest vote over the day view: a date answered
    /// goes on to the next, back steps to it again, Færdig puts the vote away
    /// and the pill with it.
    func testThePillAnswersTheVoteHere() {
        let app = launch()
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        let card = app.descendants(matching: .any)["vote.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Dato 1 af 3"), card.label)
        XCTAssertTrue(app.buttons["week.2026-10-14"].isSelected)
        app.buttons["vote.accepted"].tap()
        let second = NSPredicate(format: "label CONTAINS %@", "Dato 2 af 3")
        expectation(for: second, evaluatedWith: app.descendants(matching: .any)["vote.card"])
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["week.2026-10-17"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.buttons["week.2026-10-17"])
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.descendants(matching: .any)["vote.date.d-bg-2"].exists, "the date up, lit in its day")
        app.buttons["vote.back"].tap()
        let first = NSPredicate(format: "label CONTAINS %@", "Du svarede: Kan")
        expectation(for: first, evaluatedWith: app.descendants(matching: .any)["vote.card"])
        waitForExpectations(timeout: 5)
        app.buttons["vote.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.panel"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.pill"].exists, "put away until the app is opened again")
    }

    /// A date the day before a critical exam of yours (#114): said on the
    /// card, and a yes is asked first.
    func testADateBeforeYourExamIsWarnedAndAskedFirst() {
        let app = launch(["-casyImportant", "YES"])
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        let card = app.descendants(matching: .any)["vote.card"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("Det ligner, at du har en eksamen dagen efter"), card.label)
        app.buttons["vote.accepted"].tap()
        let yes = app.buttons["confirm.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "a yes asked first")
        XCTAssertTrue(card.label.contains("Dato 1 af 3"), "not answered yet")
        yes.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Dato 2 af 3"), evaluatedWith: card)
        waitForExpectations(timeout: 5)
    }

    /// The last date answered here: the page is told, for its notifications ask (#139).
    func testTheLastAnswerTellsThePage() {
        let app = launch()
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.card"].waitForExistence(timeout: 5))
        for _ in 0..<3 {
            let no = app.buttons["vote.declined"]
            XCTAssertTrue(no.waitForExistence(timeout: 5))
            no.tap()
        }
        // One was a no: asked why first (#66), left unsaid here.
        let skip = app.buttons["reason.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        let last = app.staticTexts["home.lastAction"]
        expectation(for: NSPredicate(format: "label == %@", "answered"), evaluatedWith: last)
        waitForExpectations(timeout: 10)
    }

    /// Every date answered: thanks, then back to the month by itself.
    func testTheLastAnswerSaysThanksAndGoesBack() {
        let app = launch()
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        for n in 1...3 {
            let card = app.descendants(matching: .any)["vote.card"]
            expectation(for: NSPredicate(format: "label CONTAINS %@", "Dato \(n) af 3"), evaluatedWith: card)
            waitForExpectations(timeout: 5)
            app.buttons[n == 2 ? "vote.maybe" : "vote.declined"].tap()
        }
        // One was a no: asked why first (#66), left unsaid here.
        let skip = app.buttons["reason.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.thanks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["vote.panel"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
    }

    /// A date agreed since this phone last looked is said over the month,
    /// then flies into its day; it is said once.
    func testAnAgreedDateIsSaidThenFliesIn() {
        let app = launch(["-casyAgreed", "ev-run"])
        let show = app.buttons["agreed.show"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Løbetur"].exists)
        // The date to send back to the chat (#274), on the card too.
        XCTAssertTrue(app.buttons["chatBack"].exists)
        _ = XCTWaiter.wait(for: [expectation(description: "typed")], timeout: 1.5)
        shot("agreed-chat-back")
        show.tap()
        XCTAssertTrue(show.waitForNonExistence(timeout: 5))
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
        app.terminate()
        let again = launch(["-casyKeepSeen", "YES"])
        XCTAssertFalse(again.buttons["agreed.show"].waitForExistence(timeout: 4), "said once")
    }

    /// An available window (#66) shows behind its hours on its days, and only there.
    @MainActor func testAnAvailableWindowShowsOnItsDay() async throws {
        var save = URLRequest(url: URL(string: "\(testBackend)/functions/v1/account")!)
        save.httpMethod = "POST"
        save.setValue("application/json", forHTTPHeaderField: "Content-Type")
        save.httpBody = Data(#"""
        {"action":"available-set","available":[{"id":"w","from":"2026-10-01","to":"2026-10-31",
         "days":[4],"start":"17:00","end":"21:00","includeNever":false}]}
        """#.utf8)
        _ = try await URLSession.shared.data(for: save)

        let app = launch()
        let day = app.buttons["day.2026-10-15"] // a Thursday
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        let band = app.otherElements["window.2026-10-15"]
        XCTAssertTrue(band.waitForExistence(timeout: 5))
        XCTAssertEqual(band.label, "Tider du kan, 17:00 til 21:00")
        app.scrollViews["day.hours"].swipeUp()
        shot("home-day-window")
        XCTAssertFalse(app.otherElements["window.2026-10-16"].exists, "Friday has none")
    }

    /// Kalendere from the home page, one group unfolded, a calendar's tick pressed, and closed again.
    private func tick(_ app: XCUIApplication, _ calendar: String, in group: String) {
        app.buttons["home.calendars"].tap()
        let bar = app.navigationBars["Kalendere"]
        let header = app.buttons["calendars.group.\(group)"]
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        header.tap()
        let tick = app.buttons["calendars.tick.\(calendar)"]
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        tick.tap()
        XCTAssertTrue(tick.waitForNonExistence(timeout: 10), "it no longer counts")
        bar.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 10))
    }

    /// A calendar unticked in Kalendere is gone from the home page as the sheet closes, without
    /// leaving the app first (#314).
    func testACalendarUntickedInKalendereLeavesTheHomePage() {
        let app = launch()
        let work = app.otherElements["column.2026-10-15"].buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Arbejde")).firstMatch
        app.buttons["day.2026-10-15"].tap()
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        app.buttons["day.back"].tap()
        tick(app, "cal-work", in: "apple")
        app.buttons["day.2026-10-15"].tap()
        XCTAssertTrue(app.otherElements["column.2026-10-15"].waitForExistence(timeout: 5))
        XCTAssertTrue(work.waitForNonExistence(timeout: 10))
    }

    /// The Danish holidays show with calendars linked too, until they are unticked (#314).
    func testTheDanishHolidaysFollowTheirTick() {
        let app = launch(["-casyNow", "2026-12-15T08:00:00.000Z"])
        let christmas = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Juledag")).firstMatch
        app.buttons["day.2026-12-25"].tap()
        XCTAssertTrue(app.buttons["day.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(christmas.waitForExistence(timeout: 10))
        app.buttons["day.back"].tap()
        tick(app, "builtin:dk-holidays", in: "builtin")
        app.buttons["day.2026-12-25"].tap()
        XCTAssertTrue(app.buttons["day.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(christmas.waitForNonExistence(timeout: 10))
    }

    /// Any other day zooms into the day view: its hours, its events, and back.
    func testADayOpensInTheDayView() {
        let app = launch()
        let day = app.buttons["day.2026-10-15"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        XCTAssertTrue(app.buttons["day.back"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["column.2026-10-15"].exists)
        XCTAssertTrue(app.buttons["week.2026-10-15"].isSelected)
        shot("home-day")
        // Mia's Arbejde, opened in its sheet.
        let work = app.otherElements["column.2026-10-15"].buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Arbejde")).firstMatch
        XCTAssertTrue(work.waitForExistence(timeout: 5))
        work.tap()
        // The web's DayRow sheet: the day as its title, Færdig to close (#281).
        let sheet = app.navigationBars["Torsdag 15. oktober"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["event.sheet"].staticTexts["Arbejde"].exists)
        // A calendar the server reads: deleted where it lives, and said so (#279).
        XCTAssertTrue(app.descendants(matching: .any)["event.cantDelete"].exists)
        XCTAssertFalse(app.buttons["event.delete"].exists)
        let slider = app.descendants(matching: .any)["event.priority"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.66, dy: 0.5)).press(forDuration: 0.15,
            thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        let inherit = app.buttons["event.inherit"]
        XCTAssertTrue(inherit.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "Ledig alligevel")
        shot("home-event")
        sheet.buttons["Færdig"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        work.tap()
        XCTAssertTrue(inherit.waitForExistence(timeout: 5))
        inherit.tap()
        XCTAssertTrue(inherit.waitForNonExistence(timeout: 5))
        sheet.buttons["Færdig"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        app.buttons["day.back"].tap()
        XCTAssertTrue(app.buttons["day.back"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(title(app).exists)
        XCTAssertEqual(pressed(app), "")
    }

    /// A trip is whole days away: in the day's all-day row, never over its hours,
    /// and a tap on it is the trip's (the page's here, as it finds them under test).
    func testATripIsInTheAllDayRow() {
        let app = launch()
        app.buttons["day.2026-10-12"].tap()
        XCTAssertTrue(app.buttons["day.back"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["column.2026-10-12"].buttons["Rejse til Oslo"].exists)
        XCTAssertTrue(app.buttons["Rejse til Oslo"].firstMatch.waitForExistence(timeout: 5))
        // The days either side are drawn too: the one on screen.
        let trip = app.buttons.matching(NSPredicate(format: "label == %@", "Rejse til Oslo"))
            .allElementsBoundByIndex.first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.maxX }
        XCTAssertNotNil(trip)
        trip?.tap()
        XCTAssertEqual(pressed(app), "day 2026-10-12")
    }

    /// One day or two: pressed once its capsule has opened (a tap before that is lost), and
    /// seen to have switched by its label. The next day's column says nothing: it is drawn
    /// beside a single day too.
    private func switchSpan(_ app: XCUIApplication) {
        let span = app.buttons["day.span"]
        let until = { (done: () -> Bool) -> Bool in
            let end = Date(timeIntervalSinceNow: 5)
            while !done() {
                if Date() >= end { return false }
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            return true
        }
        // While it opens it has no place on the screen yet (an infinite frame), and asking
        // whether it can be pressed fails the test: its frame is read instead, twice alike.
        var last: CGRect?
        XCTAssertTrue(
            until {
                let frame = try? span.snapshot().frame
                defer { last = frame }
                guard let frame, frame.minX.isFinite, !frame.isEmpty else { return false }
                return frame == last
            }, "the 1/2 day switch")
        let before = span.label
        span.tap()
        XCTAssertTrue(until { span.exists && span.label != before }, "switched")
    }

    /// A swipe turns the day, the week row a week; two days side by side; I dag.
    func testTwoDaySwipes() {
        let app = launch(["-casyMotion", "YES"])
        app.buttons["day.2026-10-12"].tap()
        switchSpan(app)
        let hours = app.scrollViews["day.hours"]
        XCTAssertTrue(app.otherElements["column.2026-10-13"].waitForExistence(timeout: 5))
        let picked = NSPredicate(format: "isSelected == true")
        for day in ["14", "16", "14", "12"] {
            if day == "16" || (day == "14" && app.buttons["week.2026-10-12"].isSelected) {
                hours.swipeLeft()
            } else {
                hours.swipeRight()
            }
            expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-" + day])
            waitForExpectations(timeout: 6)
        }
        app.buttons["week.2026-10-18"].tap()
        hours.swipeLeft()
        expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-20"])
        waitForExpectations(timeout: 6)
        hours.swipeRight()
        expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-18"])
        waitForExpectations(timeout: 6)
        app.buttons["day.back"].tap()
        XCTAssertTrue(hours.waitForNonExistence(timeout: 5))
    }

    func testMovingThroughTheDays() {
        let app = launch()
        app.buttons["day.2026-10-15"].tap()
        let hours = app.scrollViews["day.hours"]
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        hours.swipeLeft()
        XCTAssertTrue(app.buttons["week.2026-10-16"].waitForExistence(timeout: 5))
        let picked = NSPredicate(format: "isSelected == true")
        expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-16"])
        waitForExpectations(timeout: 5)
        app.buttons["week.2026-10-12"].tap()
        expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-12"])
        waitForExpectations(timeout: 5)
        switchSpan(app)
        XCTAssertTrue(app.otherElements["column.2026-10-13"].waitForExistence(timeout: 5))
        switchSpan(app)
        app.buttons["day.today"].tap()
        expectation(for: picked, evaluatedWith: app.buttons["week.2026-10-07"])
        waitForExpectations(timeout: 5)
    }

    /// A finger pressed on a date in the week row and dragged across it (a week
    /// turned by the drag): the app stays alive and answers (it froze, the
    /// hours' pager and the day chasing each other, 18 Nov 2026).
    func testDraggingAcrossTheWeekRowKeepsTheAppAlive() {
        // With the animations on, as on a phone: the freeze needed the animated scroll.
        let app = launch(["-casyMotion", "YES"])
        app.buttons["day.2026-10-15"].tap()
        let from = app.buttons["week.2026-10-15"]
        XCTAssertTrue(from.waitForExistence(timeout: 5))
        // Two days side by side, as when it froze: the pages step by two.
        switchSpan(app)
        from.press(forDuration: 0.2, thenDragTo: app.buttons["week.2026-10-18"])
        // The week before is in view, and the app still answers a press.
        XCTAssertTrue(app.buttons["week.2026-10-08"].waitForExistence(timeout: 5))
        // Slowly, a finger held and moved across the dates, both ways, a few times.
        for (a, b) in [("week.2026-10-08", "week.2026-10-05"), ("week.2026-10-15", "week.2026-10-18"),
                       ("week.2026-10-08", "week.2026-10-11"), ("week.2026-10-01", "week.2026-09-28")] {
            let start = app.buttons[a]
            XCTAssertTrue(start.waitForExistence(timeout: 5), a)
            start.press(forDuration: 0.6, thenDragTo: app.buttons[b], withVelocity: .slow, thenHoldForDuration: 0.4)
        }
        app.buttons["day.back"].tap()
        XCTAssertTrue(title(app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["day.back"].waitForNonExistence(timeout: 5))
    }

    /// Answering a vote's last date is a moment worth asking for notifications
    /// at (#202): the app asks itself, iOS not asked yet.
    func testTheAppAsksForNotificationsAfterTheLastAnswer() {
        let app = launch(["-casyAsks", "YES", "-casyPushPermission", "prompt"])
        let pill = app.buttons["home.pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 10))
        pill.tap()
        for _ in 0..<3 {
            let no = app.buttons["vote.declined"]
            XCTAssertTrue(no.waitForExistence(timeout: 5))
            no.tap()
        }
        // One was a no: asked why first (#66), left unsaid here.
        let skip = app.buttons["reason.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.staticTexts["Få besked, når datoen er fundet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["push.enable"].exists)
    }

    /// A notification's or a link's address opens the app's own screen (#202); one it
    /// doesn't have opens nothing.
    func testAnAddressOpensTheAppsOwnScreen() {
        var app = launch(["-casyOpenPath", "/events"])
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
        XCTAssertEqual(pressed(app), "path /events: opened")
        app.terminate()
        app = launch(["-casyOpenPath", "/privacy"])
        XCTAssertTrue(app.staticTexts["home.lastAction"].waitForExistence(timeout: 10))
        let label = app.staticTexts["home.lastAction"]
        expectation(for: NSPredicate(format: "label == %@", "path /privacy: not the app's"), evaluatedWith: label)
        waitForExpectations(timeout: 10)
    }

    /// A notification's tap that launches the app (#202): once the home page has
    /// settled, the app opens its screen; one it doesn't have opens nothing.
    func testANotificationsTapOpensItsScreenOnceHome() {
        var app = launch(["-casyPush", "YES", "-casyPushTap", "/events"])
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
        XCTAssertEqual(pressed(app), "push /events: opened")
        app.terminate()
        app = launch(["-casyPush", "YES", "-casyPushTap", "/privacy"])
        let label = app.staticTexts["home.lastAction"]
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "push /privacy: not the app's"), evaluatedWith: label)
        waitForExpectations(timeout: 10)
    }

    /// Each button along the top and the bottom opens its sheet in the app itself.
    func testEveryButtonOpensItsSheetHere() {
        let app = launch()
        // Each the app's own sheet (#202): the page isn't asked; closed again from its bar.
        for (button, action, title) in [
            ("home.events", "events", "Mine aftaler"), ("home.plan", "plan", "Planlæg"),
            ("home.profile", "profile", "Profil"), ("home.calendars", "calendars", "Kalendere"),
            ("home.tell", "tell", "Tilføj til kalender"),
        ] {
            let b = app.buttons[button]
            XCTAssertTrue(b.waitForExistence(timeout: 5), button)
            b.tap()
            XCTAssertEqual(pressed(app), action, button)
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(timeout: 10), title)
            bar.buttons.matching(NSPredicate(format: "label IN %@", ["Færdig", "Annuller", "Luk"])).firstMatch.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 10), "\(title) closed")
        }
        XCTAssertTrue(app.buttons["home.pill"].label.contains("Svar på Fredagsbar"))
    }

    /// The title follows the months scrolling under it; I dag glides back.
    func testTheTitleFollowsTheScrollAndTodayComesBack() {
        let app = launch()
        let months = app.scrollViews["home.months"]
        for _ in 0..<4 { months.swipeUp() }
        XCTAssertNotEqual(title(app).label, "Oktober")
        app.buttons["home.today"].tap()
        let back = NSPredicate(format: "label == %@", "Oktober")
        expectation(for: back, evaluatedWith: title(app))
        waitForExpectations(timeout: 5)
    }

    /// Scrolled down and back up again, the title is still the month under it (it stayed on
    /// "Januar" over February and March, 23 Dec 2026).
    func testTheTitleFollowsTheScrollBackUp() throws {
        let app = launch()
        let months = app.scrollViews["home.months"]
        for _ in 0..<4 { months.swipeUp() }
        var looked = 0
        for _ in 0..<8 {
            months.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(
                forDuration: 0.05, thenDragTo: months.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                withVelocity: .default, thenHoldForDuration: 0.3)
            // The week lying across the header's edge says which month it is.
            let edge = title(app).frame.maxY + 40
            let days = try months.snapshot()
            guard let day = Self.first(days, where: {
                $0.identifier.hasPrefix("day.202") && $0.frame.minY < edge - 10 && $0.frame.maxY > edge
            }) else { continue }
            looked += 1
            let names = ["Januar", "Februar", "Marts", "April", "Maj", "Juni", "Juli", "August", "September",
                         "Oktober", "November", "December"]
            let month = names[Int(day.identifier.split(separator: "-")[1])! - 1]
            XCTAssertTrue(title(app).label.hasPrefix(month), "\(title(app).label) over \(day.identifier)")
        }
        XCTAssertGreaterThan(looked, 2)
    }

    private static func first(
        _ element: XCUIElementSnapshot, where fits: (XCUIElementSnapshot) -> Bool
    ) -> XCUIElementSnapshot? {
        if fits(element) { return element }
        for child in element.children { if let found = first(child, where: fits) { return found } }
        return nil
    }

    /// An all-day event we can't tell about is striped on the month and the day (#310), one that
    /// takes the working hours isn't; and the stripes follow the owner's own choice at once.
    @MainActor func testAnAllDayEventNobodyCanTellIsStriped() async throws {
        for (guess, striped) in [("maybe", true), ("day", false)] {
            var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
            reset.httpMethod = "POST"
            reset.httpBody = Data(
                #"{"guessed":[{"calendarId":"cal-private","start":"2026-10-18T22:00:00.000Z","end":"2026-10-23T22:00:00.000Z","guess":"\#(guess)"}]}"#
                    .utf8)
            _ = try await URLSession.shared.data(for: reset)
            let app = launch(["-casyTheme", striped ? "dark" : "light", "-casy.appearance", striped ? "dark" : "light"])
            shot("stripes-month-\(guess)")
            app.buttons["day.2026-10-20"].tap()
            let bars = app.buttons.matching(NSPredicate(format: "label == %@", "Privat"))
            XCTAssertTrue(bars.firstMatch.waitForExistence(timeout: 10), app.debugDescription)
            // The day's own, not the days' beside it.
            let bar = try XCTUnwrap(bars.allElementsBoundByIndex.first { (0..<200).contains($0.frame.minX) })
            XCTAssertEqual(bar.value as? String ?? "", striped ? "Måske optaget" : "")
            shot("stripes-day-\(guess)")
            if striped {
                bar.tap()
                let sheet = app.navigationBars["Tirsdag 20. oktober"]
                XCTAssertTrue(sheet.waitForExistence(timeout: 5), app.debugDescription)
                let slider = app.descendants(matching: .any)["event.priority"].firstMatch
                XCTAssertTrue(slider.waitForExistence(timeout: 5))
                slider.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.5)).press(
                    forDuration: 0.15, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)))
                XCTAssertEqual(slider.value as? String, "Optaget hele dagen")
                shot("stripes-own")
                sheet.buttons["Færdig"].tap()
                let plain = NSPredicate { _, _ in (bar.value as? String ?? "") == "" }
                await fulfillment(of: [expectation(for: plain, evaluatedWith: nil)], timeout: 5)
                app.buttons["day.back"].tap()
                XCTAssertTrue(app.buttons["home.today"].waitForExistence(timeout: 5))
                shot("stripes-month-own")
            }
            app.terminate()
        }
    }

    /// Signed in with a password weaker than today's rules (#147): the note over
    /// the home page leads to Sikkerhed with the new password's form open.
    func testAWeakPasswordsNoteLeadsToANewOne() {
        let app = launch(["-casyWeakPassword", "YES"])
        let note = app.descendants(matching: .any)["weakPassword.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        let choose = app.links["Vælg en ny"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
        XCTAssertTrue(app.secureTextFields["security.newPassword"].waitForExistence(timeout: 15), "the form, open")
    }

    /// Luk puts it away.
    func testAWeakPasswordsNoteCanBeClosed() {
        let app = launch(["-casyWeakPassword", "YES"])
        let note = app.descendants(matching: .any)["weakPassword.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        app.buttons["weakPassword.dismiss"].tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    }
}


/// Something told to the app is deleted from its day (#279): the event sheet's
/// last row, red and asked first.
final class HomeDeleteUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(
            #"{"entries":[{"id":"entry-1","kind":"busy","label":"Tandlæge","start":"2026-10-14T08:00:00.000Z","end":"2026-10-14T09:00:00.000Z","allDay":false}]}"#
                .utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    func testAnEntryIsDeletedFromItsDay() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyNativeHome", "YES",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let day = app.buttons["day.2026-10-14"]
        XCTAssertTrue(day.waitForExistence(timeout: 20))
        day.tap()
        let entry = app.otherElements["column.2026-10-14"].buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Tandlæge")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        let delete = app.buttons["event.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        shot("home-event-delete")
        delete.tap()
        // Asked first, its yes red.
        let yes = app.buttons.matching(NSPredicate(format: "label == %@", "Slet")).allElementsBoundByIndex
            .last { $0.isHittable }
        XCTAssertNotNil(yes)
        yes?.tap()
        XCTAssertTrue(app.descendants(matching: .any)["event.sheet"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(entry.waitForNonExistence(timeout: 10))
    }
}
