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

    /// The first day the rule gives, as the slider says it.
    private func first(_ app: XCUIApplication, _ words: String) -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier == 'together.first' AND label == %@", words))
            .firstMatch.waitForExistence(timeout: 10)
    }

    /// A time of an open day: "16-19, Alle kan".
    private func free(_ app: XCUIApplication, _ words: String, within: TimeInterval = 10) -> Bool {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'together.free' AND label == %@", words))
            .firstMatch.waitForExistence(timeout: within)
    }

    private func poke(_ body: String) async throws {
        var poke = URLRequest(url: URL(string: "\(testBackend)/someone")!)
        poke.httpMethod = "POST"
        poke.httpBody = Data(body.utf8)
        _ = try await URLSession.shared.data(for: poke)
    }

    /// Fredagsbar on the month: free is what is left of everyone's day, and the slider has the first day.
    func testTheGroupLiesOnTheMonth() {
        // The first times each calendar is thrown by itself.
        let app = open(thrown: 0)
        XCTAssertEqual(app.staticTexts["home.title"].label, "Oktober")
        XCTAssertTrue(first(app, "ons. 7. okt."))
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
        for id in ["together.close", "together.who", "together.first", "day.2026-10-08"] {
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
        let app = launch()
        let faces = app.buttons["home.together"]
        XCTAssertTrue(faces.waitForExistence(timeout: 15))
        let planAt = app.buttons["home.plan"].frame
        faces.tap()
        XCTAssertTrue(says(app, "2026-10-07", "alle kan fra 16"))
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
        // Both of two have to be able to: nothing to choose.
        XCTAssertFalse(app.otherElements["together.howMany"].exists)
        Thread.sleep(forTimeInterval: 1)
        shot("together-two")
        // And Planlæg isn't there unseen: planning begins on your own month.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: planAt.midX, dy: planAt.midY)).tap()
        XCTAssertFalse(app.buttons["plan.group"].waitForExistence(timeout: 2))
        if app.buttons["together.month"].exists { app.buttons["together.month"].tap() }
        XCTAssertTrue(app.buttons["together.close"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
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
        XCTAssertTrue(app.otherElements["together.howMany"].waitForExistence(timeout: 10))
        return app
    }

    /// However many they are, the slider is as low, and the faces beside it can be scrolled.
    @MainActor func testTheSliderIsAsLowWithManyPeople() async throws {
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
        app.buttons["together.fold"].tap()
        XCTAssertTrue(app.staticTexts["Dig og 12 andre"].waitForExistence(timeout: 5))
        slide(app, from: 1, to: 0)
        XCTAssertTrue(app.buttons["together.must.Alma"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-many")
        XCTAssertTrue(rule(app, "Grøn når 8 af 13 kan"))
        inSight(app, "2026-10-07")
        inSight(app, "2026-10-21")
    }

    /// The slider to a step: 0 the fewest, 1 everyone.
    private func slide(_ app: XCUIApplication, from: Double, to: Double) {
        let slider = app.otherElements["together.howMany"]
        let at = { (x: Double) in slider.coordinate(withNormalizedOffset: CGVector(dx: x == 0 ? 0.06 : 0.94, dy: 0.5)) }
        at(from).press(forDuration: 0.2, thenDragTo: at(to), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// A day whole between the header and the slider.
    private func inSight(_ app: XCUIApplication, _ day: String, line: UInt = #line) {
        let cell = app.buttons["day.\(day)"].frame
        XCTAssertGreaterThan(cell.minY, app.staticTexts["home.title"].frame.maxY, "\(day) under the header", line: line)
        XCTAssertLessThan(cell.maxY, app.staticTexts["together.rule"].frame.minY, "\(day) over the slider", line: line)
    }

    private func rule(_ app: XCUIApplication, _ words: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label == %@", words)).firstMatch.waitForExistence(timeout: 5)
    }

    /// Everyone is weeks off: as the slider is dragged the month turns green, and shows the first
    /// day it gives. The slider itself stays where it is under the finger.
    @MainActor func testTheMonthTurnsGreenWithTheSlider() async throws {
        let app = try await openWithTildeAway()
        let slider = app.otherElements["together.howMany"]
        XCTAssertTrue(rule(app, "Grøn når alle kan"))
        XCTAssertTrue(first(app, "tirs. 27. okt."))
        XCTAssertFalse(says(app, "2026-10-09", "alle kan", within: 1))
        XCTAssertFalse(app.buttons["together.must.Tilde"].exists)
        Thread.sleep(forTimeInterval: 1)
        shot("rule-all")
        let stood = slider.frame
        slide(app, from: 1, to: 0)
        XCTAssertTrue(rule(app, "Grøn når 3 af 4 kan"))
        XCTAssertTrue(first(app, "3 uger tidligere"))
        XCTAssertTrue(says(app, "2026-10-07", "alle undtagen Tilde fra 16"))
        XCTAssertTrue((slider.value as? String ?? "").contains("3 af 4"), slider.value as? String ?? "")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(slider.frame, stood, "it never moves")
        inSight(app, "2026-10-07")
        shot("rule-some")
        // She must be there: no time is green without her.
        let tilde = app.buttons["together.must.Tilde"]
        tilde.tap()
        XCTAssertTrue(tilde.isSelected)
        XCTAssertFalse(says(app, "2026-10-07", "Tilde", within: 1))
        XCTAssertTrue(first(app, "tirs. 27. okt."))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-must")
        inSight(app, "2026-10-27")
        tilde.tap()
        XCTAssertTrue(says(app, "2026-10-07", "alle undtagen Tilde fra 16"))
        Thread.sleep(forTimeInterval: 1)
        inSight(app, "2026-10-07")
        // A day of it: the band lies under her hours, and says who it is without.
        app.buttons["day.2026-10-09"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["together.column.Tilde"].waitForExistence(timeout: 5))
        XCTAssertTrue(free(app, "fra 16, Alle undtagen Tilde"))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-day")
        // The slider is there too, and the day follows it.
        slide(app, from: 0, to: 1)
        XCTAssertTrue(rule(app, "Grøn når alle kan"))
        XCTAssertFalse(free(app, "fra 16, Alle undtagen Tilde"))
        app.buttons["together.month"].tap()
        XCTAssertTrue(app.buttons["together.close"].waitForExistence(timeout: 5))
        // Pressed, the first day opens.
        XCTAssertTrue(first(app, "tirs. 27. okt."))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["together.first"].tap()
        XCTAssertTrue(app.staticTexts["Tirsdag 27. oktober"].waitForExistence(timeout: 5))
        XCTAssertTrue(free(app, "fra 20, Alle kan"))
    }

    /// Each group has its own.
    func testAGroupKeepsItsRule() {
        let app = open()
        XCTAssertTrue(rule(app, "Grøn når alle kan"))
        slide(app, from: 1, to: 0)
        XCTAssertTrue(rule(app, "Grøn når 2 af 3 kan"))
        drop(app)
        Thread.sleep(forTimeInterval: 1)
        shot("rule-list")
        app.buttons["together.group.Løbeklubben"].tap()
        XCTAssertTrue(app.buttons["together.friend.Jonas"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Grøn når 2 af 3 kan"].exists)
        app.buttons["together.group.Fredagsbar"].tap()
        XCTAssertTrue(rule(app, "Grøn når 2 af 3 kan"))
    }

    @MainActor func testTheRuleReadsInEnglishDarkAndLarge() async throws {
        let app = try await openWithTildeAway(["-casyLang", "en", "-casyTheme", "dark"])
        slide(app, from: 1, to: 0)
        XCTAssertTrue(rule(app, "Green when 3 of 4 can"))
        app.buttons["together.must.Jonas"].tap()
        Thread.sleep(forTimeInterval: 1)
        shot("rule-dark")
        app.terminate()
        let large = try await openWithTildeAway(
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        slide(large, from: 1, to: 0)
        XCTAssertTrue(rule(large, "Grøn når 3 af 4 kan"))
        Thread.sleep(forTimeInterval: 1)
        shot("rule-large")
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
        XCTAssertTrue(free(app, "16-19, Alle kan"))
        Thread.sleep(forTimeInterval: 0.8)
        shot("together-day")
        // The list over a day too.
        drop(app)
        Thread.sleep(forTimeInterval: 0.8)
        shot("together-day-people")
        app.buttons["together.fold"].tap()
        // Swiped on from whatever is under the finger: the time everyone has, then somebody's hours.
        app.descendants(matching: .any)["together.free"].firstMatch.swipeLeft()
        XCTAssertTrue(app.staticTexts["Fredag 9. oktober"].waitForExistence(timeout: 5))
        XCTAssertTrue(free(app, "fra 16, Alle kan"))
        XCTAssertTrue(app.buttons["together.week.2026-10-09"].isSelected)
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(app.staticTexts["Torsdag 8. oktober"].waitForExistence(timeout: 5))
        // Two quick ones after each other, into the next week.
        app.buttons["together.week.2026-10-10"].tap()
        XCTAssertTrue(app.staticTexts["Lørdag 10. oktober"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["together.free"].firstMatch.swipeLeft(velocity: .fast)
        XCTAssertTrue(app.staticTexts["Søndag 11. oktober"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["together.free"].firstMatch.swipeLeft(velocity: .fast)
        XCTAssertTrue(app.buttons["together.week.2026-10-12"].waitForExistence(timeout: 3))
        XCTAssertEqual(title.label, "Mandag 12. oktober")
        app.buttons["together.week.2026-10-13"].tap()
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(app.staticTexts["Mandag 12. oktober"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["together.column.Dig"].swipeRight()
        XCTAssertTrue(app.staticTexts["Søndag 11. oktober"].waitForExistence(timeout: 3))
        app.buttons["together.week.2026-10-06"].tap()
        XCTAssertTrue(app.staticTexts["Tirsdag 6. oktober"].waitForExistence(timeout: 5))
        app.buttons["together.week.2026-10-10"].tap()
        XCTAssertTrue(app.staticTexts["Lørdag 10. oktober"].waitForExistence(timeout: 5))
        // Back on the month: the first day is still the first.
        app.buttons["together.month"].tap()
        XCTAssertTrue(app.buttons["together.close"].waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Oktober")
        XCTAssertTrue(first(app, "ons. 7. okt."))
        // And another day opens from there, and can be swiped as the first.
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons["day.2026-10-14"].tap()
        XCTAssertTrue(app.staticTexts["Onsdag 14. oktober"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 0.6)
        app.descendants(matching: .any)["together.column.Jonas"].swipeLeft()
        XCTAssertTrue(app.staticTexts["Torsdag 15. oktober"].waitForExistence(timeout: 3))
    }

    /// What the group has agreed on is orange on the month and on its day (#337), and opens when pressed.
    /// Løbeklubben runs on Sunday 11 October from 9 to 10:30; Fredagsbar has nothing in October.
    func testAnAgreedEventIsSeenAndOpens() {
        let app = open()
        let run = app.buttons["together.event.Løbetur"]
        XCTAssertFalse(run.exists, "another group's")
        drop(app)
        app.buttons["together.group.Løbeklubben"].tap()
        XCTAssertTrue(says(app, "2026-10-11", "Løbetur 9-10:30"))
        app.buttons["together.fold"].tap()
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertEqual(run.label, "Løbetur, 9-10:30")
        Thread.sleep(forTimeInterval: 1.2)
        shot("agreed-month")
        run.tap()
        XCTAssertTrue(app.navigationBars.buttons["Færdig"].waitForExistence(timeout: 10), "its page in Aftaler")
        XCTAssertTrue(app.staticTexts["Løbetur"].waitForExistence(timeout: 5))
        shot("agreed-opened")
        app.navigationBars.buttons["Færdig"].tap()
        // The rest of the day still opens the day.
        let day = app.buttons["day.2026-10-11"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        day.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(app.staticTexts["Søndag 11. oktober"].waitForExistence(timeout: 5))
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertFalse(free(app, "Hele dagen, Alle kan", within: 1), "its hours aren't free")
        Thread.sleep(forTimeInterval: 0.8)
        shot("agreed-day")
        run.tap()
        XCTAssertTrue(app.navigationBars.buttons["Færdig"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["Færdig"].tap()
        XCTAssertTrue(app.staticTexts["Søndag 11. oktober"].waitForExistence(timeout: 5), "back on the day")
    }

    func testAnAgreedEventInEnglishDarkAndLarge() {
        for (n, extra) in [
            ["-casyLang", "en", "-casyTheme", "dark"],
            ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"],
        ].enumerated() {
            let app = launch(extra)
            let faces = app.buttons["home.together"]
            XCTAssertTrue(faces.waitForExistence(timeout: 15))
            faces.tap()
            XCTAssertTrue(app.buttons["together.who"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.5)
            drop(app)
            app.buttons["together.group.Løbeklubben"].tap()
            app.buttons["together.fold"].tap()
            let run = app.buttons["together.event.Løbetur"]
            XCTAssertTrue(run.waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 1.2)
            shot("agreed-month-\(n)")
            app.buttons["day.2026-10-11"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
            XCTAssertTrue(app.descendants(matching: .any)["together.column.Freja"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            shot("agreed-day-\(n)")
            app.terminate()
        }
    }

    /// A friend gets a new plan while you look: the day changes by itself.
    @MainActor func testItFollowsTheirCalendars() async throws {
        let app = open(["-casyLive", "YES"])
        XCTAssertTrue(first(app, "ons. 7. okt."))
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
        // Any month of it: how far one swipe goes differs, on a busy Mac most (23 Dec 2026).
        let nextYear = before.staticTexts.matching(
            NSPredicate(format: "identifier == %@ AND label ENDSWITH %@", "home.title", " 2027")
        ).firstMatch
        for _ in 0..<3 where !nextYear.waitForExistence(timeout: 2) { before.swipeUp() }
        XCTAssertTrue(nextYear.exists, before.staticTexts["home.title"].label)
    }

    /// The people in the corner, dropped down.
    private func drop(_ app: XCUIApplication) {
        app.buttons["together.who"].tap()
        XCTAssertTrue(app.buttons["together.fold"].waitForExistence(timeout: 3))
    }
}
