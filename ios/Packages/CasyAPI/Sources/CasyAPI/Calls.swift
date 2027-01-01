// The calls the first native screens need: the same functions and actions the
// web's src/api makes. `errorMessage` is the screen's own fallback.

import CasyCore
import Foundation

private struct RulesSet: Encodable, Sendable {
    let action: String
    let rules: PersonalRules

    private enum CodingKeys: String, CodingKey { case action }

    /// `{ action, rules: [...] }`: the list's own encoding puts the rules key.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(action, forKey: .action)
        try rules.encode(to: encoder)
    }
}

private struct WindowsSet: Encodable, Sendable {
    let action = "available-set"
    let available: [AvailableWindow]
}

private struct BuiltSet: Encodable, Sendable {
    /// "built-set" keeps them, "built-say" only says them.
    let action: String
    let built: [BuiltRule]
    /// Periods not kept yet that the rules ask about (#293).
    var states: [RuleState]?
}

private struct TownSet: Encodable, Sendable {
    let action = "town-set"
    let town: String?

    private enum CodingKeys: String, CodingKey { case action, town }

    /// None is sent as null, not left out.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(action, forKey: .action)
        try c.encode(town, forKey: .town)
    }
}

private struct WinterWeekSet: Encodable, Sendable {
    let action = "winter-week-set"
    let week: Int
}

private struct TravelBySet: Encodable, Sendable {
    let action = "travel-by-set"
    let by: String
}

private struct RuleAsks: Decodable, Sendable {
    let asks: [RuleAsk]
}

private struct RuleAsksCall: Encodable, Sendable {
    let action = "rule-asks"
    /// This app can tell which time is a thing's alone (#299).
    let alone = true
}

private struct RuleTimesSet: Encodable, Sendable {
    let action = "rule-times"
    let times: [RuleTimes]
}

private struct StatesSet: Encodable, Sendable {
    /// "states-set" keeps them, "states-say" only says them.
    let action: String
    let states: [RuleState]
}

private struct Action: Encodable, Sendable {
    let action: String
}

/// The groups, hidden ones too (#285): the app keeps them out of Grupper itself.
private struct ListGroups: Encodable, Sendable {
    let action = "list"
    let withHidden = true
}

private struct PlanWith: Encodable, Sendable {
    let action = "plan-with"
    let profileIds: [String]
}

private struct GroupBusyAsk: Encodable, Sendable {
    let action = "busy"
    let groupId: String
    let from: String
    let to: String
    let plan: SentPlan?
    let maybe: Bool?
}

/// What is being planned (#295), for the members' rules that ask: "dinner only
/// at weekends". Sent as the event would be.
public struct SentPlan: Encodable, Sendable, Equatable {
    public var title: String
    public var place: String
    public var note: String
    public var settings: EventSettings

    public init(title: String, place: String, note: String, settings: EventSettings) {
        self.title = title
        self.place = place
        self.note = note
        self.settings = settings
    }
}

private struct GroupRefreshAsk: Encodable, Sendable {
    let action = "refresh"
    let groupId: String
    let freshForSeconds: Int
}

/// The same two about friends who share calendars with you, in no group together (#306).
private struct FriendsBusyAsk: Encodable, Sendable {
    let action = "busy"
    let profileIds: [String]
    let from: String
    let to: String
}

private struct FriendsRefreshAsk: Encodable, Sendable {
    let action = "refresh"
    let profileIds: [String]
    let freshForSeconds: Int
}

private struct ConfirmedAction: Encodable, Sendable {
    let action: String
    let confirm: Bool
}

private struct PushSet: Encodable, Sendable {
    let action = "push-set"
    let kind: String
    let on: Bool
}

private struct PushToken: Encodable, Sendable {
    let action: String
    let token: String
    let lang: String?
    /// This app has the page a blind date (#311) opens, so its phone may be told of one.
    var blind: Bool?
    /// And the one that asks you to an event whose date is set (#342).
    var asks: Bool?
}

private struct AppleToken: Encodable, Sendable {
    let action = "apple-token"
    let code: String
}

private struct SetName: Encodable, Sendable {
    let action = "set-name"
    let name: String
}

private struct GroupAction: Encodable, Sendable {
    let action: String
    let groupId: String
}

private struct TokenAction: Encodable, Sendable {
    let action: String
    let token: String
}

private struct AddFriend: Encodable, Sendable {
    let action = "add-friend"
    let token: String
    /// The page asked about calendars too, and this was the yes to it (#306).
    let share: Bool
}

private struct RenameGroup: Encodable, Sendable {
    let action = "rename"
    let groupId: String
    let name: String
}

private struct DescribeGroup: Encodable, Sendable {
    let action = "describe"
    let groupId: String
    let description: String
}

private struct SetGroupTimeZone: Encodable, Sendable {
    let action = "set-time-zone"
    let groupId: String
    let timeZone: String
}

private struct SetSearchable: Encodable, Sendable {
    let action = "set-searchable"
    let on: Bool
}

private struct SetPrimeDates: Encodable, Sendable {
    let action = "set-prime-dates"
    let groupId: String
    let on: Bool
}

private struct SetGroupPicture: Encodable, Sendable {
    let action = "set-group-picture"
    let groupId: String
    let image: String
}

private struct BlockMember: Encodable, Sendable {
    let action = "block"
    let profileId: String
}

/// What a report is about: the group, or a member of it (#142).
public enum ReportTarget: Sendable, Equatable {
    case group(groupId: String)
    case member(groupId: String, memberId: String)
    /// Someone who asks to be friends (#334), with no group between you.
    case person(id: String)
    case event(groupId: String, eventId: String)
}

private struct Report: Encodable, Sendable {
    let action = "report"
    let kind: String
    let groupId: String?
    let memberId: String?
    let eventId: String?
    let reason: String
    let note: String

    init(_ target: ReportTarget, reason: String, note: String) {
        switch target {
        case .person(let id):
            kind = "member"
            groupId = nil
            memberId = id
            eventId = nil
        case .group(let groupId):
            kind = "group"
            self.groupId = groupId
            memberId = nil
            eventId = nil
        case .member(let groupId, let memberId):
            kind = "member"
            self.groupId = groupId
            self.memberId = memberId
            eventId = nil
        case .event(let groupId, let eventId):
            kind = "event"
            self.groupId = groupId
            memberId = nil
            self.eventId = eventId
        }
        self.reason = reason
        self.note = note
    }
}

private struct MakeInvite: Encodable, Sendable {
    let action = "invite"
    let groupId: String
    /// The link opens the app when it has it (#277).
    let app = true
}

private struct InviteMembers: Encodable, Sendable {
    let action = "invite-members"
    let groupId: String
    let profileIds: [String]
    let emails: [String]
}

private struct CreateGroup: Encodable, Sendable {
    let action = "create"
    let name: String
    let description: String?
}

private struct FriendLink: Encodable, Sendable {
    let action = "friend-link"
    /// The link opens the app when it has it (#277).
    let app = true
    /// The sheet that makes it says a yes shares calendars too (#306).
    let share = true
}

private struct FindPeople: Encodable, Sendable {
    let action = "find-people"
    let query: String
}

private struct ShareAsk: Encodable, Sendable {
    let action = "share-ask"
    let profileId: String
    let groupId: String?
}

private struct ShareAnswer: Encodable, Sendable {
    let action = "share-answer"
    let profileId: String
    let yes: Bool
    let groupId: String?
}

private struct ShareWithdraw: Encodable, Sendable {
    let action = "share-withdraw"
    let profileId: String
}

private struct ShareStop: Encodable, Sendable {
    let action = "share-stop"
    let profileId: String
}

private struct RemoveFriend: Encodable, Sendable {
    let action = "remove-friend"
    let profileId: String
}

private struct Consent: Encodable, Sendable {
    let action = "ai-consent"
    let on: Bool
    let version: Int
}

private struct Unblock: Encodable, Sendable {
    let action = "unblock"
    let profileId: String
}

private struct AdminGroup: Encodable, Sendable {
    let action: String
    let groupId: String
}

private struct AdminMember: Encodable, Sendable {
    let action = "removeMember"
    let groupId: String
    let profileId: String
}

