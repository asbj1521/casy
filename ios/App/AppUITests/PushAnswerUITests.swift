import XCTest

/// Answering from the notification itself (#344): one like the server's, held down on the home
/// screen and its button pressed, with the app behind it, closed, or without internet.
final class PushAnswerUITests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        try await post("reset", #"{"asked":true,"clash":true,"blind":"asking"}"#)
    }

    @discardableResult
    private func post(_ path: String, _ json: String) async throws -> Data {
        var request = URLRequest(url: URL(string: "\(testBackend)/\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(json.utf8)
        return try await URLSession.shared.data(for: request).0
    }

    private let vote: [String: Any] = [
        "title": "Brætspilsaften", "body": "Jonas foreslår ons. 14. okt. kl. 19:00. Kan du?",
        "thread": "event-ev-boardgames", "category": "vote", "url": "/events/ev-boardgames/dates",
        "answer": ["kind": "vote", "who": "test-user", "event": "ev-boardgames", "dates": ["d-bg-1"]],
    ]

    /// The app started, the notification on its way, and the app left.
    @MainActor private func start(
        _ notification: [String: Any], after: Double = 12, _ more: [String] = []
    ) throws -> XCUIApplication {
        var said = notification
        said["after"] = after
        let app = XCUIApplication()
        app.launchArguments =
            [
                "-casyBackend", testBackend, "-casyLang", "da", "-casyKeepBackend", "YES",
                "-casyPushLocal", try JSONSerialization.data(withJSONObject: said).base64EncodedString(),
            ] + more
        app.launch()
        allowNotifications(within: 3)
        return app
    }

    /// iOS's own question, the first time on this simulator. It may be slow to come: the
    /// notification waits for the answer, so it is looked for until that is there (`hold`).
    @MainActor private func allowNotifications(within wait: TimeInterval) {
        let allow = springboard.alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: wait) { allow.tap() }
    }

    @MainActor private func hold(_ title: String) {
        let banner = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'NotificationShortLookView' AND label CONTAINS %@", title)
        ).firstMatch
        for _ in 0..<20 where !banner.waitForExistence(timeout: 2) { allowNotifications(within: 0.2) }
        XCTAssertTrue(banner.exists, "the notification")
        banner.press(forDuration: 1.2)
    }

    @MainActor private func press(_ button: String) {
        let action = springboard.buttons[button].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8), button)
        action.tap()
    }

    /// The server's word on Mia's answer to the vote's first date.
    private func answer(is wanted: String?) async throws -> Bool {
        for _ in 0..<30 {
            let data = try await post("functions/v1/events", #"{"action":"list"}"#)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let events = json?["events"] as? [[String: Any]] ?? []
            let event = events.first { $0["id"] as? String == "ev-boardgames" }
            let invitees = event?["invitees"] as? [[String: Any]] ?? []
            let me = invitees.first { $0["isYou"] as? Bool == true }?["profileId"] as? String ?? ""
            let dates = event?["candidates"] as? [[String: Any]] ?? []
            let now = (dates.first { $0["id"] as? String == "d-bg-1" }?["answers"] as? [String: String])?[me]
            if now == wanted { return true }
            try await Task.sleep(for: .milliseconds(500))
        }
        return false
    }

    @MainActor func testAVoteIsAnsweredWithTheAppBehind() async throws {
        let app = try start(vote)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        XCTAssertTrue(springboard.buttons["Kan"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(springboard.buttons["Kan ikke"].firstMatch.exists)
        shot("push-vote")
        press("Helst ikke")
        let sent = try await answer(is: "maybe")
        XCTAssertTrue(sent, "the answer reached the server")
        XCTAssertNotEqual(app.state, .runningForeground, "and the app stayed closed")
    }

    /// iOS starts the app for the button, with no screen and only the login it has kept.
    @MainActor func testAVoteIsAnsweredWithTheAppClosed() async throws {
        let session = try await URLSession.shared.data(from: URL(string: "\(testBackend)/parity/session")!).0
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: session) as? [String: String])
        let login = try XCTUnwrap(stored["sb-localhost-auth-token"])
        let user = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(login.utf8)) as? [String: Any])?["user"] as? [String: Any])
        var mine = vote
        var carried = try XCTUnwrap(vote["answer"] as? [String: Any])
        carried["who"] = user["id"]
        mine["answer"] = carried
        let app = try start(
            mine, after: 20,
            [
                "-casyPageAuth", "YES", "-casyReadPage", "YES", "-casySeedPage", session.base64EncodedString(),
            ])
        XCTAssertTrue(app.staticTexts["home.title"].waitForExistence(timeout: 15), "signed in")
        allowNotifications(within: 2)
        app.terminate()
        hold("Brætspilsaften")
        press("Kan")
        let sent = try await answer(is: "accepted")
        XCTAssertTrue(sent, "the answer reached the server")
    }

    /// No internet: said, never lost in silence, and nothing goes out later.
    @MainActor func testOneThatCouldNotBeSentIsSaid() async throws {
        _ = try start(vote)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        try await post("offline", #"{"on":true}"#)
        press("Kan")
        let failed = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Dit svar kom ikke afsted'")
        ).firstMatch
        XCTAssertTrue(failed.waitForExistence(timeout: 25))
        shot("push-failed")
        try await post("offline", #"{"on":false}"#)
        let none = try await answer(is: nil)
        XCTAssertTrue(none)
    }

    /// Somebody else is signed in by now: never answered on their behalf.
    @MainActor func testSomebodyElsesNotificationIsNotAnswered() async throws {
        var theirs = vote
        theirs["answer"] = ["kind": "vote", "who": "p-oda", "event": "ev-boardgames", "dates": ["d-bg-1"]]
        _ = try start(theirs)
        XCUIDevice.shared.press(.home)
        hold("Brætspilsaften")
        press("Kan")
        let failed = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Dit svar kom ikke afsted'")
        ).firstMatch
        XCTAssertTrue(failed.waitForExistence(timeout: 25))
        let none = try await answer(is: nil)
        XCTAssertTrue(none)
    }

    /// The other questions, each with the words its own screen has.
    @MainActor func testBlindDate() async throws {
        _ = try start([
            "title": "Skal I ses fredag?", "body": "Blind date med Fredagsbar", "thread": "blind-blind-1",
            "category": "blind", "url": "/blind/blind-1",
            "answer": ["kind": "blind", "who": "test-user", "blind": "blind-1"],
        ])
        XCUIDevice.shared.press(.home)
        hold("Skal I ses fredag?")
        XCTAssertTrue(springboard.buttons["Ikke denne gang"].firstMatch.waitForExistence(timeout: 8))
        shot("push-blind")
        press("Jeg er på, hvis I er")
        try await until { try await self.post("functions/v1/blind-dates", #"{"action":"list"}"#) } holds: {
            $0.contains(#""answered":true"#)
        }
    }

    @MainActor func testAskedToAnAgreedEvent() async throws {
        _ = try start([
            "title": "Middag", "body": "Sara spørger, om du er med: fre. 16. okt. kl. 19:00",
            "thread": "event-ev-asked", "category": "ask", "url": "/events/ev-asked",
            "answer": ["kind": "ask", "who": "test-user", "event": "ev-asked"],
        ])
        XCUIDevice.shared.press(.home)
        hold("Middag")
        shot("push-ask")
        press("Jeg er med")
        try await until { try await self.post("functions/v1/events", #"{"action":"asks"}"#) } holds: {
            !$0.contains("ev-asked")
        }
    }

    private func until(_ read: () async throws -> Data, holds: (String) -> Bool) async throws {
        for _ in 0..<30 {
            if holds(String(decoding: try await read(), as: UTF8.self)) { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTFail("the answer never reached the server")
    }
}
