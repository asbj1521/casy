// Searching an open vote again (#240), searchAgain.ts: the vote's plan as
// Planlæg's (planFromVote) and everyone's answers counted in the search
// (withAnswers). Kept equal by widen.cases.ts.

/// The vote's plan as Planlæg's settings and who it is for.
public struct VotePlan: Codable, Sendable, Equatable {
    public var sched: SchedulerSettings
    public var people: PeopleChoice
}

/// The vote's plan as Planlæg's settings (the reverse of settingsToSearch),
/// laid over `base`: the same meeting or trip, every month from today, and
/// who it is for now, the members added among them and the rest of the
/// group left out.
public func planFromVote(
    _ settings: EventSettings, invited: [String], group: [String], onto base: SchedulerSettings
) -> VotePlan {
    let optional = settings.people?.optional ?? []
    var states: [String: MemberState] = [:]
    for id in group {
        states[id] = !invited.contains(id) ? .out : optional.contains(id) ? .optional : .required
    }
    let people = PeopleChoice(states: states, atLeast: settings.people?.atLeast)
    var s = base
    s.period = nil
    switch settings.kind {
    case .single:
        s.multiDay = false
        s.startHour = settings.startHour ?? s.startHour
        s.durationMinutes = settings.durationMinutes ?? s.durationMinutes
        s.anyTime = settings.anyTime ?? false
        s.startWindow = settings.startWindow
        s.dows = settings.allowedDays ?? [0, 1, 2, 3, 4, 5, 6]
    case .trip:
        s.multiDay = true
        if let shape = settings.shape {
            s.startDow = shape.anchorDow
            s.days = shape.spanDays
        }
    case .vacation:
        s.multiDay = true
        s.startDow = nil
        s.days = settings.days ?? s.days
    }
    return VotePlan(sched: s, people: people)
}

/// Everyone's busy time with their answers to the vote's dates added: a
/// "can't" is that person busy then (never), a "rather not" time they could
/// skip. Those who aren't your friends answer by name while their times have none
/// (Unnamed.swift), so each such person's answers go to one of the unnamed. With more of
/// them than times (one has no calendar), some share: no answer is lost.
public func withAnswers(_ participants: [Participant], _ dates: [CandidateDate]) -> [Participant] {
    let unnamed = participants.filter { isUnnamed($0.profileId) }
    let strangers = Set(unnamed.flatMap { $0.among ?? [] })
    let answering = Set(dates.flatMap(\.answers.keys)).intersection(strangers).sorted()
    func answersOf(_ p: Participant) -> [String] {
        guard let place = unnamed.firstIndex(where: { $0.profileId == p.profileId }) else { return [p.profileId] }
        return answering.enumerated().filter { $0.offset % unnamed.count == place }.map(\.element)
    }
    return participants.map { p in
        let ids = answersOf(p)
        let answered: [BusyInterval] = dates.compactMap { d in
            let answers = ids.compactMap { d.answers[$0] }
            if answers.contains(.declined) { return BusyInterval(start: d.start, end: d.end, priority: .never) }
            if answers.contains(.maybe) { return BusyInterval(start: d.start, end: d.end, priority: .skip) }
            return nil
        }
        guard !answered.isEmpty else { return p }
        var q = p
        q.busy += answered
        return q
    }
}