private struct AdminUser: Encodable, Sendable {
    let action = "deleteUser"
    let profileId: String
}

private struct EventAction: Encodable, Sendable {
    let action: String
    let proposalId: String
}

/// Members of its group asked to an event whose date is set (#342).
private struct AskInto: Encodable, Sendable {
    let action = "ask-in"
    let proposalId: String
    let members: [String]
}

private struct AnswerAsk: Encodable, Sendable {
    let action = "ask-answer"
    let proposalId: String
    let yes: Bool
}

/// An agreed event for one's calendar: the one picked for it alone (#338), nil for the primary one.
private struct AddEvent: Encodable, Sendable {
    let action = "add-to-calendar"
    let proposalId: String
    let calendarId: String?
}

/// Where an event is and a note (#340); a blind date's name too (#311), nil for any other.
private struct EventDetails: Encodable, Sendable {
    let action = "edit"
    let proposalId: String
    let title: String?
    let place: String
    let note: String
}

private struct BlindAnswer: Encodable, Sendable {
    let action: String
    let id: String
    let yes: Bool
}

private struct EventChoice: Encodable, Sendable {
    let action = "choose"
    let proposalId: String
    let dateId: String
}

private struct EventDeadline: Encodable, Sendable {
    let action = "deadline"
    let proposalId: String
    let answerDays: Int?

    // `null` sent as such: no deadline at all.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(action, forKey: .action)
        try c.encode(proposalId, forKey: .proposalId)
        try c.encode(answerDays, forKey: .answerDays)
    }

    private enum CodingKeys: String, CodingKey { case action, proposalId, answerDays }
}

private struct EventAnswer: Encodable, Sendable {
    let action = "answer"
    let proposalId: String
    let dateId: String
    let response: EventResponse
}

private struct GiveReason: Encodable, Sendable {
    let action = "reason"
    let proposalId: String
    let kind: String
    let line: String?
}

private struct RuleAnswer: Encodable, Sendable {
    let dateId: String
    let question: String
    let yes: Bool?

    private enum Keys: String, CodingKey { case action, dateId, question, yes }

    /// `yes` always goes, as null to take it back.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode("rule-answer", forKey: .action)
        try c.encode(dateId, forKey: .dateId)
        try c.encode(question, forKey: .question)
        try c.encode(yes, forKey: .yes)
    }
}

private struct SetPrimary: Encodable, Sendable {
    let action = "set"
    let calendarId: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(action, forKey: .action)
        // Null clears the choice, so it is written out.
        try c.encode(calendarId, forKey: .calendarId)
    }

    enum CodingKeys: String, CodingKey { case action, calendarId }
}

private struct AutoAdd: Encodable, Sendable {
    let action = "auto-add"
    let autoAdd: Bool
}

/// One change to one calendar: its id with the change's own keys.
private struct EventLevelUpdate: Encodable, Sendable {
    let action = "event-priority"
    let calendarId, start, end, level: String
}

private struct CalendarUpdate: Encodable, Sendable {
    let calendarId: String
    let change: CalendarChange

    func encode(to encoder: Encoder) throws {
        try change.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(calendarId, forKey: .calendarId)
    }

    enum CodingKeys: String, CodingKey { case calendarId }
}

private struct AddLink: Encodable, Sendable {
    let url: String
    let name: String
}

private struct AddApple: Encodable, Sendable {
    let username: String
    let password: String
}

private struct Disconnect: Encodable, Sendable {
    let connectionId: String
}

private struct Empty: Encodable, Sendable {}

private struct PlanWithAi: Encodable, Sendable {
    let text: String
    let earlier: [String]
    let current: PlanSettings?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encode(earlier, forKey: .earlier)
        // A first description sends null: there are no settings so far.
        try c.encode(current, forKey: .current)
    }

    enum CodingKeys: String, CodingKey { case text, earlier, current }
}

/// plan-ai's answer: the plan, and the AI answers left today.
public struct PlanAnswer: Decodable, Sendable {
    public var plan: AiPlan
    public var left: Int
}

/// The event as sent to be profiled (#113): what was typed, and its planned timing.
public struct EventToProfile: Codable, Sendable, Equatable {
    public var title: String
    public var place: String
    public var note: String
    /// "meeting", "trip" or "holiday".
    public var kind: String
    public var startMinute: Int
    public var minutes: Int
    public var days: Int

    /// The web's profileInput.
    public init(_ settings: EventSettings, title: String, place: String, note: String) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.place = place.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if settings.kind == .single {
            kind = "meeting"
            startMinute =
                settings.startWindow.map { Int($0.from) }
                ?? (settings.anyTime == true ? -1 : Int(((settings.startHour ?? 0) * 60).rounded()))
            minutes = settings.durationMinutes ?? 0
            days = 1
        } else {
            kind = settings.kind == .trip ? "trip" : "holiday"
            startMinute = -1
            minutes = 0
            days = settings.kind == .trip ? (settings.shape?.spanDays ?? 0) : (settings.days ?? 0)
        }
    }
}

private struct ProfileEvent: Encodable, Sendable {
    let event: EventToProfile
}

private struct ProfileAnswer: Decodable, Sendable {
    let profile: EventImpact
}

/// Any JSON, as Foundation reads it: for a plan read strictly by readShortcutPlan.
struct AnyJSON: Decodable, @unchecked Sendable {
    let value: Any

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            value = NSNull()
        } else if let v = try? c.decode(Bool.self) {
            value = v
        } else if let v = try? c.decode(Double.self) {
            value = v
        } else if let v = try? c.decode(String.self) {
            value = v
        } else if let v = try? c.decode([AnyJSON].self) {
            value = v.map(\.value)
        } else {
            value = try c.decode([String: AnyJSON].self).mapValues(\.value)
        }
    }
}

/// A saved plan (#175): its name, its plan, and its picture.
public struct Shortcut: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var plan: ShortcutPlan
    public var pictureUrl: String?

    public init(id: String, name: String, plan: ShortcutPlan, pictureUrl: String?) {
        self.id = id
        self.name = name
        self.plan = plan
        self.pictureUrl = pictureUrl
    }
}

private struct StoredShortcut: Decodable, Sendable {
    let id: String
    let name: String
    let plan: AnyJSON
    let pictureUrl: String?
}

private struct PresetsAnswer: Decodable, Sendable {
    let presets: [StoredShortcut]?
    let savedId: String?
}

/// Missing settings take the first meeting time of the defaults, the same every time.
private let shortcutBase = SchedulerSettings(
    multiDay: false, startHour: 18, durationMinutes: 180, dows: allDows, anyTime: false, startWindow: nil, days: 3,
    startDow: 5, period: nil)

private func readAll(_ stored: [StoredShortcut]?) -> [Shortcut] {
    (stored ?? []).compactMap { s in
        readShortcutPlan(s.plan.value, base: shortcutBase).map {
            Shortcut(id: s.id, name: s.name, plan: $0, pictureUrl: s.pictureUrl)
        }
    }
}

private struct PresetAction: Encodable, Sendable {
    let action: String
    let id: String?
}

private struct SavePreset: Encodable, Sendable {
    let id: String?
    let name: String
    let plan: ShortcutPlan
    /// A JPEG (base64), "" to take it off, nil to keep the one it has.
    let picture: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode("save", forKey: .action)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(plan, forKey: .plan)
        if let picture {
            if picture.isEmpty { try c.encodeNil(forKey: .picture) } else { try c.encode(picture, forKey: .picture) }
        }
    }

    enum CodingKeys: String, CodingKey { case action, id, name, plan, picture }
}

/// A date sent in a vote, with the suggester's own answer (#101).
public struct SentDate: Codable, Sendable, Equatable {
    public var start: String
    public var end: String
    public var answer: String?

    public init(start: String, end: String, answer: String? = "accepted") {
        self.start = start
        self.end = end
        self.answer = answer
    }
}

/// A vote searched again (#240): its new dates, the members added.
private struct SearchVoteAgain: Encodable, Sendable {
    let action = "search-again"
    let proposalId: String
    let add: [String]
    let settings: EventSettings
    let dates: [SentDate]
}

