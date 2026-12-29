import AppIntents
import CasyCore
import CasyUI

/// A question answered on the widget itself (#345). In both targets: the widget draws the
/// button, and iOS runs it in the app, started in the background for it, so the login stays
/// there (`allowedExecutionTargets`; before iOS 27 `ForegroundContinuableIntent` says so).
/// Never a `LiveActivityIntent`, which runs there too: iOS waits three seconds for an activity
/// after each, and until then neither redraws the widget nor takes another press.
/// The app answers as for a notification's button (`PushAnswers`).
struct AnswerVote: AppIntent {
    static let title: LocalizedStringResource = "answer.title"
    static let isDiscoverable = false
    /// The phone unlocked first, so nobody else can answer.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    /// Set by the app as it starts; the widget has none.
    @MainActor static var send: (@MainActor @Sendable (_ button: String, _ carried: [String: String]) async -> Void)?

    @Parameter(title: "answer.title") var button: String
    @Parameter(title: "answer.title") var kind: String
    @Parameter(title: "answer.title") var who: String
    @Parameter(title: "answer.title") var id: String
    @Parameter(title: "answer.title") var date: String?
    @Parameter(title: "answer.title") var name: String

    init() {}

    init(_ button: PushButton, _ carried: [String: String], name: String) {
        self.button = button.rawValue
        kind = carried["kind"] ?? ""
        who = carried["who"] ?? ""
        id = carried["event"] ?? carried["blind"] ?? ""
        date = carried["date"]
        self.name = name
    }

    func perform() async throws -> some IntentResult {
        var carried = ["kind": kind, "who": who, "id": id, "name": name]
        carried["date"] = date
        await Self.send?(button, carried)
        return .result()
    }
}

@available(iOSApplicationExtension, unavailable)
extension AnswerVote: ForegroundContinuableIntent {}

/// The words the app's own screens have for the same answer.
func answerWords(_ kind: PushKind, _ button: PushButton) -> String {
    switch (kind, button) {
    case (.ready, _): CasyStrings.pushAnswerSend
    case (.clash, _): CasyStrings.joiningKeep
    case (.blind, .yes): CasyStrings.blindYes
    case (.ask, .yes): CasyStrings.blindJoinYes
    case (.blind, _), (.ask, _): CasyStrings.blindNo
    case (.vote, .yes): CasyStrings.voteCan
    case (.vote, .maybe): CasyStrings.voteRather
    case (.vote, .no): CasyStrings.voteCant
    }
}
