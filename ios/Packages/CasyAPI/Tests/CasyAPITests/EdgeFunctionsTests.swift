import CasyCore
import Foundation
import Testing

@testable import CasyAPI

private struct Session: SessionProviding {
    let token: String?
    func accessToken() async -> String? { token }
}

private actor Recorder {
    var requests: [URLRequest] = []
    func add(_ request: URLRequest) { requests.append(request) }
}

private struct Fake: HTTPTransport {
    let recorder = Recorder()
    var status = 200
    var body = "{}"
    var fails: (any Error)?
    var delay: Duration?

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        await recorder.add(request)
        if let delay { try await Task.sleep(for: delay) }
        if let fails { throw fails }
        let response = HTTPURLResponse(
            url: try #require(request.url), statusCode: status, httpVersion: nil,
            headerFields: nil)
        return (Data(body.utf8), try #require(response))
    }
}

private func client(
    _ fake: Fake,
    token: String? = "user-token",
    lang: Lang = .da,
    timeout: Duration = .seconds(5),
    answers: SharedAnswers = SharedAnswers()
) throws -> EdgeFunctions {
    EdgeFunctions(
        configuration: APIConfiguration(
            projectURL: try #require(URL(string: "https://example.supabase.co")),
            publishableKey: "publishable", timeout: timeout),
        session: Session(token: token),
        transport: fake,
        answers: answers,
        language: { lang }
    )
}

private struct Body: Encodable, Sendable {
    let action: String
}

private func failure(_ work: () async throws -> Void) async -> APIError? {
    do {
        try await work()
        return nil
    } catch {
        return error as? APIError
    }
}

@Test func aPostCarriesTheHeadersTheWebSends() async throws {
    let fake = Fake()
    let _: NoAnswer = try await client(fake).call("groups", body: Body(action: "list"))
    let request = try #require(await fake.recorder.requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "apikey") == "publishable")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer user-token")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    #expect(request.url?.absoluteString == "https://example.supabase.co/functions/v1/groups?lang=da")
    #expect(request.httpBody == Data(#"{"action":"list"}"#.utf8))
}

@Test func aCallWithoutABodyIsAGetWithItsParameters() async throws {
    let fake = Fake()
    let _: NoAnswer = try await client(fake, lang: .en).call(
        "calendar-busy", params: ["from": "a", "to": "b"])
    let request = try #require(await fake.recorder.requests.first)
    #expect(request.httpMethod == "GET")
    #expect(request.httpBody == nil)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == nil)
    #expect(request.url?.query == "from=a&to=b&lang=en")
}

@Test func signedOutTheKeyStandsInForTheToken() async throws {
    let fake = Fake()
    let _: NoAnswer = try await client(fake, token: nil).call("health")
    let request = try #require(await fake.recorder.requests.first)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer publishable")
}

@Test func aFunctionsOwnErrorWins() async throws {
    var fake = Fake()
    fake.status = 400
    fake.body = #"{"error":"Gruppen findes ikke"}"#
    let api = try client(fake)
    let error = await failure {
        let _: NoAnswer = try await api.call("groups", errorMessage: "Kunne ikke hente")
    }
    #expect(error == .failed(status: 400, message: "Gruppen findes ikke"))
}

@Test func withoutOneTheScreensFallbackIsUsed() async throws {
    var fake = Fake()
    fake.status = 500
    fake.body = "Internal error"
    let api = try client(fake)
    let error = await failure {
        let _: NoAnswer = try await api.call("groups", errorMessage: "Kunne ikke hente")
    }
    #expect(error == .failed(status: 500, message: "Kunne ikke hente (HTTP 500)"))
}

@Test func withNoFallbackTheFunctionIsNamed() async throws {
    var fake = Fake()
    fake.status = 503
    fake.body = ""
    let api = try client(fake, lang: .en)
    let error = await failure { let _: NoAnswer = try await api.call("groups") }
    #expect(error == .failed(status: 503, message: "groups failed (HTTP 503)"))
}

@Test func noConnectionIsSaidInTheLanguage() async throws {
    var fake = Fake()
    fake.fails = URLError(.notConnectedToInternet)
    let api = try client(fake)
    let error = await failure { let _: NoAnswer = try await api.call("groups") }
    #expect(error == .offline("Vi kan ikke finde internettet. Tjek din forbindelse, og prøv igen."))
}

@Test func theFirstCallAfterAPauseOpensANewConnection() async throws {
    let connection = FreshConnection(pause: .milliseconds(200))
    let first = await connection.session()
    #expect(await connection.session() === first)
    try await Task.sleep(for: .milliseconds(250))
    // Side by side they share it.
    async let one = connection.session()
    async let two = connection.session()
    let (a, b) = await (one, two)
    #expect(a !== first)
    #expect(a === b)
    // After one that failed the next starts over, but not for one long gone.
    await connection.failed(first)
    #expect(await connection.session() === a)
    await connection.failed(a)
    #expect(await connection.session() !== a)
}

@Test func aCallThatHangsGivesUp() async throws {
    var fake = Fake()
    fake.delay = .seconds(30)
    let api = try client(fake, lang: .en, timeout: .milliseconds(20))
    let error = await failure { let _: NoAnswer = try await api.call("groups") }
    #expect(error == .timedOut("The answer didn't find its way in time. Try again."))
}