private struct SuggestEvent: Encodable, Sendable {
    let action = "suggest"
    let groupId: String
    let title: String
    let settings: EventSettings
    let dates: [SentDate]
    let place: String
    let note: String
    let answerDays: Int?
    let impact: EventImpact?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(impact, forKey: .impact)
        try c.encode(action, forKey: .action)
        try c.encode(groupId, forKey: .groupId)
        try c.encode(title, forKey: .title)
        try c.encode(settings, forKey: .settings)
        try c.encode(dates, forKey: .dates)
        try c.encode(place, forKey: .place)
        try c.encode(note, forKey: .note)
        // No deadline is said as null (#179).
        try c.encode(answerDays, forKey: .answerDays)
    }

    enum CodingKeys: String, CodingKey { case action, groupId, title, settings, dates, place, note, answerDays, impact }
}

/// The events after a vote is sent, and the new one's id.
public struct SuggestAnswer: Decodable, Sendable {
    public var events: [SuggestedEvent]
    public var createdId: String
}

private struct RankDates: Encodable, Sendable {
    let action = "rank-dates"
    let groupId: String
    let settings: EventSettings
    let profile: EventImpact?
    let dates: [SentDate]
    let plan: SentPlan?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(action, forKey: .action)
        try c.encode(groupId, forKey: .groupId)
        try c.encode(settings, forKey: .settings)
        try c.encode(profile, forKey: .profile)
        try c.encode(dates, forKey: .dates)
        try c.encodeIfPresent(plan, forKey: .plan)
    }

    enum CodingKeys: String, CodingKey { case action, groupId, settings, profile, dates, plan }
}

/// How well each date suits the group (#119), in the order asked, and how many members shared anything.
public struct DateScores: Decodable, Sendable {
    public var scores: [Double]
    public var counted: Int
}

private struct ProposeReason: Encodable, Sendable {
    let text: String
}

private struct ProposeRules: Encodable, Sendable {
    struct Current: Encodable, Sendable {
        let rules: [PersonalRule]
        let windows: [AvailableWindow]
        let built: [BuiltRule]
        let states: [RuleState]
    }

    let text: String
    let earlier: [String]
    /// What we asked last, which `text` answers.
    var asked: String?
    /// Left out for a first description: there is no proposal yet.
    let current: Current?
    /// This app knows rules built from tests (#292).
    let built = true
    /// And periods told once (#293).
    let states = true
    /// And finds named things in the phone's calendar for them (#301).
    let named = true
    /// And shows a question or a private note about a date (#296).
    let asks = true
    /// And can ask which town you live in, for the weather (#297).
    let weather = true
    /// And can ask how you get around, for how long it takes to get there (#305).
    let travel = true
    /// And can ask which week your winter holiday is in (#298).
    let school = true
    /// And knows rules that free time your calendar blocks (#299).
    let can = true
    /// And fills in a plan from them (#299).
    let set = true
    /// And opens one on a day they found (#299).
    let nudge = true
    /// And sends a yes that a rule has ready (#299).
    let yes = true
}

private struct ProposeEntries: Encodable, Sendable {
    let text: String
    let earlier: [String]
    let current: [CasyEntry]?
    let habits: [Habit]

    /// Something remembered, without its calendar: that stays on the phone.
    struct Habit: Encodable, Sendable {
        let when: String
        let label: String
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encode(earlier, forKey: .earlier)
        // A first description sends null: there is no proposal yet.
        try c.encode(current, forKey: .current)
        try c.encode(habits, forKey: .habits)
        // This app knows repeats, places, reminders and what to remember (#348).
        try c.encode(true, forKey: .detailed)
    }

    enum CodingKeys: String, CodingKey { case text, earlier, current, habits, detailed }
}

private struct AddEntries: Encodable, Sendable {
    let action = "add"
    let entries: [CasyEntry]
}

private struct DeleteEntry: Encodable, Sendable {
    let action = "delete"
    let id: String
}

private struct AdminId: Encodable, Sendable {
    let action: String
    let id: String
}

private struct AdminAvatar: Encodable, Sendable {
    let action = "removeAvatar"
    let memberId: String
}

private struct LangAction: Encodable, Sendable {
    let action: String
    let lang: String
}

private struct AdminSyncUser: Encodable, Sendable {
    let action = "syncUser"
    let userId: String
}

private struct AdminSyncConnection: Encodable, Sendable {
    let action = "syncConnection"
    let connectionId: String
}

private struct AdminWakePhones: Encodable, Sendable {
    let action = "wakePhones"
}

private struct AdminTester: Encodable, Sendable {
    let action = "setAiTester"
    let profileId: String
    let allowed: Bool
}

private struct BlockSender: Encodable, Sendable {
    let action = "block"
    let invitationGroupId: String
}

private struct SetAvatar: Encodable, Sendable {
    let action = "set-avatar"
    let image: String
}

extension EdgeFunctions {
    /// This phone's APNs token registered with the account, in the language its
    /// notifications are written in (#202, the web's registerPushToken).
    public func registerPushToken(_ token: String, lang: Lang, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call(
            "account", body: PushToken(action: "push-register", token: token, lang: lang.rawValue, blind: true, asks: true),
            errorMessage: errorMessage)
    }

    /// This phone's token taken back from the account, as it signs out.
    public func unregisterPushToken(_ token: String, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call(
            "account", body: PushToken(action: "push-unregister", token: token, lang: nil), errorMessage: errorMessage)
    }

    /// Apple's authorization code kept, so the sign-in can be revoked with the account (#138).
    public func saveAppleSignIn(_ code: String, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("account", body: AppleToken(code: code), errorMessage: errorMessage)
    }

    public func pushSettings(errorMessage: String? = nil) async throws -> PushSettings {
        try await call("account", body: Action(action: "push-settings"), errorMessage: errorMessage)
    }

    /// One notification kind switched on or off; answers the kinds now off.
    public func setPushKind(
        _ kind: String,
        on: Bool,
        errorMessage: String? = nil
    ) async throws -> [String] {
        let answer: PushKindsOff = try await call(
            "account", body: PushSet(kind: kind, on: on), errorMessage: errorMessage)
        return answer.off
    }

    /// Everything Dine regler shows (#323): your personal rules (#66), with any of a kind this app
    /// doesn't know kept aside, your windows, built rules and periods in words, the town and the week.
    public func allRules(errorMessage: String? = nil) async throws -> AllRules {
        try await call("account", body: Action(action: "rules-all"), errorMessage: errorMessage)
    }

    /// Your personal rules replaced by `rules` (the unknown ones sent back as they came),
    /// checked whole; answers them as kept.
    public func savePersonalRules(_ rules: PersonalRules, errorMessage: String? = nil) async throws -> PersonalRules {
        let action = rules.rules.contains { $0.morning != nil } ? "rules-set-times" : "rules-set"
        return try await call("account", body: RulesSet(action: action, rules: rules), errorMessage: errorMessage)
    }

    /// Your available windows replaced by `windows`, checked whole; answers them as kept.
    public func saveAvailableWindows(_ windows: [AvailableWindow], errorMessage: String? = nil) async throws -> [AvailableWindow] {
        let answer: AvailableWindows = try await call(
            "account", body: WindowsSet(available: windows), errorMessage: errorMessage)
        return answer.available
    }

    /// Your rules built from tests (#292), in words.
    public func builtRules(errorMessage: String? = nil) async throws -> [SaidRule] {
        let answer: SaidRules = try await call("account", body: Action(action: "built"), errorMessage: errorMessage)
        return answer.built
    }

    /// Your built rules replaced by `rules`, checked whole; answers them as kept, in words.
    public func saveBuiltRules(_ rules: [BuiltRule], errorMessage: String? = nil) async throws -> [SaidRule] {
        let answer: SaidRules = try await call(
            "account", body: BuiltSet(action: "built-set", built: rules), errorMessage: errorMessage)
        return answer.built
    }

