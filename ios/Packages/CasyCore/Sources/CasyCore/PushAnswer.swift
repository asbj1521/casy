// What pressing a notification's button answers (#344). The server says in the
// notification what may be answered and whose it is (_shared/apns.ts's
// PushAnswer); the button says how. Only the two together make an answer.

import Foundation

/// The buttons a notification can have, by the name the server sends as its category.
public enum PushKind: String, CaseIterable, Sendable {
    /// One date of a vote: can, rather not, can't.
    case vote
    /// Your rule has a yes ready for every date (#299).
    case ready
    /// "Skal I ses fredag?" (#311)
    case blind
    /// Asked to an event whose date is set (#342).
    case ask
    /// Something new at the same time as an event (#343).
    case clash

    /// In the order iOS shows them: yes first, as a double tap on Apple Watch presses the first.
    public var buttons: [PushButton] {
        switch self {
        case .vote: [.yes, .maybe, .no]
        case .ready, .clash: [.yes]
        case .blind, .ask: [.yes, .no]
        }
    }
}

public enum PushButton: String, CaseIterable, Sendable {
    case yes, maybe, no
}

/// An answer to send.
public struct PushAnswer: Equatable, Sendable {
    public enum What: Equatable, Sendable {
        /// The same answer to each of these dates.
        case dates(event: String, [String], PushButton)
        case blind(String, yes: Bool)
        case ask(event: String, yes: Bool)
        case keep(event: String)
    }

    public var what: What
    /// Whose notification it was: nobody else signed in on the phone since may answer it.
    public var who: String

    /// Nil when the button or what the notification carries makes no sense: nothing is
    /// guessed at, as an answer is seen by others.
    public init?(button: String, carried: [String: Any]) {
        guard let button = PushButton(rawValue: button),
            let kind = (carried["kind"] as? String).flatMap(PushKind.init(rawValue:)), kind.buttons.contains(button),
            let who = carried["who"] as? String, !who.isEmpty
        else { return nil }
        let event = (carried["event"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        switch kind {
        case .vote, .ready:
            guard let event, let dates = carried["dates"] as? [String], !dates.isEmpty,
                kind == .ready || dates.count == 1
            else { return nil }
            what = .dates(event: event, dates, button)
        case .blind:
            guard let blind = carried["blind"] as? String, !blind.isEmpty else { return nil }
            what = .blind(blind, yes: button == .yes)
        case .ask:
            guard let event else { return nil }
            what = .ask(event: event, yes: button == .yes)
        case .clash:
            guard let event else { return nil }
            what = .keep(event: event)
        }
        self.who = who
    }
}
