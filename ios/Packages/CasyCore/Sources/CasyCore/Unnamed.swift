import Foundation

// People in a group who aren't your friends (unnamed.ts, #334): the server sends when they
// are busy without saying whose it is. They count in every search like anyone else, and are
// never shown: no calendar on the pile, no warning about their morning, and no name. An
// empty name is written as "1 other" (nameList).

private let unnamedPrefix = "unnamed:"

public func isUnnamed(_ profileId: String) -> Bool { profileId.hasPrefix(unnamedPrefix) }

/// A participant for each list of times that came without a name. `among` is everyone in the
/// group whose time you can't see: one of them is whose it is.
public func unnamedPeople(_ others: [[BusyInterval]], among: [String]) -> [Participant] {
    others.enumerated().map { i, busy in
        Participant(profileId: "\(unnamedPrefix)\(i + 1)", name: "", busy: busy, among: among)
    }
}
