/// A group as far as the nudge cares.
public struct NudgeGroup: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var members: Int
    /// People invited who haven't answered, as far as you may know.
    public var invited: Int

    public init(id: String, name: String, members: Int, invited: Int) {
        self.id = id
        self.name = name
        self.members = members
        self.invited = invited
    }
}

/// What the home page leads somebody new on to (#339), one at a time.
public enum HomeStep: Sendable, Equatable, Identifiable {
    case calendar
    case newGroup
    case invite(id: String, name: String)

    public var id: String {
        switch self {
        case .calendar: "calendar"
        case .newGroup: "newGroup"
        case .invite(let id, _): "invite:\(id)"
        }
    }
}

/// The web's `groupNudge` (#210): no group, make one; alone in all of them, invite someone to
/// the first. Nothing while an invitation waits, or once anyone has joined or been invited.
public func groupNudge(_ groups: [NudgeGroup]?, invitations: Int, sent: Set<String>) -> HomeStep? {
    guard let groups, invitations == 0 else { return nil }
    guard let first = groups.first else { return .newGroup }
    if groups.contains(where: { $0.members > 1 || $0.invited > 0 || sent.contains($0.id) }) { return nil }
    return .invite(id: first.id, name: first.name)
}

/// The next step: the calendar first, as no date can be found around somebody without one.
/// Looked at once and left (`calendarSeen`), it comes last, so it never holds up the group.
public func homeStep(
    hasCalendar: Bool, calendarSeen: Bool, groups: [NudgeGroup]?, invitations: Int, sent: Set<String>
) -> HomeStep? {
    if !hasCalendar && !calendarSeen { return .calendar }
    return groupNudge(groups, invitations: invitations, sent: sent) ?? (hasCalendar ? nil : .calendar)
}