@Test func aSuccessWithAnUnreadableBodyCountsAsEmpty() async throws {
    var fake = Fake()
    fake.body = "not json"
    let _: NoAnswer = try await client(fake).call("groups")
}

@Test func aSuccessOfTheWrongShapeIsAnErrorNotACrash() async throws {
    var fake = Fake()
    fake.body = #"{"nope":true}"#
    let api = try client(fake, lang: .en)
    let error = await failure {
        let _: AdminStatus = try await api.call("admin")
    }
    #expect(error == .unreadable("admin failed (HTTP 200)"))
}

@Test func deletingAnAccountSendsTheServersGuard() async throws {
    let fake = Fake()
    try await client(fake).deleteMyAccount()
    let request = try #require(await fake.recorder.requests.first)
    let sent = try #require(request.httpBody)
    let object = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(object["action"] as? String == "delete")
    #expect(object["confirm"] as? Bool == true)
}

@Test func switchingANotificationSendsWhatTheServerReads() async throws {
    var fake = Fake()
    fake.body = #"{"off":["vote_decided"]}"#
    let off = try await client(fake).setPushKind("vote_decided", on: false)
    #expect(off == ["vote_decided"])
    let sent = try #require(await fake.recorder.requests.first?.httpBody)
    let object = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(object["action"] as? String == "push-set")
    #expect(object["kind"] as? String == "vote_decided")
    #expect(object["on"] as? Bool == false)
}

@Test func aRuleOfAKindThisAppDoesntKnowIsSentBackAsItCame() async throws {
    var fake = Fake()
    fake.body = #"""
    {"rules":[{"id":"a","kind":"dayFree","strength":"never","days":[7]},
              {"id":"b","kind":"someday","strength":"rather","x":1}],
     "available":[],"built":[],"states":[],"town":null,"by":null,"towns":[],"week":null}
    """#
    let api = try client(fake)
    let kept = try await api.allRules().rules
    #expect(kept.rules.map(\.id) == ["a"])
    #expect(kept.unknown.count == 1)
    _ = try await api.savePersonalRules(kept)
    let sent = try #require(await fake.recorder.requests.last?.httpBody)
    let object = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(object["action"] as? String == "rules-set")
    let rules = try #require(object["rules"] as? [[String: Any]])
    #expect(rules.map { $0["id"] as? String } == ["a", "b"])
    #expect(rules[1]["kind"] as? String == "someday")
    #expect(rules[1]["x"] as? Double == 1)
}

@Test func availableWindowsAreSentAsTheServerChecksThem() async throws {
    var fake = Fake()
    fake.body = #"""
    {"available":[{"id":"w","from":"2026-11-01","to":"2026-11-30","days":[5],"includeNever":false}],
     "rules":[],"built":[],"states":[],"town":null,"by":null,"towns":[],"week":null}
    """#
    let api = try client(fake)
    let windows = try await api.allRules().windows
    #expect(windows.first?.wholeDay == true)
    var friday = try #require(windows.first)
    friday.start = "17:00"
    friday.end = "23:00"
    _ = try await api.saveAvailableWindows([friday])
    let sent = try #require(await fake.recorder.requests.last?.httpBody)
    let object = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
    #expect(object["action"] as? String == "available-set")
    let first = try #require((object["available"] as? [[String: Any]])?.first)
    #expect(first["start"] as? String == "17:00")
    #expect(first["days"] as? [Int] == [5])
    #expect(first["includeNever"] as? Bool == false)
}

// MARK: Asked for once (#323)

private func asked(_ fake: Fake) async -> [String] {
    await fake.recorder.requests.compactMap { r in
        r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["action"] as? String
    }
}

@Test func whatSeveralAskForAtOnceIsAskedForOnce() async throws {
    var fake = Fake()
    fake.body = #"{"groups":[]}"#
    fake.delay = .milliseconds(50)
    let shared = SharedAnswers()
    let (a, b) = try (client(fake, answers: shared), client(fake, answers: shared))
    async let one = a.groups()
    async let two = b.groups()
    _ = try await (one, two)
    _ = try await a.groups()
    #expect(await asked(fake) == ["list"])
    // Something else is another question, and so is someone else's login.
    _ = try await a.friends()
    _ = try await client(fake, token: "another", answers: shared).groups()
    #expect(await asked(fake) == ["list", "friends", "list"])
}

@Test func aChangeIsFollowedByAFreshAnswer() async throws {
    let fake = Fake()
    let shared = SharedAnswers()
    let api = try client(fake, answers: shared)
    _ = try await api.groups()
    // Reading a group's times changes nothing; a new name does.
    _ = try? await api.pulse()
    _ = try await api.groups()
    #expect(await asked(fake) == ["list", "pulse"])
    _ = try? await api.setDisplayName("Mia")
    _ = try await api.groups()
    #expect(await asked(fake) == ["list", "pulse", "set-name", "list"])
    await shared.forget()
    _ = try await api.groups()
    #expect(await asked(fake).count == 5)
}

@Test func aFailureIsNotKeptForTheNext() async throws {
    var fake = Fake()
    fake.status = 500
    let api = try client(fake)
    _ = try? await api.groups()
    _ = try? await api.groups()
    #expect(await asked(fake) == ["list", "list"])
}
