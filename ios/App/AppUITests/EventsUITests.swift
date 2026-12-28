import XCTest

/// Native Aftaler (#199) against the fake backend, at its fixed moment
/// (e2e/world.ts's NOW): Jonas's Brætspilsaften to answer, Mia's own
/// Julefrokost and Freja's Løbetur to come, Jonas's Fødselsdag over.
final class EventsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = extra + [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "events",
            "-casyPushPermission", "granted",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 20))
        return app
    }

    private func row(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// Someone else's new vote shows up by itself (#202): the app hears it on
    /// Realtime, the pulse has moved, and the list is fetched again.
    @MainActor func testSomeoneElsesVoteArrivesByItself() async throws {
        let app = launch(["-casyLive", "YES"])
        XCTAssertTrue(row(app, "Brætspilsaften").waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Padel").exists)
        // Joined before the change, so it is heard rather than polled.
        try await Task.sleep(for: .seconds(2))
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: poke)
        XCTAssertTrue(row(app, "Padel").waitForExistence(timeout: 4))
    }

    /// An agreed event over several days shows its days (#202): a column each up
    /// to a week, a month strip for longer.
    @MainActor func testATripShowsItsDays() async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(#"{"trips":true}"#.utf8)
        _ = try await URLSession.shared.data(for: poke)
        let app = launch()
        openEvent(app, "Weekendtur", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts["U42"].waitForExistence(timeout: 10))
        shot("span-weekend")
        app.navigationBars.buttons.firstMatch.tap()
        openEvent(app, "Norge", group: "Løbeklubben")
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label == %@", "Norge")).firstMatch.waitForExistence(timeout: 10))
        shot("span-norway")
    }

    /// A date that no longer fits your own rule about who comes (#293) says so, to you.
    @MainActor func testADateThatNoLongerFitsYourRuleSaysSo() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"ruleNotes":true}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let note = app.staticTexts["event.ruleNote"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertTrue(note.label.hasPrefix("Freja kommer ikke, og du har reglen"), note.label)
        shot("event-rule-note")
    }

    /// What needs you, what is to come and what is over, each with its group.
    func testTheRowsAreGroupedByWhatTheyNeed() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Svar nu"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Kommende"].exists)
        let vote = row(app, "Brætspilsaften")
        XCTAssertTrue(vote.exists)
        XCTAssertTrue(vote.label.contains("Fredagsbar") && vote.label.contains("Svar"), vote.label)
        XCTAssertTrue(row(app, "Julefrokost").exists)
        XCTAssertTrue(row(app, "Løbetur").exists)
        // A cancelled event is in no group at all.
        XCTAssertFalse(app.staticTexts["Aflyst"].exists)
    }

    /// Your own event is cancelled for everyone, so it is asked first.
    func testCancellingYourOwnIsAskedFirst() {
        let app = launch()
        let party = row(app, "Julefrokost")
        XCTAssertTrue(party.waitForExistence(timeout: 10))
        party.swipeLeft()
        app.buttons["Aflys"].tap()
        XCTAssertTrue(app.staticTexts["Aflys aftalen for alle?"].waitForExistence(timeout: 5))
        app.buttons["Aflys aftale"].tap()
        XCTAssertTrue(party.waitForNonExistence(timeout: 10))
    }

    /// Someone else's goes only for you: left at the press.
    func testLeavingSomeoneElsesIsAtOnce() {
        let app = launch()
        let run = row(app, "Løbetur")
        XCTAssertTrue(run.waitForExistence(timeout: 10))
        run.swipeLeft()
        app.buttons["Forlad"].tap()
        XCTAssertTrue(run.waitForNonExistence(timeout: 10))
    }

    /// A vote to answer is answered on the home page: the sheet closes for it.
    func testAVoteToAnswerHandsOverToTheHomePage() {
        let app = launch()
        let vote = row(app, "Brætspilsaften")
        XCTAssertTrue(vote.waitForExistence(timeout: 10))
        vote.tap()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForNonExistence(timeout: 10))
    }

    private func openEvent(_ app: XCUIApplication, _ title: String, group: String) {
        let target = row(app, title)
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        target.tap()
        XCTAssertTrue(app.navigationBars[group].waitForExistence(timeout: 10))
    }

    /// An agreed event says what and when, and who is coming, the suggester starred.
    func testAnAgreedEventShowsWhatWhenAndWho() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Løbetur")).firstMatch.exists)
        let freja = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Freja:")).firstMatch
        XCTAssertTrue(freja.exists)
        XCTAssertTrue(freja.label.contains("Foreslået af Freja"), freja.label)
        XCTAssertTrue(app.buttons["Rapportér aftalen"].exists)
        XCTAssertTrue(app.buttons["Forlad aftale"].exists)
        shot("dated-slice")
    }

    /// An agreed weekly event (#94) says the weekday it comes back on.
    @MainActor func testAWeeklyEventSaysItsWeekday() async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(#"{"weekly":true}"#.utf8)
        _ = try await URLSession.shared.data(for: poke)
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let every = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Hver søndag")).firstMatch
        XCTAssertTrue(every.waitForExistence(timeout: 10), "no Hver søndag")
        // The coming weeks: all can, Oliver can't, called off, all can.
        app.swipeUp()
        let weeks = app.descendants(matching: .any).matching(identifier: "dated.week")
        XCTAssertTrue(weeks.firstMatch.waitForExistence(timeout: 5))
        let labels = Set(weeks.allElementsBoundByIndex.map(\.label))
        XCTAssertTrue(labels.contains { $0.contains("18. oktober") && $0.contains("Oliver kan ikke") }, "\(labels)")
        XCTAssertTrue(labels.contains { $0.contains("25. oktober") && $0.contains("Aflyst") }, "\(labels)")
        XCTAssertTrue(labels.contains { $0.contains("1. november") && $0.contains("Alle kan") }, "\(labels)")
        shot("weekly-dated")
    }

    /// An agreed date goes back to the group chat (#274): the message as a
    /// sent bubble, "Vi ses …", and a tap opens the share sheet with it.
    func testAnAgreedDateIsSentBackToTheChat() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let bubble = app.buttons["chatBack"]
        XCTAssertTrue(bubble.waitForExistence(timeout: 10))
        XCTAssertEqual(bubble.label, "Send til gruppechatten")
        XCTAssertTrue((bubble.value as? String ?? "").hasPrefix("Vi ses "), "\(bubble.value ?? "")")
        _ = XCTWaiter.wait(for: [expectation(description: "typed")], timeout: 1.5)
        shot("chat-back")
        bubble.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15), "no share sheet")
    }

    /// Your own has no report, and cancelling it is asked first.
    func testYourOwnIsCancelledFromItsScreenAfterAsking() {
        let app = launch()
        openEvent(app, "Julefrokost", group: "Fredagsbar")
        XCTAssertFalse(app.buttons["Rapportér aftalen"].exists)
        app.buttons["dated.exit"].tap()
        XCTAssertTrue(app.staticTexts["Aflys aftalen for alle?"].waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Aflys aftale", "dated.exit"))
            .firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Julefrokost").waitForNonExistence(timeout: 10))
    }

    /// Reporting an event is the report sheet with only the event to choose.
    func testReportingAnEventSaysThankYou() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        // It lies under the pinned button until the page is scrolled.
        app.swipeUp()
        app.buttons["Rapportér aftalen"].tap()
        let spam = app.buttons["Spam eller reklame"]
        XCTAssertTrue(spam.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Hvad drejer det sig om?"].exists, "only one thing to report")
        spam.tap()
        app.buttons["Send"].tap()
        XCTAssertTrue(app.staticTexts["Tak. Vi kigger på det."].waitForExistence(timeout: 10))
    }

    /// With a primary calendar it says where, and goes straight in (#199).
    func testAnAgreedEventGoesIntoThePrimaryCalendar() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts["Vi lægger den i Privat."].waitForExistence(timeout: 10))
        app.buttons["Tilføj til min kalender"].tap()
        XCTAssertTrue(app.buttons["Lagt i Privat"].waitForExistence(timeout: 10))
    }

    /// One already in says so, and can't be added twice.
    func testOneAlreadyInSaysWhere() {
        let app = launch()
        openEvent(app, "Julefrokost", group: "Fredagsbar")
        let added = app.buttons["Lagt i Privat"]
        XCTAssertTrue(added.waitForExistence(timeout: 10))
        XCTAssertFalse(added.isEnabled)
    }

    /// Your own day around it, opening the day view at a tap (#199).
    func testTheSliceOfYourDayOpensTheDay() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let slice = app.buttons["Åbn dagen i din kalender"]
        _ = slice.waitForExistence(timeout: 10)
        if let shots = ProcessInfo.processInfo.environment["CASY_SHOTS"] {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(shots)/dated.png"))
        }
        XCTAssertTrue(slice.exists)
        slice.tap()
        XCTAssertTrue(app.navigationBars["Løbeklubben"].waitForNonExistence(timeout: 10))
    }

    /// A vote's dates, each with your answer at its end, and the suggester's tools.
    func testYourOwnVoteShowsItsDatesAndTools() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let yes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Jeg kan:")).firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Svarfrist")).firstMatch.exists)
        XCTAssertTrue(app.buttons["vote.settle"].exists)
        XCTAssertFalse(app.buttons["Rapportér aftalen"].exists)
    }

    /// Søg igen (#240, #264): the vote's own plan in a sheet (its name, no
    /// group or kind), Find dato lays the pile, the new dates are sent after
    /// the warning that everyone votes anew, and it closes back onto the vote.
    func testSearchingAVoteAgainSendsItNewDates() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let again = app.buttons["vote.searchAgain"]
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        XCTAssertTrue(again.isEnabled)
        again.tap()
        XCTAssertTrue(app.navigationBars["Søg igen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["plan.againName"].exists)
        XCTAssertFalse(app.buttons["plan.kind.trip"].exists)
        XCTAssertFalse(app.buttons["plan.group"].exists)
        let find = app.buttons["plan.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        find.swipeAcross()
        let send = app.buttons["pile.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 30), "the pile's dates")
        XCTAssertTrue(send.label.contains("nye"), send.label)
        // Pressable once the list has settled.
        let ready = expectation(for: NSPredicate(format: "isEnabled == true AND isHittable == true"), evaluatedWith: send)
        wait(for: [ready], timeout: 15)
        send.tap()
        let yes = app.buttons["confirm.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 10), "everyone votes anew, said first")
        yes.tap()
        XCTAssertTrue(app.navigationBars["Løbeklubben"].waitForExistence(timeout: 20), "back on the vote")
        XCTAssertTrue(app.buttons["vote.searchAgain"].waitForExistence(timeout: 10))
    }

    /// A tap on the cross changes your answer for that date.
    func testChangingYourAnswerIsSaved() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let no = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Jeg kan ikke:")).firstMatch
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        no.tap()
        let chosen = NSPredicate(format: "isSelected == true")
        expectation(for: chosen, evaluatedWith: no)
        waitForExpectations(timeout: 10)
    }

    /// A deadline picked from the sheet shows as a day and a time.
    func testADeadlineIsPicked() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Svarfrist")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        app.buttons["3 dage"].tap()
        let set = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Svarfrist", "kl."))
            .firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 10))
    }

    /// Settling now is asked first, then the vote leaves its screen, decided.
    func testSettlingNowIsAskedFirst() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let settle = app.buttons["vote.settle"]
        XCTAssertTrue(settle.waitForExistence(timeout: 10))
        settle.tap()
        XCTAssertTrue(
            app.staticTexts["Afgør nu med de svar, der er kommet? Kan ingen dato vinde, vælger du."]
                .waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Afgør nu", "vote.settle"))
            .firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
    }

    // MARK: Which calendar, where, and doing it again (#338, #340, #341)

    /// What Primær kalender says on the accounts' screen, in an app opened anew.
    @MainActor private func primaryNow() -> String {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyOpenScreen", "calendars:accounts", "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let row = app.buttons["accounts.primary"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        return row.label
    }

    @MainActor private func choose(_ calendar: String, always: Bool) async throws {
        try await world(#"{"primary":"none"}"#)
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts["Du vælger, hvilken kalender den skal i."].waitForExistence(timeout: 10))
        app.buttons["Tilføj til min kalender"].tap()
        let pick = app.buttons[calendar]
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Tilføj"].isEnabled, "nothing is picked for you")
        pick.tap()
        let toggle = app.switches["calendar.always"]
        for _ in 0..<3 where !toggle.isHittable { app.swipeUp() }
        if always { toggle.switches.firstMatch.tap() }
        XCTAssertEqual(toggle.value as? String, always ? "1" : "0")
        shot(always ? "calendar-always" : "calendar-once")
        app.buttons["Tilføj"].tap()
        XCTAssertTrue(app.buttons["Lagt i \(calendar)"].waitForExistence(timeout: 10))
        app.terminate()
    }

    /// With no primary calendar it asks which one, for this event alone.
    @MainActor func testACalendarIsPickedForOneEventAlone() async throws {
        try await choose("Arbejde", always: false)
        let now = primaryNow()
        XCTAssertTrue(now.contains("Spørg mig hver gang"), now)
    }

    /// "Brug altid den her" stops the asking.
    @MainActor func testACalendarCanBeAlwaysUsed() async throws {
        try await choose("Arbejde", always: true)
        let now = primaryNow()
        XCTAssertTrue(now.contains("Arbejde"), now)
    }

    /// Whoever suggested it writes where and a note, from the moment it is a vote.
    func testAVoteGetsAPlaceAndANote() {
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let place = app.buttons["event.place"]
        for _ in 0..<4 where !place.isHittable { app.swipeUp() }
        XCTAssertFalse(app.buttons["event.maps"].exists)
        shot("place-empty")
        for (row, words) in [("event.place", "Palads"), ("event.note", "Husk popcorn")] {
            app.buttons[row].tap()
            let field = app.descendants(matching: .any)["eventEdit.field"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.typeText(words)
            if row == "event.note" { shot("note-edit") }
            app.buttons["eventEdit.save"].tap()
            XCTAssertTrue(app.buttons["eventEdit.save"].waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons[row].label.contains(words), app.buttons[row].label)
        }
        XCTAssertTrue(app.buttons["event.place"].label.contains("Palads"), "the note took the place away")
        XCTAssertTrue(app.buttons["event.maps"].exists)
        shot("place-written")
    }

    /// Everyone else reads them, and finds the way there.
    @MainActor func testSomebodyElsesPlaceIsOnlyRead() async throws {
        try await world(#"{"placed":true}"#)
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let place = app.descendants(matching: .any)["event.place"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["event.place"].exists)
        XCTAssertTrue(app.buttons["event.maps"].exists)
        shot("place-read")
    }

    /// An event becomes a genvej: the editor fills itself in, and saved it folds into Genveje's grid.
    func testAnEventIsSavedAsAGenvej() {
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let save = app.buttons["event.saveShortcut"]
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        let name = app.textFields["editor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        let done = app.buttons["editor.save"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: done)
        waitForExpectations(timeout: 20)
        XCTAssertEqual(name.value as? String, "Løbetur")
        shot("genvej-editor")
        done.tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shortcut.Løbetur"].waitForExistence(timeout: 5))
        sleep(1)
        shot("genvej-grid")
        app.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(app.buttons["shortcut.Løbetur"].waitForNonExistence(timeout: 5))
        let said = NSPredicate(format: "label CONTAINS %@", "Gemt som genvej")
        expectation(for: said, evaluatedWith: save)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(save.isEnabled)
        shot("genvej-saved")
    }

    /// Room for 12: then it says so instead of opening.
    @MainActor func testNoRoomForAThirteenthGenvej() async throws {
        try await world(#"{"presets":12}"#)
        let app = launch()
        openEvent(app, "Løbetur", group: "Løbeklubben")
        let save = app.buttons["event.saveShortcut"]
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        let full = NSPredicate(format: "label CONTAINS %@", "Du har allerede 12 genveje")
        expectation(for: full, evaluatedWith: save)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.textFields["editor.name"].exists)
        shot("genvej-full")
    }

    /// What ended more than a week ago is a tap away, and opens with nothing left to change.
    func testAnOldEventOpensToDoAgain() {
        let app = launch()
        let older = app.buttons["events.older"]
        XCTAssertTrue(older.waitForExistence(timeout: 10))
        XCTAssertFalse(row(app, "Fødselsdag").exists)
        for _ in 0..<3 where !older.isHittable { app.swipeUp() }
        older.tap()
        XCTAssertTrue(row(app, "Fødselsdag").waitForExistence(timeout: 5))
        shot("events-older")
        openEvent(app, "Fødselsdag", group: "Fredagsbar")
        XCTAssertTrue(app.buttons["event.saveShortcut"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Tilføj til min kalender"].exists)
        XCTAssertFalse(app.buttons["dated.exit"].exists)
        shot("dated-over")
    }

    // MARK: Votes that got stuck (#339)

    private func world(_ seed: String) async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(seed.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    /// Påmind says who it couldn't reach, with the vote's link for the group's chat.
    @MainActor func testAReminderSaysWhoItCouldNotReach() async throws {
        try await world(#"{"noPhone":["p-oliver"]}"#)
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        app.buttons["Påmind 2"].tap()
        let missed = app.descendants(matching: .any)["vote.unreached"].firstMatch
        XCTAssertTrue(missed.waitForExistence(timeout: 10))
        XCTAssertTrue(missed.label.contains("Vi kan ikke give Oliver besked."), missed.label)
        XCTAssertFalse(app.buttons["Påmindet"].isEnabled)
        shot("remind-unreached")
        app.buttons["vote.sendLink"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15), "no share sheet")
    }

    /// When nobody got it nothing was sent, so it never says "Påmindet".
    @MainActor func testAReminderNobodyGotIsNotSaidToBeSent() async throws {
        try await world(#"{"noPhone":["p-oliver","p-freja"]}"#)
        let app = launch()
        openEvent(app, "Biograf", group: "Løbeklubben")
        let remind = app.buttons["Påmind 2"]
        remind.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vote.unreached"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(remind.exists && remind.isEnabled)
        XCTAssertFalse(app.buttons["Påmindet"].exists)
    }

    /// The suggester is gone and every date has a no: it is yours to choose, or to call off.
    @MainActor func testAVoteWhoseSuggesterIsGoneIsYoursToChoose() async throws {
        try await world(#"{"gone":true}"#)
        let app = launch()
        XCTAssertTrue(row(app, "Biograf").waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Biograf").label.contains("Vælg"), row(app, "Biograf").label)
        openEvent(app, "Biograf", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts["Ingen dato passer alle. Vælg den, der passer bedst."].waitForExistence(timeout: 5))
        shot("vote-gone")
        let off = app.buttons["event.callOff"]
        XCTAssertTrue(off.exists && app.buttons["vote.exit"].exists)
        off.tap()
        XCTAssertTrue(app.staticTexts["Aflys aftalen for alle?"].waitForExistence(timeout: 5))
        app.buttons["Behold den"].tap()
        XCTAssertTrue(app.staticTexts["Aflys aftalen for alle?"].waitForNonExistence(timeout: 5))
        app.buttons["Vælg"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Mine aftaler"].waitForExistence(timeout: 10))
    }

    /// A vote with no date left opens, and gets new dates: open again for everyone.
    @MainActor func testAVoteOutOfDatesIsSearchedAgain() async throws {
        try await world(#"{"ranOut":true}"#)
        let app = launch()
        XCTAssertTrue(app.staticTexts["Tidligere"].waitForExistence(timeout: 10))
        XCTAssertTrue(row(app, "Biograf").label.contains("Søg igen"), row(app, "Biograf").label)
        openEvent(app, "Biograf", group: "Løbeklubben")
        XCTAssertTrue(app.staticTexts["Ingen af datoerne kan bruges længere."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ingen dato passer alle. Vælg den, der passer bedst."].exists)
        XCTAssertFalse(app.buttons["vote.exit"].exists)
        let again = app.buttons["vote.searchAgain"]
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: again)], timeout: 10)
        shot("vote-ran-out")
        again.tap()
        let find = app.buttons["plan.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        find.swipeAcross()
        let send = app.buttons["pile.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 30), "the pile's dates")
        let ready = expectation(for: NSPredicate(format: "isEnabled == true AND isHittable == true"), evaluatedWith: send)
        wait(for: [ready], timeout: 15)
        send.tap()
        let yes = app.buttons["confirm.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 10))
        yes.tap()
        XCTAssertTrue(app.navigationBars["Løbeklubben"].waitForExistence(timeout: 20), "back on the vote")
        XCTAssertTrue(app.buttons["vote.exit"].waitForExistence(timeout: 10), "open again")
        XCTAssertFalse(app.staticTexts["Ingen af datoerne kan bruges længere."].exists)
    }
}