    /// A rule being changed in words, with nothing kept; `states` are the periods
    /// it can ask about that aren't kept yet.
    public func sayBuiltRule(
        _ rule: BuiltRule, states: [RuleState] = [], errorMessage: String? = nil
    ) async throws -> SaidRule? {
        let answer: SaidRules = try await call(
            "account", body: BuiltSet(action: "built-say", built: [rule], states: states.isEmpty ? nil : states),
            errorMessage: errorMessage)
        return answer.built.first
    }

    /// What your rules want this phone to find in its calendar (#301).
    public func ruleAsks(errorMessage: String? = nil) async throws -> [RuleAsk] {
        let answer: RuleAsks = try await call("account", body: RuleAsksCall(), errorMessage: errorMessage)
        return answer.asks
    }

    /// When those things are, replacing what was sent before: times only, never a title.
    public func sendRuleTimes(_ times: [RuleTimes], errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("account", body: RuleTimesSet(times: times), errorMessage: errorMessage)
    }

    /// The week the winter holiday is in where you live, for your rules (#298).
    public func setWinterWeek(_ week: Int, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("account", body: WinterWeekSet(week: week), errorMessage: errorMessage)
    }

    /// Another town, or none.
    public func setWeatherTown(_ id: String?, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("account", body: TownSet(town: id), errorMessage: errorMessage)
    }

    /// How you get around: "car", "transit" or "bike" (#305).
    public func setTravelBy(_ by: String, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("account", body: TravelBySet(by: by), errorMessage: errorMessage)
    }

    /// Your periods (#293), in words.
    public func ruleStates(errorMessage: String? = nil) async throws -> [SaidState] {
        let answer: SaidStates = try await call("account", body: Action(action: "states"), errorMessage: errorMessage)
        return answer.states
    }

    /// Your periods replaced by `states`, checked whole; answers them as kept.
    public func saveRuleStates(_ states: [RuleState], errorMessage: String? = nil) async throws -> [SaidState] {
        let answer: SaidStates = try await call(
            "account", body: StatesSet(action: "states-set", states: states), errorMessage: errorMessage)
        return answer.states
    }

    /// A period being changed in words, with nothing kept.
    public func sayRuleState(_ state: RuleState, errorMessage: String? = nil) async throws -> SaidState? {
        let answer: SaidStates = try await call(
            "account", body: StatesSet(action: "states-say", states: [state]), errorMessage: errorMessage)
        return answer.states.first
    }

    /// What was said or written about your time, as rules and windows to check
    /// (`rules-ai`): a first description, or more on the proposal so far. Nothing is kept.
    public func proposeRules(
        text: String, earlier: [String], asked: String? = nil, rules: [PersonalRule], windows: [AvailableWindow], built: [BuiltRule],
        states: [RuleState], errorMessage: String? = nil
    ) async throws -> RulesProposal {
        let current =
            rules.isEmpty && windows.isEmpty && built.isEmpty && states.isEmpty
            ? nil : ProposeRules.Current(rules: rules, windows: windows, built: built, states: states)
        return try await call(
            "rules-ai", body: ProposeRules(text: text, earlier: earlier, asked: asked, current: current), errorMessage: errorMessage)
    }

    /// What was said or written about why you can't, as one line to read before
    /// it is sent, and rules to say yes or no to (`reason-ai`). Nothing is kept or sent.
    public func proposeReason(text: String, errorMessage: String? = nil) async throws -> ReasonProposal {
        try await call("reason-ai", body: ProposeReason(text: text), errorMessage: errorMessage)
    }

    public func whoAmI(errorMessage: String? = nil) async throws -> WhoAmI {
        try await call("groups", body: Action(action: "whoami"), errorMessage: errorMessage)
    }

    /// The live pulse (#202): a hash of everything you can see that others
    /// change; when it moves, what you look at is fetched again.
    public func pulse() async throws -> String {
        let answer: PulseAnswer = try await call("groups", body: Action(action: "pulse"), errorMessage: nil)
        return answer.pulse
    }

    /// The name your groups see; answers it as it was saved.
    public func setDisplayName(_ name: String, errorMessage: String? = nil) async throws -> String {
        let answer: DisplayName = try await call(
            "groups", body: SetName(name: name), errorMessage: errorMessage)
        return answer.name
    }

    /// Your new picture, a base64 JPEG; answers a link to it.
    public func setAvatar(_ image: String, errorMessage: String? = nil) async throws -> String? {
        let answer: AvatarAnswer = try await call(
            "pictures", body: SetAvatar(image: image), errorMessage: errorMessage)
        return answer.avatarUrl
    }

    public func removeAvatar(errorMessage: String? = nil) async throws {
        let _: AvatarAnswer = try await call(
            "pictures", body: Action(action: "remove-avatar"), errorMessage: errorMessage)
    }

    public func groups(errorMessage: String? = nil) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups", body: ListGroups(), errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// The hidden group of you and these friends, made the first time (#285).
    public func planWith(_ profileIds: [String], errorMessage: String? = nil) async throws -> PlanWithAnswer {
        try await call("groups", body: PlanWith(profileIds: profileIds), errorMessage: errorMessage)
    }

    /// Everyone's busy time in one group across [from, to).
    public func groupBusy(
        _ groupId: String, from: String, to: String, plan: SentPlan? = nil, maybe: Bool = false,
        errorMessage: String? = nil
    ) async throws -> GroupBusy {
        try await call(
            "groups",
            body: GroupBusyAsk(groupId: groupId, from: from, to: to, plan: plan, maybe: maybe ? true : nil),
            errorMessage: errorMessage)
    }

    /// Syncs the members' calendars not synced for a while, so the next search is fresh;
    /// `complete` is false if some were still on their way after about ten seconds, or phones were
    /// woken for theirs (#309): worth reading again in a moment.
    public func refreshGroup(
        _ groupId: String, freshForSeconds: Int, errorMessage: String? = nil
    ) async throws -> GroupRefresh {
        try await call(
            "groups", body: GroupRefreshAsk(groupId: groupId, freshForSeconds: freshForSeconds),
            errorMessage: errorMessage)
    }

    /// Your busy time and that of friends who share calendars with you, group or no group (#306):
    /// at most 19 of them. One who doesn't share is in `notShared`, and nothing is known of theirs.
    public func friendsBusy(
        _ profileIds: [String], from: String, to: String, errorMessage: String? = nil
    ) async throws -> GroupBusy {
        try await call(
            "groups", body: FriendsBusyAsk(profileIds: profileIds, from: from, to: to), errorMessage: errorMessage)
    }

    /// `refreshGroup` for the same friends.
    public func refreshFriends(
        _ profileIds: [String], freshForSeconds: Int, errorMessage: String? = nil
    ) async throws -> GroupRefresh {
        try await call(
            "groups", body: FriendsRefreshAsk(profileIds: profileIds, freshForSeconds: freshForSeconds),
            errorMessage: errorMessage)
    }

    public func invitations(errorMessage: String? = nil) async throws -> [Invitation] {
        let answer: InvitationsAnswer = try await call(
            "groups", body: Action(action: "invitations"), errorMessage: errorMessage)
        return answer.invitations ?? []
    }

    /// What an invite link leads to: the group's name, picture, maker and size (src/api/groups.ts `previewInvite`).
    public func previewInvite(_ token: String, errorMessage: String? = nil) async throws -> InvitePreview {
        try await call("groups", body: TokenAction(action: "preview", token: token), errorMessage: errorMessage)
    }

    /// Joins the group an invite link leads to (`joinGroup`): your groups, and the one joined.
    public func joinByLink(_ token: String, errorMessage: String? = nil) async throws -> JoinedByLink {
        try await call("groups", body: TokenAction(action: "join", token: token), errorMessage: errorMessage)
    }

    /// Yes to an invitation: answers your groups and the invitations left.
    public func acceptInvitation(
        _ groupId: String, errorMessage: String? = nil
    ) async throws -> JoinedGroup {
        try await call(
            "groups", body: GroupAction(action: "accept-invitation", groupId: groupId),
            errorMessage: errorMessage)
    }

