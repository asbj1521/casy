import Foundation

/// Who you are, your groups, your friends and your invitations are asked for by several
/// parts of the app at the same moment as it opens: asked for once, the others are given
/// the same answer (#323). Good for a few seconds, and never past a change.
public actor SharedAnswers {
    public static let shared = SharedAnswers()

    typealias Answer = (Data, URLResponse)

    private let keep: Duration
    private var asked: [String: (task: Task<Answer, any Error>, at: ContinuousClock.Instant)] = [:]

    public init(keep: Duration = .seconds(10)) { self.keep = keep }

    /// The groups function's reads that are shared.
    private static let shares: Set = ["whoami", "list", "friends", "invitations"]
    /// The calls that change none of them. Any other call to these functions may, so it is
    /// followed by a fresh answer: a new action is safe without being added here.
    private static let changesNothing: [String: Set<String>] = [
        "groups": [
            "pulse", "busy", "refresh", "blocked", "preview", "preview-friend", "friend-link", "report",
        ],
        "account": [
            "data", "rules-all", "built", "built-say", "states", "states-say", "rule-asks", "rule-times",
            "push-settings", "push-set", "push-register", "push-unregister", "corrections",
        ],
        "admin": ["status", "overview", "reports", "corrections"],
        "pictures": [],
    ]

    /// `ask`, or the answer someone else just got to the very same question.
    func answer(
        _ name: String, _ request: URLRequest, _ ask: @escaping @Sendable () async throws -> Answer
    ) async throws -> Answer {
        let action = Self.action(request)
        if name == "groups", let action, Self.shares.contains(action) { return try await share(request, action, ask) }
        guard let harmless = Self.changesNothing[name], !harmless.contains(action ?? "") else { return try await ask() }
        // Forgotten before and after: one read meanwhile may be from before the change.
        forget()
        defer { forget() }
        return try await ask()
    }

    /// Someone else changed something (the live pulse), or the caller wants it as it is now.
    public func forget() { asked = [:] }

    private func share(
        _ request: URLRequest, _ action: String, _ ask: @escaping @Sendable () async throws -> Answer
    ) async throws -> Answer {
        // The login and the language are part of the question.
        let key = [action, request.url?.absoluteString ?? "", request.value(forHTTPHeaderField: "Authorization") ?? ""]
            .joined(separator: " ")
        if let known = asked[key], .now - known.at < keep { return try await known.task.value }
        let task = Task { try await ask() }
        let at = ContinuousClock.now
        asked[key] = (task, at)
        do {
            let answer = try await task.value
            if !(200..<300).contains((answer.1 as? HTTPURLResponse)?.statusCode ?? 0) { drop(key, at) }
            return answer
        } catch {
            drop(key, at)
            throw error
        }
    }

    /// A failure isn't kept: whoever asks next tries for themself.
    private func drop(_ key: String, _ at: ContinuousClock.Instant) {
        if asked[key]?.at == at { asked[key] = nil }
    }

    private static func action(_ request: URLRequest) -> String? {
        struct Asked: Decodable { let action: String? }
        return request.httpBody.flatMap { try? JSONDecoder().decode(Asked.self, from: $0) }?.action
    }
}
