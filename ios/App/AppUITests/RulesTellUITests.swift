import XCTest

/// Dine regler said in your own words (#66) against the fake backend, whose AI
/// always reads a first description as two rules and a window, and more as
/// Sundays free; it asks about "ro til min eksamen" and can't read "bare noget vrøvl".
final class RulesTellUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        addTeardownBlock { AnimationWait.ignore(false) }
        try await reset()
    }

    private func reset(_ body: String? = nil) async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = body.map { Data($0.utf8) }
        _ = try await URLSession.shared.data(for: reset)
    }

    private func openTell() -> XCUIApplication {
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

    private func write(_ app: XCUIApplication, _ text: String) {
        let box = app.textViews["tell.box"]
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        // The sheet's glass can go on for ever once the keyboard closes.
        AnimationWait.ignore(true)
        box.tap()
        box.typeText(text)
        // As in TellUITests: the simulator's keyboard swallows the first tap.
        app.navigationBars["Dine regler"].staticTexts.firstMatch.tap()
        app.buttons["tell.send"].tap()
    }

    /// A text on screen (a proposal's row), or a row of the kept list.
    private func text(_ app: XCUIApplication, _ words: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func rows(_ app: XCUIApplication, _ label: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label))
    }

    /// From looking at a rule to changing it (#304).
    private func change(_ app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        app.buttons["rules.edit"].tap()
        XCTAssertTrue(app.navigationBars["Ret regel"].waitForExistence(timeout: 10))
    }

    /// Gem or Opdater, once the changed rule has been said again.
    private func save(_ app: XCUIApplication) {
        let save = app.buttons["rules.save"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: save)
        waitForExpectations(timeout: 10)
        save.tap()
    }

    /// The parts are found one by one after the wait, however Dine regler was come back to (#300).
    func testTheMakingPlaysAfterTheWait() {
        makes("straight away") { _ in }
    }

    func testTheMakingPlaysAfterAnotherPage() {
        makes("after another page") { app in
            app.buttons["rules.add"].tap()
            XCTAssertTrue(app.navigationBars["Ny regel"].waitForExistence(timeout: 10))
            app.navigationBars["Ny regel"].buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        }
    }

    func testTheMakingPlaysAfterASwipeTakenBack() {
        makes("after a swipe back that was let go") { app in
            let edge = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.6))
            let near = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6))
            edge.press(forDuration: 0.05, thenDragTo: near, withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        }
    }

    private func makes(_ when: String, _ before: (XCUIApplication) -> Void) {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        before(app)
        write(app, "ikke fredagsbar uden Freja")
        finds(5, app, when)
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 20))
    }

    private func finds(_ parts: Int, _ app: XCUIApplication, _ when: String) {
        let found = expectation(
            for: NSPredicate(format: "value == %@", String(parts)),
            evaluatedWith: app.descendants(matching: .any)["rules.fill"])
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 30), .completed, "all \(parts) are found " + when)
    }

    /// A named thing in the calendar (#301): said, shown, changed to a word in the title, and kept.
    func testARuleAboutANamedThingInTheCalendar() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "ikke dagen efter en nattevagt")
        // The line under it is there once the rule has been put together.
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Afhænger af din kalender").waitForExistence(timeout: 30), "the phone hasn't looked yet")
        shot("rules-named")
        text(app, "Aldrig dagen efter en nattevagt").tap()
        change(app)
        app.buttons["rules.built.test.0"].tap()
        XCTAssertTrue(app.navigationBars["Noget i din kalender"].waitForExistence(timeout: 10))
        shot("rules-named-editor")
        app.buttons["Vagt"].tap()
        XCTAssertFalse(app.buttons["rules.test.save"].isEnabled, "it must be about something")
        app.buttons["Eksamen"].tap()
        XCTAssertTrue(app.buttons["rules.test.save"].isEnabled)
        app.swipeUp()
        shot("rules-named-editor-end")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "en eksamen").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        let kept = app.buttons["rules.built.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("eksamen"), kept.label)
    }

    /// A rule that frees time your calendar blocks (#299): said, its type changed and back, and kept.
    func testARuleThatSaysYouCanAnyway() {
        let app = openTell()
        write(app, "drop fitness for fredagsbaren")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-can")
        text(app, "Du kan godt mødes med Fredagsbar").tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        shot("rules-can-open")
        change(app)
        shot("rules-can-editor")
        app.buttons["rules.built.effect.never"].tap()
        XCTAssertTrue(text(app, "Aldrig med Fredagsbar").waitForExistence(timeout: 10))
        app.buttons["rules.built.effect.can"].tap()
        XCTAssertTrue(text(app, "Du kan godt mødes med Fredagsbar").waitForExistence(timeout: 10))
        // As it was, so there is nothing to update: back, and kept.
        app.navigationBars["Ret regel"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        app.navigationBars["Din regel"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        let kept = app.buttons["rules.built.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("Fitness"), kept.label)
    }

    /// "Always say yes to the Friday bar" (#299): kept as a rule that says nothing goes
    /// before Send, without days or a type to change, and never without whom it is for.
    func testARuleThatHasAYesReady() {
        let app = openTell()
        write(app, "sig altid ja til fredagsbar")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-yes")
        text(app, "Dit ja er klar til datoer med Fredagsbar").tap()
        XCTAssertTrue(text(app, "Dit ja sendes først, når du trykker Send").waitForExistence(timeout: 10))
        shot("rules-yes-open")
        change(app)
        XCTAssertFalse(app.buttons["rules.built.effect.never"].exists, "no type to change to")
        shot("rules-yes-editor")
        app.navigationBars["Ret regel"].buttons.element(boundBy: 0).tap()
        app.navigationBars["Din regel"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
        shot("rules-yes-kept")
        // It kept no date free, so none is said to come back.
        app.buttons["rules.built.0"].tap()
        app.buttons["rules.delete"].tap()
        XCTAssertTrue(app.staticTexts["Reglen slettes."].waitForExistence(timeout: 5))
        shot("rules-yes-delete")
    }

    /// "Always two hours at the pitch" (#299): kept as a rule without days, a part of it
    /// changed, and Planlæg filled in from it, taken back, and never over what you set.
    func testARuleThatFillsInThePlan() {
        var app = openTell()
        write(app, "fredagsbar er altid to timer på Café Viggo")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-set")
        text(app, "Når du planlægger med Fredagsbar").tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        shot("rules-set-open")
        change(app)
        XCTAssertFalse(app.buttons["rules.built.effect.never"].exists, "no type to change to")
        shot("rules-set-editor")
        rows(app, "Varer").firstMatch.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        shot("rules-set-lasts")
        wheel.adjust(toPickerWheelValue: "3 t")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "3 timer").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
        shot("rules-set-kept")
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyOpenScreen", "plan", "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z",
        ]
        app.launch()
        let line = app.staticTexts["plan.fromRule"]
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        XCTAssertTrue(line.label.contains("19:00 · 3 t · Café Viggo"), line.label)
        let time = app.buttons["plan.row.time"]
        XCTAssertTrue(time.label.contains("19:00 - 22:00"), time.label)
        shot("plan-from-rule")
        app.buttons["plan.undoRule"].tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 5))
        XCTAssertTrue(time.label.contains("17:00 - 19:00"), time.label)
    }

    /// "If we haven't met for six weeks" (#299): kept as a rule without days, how long
    /// changed, and its notification opening Planlæg on the day it found.
    func testARuleThatFindsADay() {
        var app = openTell()
        write(app, "find en lørdag, hvis jeg ikke har set fredagsbaren i seks uger")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-nudge")
        text(app, "Når der er gået 6 uger").tap()
        change(app)
        XCTAssertFalse(app.buttons["rules.built.effect.never"].exists, "no type to change to")
        shot("rules-nudge-editor")
        rows(app, "Uden aftale i").firstMatch.tap()
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        shot("rules-nudge-unmet")
        wheel.adjust(toPickerWheelValue: "2 måneder")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "Når der er gået 2 måneder").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        let kept = app.buttons["rules.built.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        shot("rules-nudge-kept")
        app.terminate()

        // Without notifications the rule says what it needs.
        app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyOpenScreen", "profile", "-casyLang", "da",
            "-casyNow", "2026-10-07T08:00:00.000Z", "-casyPushPermission", "prompt",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["profile.rules"].waitForExistence(timeout: 20))
        app.buttons["profile.rules"].tap()
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        kept.tap()
        XCTAssertTrue(app.buttons["rules.nudge.push"].waitForExistence(timeout: 10))
        shot("rules-nudge-push")
        app.terminate()

        app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend, "-casyLang", "da", "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyNativeHome", "YES", "-casyPush", "YES", "-casyPushPermission", "granted", "-casyPushTap", "/plan/g-friday/2026-10-17",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars["Planlæg"].waitForExistence(timeout: 20))
        let line = app.staticTexts["plan.fromRule"]
        XCTAssertTrue(line.waitForExistence(timeout: 20))
        XCTAssertTrue(line.label.contains("19:00"), line.label)
        XCTAssertFalse(line.label.contains("lør"), "the day itself is picked")
        XCTAssertTrue(text(app, "Fredagsbar").exists)
        let day = app.descendants(matching: .any)["plan.foundDay"].firstMatch
        XCTAssertTrue(day.label.contains("Lør") && day.label.contains("17. okt"), day.label)
        shot("plan-from-nudge")
    }

    /// What the plan is (#295): said, shown, and its test opened.
    func testARuleAboutWhatThePlanIs() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "kun middag i weekenden")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-event")
        text(app, "middag").tap()
        change(app)
        shot("rules-event-rule")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'rules.built.test.' AND label CONTAINS[c] 'middag'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["rules.test.save"].waitForExistence(timeout: 10))
        shot("rules-event-editor")
        app.buttons["Frokost"].tap()
        app.swipeUp()
        shot("rules-event-editor-end")
        app.buttons["rules.test.save"].tap()
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        let kept = app.buttons["rules.built.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("middag") && kept.label.contains("frokost"), kept.label)
    }

    /// A rule holds the next time you plan, without the app starting anew: Planlæg kept
    /// the calendars it had read before the rule, and offered weekday dinners.
    func testANewRuleHoldsTheNextTimeYouPlan() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-casyBackend", testBackend,
            "-casyNativeHome", "YES",
            "-casyNow", "2026-10-07T08:00:00.000Z",
            "-casyLang", "da",
        ]
        app.launch()
        let weekend = NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "Lørdag", "Søndag")
        func dates() -> (all: Int, weekend: Int) {
            let plan = app.buttons["home.plan"]
            XCTAssertTrue(plan.waitForExistence(timeout: 10))
            plan.tap()
            let name = app.textFields["plan.name"]
            XCTAssertTrue(name.waitForExistence(timeout: 10))
            if name.value as? String != "Middag" {
                name.tap()
                // Written in the bar on the keyboard; a tap beside puts it away.
                let bar = app.textFields["plan.compose"]
                XCTAssertTrue(bar.waitForExistence(timeout: 5))
                bar.typeText("Middag")
                app.navigationBars["Planlæg"].staticTexts.firstMatch.tap()
                XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
            }
            app.buttons["plan.find"].swipeAcross()
            XCTAssertTrue(app.buttons["pile.priority"].waitForExistence(timeout: 40), "the dates never came")
            let found = app.buttons.matching(identifier: "pile.date")
            let count = (found.count, found.matching(weekend).count)
            shot("rules-plan-\(count.0)-\(count.1)")
            app.buttons["pile.close"].tap()
            return count
        }
        let before = dates()
        XCTAssertGreaterThan(before.all, before.weekend, "weekdays too, before the rule")
        app.buttons["home.profile"].tap()
        let rules = app.buttons["profile.rules"]
        XCTAssertTrue(rules.waitForExistence(timeout: 10))
        rules.tap()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "kun middag i weekenden")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
        app.buttons["Færdig"].tap()
        let after = dates()
        XCTAssertGreaterThan(after.all, 0)
        XCTAssertEqual(after.all, after.weekend, "dinners only at weekends now")
    }

    /// A question only you can answer (#296): said, its words changed, and turned into being told.
    func testARuleAsksWhatOnlyYouCanAnswer() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "kun hvis jeg har fået løn")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        shot("rules-answer")
        text(app, "Har du fået løn?").tap()
        change(app)
        shot("rules-answer-effects")
        app.buttons["rules.built.test.0"].tap()
        let question = app.textFields["rules.test.question"]
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        shot("rules-answer-editor")
        question.tap()
        question.typeText(XCUIKeyboardKey.delete.rawValue + " i dag?")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "Har du fået løn i dag?").waitForExistence(timeout: 10))
        app.buttons["rules.built.effect.tell"].tap()
        XCTAssertTrue(text(app, "Du får besked om").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
    }

    /// The weather (#297): a rule is changed by hand, and only then is a town asked for.
    func testARuleAboutTheWeatherAsksForATown() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["rules.town"].exists, "nobody needs it yet")
        write(app, "ikke i regnvejr")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        text(app, "Aldrig når der er regn").tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, "Vælg din by").exists)
        shot("rules-weather")
        change(app)
        app.buttons["rules.built.test.0"].tap()
        XCTAssertTrue(app.navigationBars["Vejret"].waitForExistence(timeout: 10))
        text(app, "Sne").tap()
        shot("rules-weather-editor")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "Aldrig når der er regn eller sne").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        let town = app.buttons["rules.town"]
        XCTAssertTrue(town.waitForExistence(timeout: 10), "asked where the rule is made")
        shot("rules-town")
        town.tap()
        let search = app.textFields["rules.town.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        shot("rules-town-picker")
        search.tap()
        search.typeText("aarh")
        app.descendants(matching: .any)["rules.town.aarhus"].firstMatch.tap()
        XCTAssertTrue(text(app, "Aarhus").waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(text(app, "Vi ser på vejret").waitForExistence(timeout: 10), "the rule no longer waits for it")
        XCTAssertFalse(town.exists, "Dine regler itself is only the rules")
        shot("rules-town-kept")
    }

    /// How long it takes to get there (#305): the town and how you get around are asked where the rule is made.
    func testARuleAboutHowFarItIsAsksWhereFromAndHow() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "over 40 minutter væk kun i weekenden")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        let (town, way) = (app.buttons["rules.town"], app.buttons["rules.way"])
        XCTAssertTrue(town.waitForExistence(timeout: 10))
        XCTAssertTrue(way.label.contains("Vælg"), way.label)
        shot("rules-travel-asked")
        town.tap()
        XCTAssertTrue(app.textFields["rules.town.search"].waitForExistence(timeout: 10))
        app.descendants(matching: .any)["rules.town.aarhus"].firstMatch.tap()
        XCTAssertTrue(way.waitForExistence(timeout: 10))
        way.tap()
        XCTAssertTrue(app.navigationBars["Du kommer rundt"].waitForExistence(timeout: 10))
        shot("rules-travel-way")
        app.descendants(matching: .any)["rules.way.bike"].firstMatch.tap()
        XCTAssertTrue(way.waitForExistence(timeout: 10))
        XCTAssertTrue(way.label.contains("På cykel"), way.label)
        // The rule itself, and how far changed by hand.
        text(app, "over 40 minutter dertil").tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        shot("rules-travel")
        change(app)
        app.buttons["rules.built.test.0"].tap()
        XCTAssertTrue(app.navigationBars["Hvor lang tid derhen"].waitForExistence(timeout: 10))
        let car = app.descendants(matching: .any)["rules.test.by.car"].firstMatch
        XCTAssertTrue(car.waitForExistence(timeout: 10))
        if !car.isHittable { app.swipeUp() }
        car.tap()
        shot("rules-travel-editor")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "over 40 minutter dertil i bil").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(town.waitForExistence(timeout: 10))
        XCTAssertFalse(way.exists, "the rule says how itself")
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
        XCTAssertFalse(town.exists)
        shot("rules-travel-kept")
    }

    /// School holidays (#298): only a rule about the winter one asks for its week, and shows its days once it is picked.
    func testARuleAboutTheWinterHolidayAsksForItsWeek() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        let week = app.descendants(matching: .any)["rules.winter.8"].firstMatch
        XCTAssertFalse(week.exists, "nobody needs it yet")
        write(app, "ikke i vinterferien")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Hvornår har du vinterferie?").exists, "asked where the rule is made")
        shot("rules-school-asked")
        text(app, "Aldrig i vinterferien").tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, "Vælg, hvornår du har vinterferie").exists)
        shot("rules-school")
        change(app)
        app.buttons["rules.built.test.0"].tap()
        XCTAssertTrue(app.navigationBars["Skoleferier"].waitForExistence(timeout: 10))
        text(app, "Før ferien").tap()
        shot("rules-school-editor")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "Aldrig i ugen før vinterferien").waitForExistence(timeout: 10))
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
        XCTAssertFalse(week.exists, "Dine regler itself is only the rules")
        shot("rules-winter-week")
        app.buttons["rules.built.0"].tap()
        let ask = app.buttons["rules.winter"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10), "asked in the rule")
        ask.tap()
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        week.tap()
        app.navigationBars.buttons.firstMatch.tap()
        // Its days are marked, and it is a row of the rule from now on.
        XCTAssertTrue(app.descendants(matching: .any)["rules.marked.2027-02-13"].waitForExistence(timeout: 10))
        XCTAssertFalse(ask.exists)
        shot("rules-winter-week-rule")
        change(app)
        XCTAssertTrue(ask.label.contains("Uge 8"), ask.label)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        // Week 8 of 2027 begins with Saturday the 20th, so the week before it with the 13th.
        XCTAssertTrue(text(app, "13.\u{a0}feb").waitForExistence(timeout: 10), "the rule shows its days")
        shot("rules-winter-week-kept")
    }

    /// Another week than 7 or 8 (#298), picked on the wheel where the rule is made, and the rule says its days at once.
    func testAnotherWinterWeekIsPickedWhereTheRuleIsMade() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10))
        write(app, "ikke i vinterferien")
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        let other = app.descendants(matching: .any)["rules.winter.other"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 10))
        if !other.isHittable { app.swipeUp() }
        other.tap()
        XCTAssertTrue(app.descendants(matching: .any)["rules.winter.wheel"].firstMatch.waitForExistence(timeout: 10))
        // Week 9 of 2027 begins with Saturday 27 February.
        XCTAssertTrue(text(app, "27.\u{a0}feb").waitForExistence(timeout: 10), "the rule shows its days")
        shot("rules-school-other")
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.buttons["rules.built.0"].waitForExistence(timeout: 10))
    }

    /// Said, changed, added to, one left out, kept; said again it replaces, never doubles.
    func testRulesAreSaidCheckedAndKept() {
        let app = openTell()
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 10), "none yet: straight to making one")
        shot("rules-tell")
        XCTAssertFalse(app.buttons["rules.tell.save"].exists, "nothing to keep yet")
        write(app, "Ikke for tidligt i weekenden")
        // Put together from its parts while you watch, then listed with what the rules do.
        XCTAssertTrue(app.descendants(matching: .any)["rules.fill"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Dine regler"].exists, "all on the one screen")
        XCTAssertFalse(app.buttons["rules.tell.save"].exists, "nothing to press while it plays")
        XCTAssertTrue(text(app, "Aldrig før kl. 10:00 i weekenden").waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Aldrig mere end 2 aftaler om ugen").exists)
        let effects = app.descendants(matching: .any)["rules.tell.effects"]
        XCTAssertTrue(effects.exists)
        for line in [
            "Disse regler sørger for, at:", "vi ikke finder noget før kl. 10:00 i weekenden",
            "en uge er lukket, når du har 2 bekræftede aftaler her i appen",
            "din kalender ikke tæller med fredag fra 17:00 til 23:00 (1. nov. til 30. nov.)",
        ] { XCTAssertTrue(effects.label.contains(line), effects.label) }
        XCTAssertTrue(text(app, "Du kan fredag fra 17:00 til 23:00").exists)
        shot("rules-tell-proposal")

        // A tap changes one, with nothing kept by it.
        text(app, "Aldrig mere end 2 aftaler om ugen").tap()
        change(app)
        app.buttons["rules.plus"].tap()
        save(app)
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, "Aldrig mere end 3 aftaler om ugen").waitForExistence(timeout: 10))
        XCTAssertTrue(effects.label.contains("når du har 3 bekræftede"), "the changed rule's own words: \(effects.label)")

        // More, on top of what stands there; the window left out.
        app.buttons["Tilføj detaljer"].tap()
        write(app, "Og hold søndag fri")
        // A tap goes straight to the result.
        let playing = app.descendants(matching: .any)["rules.fill"]
        XCTAssertTrue(playing.waitForExistence(timeout: 10))
        playing.tap()
        XCTAssertTrue(text(app, "Aldrig søndag").waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, "Aldrig mere end 3 aftaler om ugen").exists, "what was changed stays")
        app.buttons["rules.tell.window.0.drop"].tap()
        XCTAssertTrue(text(app, "Du kan fredag fra 17:00 til 23:00").waitForNonExistence(timeout: 5))
        app.buttons["rules.tell.save"].tap()

        // Kept: in the list, read again from the server.
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(rows(app, "Aldrig mere end 3 aftaler om ugen").firstMatch.waitForExistence(timeout: 10))
        app.navigationBars["Dine regler"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 10))
        app.buttons["profile.rules"].tap()
        XCTAssertTrue(rows(app, "Aldrig mere end 3 aftaler om ugen").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(rows(app, "Aldrig før kl. 10:00 i weekenden").firstMatch.exists)
        XCTAssertTrue(rows(app, "Aldrig søndag").firstMatch.exists)
        XCTAssertFalse(rows(app, "Du kan").firstMatch.exists, "the window was left out")

        // Said again: the same rule isn't kept twice, and a new weekly limit takes the old one's place.
        write(app, "Ikke for tidligt i weekenden")
        XCTAssertTrue(text(app, "Erstatter: Aldrig mere end 3 aftaler om ugen").waitForExistence(timeout: 30))
        shot("rules-tell-replaces")
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(rows(app, "Aldrig mere end 2 aftaler om ugen").firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(rows(app, "Aldrig mere end 3 aftaler om ugen").firstMatch.exists)
        XCTAssertEqual(rows(app, "Aldrig før kl. 10:00 i weekenden").count, 1)
        shot("rules-front")
        XCTAssertTrue(rows(app, "Du kan fredag fra 17:00 til 23:00").firstMatch.waitForExistence(timeout: 10))

        // Four by now: folded behind one row the next time.
        app.navigationBars["Dine regler"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Profil"].waitForExistence(timeout: 10))
        app.buttons["profile.rules"].tap()
        let fold = app.buttons["rules.fold"]
        XCTAssertTrue(fold.waitForExistence(timeout: 10))
        XCTAssertTrue(fold.label.contains("4"), fold.label)
        XCTAssertFalse(rows(app, "Aldrig søndag").firstMatch.exists)
        shot("rules-front-folded")
        fold.tap()
        XCTAssertTrue(rows(app, "Aldrig søndag").firstMatch.waitForExistence(timeout: 5))
    }

    /// A question is asked back, and what can't be read stays in the box.
    func testAQuestionIsAskedAndAFailureKeepsTheWords() {
        let app = openTell()
        write(app, "bare noget vrøvl")
        XCTAssertTrue(text(app, "Vi kunne ikke få en regel ud af det").waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["tell.box"].value as? String, "bare noget vrøvl")
        app.navigationBars["Dine regler"].buttons.element(boundBy: 0).tap()
        app.buttons["profile.rules"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        write(app, "ro til min eksamen")
        let message = app.descendants(matching: .any)["tell.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertTrue(message.label.contains("Hvornår er din eksamen?"), message.label)
        shot("rules-tell-question")
        XCTAssertFalse(app.buttons["rules.tell.save"].exists)
        XCTAssertTrue(app.textViews["tell.box"].exists, "the answer goes in the box")
    }

    /// A rule of several tests (#292): one sentence and its dates, a test changed and
    /// one left out with both said again, a change it can't take refused, then kept.
    func testARuleOfSeveralTestsIsSaidChangedAndKept() {
        let app = openTell()
        write(app, "ikke fredagsbar uden Freja")
        XCTAssertTrue(app.descendants(matching: .any)["rules.fill"].waitForExistence(timeout: 10))
        let row = text(app, "Aldrig med Fredagsbar på fredage i oktober og november før kl. 19:00")
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Næste dage: fre.\u{a0}9.\u{a0}okt., fre.\u{a0}16.\u{a0}okt., fre.\u{a0}23.\u{a0}okt.").waitForExistence(timeout: 30))
        shot("rules-built-proposal")
        row.tap()

        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        let say = app.staticTexts["rules.built.say"]
        XCTAssertTrue(say.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["rules.marked.2026-10-09"].exists, "its days are marked")
        XCTAssertFalse(app.descendants(matching: .any)["rules.marked.2026-10-10"].exists)
        shot("rules-built-look")
        change(app)
        shot("rules-built-editor")
        // Fridays become Fridays and Saturdays, right there.
        app.buttons["rules.day.6"].tap()
        XCTAssertTrue(text(app, "på fredage og lørdage").waitForExistence(timeout: 10))
        // The months left out: the sentence no longer says them.
        shot("rules-built-days")
        app.buttons["rules.built.test.2"].tap()
        XCTAssertTrue(app.navigationBars["Måneder"].waitForExistence(timeout: 10))
        app.buttons["rules.test.remove"].tap()
        expectation(for: NSPredicate(format: "NOT (label CONTAINS 'oktober')"), evaluatedWith: say)
        waitForExpectations(timeout: 10)
        // Against whoever is with Freja: never, so it stays as it was.
        text(app, "Grupper, hvor Freja er med").tap()
        XCTAssertTrue(app.navigationBars["Personer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Freja"].waitForExistence(timeout: 10))
        shot("rules-built-people")
        app.switches["rules.test.not"].firstMatch.switches.firstMatch.tap()
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "Sådan kan reglen ikke være").waitForExistence(timeout: 10))
        save(app)

        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        app.buttons["rules.tell.save"].tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        let kept = app.buttons["rules.built.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("på fredage og lørdage"), kept.label)
        shot("rules-built-list")

        // Changed there, then deleted.
        kept.tap()
        change(app)
        app.buttons["rules.built.effect.rather"].tap()
        save(app)
        // Back to looking at it, as it is now.
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(text(app, "Helst ikke med Fredagsbar").waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["rules.marked.2026-10-10"].exists)
        shot("rules-built-rather")
        app.buttons["rules.delete"].tap()
        app.buttons["Slet"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(kept.waitForNonExistence(timeout: 10))
    }

    /// A period told once (#293): its days are asked for, answered, kept with the
    /// rule, given a name and more days there, and deleted.
    func testAPeriodIsToldOnceAndKept() {
        let app = openTell()
        write(app, "kun når jeg ikke har børnene")
        XCTAssertTrue(text(app, "Hvilke dage gælder \"Børnene er her\"?").waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Aldrig når \"Børnene er her\" gælder").exists)
        XCTAssertTrue(text(app, "Vi mangler dagene").exists)
        XCTAssertTrue(text(app, "Handler en om helbred").exists, "said before it is kept")
        shot("rules-period-asked")
        write(app, "lige uger")
        XCTAssertTrue(text(app, "I lige uger").waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["rules.tell.state.0.drop"].exists, "it goes with the rule that asks about it")
        shot("rules-period-proposal")
        app.buttons["rules.tell.save"].tap()

        let kept = app.buttons["rules.state.0"]
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("I lige uger"), kept.label)
        XCTAssertTrue(app.buttons["rules.built.0"].exists)
        shot("rules-period-list")
        kept.tap()
        XCTAssertTrue(app.navigationBars["Periode"].waitForExistence(timeout: 10))
        shot("rules-period-editor")
        app.buttons["rules.state.add.dates"].tap()
        XCTAssertTrue(app.navigationBars["Datoer"].waitForExistence(timeout: 10))
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(app.staticTexts["Eller"].waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: app.buttons["rules.state.save"])
        waitForExpectations(timeout: 10)
        shot("rules-period-more")
        app.buttons["rules.state.save"].tap()
        XCTAssertTrue(kept.waitForExistence(timeout: 10))
        XCTAssertTrue(kept.label.contains("eller"), kept.label)

        kept.tap()
        XCTAssertTrue(app.navigationBars["Periode"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.buttons["rules.state.delete"].tap()
        XCTAssertTrue(text(app, "Regler, der bruger den, gør ingenting uden den").waitForExistence(timeout: 5))
        app.buttons["Slet"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Dine regler"].waitForExistence(timeout: 10))
        XCTAssertTrue(kept.waitForNonExistence(timeout: 10))
    }

    /// The rule left out takes its period with it, and what we asked about its days.
    func testLeavingARuleOutTakesItsPeriodAndQuestion() {
        let app = openTell()
        write(app, "kun når jeg ikke har børnene")
        let question = text(app, "Hvilke dage gælder \"Børnene er her\"?")
        XCTAssertTrue(question.waitForExistence(timeout: 30))
        app.buttons["rules.tell.built.0.drop"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        XCTAssertFalse(text(app, "Vi mangler dagene").exists)
        XCTAssertTrue(app.buttons["rules.add"].waitForExistence(timeout: 5))
    }

    /// A rule about who comes (#293) says it waits for that, and who can be changed.
    func testARuleAboutWhoComes() {
        let app = openTell()
        write(app, "kun fredage med Freja")
        let row = text(app, "undtagen når Freja kommer")
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Afhænger af, hvem der kommer").waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.navigationBars["Din regel"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["rules.built.say"].waitForExistence(timeout: 10))
        shot("rules-coming-editor")
        change(app)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'rules.built.test.' AND label CONTAINS 'Når Freja kommer'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Hvem der kommer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Jonas"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Alle sammen"].exists, "nothing to choose with one")
        app.buttons["Jonas"].tap()
        XCTAssertTrue(app.buttons["Alle sammen"].waitForExistence(timeout: 5))
        app.buttons["Alle sammen"].tap()
        shot("rules-coming-people")
        app.buttons["rules.test.save"].tap()
        XCTAssertTrue(text(app, "når både Freja og Jonas kommer").waitForExistence(timeout: 10))
    }

    /// Words that can be read in two ways: both are shown, and the one picked is what is kept.
    func testTwoWaysToReadItAreAskedAbout() {
        let app = openTell()
        write(app, "ikke løb tidligt")
        // Both ways are made before it is asked (#300): their parts found, then joined.
        finds(3, app, "with two ways to read it")
        let made = expectation(
            for: NSPredicate(format: "value == 'made'"),
            evaluatedWith: app.descendants(matching: .any)["rules.fill"])
        XCTAssertEqual(XCTWaiter.wait(for: [made], timeout: 15), .completed, "both ways are made")
        let second = app.buttons["rules.choice.1"]
        XCTAssertTrue(second.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["rules.choice.0"].label.contains("Aldrig med Løbeklubben før kl. 10:00"))
        XCTAssertTrue(text(app, "Forskellen er fx tors. 8. okt. kl. 09:00 med Løbeklubben.").exists)
        XCTAssertFalse(app.buttons["rules.tell.save"].exists, "nothing to keep until one is picked")
        shot("rules-built-choice")
        // None of them: said another way, in the box under them.
        app.buttons["rules.choice.neither"].tap()
        XCTAssertTrue(app.textViews["tell.box"].waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)
        second.tap()
        XCTAssertTrue(app.buttons["rules.tell.save"].waitForExistence(timeout: 30))
        XCTAssertTrue(text(app, "Aldrig med Løbeklubben i weekenden før kl. 10:00").exists)
        XCTAssertFalse(second.exists)
    }

    /// Without the yes to the AI it asks first, and goes on with what was written.
    @MainActor
    func testTheAiIsAskedAboutFirst() async throws {
        try await reset(#"{"aiConsent":false}"#)
        let app = openTell()
        write(app, "Ikke for tidligt i weekenden")
        let next = app.buttons["aiConsent.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        for _ in 0..<4 where next.exists { next.tap() }
        XCTAssertTrue(text(app, "Aldrig før kl. 10:00 i weekenden").waitForExistence(timeout: 30))
    }
}
