import XCTest

/// The native Planlæg sheet (#282), over the home page: the group, the time
/// as rows with their pickers, the months and how many must come. The fake
/// world's group Fredagsbar has four members.
final class PlanUITests: XCTestCase {
    /// A fresh world each test: a genvej one test saves is no other test's.
    override func setUp() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    override func tearDown() {
        AnimationWait.ignore(false)
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = extra + [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "plan",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Planlæg"].waitForExistence(timeout: 20))
        return app
    }

    /// Begun from a starred day (#171): said at the top, its group picked, and
    /// the time any time in its free hours ("Fra 18:00"), for three hours, that day only.
    func testAStarredDayBeginsThePlan() {
        let app = launch(["-casyPrime", "g-friday"])
        XCTAssertTrue(
            app.descendants(matching: .any)["plan.prime"].waitForExistence(timeout: 10), "the starred day said first")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Fredag 16. oktober"))
                .firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Fredagsbar"].waitForExistence(timeout: 10))
        let time = app.buttons["plan.row.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 5))
        XCTAssertTrue(time.label.contains("Fra 18:00, 3 t"), time.label)
    }

    /// The first meeting's time is the preset the test launch draws: 17:00 to 19:00.
    func testTheTimeRowsShowTheMeetingAndStepItsFlex() {
        let app = launch()
        XCTAssertTrue(app.buttons["plan.row.time"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["17:00 - 19:00"].exists)
        XCTAssertTrue(app.staticTexts["Nej"].exists)
        app.buttons["Mere plads at rykke"].tap()
        XCTAssertTrue(app.staticTexts["± 30 min"].waitForExistence(timeout: 5))
        app.buttons["Mindre plads at rykke"].tap()
        XCTAssertTrue(app.staticTexts["Nej"].waitForExistence(timeout: 5))
    }

    /// A new start hour on the wheel moves the meeting, and with flex on it
    /// keeps its flex (the pick once crashed the app as it read the flex).
    func testANewStartHourMovesTheMeeting() {
        let app = launch()
        XCTAssertTrue(app.buttons["plan.row.time"].waitForExistence(timeout: 10))
        app.buttons["Mere plads at rykke"].tap()
        XCTAssertTrue(app.staticTexts["± 30 min"].waitForExistence(timeout: 5))
        app.buttons["plan.row.time"].tap()
        let start = app.pickerWheels.firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.adjust(toPickerWheelValue: "07:00")
        XCTAssertTrue(app.state == .runningForeground)
        start.adjust(toPickerWheelValue: "06:00")
        app.tap()
        let row = app.buttons["plan.row.time"]
        XCTAssertTrue(
            NSPredicate(format: "label CONTAINS %@", "06:00").evaluate(with: row) || row.label.contains("06"),
            row.label)
        XCTAssertTrue(app.staticTexts["± 30 min"].exists, "the flex kept")
    }

    /// Tur / ferie swaps the meeting's rows for the trip's days and start day.
    func testATripAsksForDaysAndStartDay() {
        let app = launch()
        app.buttons["plan.kind.trip"].tap()
        XCTAssertTrue(app.staticTexts["Antal dage"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Starter"].exists)
        XCTAssertFalse(app.buttons["plan.row.time"].exists)
        app.buttons["Flere dage"].tap()
        XCTAssertTrue(app.staticTexts["4 dage"].waitForExistence(timeout: 5))
    }

    /// A month picked narrows the search to it; a tap on "Alle måneder" lifts it again.
    func testPickingAMonthAndAllMonths() {
        let app = launch()
        let november = app.buttons["plan.month.1"]
        XCTAssertTrue(november.waitForExistence(timeout: 10))
        november.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Tryk på de måneder")).firstMatch
            .waitForExistence(timeout: 5))
        app.buttons["Alle måneder"].tap()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Tryk på de måneder")).firstMatch.exists)
    }

    /// The days picker is a small panel off its row; a quick pick changes the row's value.
    func testDaysPickerChangesTheRow() {
        let app = launch()
        app.buttons["plan.row.days"].tap()
        let weekdays = app.buttons["Hverdage"]
        XCTAssertTrue(weekdays.waitForExistence(timeout: 5))
        weekdays.tap()
        XCTAssertTrue(app.staticTexts["Hverdage"].waitForExistence(timeout: 5))
    }

    /// Everyone is four of four: the slider says what the step buys.
    func testHowManyMustComeSliderShowsTheCounts() {
        let app = launch()
        let slider = app.otherElements["plan.howMany"]
        XCTAssertTrue(slider.waitForExistence(timeout: 15))
        let before = slider.value as? String ?? ""
        // It sits under the sheet's fold, behind "Find dato".
        app.buttons["plan.row.days"].swipeUp()
        // Held and dragged a step down: the knob is glass on the way (filmed),
        // and let go the count is the one under it.
        let knob = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.6))
        let left = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.6))
        knob.press(forDuration: 0.4, thenDragTo: left, withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertNotEqual(slider.value as? String ?? "", before, "a step down from everyone")
        // Settled back to the solid pill on its step (seen on film).
        _ = app.staticTexts["plan.never"].waitForExistence(timeout: 1)
    }

    /// Written and sent with return: the AI's plan fills the sheet in, its title the name.
    func testTheAiFillsTheSheetIn() {
        let app = launch()
        let field = app.textFields["plan.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["plan.mic"].waitForExistence(timeout: 10), "the microphone while it is empty")
        field.tap()
        // Written in the bar on the keyboard; a word first: ✨ comes as the
        // bar fills, and a letter typed at test speed then can go missing.
        let bar = app.textFields["plan.compose"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.typeText("møde ")
        bar.typeText("om formiddagen på hverdage i oktober\n")
        XCTAssertTrue(app.staticTexts["10:00 - 12:00"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Hverdage"].waitForExistence(timeout: 10))
        XCTAssertEqual(field.value as? String, "Møde")
    }

    /// The AI's questions come first; answering the last closes them, and its answer is filled in.
    func testTheAiAsksItsQuestionsFirst() {
        let app = launch()
        let field = app.textFields["plan.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        let bar = app.textFields["plan.compose"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.typeText("mange ")
        bar.typeText("spørgsmål\n")
        XCTAssertTrue(app.staticTexts["Hvornår?"].waitForExistence(timeout: 20))
        app.buttons.matching(identifier: "Om aftenen").element(boundBy: 0).tap()
        app.buttons.matching(identifier: "Om aftenen").element(boundBy: 1).tap()
        app.buttons.matching(identifier: "Sent om aftenen").element(boundBy: 2).tap()
        XCTAssertTrue(app.staticTexts["Hvornår?"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["21:00 - 23:00"].waitForExistence(timeout: 20))
    }

    /// Find dato: the pile, the dates checked, and sending them closes Planlæg.
    func testFindDateSendsTheVote() {
        let app = launch()
        let find = app.buttons["plan.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 15))
        find.swipeAcross()
        let send = app.buttons["pile.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 40), "the list never finished")
        XCTAssertTrue(app.staticTexts["De 5 bedste datoer"].exists)
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pile.screen"].waitForNonExistence(timeout: 15))
    }

    /// Fast aftale (#94), its own tab: a plain meeting has no repeat rows;
    /// weekly is the start, it asks what a week someone can't make does, the
    /// pile's slots say how many of eight weeks work, and the vote is sent.
    func testAWeeklyPlanIsVotedOnAsWeeklySlots() {
        let app = launch()
        let row = app.buttons["plan.row.repeatEvery"]
        XCTAssertTrue(app.buttons["plan.row.time"].waitForExistence(timeout: 15))
        XCTAssertFalse(row.exists, "a plain meeting doesn't ask")
        app.buttons["plan.kind.repeating"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Hver uge"), row.label)
        // The days stay in the Dage row, in their place.
        let days = app.buttons["plan.row.days"]
        XCTAssertTrue(days.exists, "the Dage row stays")
        days.tap()
        let fri = app.buttons["Fre"]
        XCTAssertTrue(fri.waitForExistence(timeout: 5))
        if !fri.isSelected { fri.tap() }
        for day in ["Man", "Tir", "Ons", "Tor", "Lør", "Søn"] where app.buttons[day].isSelected {
            app.buttons[day].tap()
        }
        app.navigationBars["Planlæg"].tap()
        XCTAssertTrue(
            NSPredicate(format: "label CONTAINS %@", "Hver fredag").evaluate(with: row), row.label)
        let clash = app.buttons["plan.row.clash"]
        XCTAssertTrue(clash.waitForExistence(timeout: 5))
        XCTAssertTrue(clash.label.contains("Vi ses alligevel"), clash.label)
        clash.tap()
        app.buttons["Aflys, hvis for få kan"].tap()
        XCTAssertTrue(clash.label.contains("Aflys"), clash.label)
        // How few are too few: one fewer than everyone.
        let below = app.descendants(matching: .any)["plan.row.cancelBelow"]
        XCTAssertTrue(below.waitForExistence(timeout: 5))
        let all = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^(\\d+) af \\1$")).firstMatch
        XCTAssertTrue(all.exists, "starts at everyone")
        app.buttons["Aflys ved færre"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "En uge, hvor færre end")).firstMatch
                .exists)
        shot("weekly-plan")
        app.buttons["plan.find"].swipeAcross()
        let send = app.buttons["pile.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 40), "the list never finished")
        let fit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "af 8 gange")).firstMatch
        XCTAssertTrue(fit.waitForExistence(timeout: 5), app.debugDescription)
        shot("weekly-pile")
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pile.screen"].waitForNonExistence(timeout: 15))
    }

    /// A date the evening before a critical exam of yours (#114, the home test's made-up
    /// Opened and put away with a tap beside while the keyboard is up, as by hand
    /// (no typing, which in a test swaps the keyboard for the Mac's): the field
    /// goes down with the keyboard and back up with it.
    func testTheBarGoesBackWithTheKeyboard() {
        let app = launch(["-casyMotion", "YES"])
        let field = app.textFields["plan.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        _ = XCTWaiter.wait(for: [expectation(description: "settled")], timeout: 1.5)
        field.tap()
        XCTAssertTrue(app.textFields["plan.compose"].waitForExistence(timeout: 5))
        _ = XCTWaiter.wait(for: [expectation(description: "open")], timeout: 1.5)
        app.staticTexts["Planlæg"].firstMatch.tap()
        XCTAssertTrue(app.textFields["plan.compose"].waitForNonExistence(timeout: 5))
        _ = XCTWaiter.wait(for: [expectation(description: "back")], timeout: 1.5)
    }

    /// "Hvad skal I" is written in a bar on the keyboard (PlanComposer): the
    /// sheet doesn't move, the words are the sheet's own, and a tap beside or
    /// return with nothing written puts the keyboard away.
    func testWritingOpensTheBarOnTheKeyboard() {
        // With motion, as on a phone: the field travels with the keyboard.
        let app = launch(["-casyMotion", "YES"])
        let field = app.textFields["plan.name"]
        let row = app.buttons["plan.row.time"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        _ = XCTWaiter.wait(for: [expectation(description: "settled")], timeout: 1)
        let before = row.frame
        field.tap()
        let bar = app.textFields["plan.compose"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "no bar")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "no keyboard")
        _ = XCTWaiter.wait(for: [expectation(description: "open")], timeout: 1)
        shot("compose-open")
        XCTAssertEqual(row.frame, before, "the sheet moved for the keyboard")
        bar.typeText("bytur")
        shot("compose-typed")
        XCTAssertEqual(bar.value as? String, "bytur", "the bar itself")
        // A tap beside puts it away; the words stay in the sheet.
        app.staticTexts["Planlæg"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "a tap beside didn't put it away")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        _ = XCTWaiter.wait(for: [expectation(description: "back")], timeout: 1)
        shot("compose-closed")
        XCTAssertEqual(app.textFields.matching(identifier: "plan.compose").count, 0, "the bar is still there")
        XCTAssertFalse(app.buttons["plan.compose.ai"].exists, "the bar's ✨ is still there")
        XCTAssertEqual(row.frame, before, "the sheet moved as the keyboard went")
        XCTAssertEqual(field.value as? String, "bytur")
        // Return with nothing written just puts it away.
        field.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "the keyboard stayed")
    }

    /// Any repeat (#94): monthly asks which day of the month; Tilpasset's
    /// wheels say any other, in the list's own place.
    func testAnyRepeatIsPicked() {
        let app = launch()
        XCTAssertTrue(app.buttons["plan.kind.repeating"].waitForExistence(timeout: 15))
        app.buttons["plan.kind.repeating"].tap()
        let row = app.buttons["plan.row.repeatEvery"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["Hver måned"].tap()
        XCTAssertTrue(NSPredicate(format: "label CONTAINS %@", "Hver måned").evaluate(with: row), row.label)
        let monthBy = app.buttons["plan.row.monthBy"]
        XCTAssertTrue(monthBy.waitForExistence(timeout: 5))
        XCTAssertTrue(monthBy.label.contains("Samme ugedag"), monthBy.label)
        monthBy.tap()
        app.buttons["Samme dato, fx den 12."].tap()
        XCTAssertTrue(monthBy.label.contains("Samme dato"), monthBy.label)
        // Tilpasset: every 3 weeks; the month's row steps aside.
        row.tap()
        app.buttons["Tilpasset…"].tap()
        let interval = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(interval.waitForExistence(timeout: 5))
        interval.adjust(toPickerWheelValue: "3")
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "uge")
        XCTAssertTrue(app.staticTexts["Hver tredje uge"].waitForExistence(timeout: 5))
        shot("repeat-custom")
        app.navigationBars["Planlæg"].tap()
        XCTAssertTrue(NSPredicate(format: "label CONTAINS %@", "Hver tredje uge").evaluate(with: row), row.label)
        XCTAssertFalse(app.buttons["plan.row.monthBy"].exists)
        app.buttons["plan.find"].swipeAcross()
        let send = app.buttons["pile.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 40), "the list never finished")
        let fit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "af 8 gange")).firstMatch
        XCTAssertTrue(fit.waitForExistence(timeout: 5))
    }

    /// exam on the morning of 15 October): warned under it in the pile's list.
    func testThePileWarnsOfYourImportantEvent() {
        let app = launch(["-casyNativeHome", "YES", "-casyImportant", "YES"])
        app.buttons["plan.find"].swipeAcross()
        XCTAssertTrue(app.buttons["pile.change"].waitForExistence(timeout: 40))
        let warned = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Det ligner, at du har en eksamen dagen efter")
        ).firstMatch
        XCTAssertTrue(warned.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(warned.label.contains("14. oktober"), warned.label)
    }

    /// Jonas's phone, woken as Planlæg opened, sends a full Wednesday 14 October (#309): the
    /// dates found leave it out, though it is among the best without (the test above).
    func testTheDatesFollowACalendarThatComesInWhilePlanning() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(
            #"{"comesIn":[{"profileId":"p-jonas","start":"2026-10-13T22:00:00.000Z","end":"2026-10-14T22:00:00.000Z"}]}"#
                .utf8)
        _ = try await URLSession.shared.data(for: reset)
        await MainActor.run {
            let app = launch(["-casyNativeHome", "YES"])
            app.buttons["plan.find"].swipeAcross()
            XCTAssertTrue(app.buttons["pile.change"].waitForExistence(timeout: 40))
            // The pile's own, not the calendar's days behind it.
            let dates = app.buttons.matching(identifier: "pile.date")
            XCTAssertGreaterThanOrEqual(dates.count, 5, app.debugDescription)
            XCTAssertEqual(dates.matching(NSPredicate(format: "label CONTAINS %@", "14. oktober")).count, 0)
        }
    }

    /// Jonas has something all day that nobody can tell about (#310): the dates are still found,
    /// and say that Jonas might make it rather than that everyone can.
    func testSomebodyWhoMayNotBeAbleIsSaidSo() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(
            #"{"busy":[{"profileId":"p-jonas","start":"2026-10-04T22:00:00.000Z","end":"2027-10-30T22:00:00.000Z","priority":"maybe"}]}"#
                .utf8)
        _ = try await URLSession.shared.data(for: reset)
        await MainActor.run {
            let app = launch(["-casyNativeHome", "YES"])
            app.buttons["plan.find"].swipeAcross()
            XCTAssertTrue(app.buttons["pile.change"].waitForExistence(timeout: 40))
            let date = app.buttons.matching(identifier: "pile.date").firstMatch
            XCTAssertTrue(date.waitForExistence(timeout: 10))
            date.tap()
            XCTAssertTrue(app.staticTexts["Jonas kan måske"].waitForExistence(timeout: 5), app.debugDescription)
            let rest = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^\\d+ kan$")).firstMatch
            XCTAssertTrue(rest.exists, "how many can beside Jonas")
            let everyone = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^Alle \\d+ kan$")).firstMatch
            XCTAssertFalse(everyone.exists)
            shot("pile-maybe")
        }
    }

    /// Ret planen goes back to the sheet, the plan as it was.
    func testChangeThePlanFromThePile() {
        let app = launch()
        app.buttons["plan.kind.trip"].tap()
        app.buttons["plan.find"].swipeAcross()
        let change = app.buttons["pile.change"]
        XCTAssertTrue(change.waitForExistence(timeout: 40))
        change.tap()
        XCTAssertTrue(app.staticTexts["Antal dage"].waitForExistence(timeout: 10), "the trip is kept")
    }

    /// Genveje: a new one saved from the plan, run from its square, and deleted again.
    func testAGenvejIsSavedRunAndDeleted() {
        let app = launch()
        let shortcuts = app.buttons["plan.shortcuts"]
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 15))
        shortcuts.tap()
        XCTAssertTrue(app.staticTexts["Gem en plan, du bruger tit, og find en dato med ét tryk."].waitForExistence(timeout: 15))
        let add = app.buttons.matching(NSPredicate(format: "label == %@", "Ny genvej")).firstMatch
        if !add.waitForExistence(timeout: 5) { print(app.debugDescription) }
        add.tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        // From the keyboard on, iOS may leave the sheet's glass with endless
        // animations: each step waits for the app to be idle, not for those.
        AnimationWait.ignore(true)
        name.tap()
        name.typeText("Padel\n")
        app.buttons["editor.save"].tap()
        let square = app.buttons["shortcut.Padel"]
        XCTAssertTrue(square.waitForExistence(timeout: 15), "the new genvej's square")
        square.tap()
        let find = app.buttons["shortcuts.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Snarest"].exists, "Hvornår under it")
        find.swipeAcross()
        XCTAssertTrue(app.buttons["pile.change"].waitForExistence(timeout: 40), "the pile ran")
        app.buttons["pile.change"].tap()
        XCTAssertTrue(app.buttons["plan.shortcuts"].waitForExistence(timeout: 10))
        app.buttons["plan.shortcuts"].tap()
        let edit = app.buttons["Ret Padel"]
        XCTAssertTrue(edit.waitForExistence(timeout: 15))
        edit.tap()
        let remove = app.buttons["editor.remove"]
        if !remove.waitForExistence(timeout: 10) { print(app.debugDescription) }
        remove.tap()
        let confirm = app.buttons["confirm.yes"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["shortcut.Padel"].waitForNonExistence(timeout: 15))
    }
}

/// Planning with friends, not only groups (#285): under the groups, friends
/// picked one by one plan for exactly them and you.
final class PlanWithFriendsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(
            #"{"friends":[{"profileId":"p-sara","name":"Sara"},{"profileId":"p-jonas","name":"Jonas"}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    func testFriendsArePickedAndThePlanIsForThem() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "plan",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let group = app.buttons["plan.group"]
        XCTAssertTrue(group.waitForExistence(timeout: 20))
        group.tap()
        XCTAssertTrue(app.navigationBars["Hvem skal med"].waitForExistence(timeout: 5))
        // The plan's group to begin with: itself in the box, not its members.
        XCTAssertTrue(app.buttons["who.group.Fredagsbar"].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["who.picked.group"].exists)
        // Venner is a pick of its own: nobody from the group carried over.
        app.buttons["who.tab.friends"].tap()
        let sara = app.buttons["who.friend.Sara"]
        XCTAssertTrue(sara.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["who.picked.Sara"].exists)
        sara.tap()
        app.buttons["who.friend.Jonas"].tap()
        XCTAssertTrue(app.buttons["who.picked.Sara"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["who.picked.Jonas"].exists)
        shot("plan-who")
        // Fjern alle, then Sara and Jonas again.
        app.buttons["who.clear"].tap()
        XCTAssertTrue(app.buttons["who.picked.Sara"].waitForNonExistence(timeout: 5))
        sara.tap()
        app.buttons["who.friend.Jonas"].tap()
        let done = app.navigationBars["Hvem skal med"].buttons["Færdig"]
        done.tap()
        // Closed at once, the friends said in the row while their plan is made.
        XCTAssertTrue(app.navigationBars["Hvem skal med"].waitForNonExistence(timeout: 3))
        let named = NSPredicate(format: "label CONTAINS %@", "Sara og Jonas")
        expectation(for: named, evaluatedWith: group)
        waitForExpectations(timeout: 10)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["plan.find"])
        waitForExpectations(timeout: 10)
        // Back to the group: Grupper's own pick.
        group.tap()
        XCTAssertTrue(app.buttons["who.picked.Sara"].waitForExistence(timeout: 5), "opens on Venner, as planned")
        app.buttons["who.tab.groups"].tap()
        // Tapping the picked group would unpick it: it is the group tab's pick already or not.
        let friday = app.buttons["who.group.Fredagsbar"]
        if !friday.isSelected { friday.tap() }
        done.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Fredagsbar"), evaluatedWith: group)
        waitForExpectations(timeout: 10)
        // One friend: just the two of you, so nothing to say about how many must come.
        group.tap()
        app.buttons["who.tab.friends"].tap()
        if app.buttons["who.clear"].waitForExistence(timeout: 2) { app.buttons["who.clear"].tap() }
        app.buttons["who.friend.Sara"].tap()
        done.tap()
        expectation(for: NSPredicate(format: "label CONTAINS %@", "Sara"), evaluatedWith: group)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.otherElements["plan.howMany"].waitForExistence(timeout: 3))
        // Sara is in Fredagsbar too, so her time is known.
        XCTAssertFalse(app.staticTexts["plan.unknown"].exists)
    }

    /// Asked from Planlæg, she says yes while the sheet is still open: her time is known at once.
    @MainActor func testHerYesShowsWhilePlanlaegIsOpen() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[{"profileId":"p-past","name":"Tilde"}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyOpenScreen", "plan", "-casyLang", "da", "-casyLive", "YES",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let group = app.buttons["plan.group"]
        XCTAssertTrue(group.waitForExistence(timeout: 20))
        group.tap()
        app.buttons["who.tab.friends"].tap()
        XCTAssertTrue(app.buttons["who.friend.Tilde"].waitForExistence(timeout: 5))
        app.buttons["who.friend.Tilde"].tap()
        app.navigationBars["Hvem skal med"].buttons["Færdig"].tap()
        XCTAssertTrue(app.buttons["plan.askToShare"].waitForExistence(timeout: 10))
        app.buttons["plan.askToShare"].tap()
        XCTAssertTrue(app.buttons["confirm.yes"].waitForExistence(timeout: 5))
        app.buttons["confirm.yes"].tap()
        XCTAssertTrue(app.staticTexts["plan.asked"].waitForExistence(timeout: 10))
        try await Task.sleep(for: .seconds(2))
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(#"{"tilde":"on"}"#.utf8)
        _ = try await URLSession.shared.data(for: poke)
        XCTAssertTrue(app.staticTexts["plan.unknown"].waitForNonExistence(timeout: 15), "her yes never came")
        shot("plan-her-yes")
    }

    /// Tilde has asked already, so Planlæg offers the answer; the yes makes her time known.
    func testAFriendWhoHasAskedIsAnsweredInPlanlaeg() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[{"profileId":"p-past","name":"Tilde","share":"asks"}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "plan",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let group = app.buttons["plan.group"]
        XCTAssertTrue(group.waitForExistence(timeout: 20))
        group.tap()
        app.buttons["who.tab.friends"].tap()
        XCTAssertTrue(app.buttons["who.friend.Tilde"].waitForExistence(timeout: 5))
        app.buttons["who.friend.Tilde"].tap()
        app.navigationBars["Hvem skal med"].buttons["Færdig"].tap()
        let answer = app.buttons["plan.askToShare"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertEqual(answer.label, "Svar")
        answer.tap()
        XCTAssertTrue(app.buttons["share.yes"].waitForExistence(timeout: 5))
        shot("plan-share-answer")
        app.buttons["share.yes"].tap()
        XCTAssertTrue(app.staticTexts["plan.unknown"].waitForNonExistence(timeout: 10))
    }

    /// Tilde is in no group of Mia's and hasn't said yes to sharing calendars (#306).
    func testAFriendWhoDoesNotShareIsUnknownAndCanBeAsked() async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[{"profileId":"p-past","name":"Tilde"}]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "plan",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let group = app.buttons["plan.group"]
        XCTAssertTrue(group.waitForExistence(timeout: 20))
        group.tap()
        app.buttons["who.tab.friends"].tap()
        let tilde = app.buttons["who.friend.Tilde"]
        XCTAssertTrue(tilde.waitForExistence(timeout: 5))
        XCTAssertTrue(tilde.label.contains("Deler ikke kalender"))
        tilde.tap()
        shot("plan-who-unknown")
        app.navigationBars["Hvem skal med"].buttons["Færdig"].tap()
        let unknown = app.staticTexts["plan.unknown"]
        XCTAssertTrue(unknown.waitForExistence(timeout: 10))
        XCTAssertEqual(unknown.label, "Vi ved ikke, hvornår Tilde kan")
        shot("plan-unknown")
        // What a yes means is said first; then it says Spurgt.
        app.buttons["plan.askToShare"].tap()
        let yes = app.buttons["confirm.yes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        shot("plan-share-ask")
        yes.tap()
        XCTAssertTrue(app.staticTexts["plan.asked"].waitForExistence(timeout: 10))
        XCTAssertTrue(yes.waitForNonExistence(timeout: 5))
        shot("plan-asked")
        // The dates can be found all the same, and say who hasn't been heard.
        app.buttons["plan.find"].swipeAcross()
        XCTAssertTrue(app.buttons["pile.send"].waitForExistence(timeout: 40), "the list never finished")
        shot("plan-unknown-pile")
        app.buttons.matching(identifier: "pile.date").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Du kan, og Tilde svarer selv"].waitForExistence(timeout: 5), app.debugDescription)
        // Nothing is claimed for a group that isn't known: no score, no "nobody has to skip".
        XCTAssertFalse(app.staticTexts["Ingen skal give noget op"].exists)
        XCTAssertFalse(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "for gruppen")).firstMatch.exists)
        shot("plan-unknown-date")
    }
}

/// The search starts with a swipe (#284): a tap only hints, a swipe part way
/// springs back, all the way across finds the dates.
final class SwipeToFindUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    func testOnlyAWholeSwipeFinds() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyOpenScreen", "plan",
            "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let find = app.buttons["plan.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 20))
        XCTAssertEqual(find.label, "Find dato")
        shot("plan-swipe")
        let pile = app.descendants(matching: .any)["pile.screen"]
        find.tap()
        XCTAssertFalse(pile.waitForExistence(timeout: 3), "a tap is only a hint")
        let from = find.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        from.press(
            forDuration: 0.05, thenDragTo: find.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertFalse(pile.waitForExistence(timeout: 3), "half way springs back")
        find.swipeAcross()
        XCTAssertTrue(pile.waitForExistence(timeout: 20), "all the way finds")
    }
}