    /// No thanks: answers the invitations left. The group is never told.
    public func declineInvitation(
        _ groupId: String, errorMessage: String? = nil
    ) async throws -> [Invitation] {
        let answer: InvitationsAnswer = try await call(
            "groups", body: GroupAction(action: "decline-invitation", groupId: groupId),
            errorMessage: errorMessage)
        return answer.invitations ?? []
    }

    /// Blocks whoever sent this invitation, which is declined with it (#142).
    public func blockInvitationSender(
        _ groupId: String, errorMessage: String? = nil
    ) async throws -> BlockAnswer {
        try await call(
            "groups", body: BlockSender(invitationGroupId: groupId), errorMessage: errorMessage)
    }

    /// Leaves a group; the last one out deletes it.
    public func leaveGroup(_ groupId: String, errorMessage: String? = nil) async throws -> LeftGroup {
        try await call(
            "groups", body: GroupAction(action: "leave", groupId: groupId),
            errorMessage: errorMessage)
    }

    /// Deletes a group for everyone: only whoever made it may.
    public func deleteGroup(_ groupId: String, errorMessage: String? = nil) async throws -> LeftGroup {
        try await call(
            "groups", body: GroupAction(action: "delete", groupId: groupId),
            errorMessage: errorMessage)
    }

    /// A group's new name; answers your groups.
    public func renameGroup(
        _ groupId: String, to name: String, errorMessage: String? = nil
    ) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups", body: RenameGroup(groupId: groupId, name: name), errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// What the group is for (#152), empty for none; answers your groups.
    public func describeGroup(
        _ groupId: String, as description: String, errorMessage: String? = nil
    ) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups", body: DescribeGroup(groupId: groupId, description: description),
            errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// The group's home time zone (#94), by any member; answers your groups.
    public func setGroupTimeZone(
        _ groupId: String, to timeZone: String, errorMessage: String? = nil
    ) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups", body: SetGroupTimeZone(groupId: groupId, timeZone: timeZone), errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// Blind date (#311) on or off for you; answers your groups.
    public func setPrimeDates(
        _ groupId: String, on: Bool, errorMessage: String? = nil
    ) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups", body: SetPrimeDates(groupId: groupId, on: on), errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// A group's new picture (#188), a base64 JPEG; answers a link to it.
    public func setGroupPicture(
        _ groupId: String, _ image: String, errorMessage: String? = nil
    ) async throws -> String? {
        let answer: GroupPictureAnswer = try await call(
            "pictures", body: SetGroupPicture(groupId: groupId, image: image),
            errorMessage: errorMessage)
        return answer.pictureUrl
    }

    public func removeGroupPicture(_ groupId: String, errorMessage: String? = nil) async throws {
        let _: GroupPictureAnswer = try await call(
            "pictures", body: GroupAction(action: "remove-group-picture", groupId: groupId),
            errorMessage: errorMessage)
    }

    /// A report to us (#142): `reason` is spam, offensive, harassment or other.
    public func report(
        _ target: ReportTarget, reason: String, note: String, errorMessage: String? = nil
    ) async throws {
        let _: ReportAnswer = try await call(
            "groups", body: Report(target, reason: reason, note: note), errorMessage: errorMessage)
    }

    /// Blocks a member (#142): no more invitations from them.
    public func blockPerson(_ profileId: String, errorMessage: String? = nil) async throws -> BlockAnswer {
        try await call("groups", body: BlockMember(profileId: profileId), errorMessage: errorMessage)
    }

