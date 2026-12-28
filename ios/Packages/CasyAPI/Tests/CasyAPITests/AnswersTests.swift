import Foundation
import Testing

import CasyCore
@testable import CasyAPI

// The answers the fake backend gives the browser tests (e2e/apiAnswers.parity.ts).
// Each must read, and write back with nothing lost: a field the web's types
// have and these don't fails here.

private indirect enum Value: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([Value])
    case object([String: Value])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Double.self) {
            self = .number(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([Value].self) {
            self = .array(v)
        } else {
            self = .object(try c.decode([String: Value].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    var withoutNulls: Value {
        switch self {
        case .array(let v): .array(v.map(\.withoutNulls))
        case .object(let v): .object(v.compactMapValues { $0 == .null ? nil : $0.withoutNulls })
        default: self
        }
    }
}

private func data(_ name: String) throws -> Data {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Answers"))
    return try Data(contentsOf: url)
}

@discardableResult
private func readsWithNothingLost<T: Codable>(_ name: String, as type: T.Type) throws -> T {
    let raw = try data(name)
    let decoded = try JSONDecoder().decode(T.self, from: raw)
    let original = try JSONDecoder().decode(Value.self, from: raw).withoutNulls
    let back = try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(decoded))
    #expect(back.withoutNulls == original, "\(name)")
    return decoded
}

@Test func whoAmIReads() throws {
    let me = try readsWithNothingLost("whoami", as: WhoAmI.self)
    #expect(!me.name.isEmpty)
}

@Test func groupsRead() throws {
    let answer = try readsWithNothingLost("groups-list", as: GroupsAnswer.self)
    let groups = try #require(answer.groups)
    #expect(!groups.isEmpty)
    #expect(groups.allSatisfy { !$0.members.isEmpty })
}

@Test func noGroupsRead() throws {
    let answer = try readsWithNothingLost("groups-list-empty", as: GroupsAnswer.self)
    #expect(answer.groups?.isEmpty == true)
}

@Test func invitationsRead() throws {
    try readsWithNothingLost("groups-invitations", as: InvitationsAnswer.self)
}

@Test func myDataReads() throws {
    let mine = try readsWithNothingLost("account-data", as: MyData.self)
    #expect(!mine.calendars.isEmpty)
}

@Test func myDataWithNothingLinkedReads() throws {
    let mine = try readsWithNothingLost("account-data-empty", as: MyData.self)
    #expect(mine.calendars.isEmpty)
}

@Test func adminStatusReads() throws {
    try readsWithNothingLost("admin-status", as: AdminStatus.self)
}

@Test func deletingAnAccountReads() throws {
    try readsWithNothingLost("account-delete", as: NoAnswer.self)
}

@Test func allTheRulesAreReadInOne() throws {
    let all = try JSONDecoder().decode(AllRules.self, from: data("account-rules-all"))
    #expect(!all.town.towns.isEmpty)
}

@Test func pushSettingsRead() throws {
    try readsWithNothingLost("account-push-settings", as: PushSettings.self)
}

@Test func changingAPushKindReads() throws {
    let answer = try readsWithNothingLost("account-push-set", as: PushKindsOff.self)
    #expect(answer.off.contains("deadline_near"))
}

@Test func joiningReadsBothLists() throws {
    let answer = try readsWithNothingLost("groups-accept-invitation", as: JoinedGroup.self)
    #expect(answer.groups?.isEmpty == false)
    #expect(answer.invitations?.contains { $0.groupId == "g-badminton" } == false)
}

@Test func decliningReads() throws {
    let answer = try readsWithNothingLost("groups-decline-invitation", as: InvitationsAnswer.self)
    #expect(answer.invitations?.contains { $0.groupId == "g-badminton" } == false)
}

@Test func blockingTheSenderReads() throws {
    let answer = try readsWithNothingLost("groups-block", as: BlockAnswer.self)
    #expect(answer.blocked.first?.name == "Sara")
    #expect(answer.invitations?.isEmpty == true)
}

@Test func leavingAndDeletingRead() throws {
    let left = try readsWithNothingLost("groups-leave", as: LeftGroup.self)
    #expect(left.outcome == "left")
    #expect(left.groups?.contains { $0.id == "g-running" } == false)
    let deleted = try readsWithNothingLost("groups-delete", as: LeftGroup.self)
    #expect(deleted.outcome == "deleted")
}

@Test func groupChangesAnswerYourGroups() throws {
    for name in ["groups-rename", "groups-describe", "groups-set-prime-dates"] {
        let answer = try readsWithNothingLost(name, as: GroupsAnswer.self)
        #expect(answer.groups?.contains { $0.id == "g-friday" } == true, "\(name)")
    }
}

@Test func aReportAndABlockRead() throws {
    #expect(try readsWithNothingLost("groups-report", as: ReportAnswer.self).reported)
    let blocked = try readsWithNothingLost("groups-block-member", as: BlockAnswer.self)
    #expect(blocked.blocked.first?.profileId == "p-jonas")
}

@Test func aGroupPictureIsALinkOrNone() throws {
    let set = try readsWithNothingLost("pictures-set-group-picture", as: GroupPictureAnswer.self)
    #expect(set.pictureUrl != nil)
    let removed = try readsWithNothingLost("pictures-remove-group-picture", as: GroupPictureAnswer.self)
    #expect(removed.pictureUrl == nil)
}

@Test func invitingReads() throws {
    _ = try readsWithNothingLost("groups-friends", as: FriendsAnswer.self)
    let link = try readsWithNothingLost("groups-invite", as: InviteLink.self)
    #expect(link.url.contains("/join/"))
    let invited = try readsWithNothingLost("groups-invite-members", as: GroupsAnswer.self)
    #expect(invited.groups?.isEmpty == false)
    let made = try readsWithNothingLost("groups-create", as: CreatedGroup.self)
    #expect(made.groups.contains { $0.id == made.createdId })
}

@Test func friendsRead() throws {
    let link = try readsWithNothingLost("groups-friend-link", as: InviteLink.self)
    #expect(link.url.contains("/friend/"))
    _ = try readsWithNothingLost("groups-remove-friend", as: FriendsAnswer.self)
    _ = try readsWithNothingLost("groups-share-withdraw", as: FriendsAnswer.self)
}

@Test func findingPeopleReads() throws {
    let found = try readsWithNothingLost("groups-find-people", as: FoundPeople.self)
    #expect(found.people.map(\.name) == ["Frederik Bak", "Freddie Juul"])
    #expect(found.people.map(\.mutual) == [2, 0])
    #expect(found.people.map(\.share) == [.asked, nil])
    #expect(try readsWithNothingLost("groups-be-found", as: WhoAmI.self).findable == true)
    #expect(try readsWithNothingLost("groups-set-searchable", as: WhoAmI.self).searchable == false)
}

@Test func beingAskedIntoAGroupReads() throws {
    let asks = try readsWithNothingLost("groups-friends-offer", as: FriendsAnswer.self)
    #expect(asks.friends?.first?.group?.name == "Koret")
    #expect(asks.friends?.first?.group?.friends == 2)
    let yes = try readsWithNothingLost("groups-share-answer-group", as: FriendsAnswer.self)
    #expect(yes.joinedId == "g-choir")
    let added = try readsWithNothingLost("groups-list-added", as: GroupsAnswer.self)
    #expect(added.groups?.first?.addedBy?.name == "Jonas")
}

@Test func sharingCalendarsReads() throws {
    let after = try readsWithNothingLost("groups-share-answer", as: FriendsAnswer.self)
    #expect(after.friends?.prefix(3).map(\.share) == [.asked, nil, .on])
    let busy = try readsWithNothingLost("groups-busy-not-shared", as: GroupBusy.self)
    #expect(busy.notShared == ["p-past"])
    #expect(busy.connected["p-past"] == false)
    #expect(busy.busy["p-past"] == [])
}

@Test func friendsTimeWithoutAGroupReads() throws {
    let busy = try readsWithNothingLost("groups-busy-friends", as: GroupBusy.self)
    let you = GroupMember(profileId: "p-mia", name: "Mia", isYou: true)
    let friends = busy.connected.keys.filter { $0 != "p-mia" }.sorted().map {
        GroupMember(profileId: $0, name: $0, isYou: false)
    }
    let people = participantsFrom([you] + friends, busy, now: 1_791_360_000_000, "Europe/Copenhagen")
    // Friends are searched, the others only counted (#334): nothing is known of their time.
    #expect(people.participants.map(\.profileId) == ["p-mia", "p-jonas"])
    #expect(people.waitingFor.isEmpty)
    #expect(people.unnamedWaiting == 1)
    #expect(people.someWaiting)
}

/// Those in a group who aren't your friends (#334) are searched without saying who they are.
@Test func timesWithoutANameRead() throws {
    let busy = try readsWithNothingLost("groups-busy-others", as: GroupBusy.self)
    #expect(busy.notShared == ["p-freja", "p-oliver"])
    #expect(busy.others?.count == 2)
    let members = ["p-mia", "p-freja", "p-oliver"].map {
        GroupMember(profileId: $0, name: $0, isYou: $0 == "p-mia")
    }
    let people = participantsFrom(members, busy, now: 1_791_360_000_000, "Europe/Copenhagen")
    #expect(people.participants.map(\.profileId) == ["p-mia", "unnamed:1", "unnamed:2"])
    #expect(people.participants.map(\.name) == ["p-mia", "", ""])
    #expect(people.participants[1].busy.count >= busy.others?[0].count ?? 0)
    #expect(people.waitingFor.isEmpty)
    #expect(people.unnamedWaiting == 0)
}

/// What a busy time counts as reaches the search (#310): the app left it out before, so a
/// calendar that can be skipped, or never is, counted as any other.
@Test func aBusyTimesPriorityReachesTheSearch() throws {
    let span = #""start":"2026-10-12T08:00:00.000Z","end":"2026-10-12T10:00:00.000Z""#
    let blocks = [#""priority":"skip""#, #""priority":"never""#, #""priority":"maybe""#, #""priority":"later""#, #""category":"work""#]
        .map { "{\(span),\($0)}" }.joined(separator: ",")
    let busy = try JSONDecoder().decode(
        GroupBusy.self, from: Data(#"{"busy":{"p-mia":[\#(blocks)]},"connected":{"p-mia":true},"truncated":false}"#.utf8))
    let people = participantsFrom(
        [GroupMember(profileId: "p-mia", name: "Mia", isYou: true)], busy, now: 1_791_360_000_000, "Europe/Copenhagen")
    let read = people.participants[0].busy.filter { $0.holiday != true }
    #expect(read.map(\.priority) == [.skip, .never, .maybe, nil, nil])
    #expect(read.last?.category == .work)
}

@Test func aFriendLinkSaysWhatItIsAbout() throws {
    let link = try readsWithNothingLost("groups-preview-friend", as: FriendPreview.self)
    #expect(link.shares == true)
}

@Test func dineDataActionsRead() throws {
    _ = try readsWithNothingLost("account-ai-consent", as: Outcome.self)
    _ = try readsWithNothingLost("groups-blocked", as: BlockedAnswer.self)
    _ = try readsWithNothingLost("groups-unblock", as: BlockedAnswer.self)
    // The export is handed on whole: every field comes back out.
    let export = try readsWithNothingLost("account-export", as: JSONValue.self)
    guard case .object(let fields) = export else { Issue.record("not an object"); return }
    #expect(fields["account"] != nil)
}

@Test func theAdminOverviewReads() throws {
    let overview = try readsWithNothingLost("admin-overview", as: AdminOverview.self)
    #expect(overview.users.count == 2)
}

@Test func adminActionsRead() throws {
    _ = try readsWithNothingLost("admin-delete-group", as: Outcome.self)
    _ = try readsWithNothingLost("admin-remove-member", as: Outcome.self)
    _ = try readsWithNothingLost("admin-delete-user", as: AdminDeleted.self)
    _ = try readsWithNothingLost("admin-sync-user", as: AdminUserSync.self)
    _ = try readsWithNothingLost("admin-report-handled", as: Outcome.self)
    _ = try readsWithNothingLost("admin-remove-avatar", as: Outcome.self)
    _ = try readsWithNothingLost("admin-remove-group-picture", as: Outcome.self)
    _ = try readsWithNothingLost("admin-push-test", as: PushTestAnswer.self)
    _ = try readsWithNothingLost("admin-sync-connection", as: AdminConnectionSync.self)
    #expect(try readsWithNothingLost("admin-wake-phones", as: AdminWoken.self) == AdminWoken(woken: 0, refused: 0, cannot: 0))
    #expect(try readsWithNothingLost("admin-set-ai-tester", as: AdminTesterAnswer.self).tester)
}

@Test func adminReviewsRead() throws {
    let reports = try readsWithNothingLost("admin-reports", as: AdminReports.self).reports
    #expect(reports.map(\.kind) == ["group", "member"])
    #expect(reports[1].content.memberId == "p-kim")
}

@Test func eventsRead() throws {
    let events = try readsWithNothingLost("events-list", as: EventsAnswer.self).events
    #expect(events.count == 7)
    #expect(events.first { $0.id == "ev-boardgames" }?.mode == .vote)
    #expect(try readsWithNothingLost("events-list-empty", as: EventsAnswer.self).events.isEmpty)
    _ = try readsWithNothingLost("events-cancel", as: EventsAnswer.self)
    _ = try readsWithNothingLost("events-leave", as: EventsAnswer.self)
    #expect(try readsWithNothingLost("events-answer", as: AnswerOutcome.self).outcome == "answered")
    _ = try readsWithNothingLost("events-settle", as: EventsAnswer.self)
    _ = try readsWithNothingLost("events-deadline", as: EventsAnswer.self)
    _ = try readsWithNothingLost("events-remind", as: RemindAnswer.self)
}

@Test func calendarsRead() throws {
    let connections = try readsWithNothingLost("calendar-status", as: CalendarConnections.self).connections ?? []
    #expect(!connections.isEmpty)
    #expect(try readsWithNothingLost("calendar-primary", as: PrimaryAnswer.self).primary?.calendarId == "cal-private")
    #expect(try readsWithNothingLost("calendar-primary-set", as: PrimaryAnswer.self).primary?.calendarId == "cal-work")
    let added = try readsWithNothingLost("events-add-to-calendar", as: EventsAnswer.self).events
    #expect(added.first { $0.id == "ev-run" }?.myCalendar?.state == "added")
    #expect(try readsWithNothingLost("events-ics", as: EventFile.self).filename == "casy.ics")
    let busy = try readsWithNothingLost("calendar-busy", as: OverviewData.self)
    #expect(!busy.calendars.isEmpty && !busy.blocks.isEmpty)
}

@Test func calendarChangesRead() throws {
    #expect(try readsWithNothingLost("calendar-primary-clear", as: PrimaryAnswer.self).primary == nil)
    #expect(try readsWithNothingLost("calendar-primary-auto-add", as: PrimaryAnswer.self).primary?.autoAdd == true)
    _ = try readsWithNothingLost("calendar-set-purpose", as: Ignored.self)
    _ = try readsWithNothingLost("calendar-disconnect", as: Ignored.self)
    #expect(try readsWithNothingLost("calendar-add-ics", as: LinkAdded.self).label == "Skema")
    let apple = try readsWithNothingLost("calendar-add-apple", as: AppleConnected.self)
    #expect(apple.label == "mia@icloud.com" && apple.calendars == 1)
    #expect(try readsWithNothingLost("calendar-sync", as: SyncAnswer.self).results.allSatisfy(\.ok))
}

@Test func aCalendarChangeIsSentWithTheKeysTheServerReads() throws {
    func body(_ change: CalendarChange) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(change)) as? [String: Any] ?? [:]
    }
    #expect(try body(.purpose(nil)).keys.sorted() == ["purpose"])
    #expect(try body(.purpose(nil))["purpose"] is NSNull)
    #expect(try body(.purpose("work", categoryName: "Fodbold"))["categoryName"] as? String == "Fodbold")
    #expect(try body(.name(nil))["name"] is NSNull)
    #expect(try body(.included(false))["included"] as? Bool == false)
}

@Test func builtRulesAreReadWithEveryTest() throws {
    let proposal = try readsWithNothingLost("rules-ai-built", as: RulesProposal.self)
    let rule = try #require(proposal.built?.first)
    #expect(rule.tests.compactMap { rule.rule[$0]?.fact } == ["group", "weekday", "month", "clock", "member"])
    #expect(rule.rule.any[0][1][numbers: "days"] == [5] && rule.rule.except[0][0][strings: "people"] == ["p-freja"])
    #expect(proposal.alternatives?.isEmpty == true && rule.next.count == 3)
    let choice = try readsWithNothingLost("rules-ai-choice", as: RulesProposal.self)
    #expect(choice.alternatives?.count == 2 && choice.doubt?.group == "Løbeklubben")
}

/// A period told without its days, and the rule that asks about it (#293).
@Test func periodsRead() throws {
    let proposal = try readsWithNothingLost("rules-ai-states", as: RulesProposal.self)
    let state = try #require(proposal.states?.first)
    #expect(state.state.when.isEmpty && state.next.isEmpty && state.used)
    #expect(proposal.built?.first?.depends == "days")
    #expect(proposal.built?.first?.rule.any[0][0]["state"] == state.id)
}

/// What a newer rule holds that this app doesn't know survives being read and saved.
@Test func anUnknownTestIsKeptAsItCame() throws {
    let sent = Data(
        #"{"id":"a","effect":"warn","ask":{"x":1},"any":[[{"fact":"sun","least":0.5,"not":true}]],"except":[]}"#.utf8)
    let rule = try JSONDecoder().decode(BuiltRule.self, from: sent)
    #expect(rule.any[0][0].not && rule.any[0][0].fact == "sun")
    let back = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(rule))
    #expect(try back == JSONDecoder().decode(JSONValue.self, from: sent))
}

@Test func proposedRulesRead() throws {
    let proposal = try readsWithNothingLost("rules-ai", as: RulesProposal.self)
    #expect(proposal.rules.map(\.kind) == [.notBefore, .perWeek])
    #expect(proposal.windows.first?.start == "17:00" && proposal.left == 29)
}

@Test func reasonsRead() throws {
    let proposal = try readsWithNothingLost("reason-ai", as: ReasonProposal.self)
    #expect(proposal.reason.kind == "work" && proposal.rules.map(\.kind) == [.quiet])
    let events = try readsWithNothingLost("events-reason", as: EventsAnswer.self).events
    #expect(events.compactMap(\.reasons).flatMap { $0 }.map(\.line) == ["Vi flytter den dag"])
}

@Test func entriesRead() throws {
    let proposal = try readsWithNothingLost("entries-ai", as: EntriesProposal.self)
    #expect(proposal.entries.first?.label == "Rejse" && proposal.left == 29)
    let saved = try readsWithNothingLost("calendar-entries-add", as: EntriesAnswer.self).entries
    #expect(saved.first?.entry.allDay == true)
}

/// Blind date (#311): asked, answered (what never comes back), on without you, and its event.
@Test func blindDatesRead() throws {
    let asked = try #require(try readsWithNothingLost("blind-asking", as: BlindDatesAnswer.self).blindDates.first)
    #expect(asked.state == .asking && asked.answered == false && asked.everyone == true)
    #expect(asked.people?.last?.isYou == true)
    #expect(try readsWithNothingLost("blind-answer", as: BlindDatesAnswer.self).blindDates.first?.answered == true)
    let on = try #require(try readsWithNothingLost("blind-on", as: BlindDatesAnswer.self).blindDates.first)
    #expect(on.state == .on && on.going == 2 && on.people == nil)
    let events = try readsWithNothingLost("events-edit-blind", as: EventsAnswer.self)
    #expect(events.events.first { $0.blind != nil }?.blind?.named == true)
}

/// Asked to an event whose date is set (#342): its screen drawn from the question, and those
/// asked beside the ones who are on it.
@Test func eventAsksRead() throws {
    let ask = try #require(try readsWithNothingLost("event-asks", as: EventAsksAnswer.self).asks.first)
    #expect(ask.askedBy == "Sara" && ask.event.status == .scheduled && ask.event.currentDate?.start == ask.start)
    #expect(ask.event.invitees.allSatisfy { $0.response == .accepted && !$0.isYou })
    let events = try readsWithNothingLost("events-ask-in", as: EventsAnswer.self).events
    let event = try #require(events.first { $0.asked?.isEmpty == false })
    let emil = GroupMember(profileId: "p-emil", name: "Emil", isYou: false)
    let ida = GroupMember(profileId: "p-ida", name: "Ida", isYou: false)
    #expect(canBeAsked(event, [emil, ida]).map(\.name) == ["Ida"])
    #expect(askedPeople(event, [emil, ida]).map(\.name) == ["Emil"])
}
