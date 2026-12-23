import XCTest

/// Everyone's calendars on top of yours (#288), on the native home page against the fake
/// backend: Mia's Fredagsbar with Jonas and Sara, whose calendars are read, and Emil, who
/// has none; Freja and Oliver from Løbeklubben. Wednesday 7 October 2026, ten in the morning.
final class TogetherUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: reset)
    }

    /// `thrown`: how often the pile has been thrown before; often enough, and it lands all at once.
    private func launch(_ extra: [String] = [], thrown: Int = 9, now: String = "2026-10-07T08:00:00.000Z") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend,
                "-casyNativeHome", "YES",
                "-casyLang", "da", "-casyTheme", "light",
                "-casyNow", now, "-casy.together.thrown", "\(thrown)",
            ] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 20))
        return app
    }

    /// Launched, and everyone in Fredagsbar laid on the month.
    private func open(_ extra: [String] = [], thrown: Int = 9) -> XCUIApplication {
        let app = launch(extra, thrown: thrown)
        let faces = app.buttons["home.together"]
        XCTAssertTrue(faces.waitForExistence(timeout: 15), "the faces in the toolbar")
        faces.tap()
        XCTAssertTrue(says(app, "2026-10-07", "alle kan fra 16"), "both calendars landed")
        return app
    }

    /// What a day of the month says it is, waited for.
    private func says(_ app: XCUIApplication, _ day: String, _ words: String, within: TimeInterval = 10) -> Bool {
        let cell = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS[c] %@", "day.\(day)", words))
        return cell.firstMatch.waitForExistence(timeout: within)
    }

    private func plan(_ app: XCUIApplication, _ words: String) -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier == 'together.plan' AND label == %@", words))
            .firstMatch.waitForExistence(timeout: 10)
    }

    private func poke(_ body: String) async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(body.utf8)
        _ = try await URLSession.shared.data(for: poke)
    }

    /// Fredagsbar on the month: free is what is left of everyone's day, and the button has the next time.
    func testTheGroupLiesOnTheMonth() {
        // The first times each calendar is thrown by itself.
        let app = open(thrown: 0)
        XCTAssertEqual(app.staticTexts["home.title"].label, "Oktober")
        XCTAssertTrue(plan(app, "Planlæg ons. 7. okt. fra 16"))
        XCTAssertTrue(says(app, "2026-10-08", "alle kan 16-19"))
        XCTAssertTrue(says(app, "2026-10-10", "alle kan hele dagen"))
        XCTAssertTrue(app.staticTexts["Fredagsbar uden Emil"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.5)
        shot("together")
        // Emil has no calendar: said, never counted as free.
        drop(app)
        XCTAssertEqual(app.buttons["together.face.Emil"].value as? String, "Ingen kalender endnu")
        // Out of it, and in again: what there is to say about it stands in the list.
        app.buttons["together.face.Emil"].tap()
        XCTAssertTrue(app.buttons["together.friend.Emil"].waitForExistence(timeout: 3))
        app.buttons["together.friend.Emil"].tap()
        XCTAssertTrue(app.staticTexts["Emil har ingen kalender endnu"].waitForExistence(timeout: 3))
        // Back on your own month, as it was.
        app.buttons["together.close"].tap()
        XCTAssertTrue(app.buttons["home.together"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.plan"].isHittable)
        XCTAssertTrue(app.buttons["home.today"].isHittable)
    }

    /// The list expands from the corner over the month, which stays where it is: each person taken
    /// out flies down among the others and lifts their calendar off, or up and lays it back, and a
    /// group swaps them all.
    func testWhoIsOnThePile() {
        let app = open()
        for id in ["together.close", "together.who", "together.plan", "day.2026-10-08"] {
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
        let sunday = app.buttons["day.2026-10-11"].frame
        let button = app.buttons["together.who"].frame
        drop(app)
        Thread.sleep(forTimeInterval: 1)
        shot("together-people")
        XCTAssertEqual(app.buttons["day.2026-10-11"].frame, sunday, "the month never moves")
        XCTAssertTrue(app.staticTexts["together.note"].exists)
        // The people in one column, the groups in the other, inside the button's own width.
        let jonas = app.buttons["together.face.Jonas"].frame
        let group = app.buttons["together.group.Fredagsbar"].frame
        XCTAssertGreaterThanOrEqual(jonas.minX, button.minX - 1)
        XCTAssertGreaterThan(group.minX, jonas.maxX)
        XCTAssertLessThanOrEqual(group.maxX, button.maxX + 1)
        // Jonas has Thursday evenings to 22: without his, the evening opens an hour sooner.
        XCTAssertFalse(says(app, "2026-10-08", "fra 21", within: 1))
        app.buttons["together.face.Jonas"].tap()
        XCTAssertTrue(says(app, "2026-10-08", "alle kan 16-19, alle kan fra 21"))
        let out = app.buttons["together.friend.Jonas"]
        XCTAssertTrue(out.waitForExistence(timeout: 3))
        XCTAssertEqual(out.value as? String, "Ikke med")
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertGreaterThan(out.frame.minY, app.buttons["together.face.Emil"].frame.maxY, "down among the others")
        out.tap()
        let evening = NSPredicate(format: "identifier == 'day.2026-10-08' AND label CONTAINS 'fra 21'")
        XCTAssertTrue(app.buttons.matching(evening).firstMatch.waitForNonExistence(timeout: 5), "his calendar back on it")
        // Freja too: four of you, and a Friday only Sara can't.
        app.buttons["together.friend.Freja"].tap()
        XCTAssertTrue(says(app, "2026-10-16", "alle undtagen Sara fra 16"))
        XCTAssertTrue(app.buttons["together.face.Freja"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        shot("together-four")
        // A tap beside the list closes it, and opens nothing.
        app.buttons["day.2026-10-05"].tap()
        XCTAssertTrue(app.buttons["together.who"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["together.note"].exists)
        XCTAssertTrue(app.buttons["together.close"].exists)
        XCTAssertTrue(
            app.staticTexts["Dig, Sara, Jonas og Freja"].waitForExistence(timeout: 5), app.staticTexts["together.title"].label)
        // One more, and the line says how many instead of a name cut short.
        drop(app)
        app.buttons["together.friend.Oliver"].tap()
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Dig og 4 andre"].waitForExistence(timeout: 5), app.staticTexts["together.title"].label)
        // Another group: theirs and nobody else's.
        drop(app)
        app.buttons["together.group.Løbeklubben"].tap()
        XCTAssertTrue(app.buttons["together.friend.Jonas"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["together.group.Løbeklubben"].isSelected)
        XCTAssertFalse(app.buttons["together.face.Jonas"].exists)
        XCTAssertTrue(says(app, "2026-10-07", "alle kan fra 21"))
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Løbeklubben"].waitForExistence(timeout: 5))
    }

    /// From a group to one person: the group pressed again takes everyone off, then the one you want.
    func testAGroupPressedAgainClearsTheList() {
        let app = open()
        drop(app)
        let group = app.buttons["together.group.Fredagsbar"]
        XCTAssertTrue(group.isSelected)
        group.tap()
        for name in ["Jonas", "Sara", "Emil"] {
            XCTAssertTrue(app.buttons["together.friend.\(name)"].waitForExistence(timeout: 3), name)
        }
        XCTAssertFalse(group.isSelected)
        Thread.sleep(forTimeInterval: 1)
        shot("together-cleared")
        app.buttons["together.friend.Sara"].tap()
        XCTAssertTrue(app.buttons["together.face.Sara"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["together.friend.Jonas"].exists)
        Thread.sleep(forTimeInterval: 1)
        shot("together-one")
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Dig og Sara"].waitForExistence(timeout: 5), app.staticTexts["together.title"].label)
        // With somebody else on already, it is the whole group again.
        drop(app)
        group.tap()
        XCTAssertTrue(app.buttons["together.face.Jonas"].waitForExistence(timeout: 3))
        XCTAssertTrue(group.isSelected)
    }

    /// The world again with these friends beside the groups.
    private func seed(_ friends: String, busy: String = "") async throws {
        var reset = URLRequest(url: URL(string: "\(testBackend)/reset")!)
        reset.httpMethod = "POST"
        reset.httpBody = Data(#"{"friends":[\#(friends)],"busy":[\#(busy)]}"#.utf8)
        _ = try await URLSession.shared.data(for: reset)
    }

    /// Tilde shares calendars with you and is in none of your groups (#306): in the list beside
    /// the members, mixed with them freely. Viggo doesn't share, so he isn't. Last is the way to Venner.
    @MainActor func testAFriendWhoSharesIsInTheList() async throws {
        try await seed(
            #"{"profileId":"p-past","name":"Tilde","share":"on"},{"profileId":"p-viggo","name":"Viggo","share":"asked"}"#)
        let app = open()
        drop(app)
        let tilde = app.buttons["together.friend.Tilde"]
        XCTAssertTrue(tilde.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["together.friend.Viggo"].exists, "he hasn't said yes")
        tilde.tap()
        XCTAssertTrue(says(app, "2026-10-07", "alle kan fra 17"), "her day is an hour longer than theirs")
        Thread.sleep(forTimeInterval: 1)
        shot("together-friend")
        // Only her, then planned from there.
        app.buttons["together.group.Fredagsbar"].tap()
        app.buttons["together.group.Fredagsbar"].tap()
        XCTAssertTrue(tilde.waitForExistence(timeout: 3))
        tilde.tap()
        XCTAssertTrue(app.buttons["together.face.Tilde"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        shot("together-more")
        // The + is after everyone else.
        let more = app.buttons["together.more"]
        XCTAssertGreaterThan(more.frame.minY, app.buttons["together.friend.Sara"].frame.maxY)
        more.tap()
        XCTAssertTrue(app.navigationBars["Venner"].waitForExistence(timeout: 10))
        shot("together-venner")
        app.navigationBars["Venner"].buttons["Færdig"].tap()
        XCTAssertTrue(app.buttons["together.fold"].waitForExistence(timeout: 5))
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Dig og Tilde"].waitForExistence(timeout: 5), app.staticTexts["together.title"].label)
    }

    /// With more people than there is room for, the way to Venner stays in sight at the bottom (#306).
    @MainActor func testThePlusStaysInSightWithManyPeople() async throws {
        let names = ["Alma", "Bertil", "Clara", "Ditte", "Elias", "Frida", "Gustav", "Holger", "Iben", "Jonas Lund"]
        try await seed(
            names.enumerated().map { #"{"profileId":"p-\#($0)","name":"\#($1)","share":"on"}"# }.joined(separator: ","))
        let app = open()
        drop(app)
        let more = app.buttons["together.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        let first = app.buttons["together.friend.Alma"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        shot("together-many")
        let at = more.frame
        XCTAssertLessThan(at.maxY, app.frame.height - 60, "it is on the screen")
        let stood = first.frame.minY
        first.press(forDuration: 0.05, thenDragTo: app.buttons["together.fold"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(first.frame.minY, stood, "the people scroll")
        XCTAssertEqual(more.frame.minY, at.minY, accuracy: 1, "and it stays")
        shot("together-many-down")
        more.tap()
        XCTAssertTrue(app.navigationBars["Venner"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
        shot("friends-many")
    }

    // MARK: When it is green (#308)

    /// Fredagsbar and Tilde, who is away from the 7th to the 26th.
    @MainActor private func openWithTildeAway(_ extra: [String] = []) async throws -> XCUIApplication {
        try await seed(
            #"{"profileId":"p-past","name":"Tilde","share":"on"}"#,
            busy: #"{"profileId":"p-past","start":"2026-10-07T04:00:00.000Z","end":"2026-10-26T20:00:00.000Z"}"#)
        let app = launch(extra)
        let faces = app.buttons["home.together"]
        XCTAssertTrue(faces.waitForExistence(timeout: 15))
        faces.tap()
        XCTAssertTrue(app.buttons["together.who"].waitForExistence(timeout: 10))
        drop(app)
        XCTAssertTrue(app.buttons["together.friend.Tilde"].waitForExistence(timeout: 5))
        app.buttons["together.friend.Tilde"].tap()
        XCTAssertTrue(app.buttons["together.face.Tilde"].waitForExistence(timeout: 5))
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.buttons["together.offer"].waitForExistence(timeout: 10), "what doing without her gives")
        return app
    }

    /// Many faces make the sheet taller, never so tall that the time found is behind it.
    @MainActor func testTheTimeFoundStaysInSightWithManyPeople() async throws {
        let names = ["Alma", "Bertil", "Clara", "Ditte", "Elias", "Frida", "Gustav", "Holger", "Iben", "Karla"]
        try await seed(
            names.enumerated().map { #"{"profileId":"p-\#($0)","name":"\#($1)","share":"on"}"# }.joined(separator: ","),
            // Each has a calendar, so each is counted.
            busy: names.indices.map {
                #"{"profileId":"p-\#($0)","start":"2026-10-05T08:00:00.000Z","end":"2026-10-05T09:00:00.000Z"}"#
            }.joined(separator: ","))
        let app = open()
        drop(app)
        // Each picked one moves up among those who are there, so the next takes its place.
        for name in names {
            let friend = app.buttons["together.friend.\(name)"]
            XCTAssertTrue(friend.waitForExistence(timeout: 5), name)
            friend.tap()
            XCTAssertTrue(app.buttons["together.face.\(name)"].waitForExistence(timeout: 5), name)
        }
        // By its place: XCTest takes the people scrolled away under it for lying over it.
        app.buttons["together.green"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.otherElements["together.howMany"].waitForExistence(timeout: 5))
        slide(app, from: 1, to: 0)
        XCTAssertTrue(app.buttons["together.must.Alma"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-many")
        inSight(app, "2026-10-07")
    }

    /// The slider to a step: 0 the fewest, 1 everyone.
    private func slide(_ app: XCUIApplication, from: Double, to: Double) {
        let slider = app.otherElements["together.howMany"]
        let at = { (x: Double) in slider.coordinate(withNormalizedOffset: CGVector(dx: x == 0 ? 0.06 : 0.94, dy: 0.62)) }
        at(from).press(forDuration: 0.2, thenDragTo: at(to), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// A day whole between the header and the sheet with the rule.
    private func inSight(_ app: XCUIApplication, _ day: String, line: UInt = #line) {
        let cell = app.buttons["day.\(day)"].frame
        XCTAssertGreaterThan(cell.minY, app.staticTexts["home.title"].frame.maxY, "\(day) under the header", line: line)
        XCTAssertLessThan(cell.maxY, app.buttons["Færdig"].firstMatch.frame.minY, "\(day) over the sheet", line: line)
    }

    private func rule(_ app: XCUIApplication, _ words: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label == %@", words)).firstMatch.waitForExistence(timeout: 5)
    }

    /// Everyone is weeks off, so the app says what doing without one gives; pressed, the month
    /// turns green over the sheet, and as the slider is dragged.
    @MainActor func testTheMonthTurnsGreenWithTheSlider() async throws {
        let app = try await openWithTildeAway()
        XCTAssertTrue(
            app.buttons["together.offer"].label.hasSuffix("tidligere uden Tilde"), app.buttons["together.offer"].label)
        XCTAssertFalse(says(app, "2026-10-09", "alle kan", within: 1))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-offer")
        app.buttons["together.offer"].tap()
        XCTAssertTrue(rule(app, "Grøn når 3 af 4 kan"))
        XCTAssertTrue(says(app, "2026-10-07", "alle undtagen Tilde fra 16"))
        let slider = app.otherElements["together.howMany"]
        XCTAssertTrue((slider.value as? String ?? "").contains("3 af 4"), slider.value as? String ?? "")
        Thread.sleep(forTimeInterval: 1)
        shot("rule-sheet")
        // The month is in reach over the sheet, and has moved to the time that was found.
        inSight(app, "2026-10-07")
        // She must be there: no time is green without her.
        let tilde = app.buttons["together.must.Tilde"]
        tilde.tap()
        XCTAssertTrue(tilde.isSelected)
        XCTAssertFalse(says(app, "2026-10-07", "Tilde", within: 1))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-must")
        tilde.tap()
        XCTAssertTrue(says(app, "2026-10-07", "alle undtagen Tilde fra 16"))
        // Everyone again, and nobody left to choose among.
        slide(app, from: 0, to: 1)
        XCTAssertTrue(rule(app, "Grøn når alle kan"))
        XCTAssertTrue(tilde.waitForNonExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-all")
        inSight(app, "2026-10-27")
        slide(app, from: 1, to: 0)
        XCTAssertTrue(rule(app, "Grøn når 3 af 4 kan"))
        // A tap on the month puts the sheet away, and opens no day.
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(slider.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["together.offer"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["together.offer"].label, "Uden Tilde")
        XCTAssertTrue(plan(app, "Planlæg ons. 7. okt. fra 16"))
        XCTAssertEqual(app.staticTexts["home.title"].label, "Oktober")
        Thread.sleep(forTimeInterval: 1)
        shot("rule-without")
        // A day of it: the band lies under her hours, and says who it is without.
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["together.column.Tilde"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["together.free"].label.hasSuffix("Alle undtagen Tilde"), app.buttons["together.free"].label)
        Thread.sleep(forTimeInterval: 1)
        shot("rule-day")
    }

    /// Each group has its own, and Planlæg opens on it.
    func testAGroupKeepsItsRule() {
        let app = open()
        drop(app)
        let green = app.buttons["together.green"]
        XCTAssertEqual(green.label, "Grøn når alle kan")
        Thread.sleep(forTimeInterval: 1)
        shot("rule-list")
        green.tap()
        XCTAssertTrue(rule(app, "Grøn når alle kan"))
        slide(app, from: 1, to: 0)
        XCTAssertTrue(rule(app, "Grøn når 2 af 3 kan"))
        app.buttons["Færdig"].firstMatch.tap()
        XCTAssertTrue(app.otherElements["together.howMany"].waitForNonExistence(timeout: 5))
        drop(app)
        XCTAssertEqual(green.label, "Grøn når 2 af 3 kan")
        app.buttons["together.group.Løbeklubben"].tap()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "identifier == 'together.green' AND label == 'Grøn når alle kan'"))
                .firstMatch.waitForExistence(timeout: 5))
        app.buttons["together.group.Fredagsbar"].tap()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "identifier == 'together.green' AND label == 'Grøn når 2 af 3 kan'"))
                .firstMatch.waitForExistence(timeout: 5))
        app.buttons["together.fold"].tap()
        app.buttons["together.plan"].tap()
        // Emil is invited too, though his time isn't known: one of the four may be missing.
        let howMany = app.otherElements["plan.howMany"]
        XCTAssertTrue(howMany.waitForExistence(timeout: 10))
        XCTAssertTrue((howMany.value as? String ?? "").contains("3 af 4"), howMany.value as? String ?? "")
    }

    @MainActor func testTheRuleReadsInEnglishDarkAndLarge() async throws {
        let app = try await openWithTildeAway(["-casyLang", "en", "-casyTheme", "dark"])
        Thread.sleep(forTimeInterval: 1)
        shot("rule-offer-dark")
        app.buttons["together.offer"].tap()
        XCTAssertTrue(rule(app, "Green when 3 of 4 can"))
        app.buttons["together.must.Jonas"].tap()
        Thread.sleep(forTimeInterval: 1)
        shot("rule-sheet-dark")
        app.terminate()
        let large = try await openWithTildeAway(
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        Thread.sleep(forTimeInterval: 1)
        shot("rule-offer-large")
        large.buttons["together.offer"].tap()
        XCTAssertTrue(rule(large, "Grøn når 3 af 4 kan"))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-sheet-large")
    }

    /// Her yes, from the notification: the shared calendar with just the two of you.
    @MainActor func testAFriendsYesOpensYoursTogether() async throws {
        try await seed(#"{"profileId":"p-past","name":"Tilde","share":"on"}"#)
        let tap = ["-casyPush", "YES", "-casyPushPermission", "granted", "-casyPushTap", "/profile/friends?with=p-past"]
        let app = launch(tap)
        XCTAssertTrue(app.staticTexts["Dig og Tilde"].waitForExistence(timeout: 15))
        XCTAssertTrue(says(app, "2026-10-07", "alle kan fra 17"))
        shot("together-yes")
        app.terminate()
        // Taken back before you looked: Venner, where she is.
        try await seed(#"{"profileId":"p-past","name":"Tilde"}"#)
        let after = launch(tap)
        XCTAssertTrue(after.navigationBars["Venner"].waitForExistence(timeout: 15))
    }

    /// A day spread out side by side: who is busy when, the time everyone has, and the next day along.
    func testADaySideBySide() {
        let app = open()
        app.buttons["day.2026-10-08"].tap()
        let title = app.staticTexts["home.title"]
        XCTAssertTrue(app.descendants(matching: .any)["together.column.Jonas"].waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Torsdag 8. oktober")
        XCTAssertEqual(
            app.descendants(matching: .any)["together.column.Jonas"].value as? String, "Optaget til 15, 19-22")
        XCTAssertEqual(app.buttons["together.free"].label, "16-19, Alle kan")
        XCTAssertTrue(plan(app, "Planlæg tors. 8. okt. 16-19"))
        Thread.sleep(forTimeInterval: 0.8)
        shot("together-day")
        // The list over a day too.
        drop(app)
        Thread.sleep(forTimeInterval: 0.8)
        shot("together-day-people")
        app.buttons["together.fold"].tap()
        // Swiped on from whatever is under the finger: the time everyone has, then somebody's hours.
        app.buttons["together.free"].swipeLeft()
        XCTAssertTrue(plan(app, "Planlæg fre. 9. okt. fra 16"))
        XCTAssertEqual(title.label, "Fredag 9. oktober")
        XCTAssertTrue(app.buttons["together.week.2026-10-09"].isSelected)
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(plan(app, "Planlæg tors. 8. okt. 16-19"))
        // Two quick ones after each other, into the next week.
        app.buttons["together.week.2026-10-10"].tap()
        XCTAssertTrue(plan(app, "Planlæg lør. 10. okt."))
        app.buttons["together.free"].swipeLeft(velocity: .fast)
        XCTAssertTrue(plan(app, "Planlæg søn. 11. okt."))
        app.buttons["together.free"].swipeLeft(velocity: .fast)
        XCTAssertTrue(app.buttons["together.week.2026-10-12"].waitForExistence(timeout: 3))
        XCTAssertEqual(title.label, "Mandag 12. oktober")
        app.buttons["together.week.2026-10-13"].tap()
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(app.staticTexts["Mandag 12. oktober"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(app.staticTexts["Søndag 11. oktober"].waitForExistence(timeout: 3))
        app.buttons["together.week.2026-10-06"].tap()
        XCTAssertTrue(plan(app, "Ingen tid, hvor alle kan"))
        XCTAssertFalse(app.buttons["together.plan"].isEnabled)
        app.buttons["together.week.2026-10-10"].tap()
        XCTAssertTrue(plan(app, "Planlæg lør. 10. okt."))
        // Back on the month: the day looked at is still the one offered.
        app.buttons["together.month"].tap()
        XCTAssertTrue(app.buttons["together.close"].waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Oktober")
        XCTAssertTrue(plan(app, "Planlæg lør. 10. okt."))
        // And another day opens from there, and can be swiped as the first.
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["day.2026-10-14"].tap()
        XCTAssertTrue(app.staticTexts["Onsdag 14. oktober"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 0.6)
        app.descendants(matching: .any)["together.column.Jonas"].swipeLeft()
        XCTAssertTrue(app.staticTexts["Torsdag 15. oktober"].waitForExistence(timeout: 3))
    }

    /// Planlæg from the pile: the group, the day and the hour filled in, nothing sent.
    func testItIsPlannedFromThere() {
        let app = open()
        app.buttons["together.plan"].tap()
        XCTAssertTrue(app.buttons["plan.group"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["plan.group"].label.contains("Fredagsbar"))
        XCTAssertTrue(app.staticTexts["16:00 - 19:00"].waitForExistence(timeout: 5))
        shot("together-plan")
        // Closed again: still on the pile.
        app.buttons["Annuller"].firstMatch.tap()
        XCTAssertTrue(app.buttons["together.plan"].waitForExistence(timeout: 5))
        // Without Jonas it is nobody's group: planned with exactly those who are left.
        drop(app)
        for name in ["Jonas", "Emil"] { app.buttons["together.face.\(name)"].tap() }
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Dig og Sara"].waitForExistence(timeout: 5))
        app.buttons["together.plan"].tap()
        XCTAssertTrue(app.buttons["plan.group"].waitForExistence(timeout: 10))
        let sara = NSPredicate(format: "label CONTAINS 'Sara' AND NOT label CONTAINS 'Fredagsbar'")
        expectation(for: sara, evaluatedWith: app.buttons["plan.group"])
        waitForExpectations(timeout: 10)
    }

    /// A friend gets a new plan while you look: the day changes by itself.
    @MainActor func testItFollowsTheirCalendars() async throws {
        let app = open(["-casyLive", "YES"])
        XCTAssertTrue(plan(app, "Planlæg ons. 7. okt. fra 16"))
        // Wednesday 14 October 18:00 to 23:00, Jonas.
        XCTAssertTrue(says(app, "2026-10-14", "alle kan fra 16"))
        try await Task.sleep(for: .seconds(3))
        try await poke(#"{"jonasBusy":{"start":"2026-10-14T16:00:00.000Z","end":"2026-10-14T21:00:00.000Z"}}"#)
        XCTAssertTrue(says(app, "2026-10-14", "alle kan 16-18"))
    }

    /// The year is only said while it is another: "Januar" once it is January.
    func testTheTitleLeavesOutThisYear() {
        let app = launch(now: "2027-01-04T08:00:00.000Z")
        XCTAssertEqual(app.staticTexts["home.title"].label, "Januar")
        app.terminate()
        let before = launch(now: "2026-12-30T08:00:00.000Z")
        XCTAssertEqual(before.staticTexts["home.title"].label, "December")
        before.swipeUp()
        XCTAssertTrue(before.staticTexts["Januar 2027"].waitForExistence(timeout: 5))
    }

    /// The people in the corner, dropped down.
    private func drop(_ app: XCUIApplication) {
        app.buttons["together.who"].tap()
        XCTAssertTrue(app.buttons["together.fold"].waitForExistence(timeout: 3))
    }
}