    /// People from groups since gone (#222).
    public func friends(errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: Action(action: "friends"), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// Anyone by name (#334), a few at a time: nobody until three letters are written, or a whole
    /// name of two. A lot in one day is refused.
    public func findPeople(_ query: String, errorMessage: String? = nil) async throws -> [FoundPerson] {
        let answer: FoundPeople = try await call(
            "groups", body: FindPeople(query: query), errorMessage: errorMessage)
        return answer.people
    }

    /// They have read that anyone can find them by name: from now on they can be.
    public func beFound(errorMessage: String? = nil) async throws -> WhoAmI {
        try await call("groups", body: Action(action: "be-found"), errorMessage: errorMessage)
    }

    /// Whether people you don't know can find you by name (#334): the switch in Indstillinger.
    public func setSearchable(_ on: Bool, errorMessage: String? = nil) async throws -> WhoAmI {
        try await call("groups", body: SetSearchable(on: on), errorMessage: errorMessage)
    }

    /// A link anyone can open to become your friend (#226).
    public func makeFriendLink(errorMessage: String? = nil) async throws -> InviteLink {
        try await call("groups", body: FriendLink(), errorMessage: errorMessage)
    }

    /// The oldest app release still worked with, and the App Store page (#143); public, no login needed.
    public func appVersion() async throws -> AppVersionInfo {
        try await call("app-version")
    }

    /// Who made a friend link, for its page before anyone signs in (`previewFriend`).
    public func previewFriend(_ token: String, errorMessage: String? = nil) async throws -> FriendPreview {
        try await call("groups", body: TokenAction(action: "preview-friend", token: token), errorMessage: errorMessage)
    }

    /// Yes to a friend link (`addFriend`): friends both ways, and with `share` your calendars
    /// too (#306); answers your friends, what came of it among them.
    public func addFriend(_ token: String, share: Bool, errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: AddFriend(token: token, share: share), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// Asks someone to be friends (#306, #334), a yes if they have asked you; answers your friends. With a
    /// group of yours, a yes puts them in it, and a friend is in it at once.
    public func askToShare(_ profileId: String, groupId: String? = nil, errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: ShareAsk(profileId: profileId, groupId: groupId), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// Your answer to someone who asked to be friends; a no is never told. `groupId`: the group you
    /// were shown that a yes puts you in too, which comes back as `joinedId`.
    public func answerShare(
        _ profileId: String, yes: Bool, groupId: String? = nil, errorMessage: String? = nil
    ) async throws -> FriendsAnswer {
        try await call(
            "groups", body: ShareAnswer(profileId: profileId, yes: yes, groupId: groupId), errorMessage: errorMessage)
    }

    /// Takes your own question back, for both of you; they aren't told. Refused once it is answered yes.
    public func takeBackAsk(_ profileId: String, errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: ShareWithdraw(profileId: profileId), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// Stops sharing calendars with a friend, for both of you.
    public func stopSharing(_ profileId: String, errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: ShareStop(profileId: profileId), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// No longer friends; answers the friends left.
    public func removeFriend(_ profileId: String, errorMessage: String? = nil) async throws -> [Friend] {
        let answer: FriendsAnswer = try await call(
            "groups", body: RemoveFriend(profileId: profileId), errorMessage: errorMessage)
        return answer.friends ?? []
    }

    /// A fresh link to the group: only a fingerprint is stored, so an old one
    /// can't be shown again.
    public func makeInviteLink(_ groupId: String, errorMessage: String? = nil) async throws -> InviteLink {
        try await call("groups", body: MakeInvite(groupId: groupId), errorMessage: errorMessage)
    }

    /// Invitations by name and by email; answers your groups, the people now
    /// marked invited. Never says which emails have an account.
    public func inviteMembers(
        _ groupId: String, profileIds: [String], emails: [String], errorMessage: String? = nil
    ) async throws -> [Group] {
        let answer: GroupsAnswer = try await call(
            "groups",
            body: InviteMembers(groupId: groupId, profileIds: profileIds, emails: emails),
            errorMessage: errorMessage)
        return answer.groups ?? []
    }

    /// A new group with you in it; `description` nil for none.
    public func createGroup(
        name: String, description: String?, errorMessage: String? = nil
    ) async throws -> CreatedGroup {
        try await call(
            "groups", body: CreateGroup(name: name, description: description),
            errorMessage: errorMessage)
    }

    /// Your yes to the AI reading your calendars' names and events' titles
    /// (#120), given or taken back.
    /// `version`: which wording they read; a yes covers no more than that.
    public func setAiConsent(_ on: Bool, version: Int, errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "account", body: Consent(on: on, version: version), errorMessage: errorMessage)
    }

    /// Deletes every reason you gave for not being able to make a date (#66).
    public func deleteMyReasons(errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "account", body: Action(action: "reasons-delete"), errorMessage: errorMessage)
    }

    /// Everything we hold about you, whole, for Hent en kopi.
    public func exportMyData(errorMessage: String? = nil) async throws -> JSONValue {
        try await call("account", body: Action(action: "export"), errorMessage: errorMessage)
    }

    public func blocked(errorMessage: String? = nil) async throws -> [BlockedPerson] {
        let answer: BlockedAnswer = try await call(
            "groups", body: Action(action: "blocked"), errorMessage: errorMessage)
        return answer.blocked
    }

    public func unblock(_ profileId: String, errorMessage: String? = nil) async throws -> [BlockedPerson] {
        let answer: BlockedAnswer = try await call(
            "groups", body: Unblock(profileId: profileId), errorMessage: errorMessage)
        return answer.blocked
    }

    /// Everything admin mode shows; the server checks who is asking.
    public func adminOverview(errorMessage: String? = nil) async throws -> AdminOverview {
        try await call("admin", body: Action(action: "overview"), errorMessage: errorMessage)
    }

    public func adminDeleteGroup(_ groupId: String, errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "admin", body: AdminGroup(action: "deleteGroup", groupId: groupId), errorMessage: errorMessage)
    }

    /// Takes someone out of a group; the last one out deletes it.
    public func adminRemoveMember(
        _ profileId: String, from groupId: String, errorMessage: String? = nil
    ) async throws {
        let _: Outcome = try await call(
            "admin", body: AdminMember(groupId: groupId, profileId: profileId), errorMessage: errorMessage)
    }

    /// Deletes an account; answers how many groups went with it.
    public func adminDeleteUser(_ profileId: String, errorMessage: String? = nil) async throws -> AdminDeleted {
        try await call("admin", body: AdminUser(profileId: profileId), errorMessage: errorMessage)
    }

    /// Every calendar account of one person, synced now.
    public func adminSyncUser(_ userId: String, errorMessage: String? = nil) async throws -> AdminUserSync {
        try await call("admin", body: AdminSyncUser(userId: userId), errorMessage: errorMessage)
    }

    public func adminSyncConnection(
        _ connectionId: String, errorMessage: String? = nil
    ) async throws -> AdminConnectionSync {
        try await call(
            "admin", body: AdminSyncConnection(connectionId: connectionId), errorMessage: errorMessage)
    }

    /// Every phone whose calendars haven't come in for a quarter, woken without a word on it (#309).
    public func adminWakePhones(errorMessage: String? = nil) async throws -> AdminWoken {
        try await call("admin", body: AdminWakePhones(), errorMessage: errorMessage)
    }

    /// An AI tester gets every AI feature otherwise only for admins (#111).
    public func adminSetAiTester(
        _ profileId: String, allowed: Bool, errorMessage: String? = nil
    ) async throws -> Bool {
        let answer: AdminTesterAnswer = try await call(
            "admin", body: AdminTester(profileId: profileId, allowed: allowed), errorMessage: errorMessage)
        return answer.tester
    }

    /// Your genveje, oldest first (#175).
    public func shortcuts(errorMessage: String? = nil) async throws -> [Shortcut] {
        let answer: PresetsAnswer = try await call(
            "plan-presets", body: PresetAction(action: "list", id: nil), errorMessage: errorMessage)
        return readAll(answer.presets)
    }

    /// A new genvej (no id) or a changed one; all of them after, and the one saved.
    /// `picture`: a JPEG (base64), "" to take it off, nil to keep it.
    public func saveShortcut(
        id: String?, name: String, plan: ShortcutPlan, picture: String?, errorMessage: String? = nil
    ) async throws -> (shortcuts: [Shortcut], savedId: String) {
        let answer: PresetsAnswer = try await call(
            "plan-presets", body: SavePreset(id: id, name: name, plan: plan, picture: picture),
            errorMessage: errorMessage)
        return (readAll(answer.presets), answer.savedId ?? "")
    }

    public func deleteShortcut(_ id: String, errorMessage: String? = nil) async throws -> [Shortcut] {
        let answer: PresetsAnswer = try await call(
            "plan-presets", body: PresetAction(action: "delete", id: id), errorMessage: errorMessage)
        return readAll(answer.presets)
    }

    /// Dates sent to a group to vote on (#74), each with the suggester's answer.
    public func suggestEvent(
        groupId: String, title: String, settings: EventSettings, dates: [SentDate], place: String = "",
        note: String = "", answerDays: Int?, impact: EventImpact? = nil, errorMessage: String? = nil
    ) async throws -> SuggestAnswer {
        try await call(
            "events",
            body: SuggestEvent(
                groupId: groupId, title: title, settings: settings, dates: dates, place: place, note: note,
                answerDays: answerDays, impact: impact),
            errorMessage: errorMessage)
    }

    /// An open vote given new dates (#240), the members `add`ed among those it
    /// is for; everyone answers anew. The events as they are now.
    public func searchVoteAgain(
        _ id: String, add: [String], settings: EventSettings, dates: [SentDate], errorMessage: String? = nil
    ) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: SearchVoteAgain(proposalId: id, add: add, settings: settings, dates: dates),
            errorMessage: errorMessage)
        return answer.events
    }

    /// What the event being planned is likely to cause (#113); nothing is stored.
    public func profileEvent(_ event: EventToProfile, errorMessage: String? = nil) async throws -> EventImpact {
        let answer: ProfileAnswer = try await call(
            "event-profile", body: ProfileEvent(event: event), errorMessage: errorMessage)
        return answer.profile
    }

    /// How well each date suits the group by everyone's important events (#119).
    public func rankDates(
        groupId: String, settings: EventSettings, profile: EventImpact?, dates: [SentDate], plan: SentPlan? = nil,
        errorMessage: String? = nil
    ) async throws -> DateScores {
        try await call(
            "events",
            body: RankDates(groupId: groupId, settings: settings, profile: profile, dates: dates, plan: plan),
            errorMessage: errorMessage)
    }

    /// Every event you were asked about.
    public func events(errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: Action(action: "list"), errorMessage: errorMessage)
        return answer.events
    }

    /// Your own event, cancelled for everyone; the events as they are now.
    public func cancelEvent(_ id: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventAction(action: "cancel", proposalId: id), errorMessage: errorMessage)
        return answer.events
    }

    /// Your answer for one date; `outcome` says whether that settled the vote.
    public func answerDate(
        _ id: String, dateId: String, response: EventResponse, errorMessage: String? = nil
    ) async throws -> AnswerOutcome {
        try await call(
            "events", body: EventAnswer(proposalId: id, dateId: dateId, response: response),
            errorMessage: errorMessage)
    }

    /// Why you can't (#66), for whoever suggested it alone; in place of one given before.
    public func giveReason(
        _ id: String, kind: String, line: String?, errorMessage: String? = nil
    ) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: GiveReason(proposalId: id, kind: kind, line: line), errorMessage: errorMessage)
        return answer.events
    }

    /// Yes or no to a question in a rule of your own about one date (#296); nil takes it back.
    public func answerRule(
        dateId: String, question: String, yes: Bool?, errorMessage: String? = nil
    ) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: RuleAnswer(dateId: dateId, question: question, yes: yes), errorMessage: errorMessage)
        return answer.events
    }

    /// Takes your reason back.
    public func removeReason(_ id: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventAction(action: "reason-remove", proposalId: id), errorMessage: errorMessage)
        return answer.events
    }

    /// Into the calendar picked for it, or your primary one, now; on a phone calendar,
    /// "adding" until the app writes it.
    public func addToMyCalendar(
        _ id: String, calendarId: String? = nil, errorMessage: String? = nil
    ) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: AddEvent(proposalId: id, calendarId: calendarId), errorMessage: errorMessage)
        return answer.events
    }

    /// A scheduled event as a calendar file, for adding by hand.
    public func eventFile(_ id: String, errorMessage: String? = nil) async throws -> EventFile {
        try await call("events", body: EventAction(action: "ics", proposalId: id), errorMessage: errorMessage)
    }

    /// Every account you linked, with its calendars.
    public func calendarConnections(errorMessage: String? = nil) async throws -> [CalendarConnection] {
        let answer: CalendarConnections = try await call("calendar-status", errorMessage: errorMessage)
        return answer.connections ?? []
    }

    /// Your calendar's busy blocks over [from, to), ISO instants.
    public func calendarBusy(from: String, to: String, errorMessage: String? = nil) async throws -> OverviewData {
        try await call("calendar-busy", params: ["from": from, "to": to], errorMessage: errorMessage)
    }

    /// Your primary calendar, or nil if you haven't chosen one.
    public func primaryCalendar(errorMessage: String? = nil) async throws -> PrimaryCalendar? {
        let answer: PrimaryAnswer = try await call(
            "calendar-primary", body: Action(action: "get"), errorMessage: errorMessage)
        return answer.primary
    }

    /// Agreed events added by themselves once everyone has said yes, or not.
    public func setAutoAdd(_ on: Bool, errorMessage: String? = nil) async throws -> PrimaryCalendar? {
        let answer: PrimaryAnswer = try await call(
            "calendar-primary", body: AutoAdd(autoAdd: on), errorMessage: errorMessage)
        return answer.primary
    }

    public func setEventLevel(_ block: OverviewBlock, level: String, errorMessage: String) async throws {
        let _: Ignored = try await call(
            "calendar-set-purpose",
            body: EventLevelUpdate(calendarId: block.calendarId, start: block.start, end: block.end, level: level),
            errorMessage: errorMessage)
    }

    /// One change to one of your calendars: its category, priority, name, or whether it counts.
    public func updateCalendar(_ calendarId: String, _ change: CalendarChange, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call(
            "calendar-set-purpose", body: CalendarUpdate(calendarId: calendarId, change: change),
            errorMessage: errorMessage)
    }

    /// A calendar added by its link (a timetable, a shared feed).
    public func addCalendarLink(url: String, name: String, errorMessage: String? = nil) async throws -> LinkAdded {
        try await call("calendar-add-ics", body: AddLink(url: url, name: name), errorMessage: errorMessage)
    }

    /// An Apple account signed in with an app-specific password, its busy times copied.
    public func connectApple(username: String, password: String, errorMessage: String? = nil) async throws
        -> AppleConnected
    {
        try await call(
            "calendar-add-apple", body: AddApple(username: username, password: password), errorMessage: errorMessage)
    }

    /// One linked account removed, with everything synced from it.
    public func disconnectCalendar(_ connectionId: String, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call(
            "calendar-disconnect", body: Disconnect(connectionId: connectionId), errorMessage: errorMessage)
    }

    /// Every account's busy times fetched now; one synced in the last minute is left out.
    public func syncCalendars(errorMessage: String? = nil) async throws -> [SyncResult] {
        let answer: SyncAnswer = try await call("calendar-sync", body: Empty(), errorMessage: errorMessage)
        return answer.results
    }

    /// A plan from a description (`current` nil) or more details on the settings so far (`plan-ai`).
    public func planWithAi(
        text: String, earlier: [String], current: PlanSettings?, errorMessage: String? = nil
    ) async throws -> PlanAnswer {
        try await call(
            "plan-ai", body: PlanWithAi(text: text, earlier: earlier, current: current), errorMessage: errorMessage)
    }

    /// What was said or written about time in no calendar, as entries (`entries-ai`):
    /// a first description, or more details with what was written before and the proposal so far.
    /// `habits`: what the phone remembers (#348); an entry's `habit` counts in them from 1.
    public func proposeEntries(
        text: String, earlier: [String], current: [CasyEntry]?, habits: [(when: String, label: String)] = [],
        errorMessage: String? = nil
    ) async throws -> EntriesProposal {
        try await call(
            "entries-ai",
            body: ProposeEntries(
                text: text, earlier: earlier, current: current,
                habits: habits.map { ProposeEntries.Habit(when: $0.when, label: $0.label) }),
            errorMessage: errorMessage)
    }

    /// The entries kept.
    public func saveEntries(_ entries: [CasyEntry], errorMessage: String? = nil) async throws -> [StoredEntry] {
        let answer: EntriesAnswer = try await call(
            "calendar-entries", body: AddEntries(entries: entries), errorMessage: errorMessage)
        return answer.entries
    }

    public func deleteEntry(_ id: String, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("calendar-entries", body: DeleteEntry(id: id), errorMessage: errorMessage)
    }

    /// A calendar chosen as primary, or nil to stop using one.
    public func setPrimaryCalendar(_ calendarId: String?, errorMessage: String? = nil) async throws -> PrimaryCalendar? {
        let answer: PrimaryAnswer = try await call(
            "calendar-primary", body: SetPrimary(calendarId: calendarId), errorMessage: errorMessage)
        return answer.primary
    }

    /// The suggester picks the date of a vote no date could win.
    public func chooseDate(_ id: String, dateId: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventChoice(proposalId: id, dateId: dateId), errorMessage: errorMessage)
        return answer.events
    }

    /// The suggester's deadline: 1 to 7 days from now, or nil for none (#179).
    public func setVoteDeadline(_ id: String, days: Int?, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventDeadline(proposalId: id, answerDays: days), errorMessage: errorMessage)
        return answer.events
    }

    /// The suggester settles an open vote now, with the answers so far (#179).
    public func settleVote(_ id: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventAction(action: "settle", proposalId: id), errorMessage: errorMessage)
        return answer.events
    }

    /// A notification to those still to answer, once a day at most.
    public func remindVoters(_ id: String, errorMessage: String? = nil) async throws -> RemindAnswer {
        try await call("events", body: EventAction(action: "remind", proposalId: id), errorMessage: errorMessage)
    }

    /// Someone else's event, left: you're no longer asked or counted.
    public func leaveEvent(_ id: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventAction(action: "leave", proposalId: id), errorMessage: errorMessage)
        return answer.events
    }

    /// Where an event is and a note (#340), and a blind date's name (#311); empty is none.
    public func editEvent(
        _ id: String, title: String?, place: String, note: String, errorMessage: String? = nil
    ) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventDetails(proposalId: id, title: title, place: place, note: note),
            errorMessage: errorMessage)
        return answer.events
    }

    /// Events whose date is set that somebody on them asks you to (#342).
    public func eventAsks(errorMessage: String? = nil) async throws -> [EventAsk] {
        let answer: EventAsksAnswer = try await call(
            "events", body: Action(action: "asks"), errorMessage: errorMessage)
        return answer.asks
    }

    /// "Er du med?" answered: a yes makes it an event of yours. What is still asked comes back.
    public func answerEventAsk(_ id: String, yes: Bool, errorMessage: String? = nil) async throws -> [EventAsk] {
        let answer: EventAsksAnswer = try await call(
            "events", body: AnswerAsk(proposalId: id, yes: yes), errorMessage: errorMessage)
        return answer.asks
    }

    /// Members of its group asked to an event whose date is set (#342).
    public func askInto(_ id: String, members: [String], errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: AskInto(proposalId: id, members: members), errorMessage: errorMessage)
        return answer.events
    }

    /// "Jeg kommer stadig": what else is in your calendar then is fine (#343).
    public func keepComing(_ id: String, errorMessage: String? = nil) async throws -> [SuggestedEvent] {
        let answer: EventsAnswer = try await call(
            "events", body: EventAction(action: "clash-keep", proposalId: id), errorMessage: errorMessage)
        return answer.events
    }

    /// The blind dates you are asked about (#311).
    public func blindDates(errorMessage: String? = nil) async throws -> [BlindDate] {
        let answer: BlindDatesAnswer = try await call(
            "blind-dates", body: Action(action: "list"), errorMessage: errorMessage)
        return answer.blindDates
    }

    /// Whether you are on if the others are; it can be changed until it is settled.
    public func answerBlindDate(_ id: String, yes: Bool, errorMessage: String? = nil) async throws -> [BlindDate] {
        let answer: BlindDatesAnswer = try await call(
            "blind-dates", body: BlindAnswer(action: "answer", id: id, yes: yes), errorMessage: errorMessage)
        return answer.blindDates
    }

    /// "Er du med?", once it has become something.
    public func joinBlindDate(_ id: String, yes: Bool, errorMessage: String? = nil) async throws -> [BlindDate] {
        let answer: BlindDatesAnswer = try await call(
            "blind-dates", body: BlindAnswer(action: "join", id: id, yes: yes), errorMessage: errorMessage)
        return answer.blindDates
    }

    /// What people reported, newest first (#142).
    public func adminReports(errorMessage: String? = nil) async throws -> [AdminReport] {
        let answer: AdminReports = try await call(
            "admin", body: Action(action: "reports"), errorMessage: errorMessage)
        return answer.reports
    }

    /// One dealt with: deleted (#142).
    public func adminReportHandled(_ id: String, errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "admin", body: AdminId(action: "reportHandled", id: id), errorMessage: errorMessage)
    }

    /// A reported member's profile picture taken down (#187).
    public func adminRemoveAvatar(_ memberId: String, errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "admin", body: AdminAvatar(memberId: memberId), errorMessage: errorMessage)
    }

    /// A reported group's picture taken down (#188).
    public func adminRemoveGroupPicture(_ groupId: String, errorMessage: String? = nil) async throws {
        let _: Outcome = try await call(
            "admin", body: AdminGroup(action: "removeGroupPicture", groupId: groupId),
            errorMessage: errorMessage)
    }

    /// A test notification to the admin's own phones (#139).
    public func adminPushTest(lang: String, errorMessage: String? = nil) async throws -> PushTestAnswer {
        try await call("admin", body: LangAction(action: "pushTest", lang: lang), errorMessage: errorMessage)
    }

    public func isAdmin(errorMessage: String? = nil) async throws -> Bool {
        let answer: AdminStatus = try await call(
            "admin", body: Action(action: "status"), errorMessage: errorMessage)
        return answer.isAdmin
    }

    public func myData(errorMessage: String? = nil) async throws -> MyData {
        try await call("account", body: Action(action: "data"), errorMessage: errorMessage)
    }

    /// Deletes the account. `confirm` is the server's own guard against a stray call.
    public func deleteMyAccount(errorMessage: String? = nil) async throws {
        let _: NoAnswer = try await call(
            "account", body: ConfirmedAction(action: "delete", confirm: true),
            errorMessage: errorMessage)
    }
}

// MARK: - Event labels (#112, calendar-label; src/api/eventLabels.ts)

private struct LabelAsk: Encodable, Sendable {
    let events: [EventToLabel]
    let corrections: [SentCorrection]
}

/// A label per event sent, in order; nil where the AI gave none.
public struct LabelAnswer: Codable, Sendable, Equatable {
    public var labels: [EventLabel?]
}

extension EdgeFunctions {
    /// This phone's titles labelled by AI, with the person's corrections in hand.
    /// The server keeps nothing; the labels are kept on the phone.
    public func labelEvents(
        _ events: [EventToLabel], corrections: [SentCorrection], errorMessage: String? = nil
    ) async throws -> [EventLabel?] {
        let answer: LabelAnswer = try await call(
            "calendar-label", body: LabelAsk(events: events, corrections: corrections), errorMessage: errorMessage)
        return answer.labels
    }
}

// MARK: - Day facts (#119, day-facts; src/api/dayFacts.ts)

private struct DayFactsAsk: Encodable, Sendable {
    let facts: [DayFact]
}

extension EdgeFunctions {
    /// This phone's important events for ranking a vote's dates: replaces the
    /// person's facts as a whole (an empty list clears them).
    public func pushDayFacts(_ facts: [DayFact], errorMessage: String? = nil) async throws {
        let _: Ignored = try await call("day-facts", body: DayFactsAsk(facts: facts), errorMessage: errorMessage)
    }
}

// MARK: - Calendars sorted by AI (#118, calendar-categorize)

private struct CategorizeAsk: Encodable, Sendable {
    let titles: [String: [String]]?
    let accountKinds: [String: String]?
}

/// A calendar the AI sorted, and what it became (nil: it couldn't tell).
public struct Categorized: Codable, Sendable, Equatable {
    public var calendarId: String
    public var purpose: String?
}

private struct CategorizeAnswer: Codable, Sendable {
    var categorized: [Categorized]
}

extension EdgeFunctions {
    /// The calendars nobody has given a category sorted by AI; the server only
    /// fills untouched ones. A few of this phone's titles and its account kinds help.
    public func categorizeCalendars(
        titles: [String: [String]]?, accountKinds: [String: String]?, errorMessage: String? = nil
    ) async throws -> [Categorized] {
        let answer: CategorizeAnswer = try await call(
            "calendar-categorize", body: CategorizeAsk(titles: titles, accountKinds: accountKinds),
            errorMessage: errorMessage)
        return answer.categorized
    }
}

// MARK: - Trip legs (#115, trip-legs; src/api/tripLegs.ts)

private struct TripLegsAsk: Encodable, Sendable {
    let events: [EventToRead]
}

private struct TripLegsAnswer: Codable, Sendable {
    var legs: [TripLeg?]
}

extension EdgeFunctions {
    /// This phone's travel events read as legs: which way, between which cities.
    /// One per event sent, in order; nil where none was read. The server keeps nothing.
    public func readTripLegs(_ events: [EventToRead], errorMessage: String? = nil) async throws -> [TripLeg?] {
        let answer: TripLegsAnswer = try await call("trip-legs", body: TripLegsAsk(events: events), errorMessage: errorMessage)
        return answer.legs
    }
}

// MARK: - This phone's calendars (calendar-phone; src/api/calendars.ts)

private struct PhonePushAsk: Encodable, Sendable {
    let deviceId: String
    let label: String
    let create: Bool
    let issueToken: Bool
    let wakeToken: String?
    let calendars: [PhoneCalendarPush]
}

/// How a send went (`PhonePushResult`): `gone` when the connection was removed since.
public struct PhonePush: Codable, Sendable, Equatable {
    public var gone: Bool?
    public var connectionId: String?
    public var calendars: Int?
    public var busyBlocks: Int?
    /// Asked for with `issueToken`: the phone's own token for the background refresh.
    public var deviceToken: String?
}

private struct PhoneWritesAsk: Encodable, Sendable {
    let action = "writes"
    let deviceId: String
}

private struct PhoneWrittenAsk: Encodable, Sendable {
    let action = "written"
    let deviceId: String
    let reports: JSONValue
}

/// The calendar work the server has for this phone (`PhoneWork`), carried out as-is.
public struct PhoneWork: Codable, Sendable, Equatable {
    public var gone: Bool?
    public var tasks: [JSONValue]
    public var check: [JSONValue]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gone = try c.decodeIfPresent(Bool.self, forKey: .gone)
        tasks = try c.decodeIfPresent([JSONValue].self, forKey: .tasks) ?? []
        check = try c.decodeIfPresent([JSONValue].self, forKey: .check) ?? []
    }
}

extension EdgeFunctions {
    /// The phone's calendars and busy blocks sent; `create` makes the connection if there is none,
    /// `wakeToken` is where Apple can wake the phone to send them again (#309).
    public func pushPhoneCalendars(
        deviceId: String, label: String, create: Bool, issueToken: Bool, wakeToken: String? = nil,
        calendars: [PhoneCalendarPush], errorMessage: String? = nil
    ) async throws -> PhonePush {
        try await call(
            "calendar-phone",
            body: PhonePushAsk(
                deviceId: deviceId, label: label, create: create, issueToken: issueToken, wakeToken: wakeToken,
                calendars: calendars),
            errorMessage: errorMessage)
    }

    /// The agreed events this phone should put in, change in or take out of its calendars (#105).
    public func phoneWritesToDo(deviceId: String, errorMessage: String? = nil) async throws -> PhoneWork {
        try await call("calendar-phone", body: PhoneWritesAsk(deviceId: deviceId), errorMessage: errorMessage)
    }

    /// What was done with them, as the calendar writer reported it.
    public func reportPhoneWrites(deviceId: String, reports: JSONValue, errorMessage: String? = nil) async throws {
        let _: Ignored = try await call(
            "calendar-phone", body: PhoneWrittenAsk(deviceId: deviceId, reports: reports), errorMessage: errorMessage)
    }
}

private struct PulseAnswer: Decodable { let pulse: String }
