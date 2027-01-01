// The Edge Functions' answers, as src/api/groups.ts, account.ts and
// adminStatus.ts type them. More arrive with the screens that need them.
// What TypeScript marks optional or nullable is optional here. Words the
// screens only display (a provider, a status) stay strings, so a new value
// from the server can't stop a whole answer from reading.

import CasyCore
import Foundation

public struct WhoAmI: Codable, Sendable, Equatable {
    public var name: String
    public var unnamed: Bool?
    /// Told that anyone can find them by name (#334), and findable since, once they have one.
    public var findable: Bool?
    /// Their switch in Indstillinger: off, only people they know find them. Missing from an older function.
    public var searchable: Bool?
    /// Has no name to be found by: none at all, or only the part of their email address.
    public var needsName: Bool?
    /// Had an account before friends, and hasn't been told what is new (#334).
    public var beforeFriends: Bool?
    public var avatarUrl: String?
    public var aiAllowed: Bool?
    public var aiTester: Bool?
    public var eventLabels: Bool?
    public var aiConsent: Bool?
    /// Whether that yes names everything the AI may do now (#310).
    public var aiConsentCurrent: Bool?
}

public struct DisplayName: Codable, Sendable, Equatable {
    public var name: String
}

public struct AvatarAnswer: Codable, Sendable, Equatable {
    public var avatarUrl: String?
}

public struct GroupMember: Codable, Sendable, Equatable, Identifiable {
    public var profileId: String
    public var name: String
    public var isYou: Bool
    public var joinedAt: String
    public var avatarUrl: String?

    public var id: String { profileId }

    public init(profileId: String, name: String, isYou: Bool, joinedAt: String = "", avatarUrl: String? = nil) {
        self.profileId = profileId
        self.name = name
        self.isYou = isYou
        self.joinedAt = joinedAt
        self.avatarUrl = avatarUrl
    }
}

public struct Group: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var description: String?
    /// Its home time zone (#94): where its plans are searched and shown; nil = Copenhagen.
    public var timeZone: String?
    public var createdAt: String
    public var createdBy: String?
    public var pictureUrl: String?
    public var primeDates: Bool?
    /// Whether the group has blind dates at all (#311): only then is there a switch for them.
    public var blindDates: Bool?
    /// How many coming events deleting it cancels for everyone (#320).
    public var comingEvents: Int?
    public var members: [GroupMember]
    public var invited: [String]
    /// A plan with friends (#285): never shown in Grupper or as a group to pick.
    public var hidden: Bool?
    /// The friend who put you in it (#334), said for its first week.
    public var addedBy: AddedBy?

    public struct AddedBy: Codable, Sendable, Equatable {
        public var profileId: String
        public var name: String
        public var at: String
    }

    public var isHidden: Bool { hidden == true }
}

/// What a group's members are busy with, as far as anyone else may know (the web's GroupBusy).
public struct GroupBusy: Codable, Sendable, Equatable {
    public struct Block: Codable, Sendable, Equatable {
        public var start: String
        public var end: String
        public var category: EventCategory?
        /// "skip", "never" or "maybe" (#310), when it isn't an ordinary one.
        public var priority: String?
    }

    /// Busy blocks per member; one with no calendar linked has none.
    public var busy: [String: [Block]]
    /// Whether each member has a working calendar at all.
    public var connected: [String: Bool]
    /// Members whose calendar hasn't been updated for two days or more, and when it last was.
    public var outdated: [String: String]?
    /// The backend stopped early because there were too many blocks.
    public var truncated: Bool
    /// Someone's rule asks what is planned (#295), so the times change with the plan. Never whose.
    public var aboutPlan: Bool?
    /// Members who aren't your friends (#334): `busy` and `connected` say nothing of them.
    public var notShared: [String]?
    /// When those of them who have a calendar are busy, a list for each, without saying whose.
    public var others: [[Block]]?
}

public struct GroupRefresh: Codable, Sendable, Equatable {
    public var complete: Bool
    public var synced: Bool
}

/// A group in the shape the search wants (the web's participantsFromGroup, #82):
/// members with a calendar are searched, with Christmas and New Year blocked
/// for everyone; those without are named in `waitingFor`, who check dates
/// themselves. With no calendar in the group at all everyone is searched as
/// free, so it still gets dates to answer by hand. While the busy times load
/// (`data` nil) nobody is searched. Members who aren't your friends (#334) are searched
/// without a name (CasyCore's Unnamed.swift), and those of them with no calendar are only
/// counted, in `unnamedWaiting`.
public struct GroupPeople: Sendable, Equatable {
    public var participants: [Participant]
    public var waitingFor: [GroupMember]
    public var unnamedWaiting: Int
    /// Somebody has no calendar, and checks the dates by hand.
    public var someWaiting: Bool { !waitingFor.isEmpty || unnamedWaiting > 0 }
    /// Searched members whose calendar is days old, and since when.
    public var outdated: [(member: GroupMember, since: String)]

    public static func == (a: GroupPeople, b: GroupPeople) -> Bool {
        a.participants == b.participants && a.waitingFor == b.waitingFor
            && a.unnamedWaiting == b.unnamedWaiting
            && a.outdated.map(\.since) == b.outdated.map(\.since)
    }
}

public func participantsFromGroup(
    _ group: Group, _ data: GroupBusy?, markYou: (String) -> String = { $0 }, now: Int64, _ timeZone: String
) -> GroupPeople {
    participantsFrom(group.members, data, markYou: markYou, now: now, timeZone)
}

/// The same for people who needn't be a group: friends who share calendars with you (#306).
public func participantsFrom(
    _ members: [GroupMember], _ data: GroupBusy?, markYou: (String) -> String = { $0 }, now: Int64, _ timeZone: String
) -> GroupPeople {
    let connected = members.filter { data?.connected[$0.profileId] == true }
    let others = data?.others ?? []
    let notShared = Set(data?.notShared ?? [])
    let searched = connected.count + others.count > 0 || data == nil ? connected : members
    func intervals(_ blocks: [GroupBusy.Block]) -> [BusyInterval] {
        blocks.map {
            BusyInterval(
                start: $0.start, end: $0.end, category: $0.category,
                // One this app doesn't know yet counts as taken.
                priority: $0.priority.flatMap(CalendarPriority.init(rawValue:)))
        }
    }
    let people = searched.map { m in
        Participant(
            profileId: m.profileId, name: m.isYou ? markYou(m.name) : m.name,
            busy: intervals(data?.busy[m.profileId] ?? []))
    } + unnamedPeople(others.map(intervals), among: data?.notShared ?? [])
    return GroupPeople(
        participants: withHolidayBlocks(people, timeZone, now: now),
        waitingFor: members.filter { data?.connected[$0.profileId] != true && !notShared.contains($0.profileId) },
        unnamedWaiting: notShared.count - others.count,
        outdated: connected.compactMap { m in data?.outdated?[m.profileId].map { (m, $0) } })
}

public struct Invitation: Codable, Sendable, Equatable, Identifiable {
    public var groupId: String
    public var groupName: String
    public var groupDescription: String?
    public var memberCount: Int
    public var invitedBy: String?
    public var pictureUrl: String?
    public var createdAt: String

    public var id: String { groupId }
}

/// What an invite link leads to (#211, #224), shown before joining: only to whoever holds the link.
public struct InvitePreview: Codable, Sendable, Equatable {
    public var group: InvitedGroup

    public struct InvitedGroup: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var description: String?
        public var memberCount: Int
        /// Who made the link; nil once their account is gone.
        public var invitedBy: String?
        /// The group's picture, else the maker's; none shows the group's first letter.
        public var pictureUrl: String?
    }
}

/// Joined by a link: your groups now, and which one was joined.
public struct JoinedByLink: Codable, Sendable, Equatable {
    public var groups: [Group]?
    public var joinedId: String?
}

/// A blind date you are asked about (#311), as only you are shown it: `asking`, whether you have
/// answered (never what, or that anybody else has), or `on`, with how many are, not who.
public struct BlindDate: Codable, Sendable, Equatable, Identifiable {
    public struct Group: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var pictureUrl: String?
    }
    public struct Person: Codable, Sendable, Equatable {
        public var profileId: String
        public var name: String
        public var isYou: Bool
        public var avatarUrl: String?
    }
    public enum State: String, Codable, Sendable { case asking, on }

    public var id: String
    public var group: Group
    public var start: String
    public var end: String
    public var state: State
    public var answered: Bool?
    /// Whether everyone in the group can that day.
    public var everyone: Bool?
    /// Those asked, you last.
    public var people: [Person]?
    public var going: Int?
}

public struct BlindDatesAnswer: Codable, Sendable, Equatable {
    public var blindDates: [BlindDate]
}

public struct GroupsAnswer: Codable, Sendable, Equatable {
    public var groups: [Group]?
}

/// Your groups, and the one planning with these friends (#285).
public struct PlanWithAnswer: Codable, Sendable, Equatable {
    public var groups: [Group]
    public var groupId: String
}

public struct InvitationsAnswer: Codable, Sendable, Equatable {
    public var invitations: [Invitation]?
}

/// What leaving or deleting a group answers: your groups as they now are.
/// `outcome` is "left", "group_deleted" (you were the last) or "deleted".
public struct LeftGroup: Codable, Sendable, Equatable {
    public var groups: [Group]?
    public var outcome: String?
}

/// Joining answers both lists, the new group in yours.
public struct JoinedGroup: Codable, Sendable, Equatable {
    public var groups: [Group]?
    public var invitations: [Invitation]?
}

/// Someone you blocked (#142); `name` is null when their account is gone.
public struct BlockedPerson: Codable, Sendable, Equatable, Identifiable {
    public var profileId: String
    public var name: String?
    public var blockedAt: String

    public var id: String { profileId }
}

/// Blocking answers whom you block now, and the invitations still open.
public struct BlockAnswer: Codable, Sendable, Equatable {
    public var blocked: [BlockedPerson]
    public var invitations: [Invitation]?
}

/// A group's new picture: a link to it, null once removed.
public struct GroupPictureAnswer: Codable, Sendable, Equatable {
    public var pictureUrl: String?
}

/// A report has arrived.
public struct ReportAnswer: Codable, Sendable, Equatable {
    public var reported: Bool
}

/// Being friends, who see when each other are busy (#306, #334): you are, you have asked, or they are asking you.
public enum CalendarShare: String, Codable, Sendable {
    case on, asked, asks
}

/// Someone you know (#222), are friends with (#334), or have a question about it with: `share`.
public struct Friend: Codable, Sendable, Equatable, Identifiable {
    public var profileId: String
    public var name: String
    public var avatarUrl: String?
    public var share: CalendarShare?
    /// They ask, and a yes also puts you in this group of theirs.
    public var group: OfferedGroup?

    public var id: String { profileId }

    public struct OfferedGroup: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var pictureUrl: String?
        public var memberCount: Int
        /// How many of its members are your friends.
        public var friends: Int
    }
}

/// Someone found by name (#334), who can be asked to be friends.
public struct FoundPerson: Codable, Sendable, Equatable, Identifiable {
    public var profileId: String
    public var name: String
    public var avatarUrl: String?
    /// How many friends you have in common.
    public var mutual: Int
    public var share: CalendarShare?

    public var id: String { profileId }
}

public struct FoundPeople: Codable, Sendable, Equatable {
    public var people: [FoundPerson]
}

public struct FriendsAnswer: Codable, Sendable, Equatable {
    public var friends: [Friend]?
    /// The group a yes put you in (#334), to open.
    public var joinedId: String?
    /// Why it didn't: "full", or "invited" when you are in too many yourself and it waits as an invitation.
    public var missed: String?
}

/// Who a friend link is from: their name and picture, nil once their account is gone.
public struct FriendPreview: Codable, Sendable, Equatable {
    public var friend: Person
    /// Made with the text that says a yes shares calendars too (#306); older links make friends only.
    public var shares: Bool?

    public struct Person: Codable, Sendable, Equatable {
        public var name: String?
        public var avatarUrl: String?
    }
}

/// A fresh invite link: anyone holding it can join until it runs out.
public struct InviteLink: Codable, Sendable, Equatable {
    public var url: String
    public var expiresAt: String
}

/// A new group: your groups, the new one among them.
public struct CreatedGroup: Codable, Sendable, Equatable {
    public var groups: [Group]
    public var createdId: String
}

/// What an action did, in the server's word ("given", "deleted").
public struct Outcome: Codable, Sendable, Equatable {
    public var outcome: String?
}

/// Whom you have blocked (#142).
public struct BlockedAnswer: Codable, Sendable, Equatable {
    public var blocked: [BlockedPerson]
}

/// Any JSON as it came, for Hent en kopi: the export is handed on whole,
/// never read field by field, so nothing in it is lost on the way.
public indirect enum JSONValue: Codable, Sendable, Equatable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Double.self) {
            self = .number(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([JSONValue].self) {
            self = .array(v)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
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
}

/// Everything admin mode shows (`AdminOverview` in src/api/admin.ts).
public struct AdminOverview: Codable, Sendable, Equatable {
    public struct Health: Codable, Sendable, Equatable {
        public var ok: Bool
        /// "stale" or "failing" when not ok.
        public var reason: String?
    }

    public struct Skill: Codable, Sendable, Equatable {
        public var skill: String
        public var today: Int
        public var last30Days: Int
        public var costToday: Double
        public var cost30Days: Double
    }

    public struct AI: Codable, Sendable, Equatable {
        public var today: Int
        public var limit: Int
        public var skills: [Skill]?
    }

    public struct Stats: Codable, Sendable, Equatable {
        public var users: Int
        public var groups: Int
        public var connectedAccounts: Int
        public var failingSyncs: Int
        public var busyBlocks: Int
    }

    public struct Member: Codable, Sendable, Equatable, Identifiable {
        public var profileId: String
        public var name: String
        public var joinedAt: String

        public var id: String { profileId }
    }

    public struct Group: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var createdAt: String
        public var createdBy: String?
        public var createdByName: String?
        public var comingEvents: Int?
        public var members: [Member]
    }

    public struct User: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var createdAt: String
        public var lastSignInAt: String?
        public var groups: Int
        public var calendars: Int
        /// "admin", "allowed" or "off".
        public var ai: String?
        public var tester: Bool?
    }

    public struct Connection: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var ownerId: String
        public var ownerName: String
        public var provider: String
        /// "pending", "connected" or "error".
        public var status: String
        public var calendars: Int
        public var createdAt: String
        public var lastSyncedAt: String?
        public var lastSyncAttemptAt: String?
        public var syncError: String?
        public var needsReconnect: Bool
        /// A phone's own calendars (#309): whether it can be woken to send them, when it last was, and
        /// when it last answered. Nil for an account, or from a server too old to say.
        public var canWake: Bool?
        public var wokenAt: String?
        public var answeredAt: String?
    }

    public var health: Health
    public var ai: AI?
    public var stats: Stats
    public var groups: [Group]
    public var users: [User]
    public var usersTruncated: Bool
    public var connections: [Connection]
}

public struct AdminDeleted: Codable, Sendable, Equatable {
    public var outcome: String
    public var leftGroups: Int
    public var deletedGroups: Int
}

public struct AdminUserSync: Codable, Sendable, Equatable {
    public var synced: Int
    public var failed: Int
    public var busyBlocks: Int
}

public struct AdminConnectionSync: Codable, Sendable, Equatable {
    public var ok: Bool
    public var message: String?
    public var busyBlocks: Int?
}

public struct AdminTesterAnswer: Codable, Sendable, Equatable {
    public var tester: Bool
}

public struct AdminStatus: Codable, Sendable, Equatable {
    public var isAdmin: Bool
}

/// Which notification kinds are off, and how many phones they go to.
public struct PushSettings: Codable, Sendable, Equatable {
    public var off: [String]
    public var devices: Int
}

/// The kinds off after changing one.
public struct PushKindsOff: Codable, Sendable, Equatable {
    public var off: [String]
}

/// An answer nobody reads.
public struct NoAnswer: Codable, Sendable, Equatable {
    public init() {}
}

public struct MyData: Codable, Sendable, Equatable {
    public struct Push: Codable, Sendable, Equatable {
        public var devices: Int
        public var off: [String]
    }

    public struct Account: Codable, Sendable, Equatable {
        public var email: String?
        public var name: String?
        public var nameIsCustom: Bool
        /// When you were told that people find each other by name (#334); missing from an older function.
        public var findableSince: String?
        /// Your switch for it in Indstillinger.
        public var searchable: Bool?
        public var picture: Bool?
        public var signIn: [String]
        public var push: Push
        public var appleToken: Bool
        public var language: String?
        public var createdAt: String?
    }

    public struct Calendar: Codable, Sendable, Equatable {
        public var eventPriorities: [[String: String]]?
        public var name: String?
        public var customName: String?
        public var purpose: String?
        public var categoryName: String?
        public var purposeGuessed: Bool
        public var priority: String
        public var included: Bool
        public var busyCount: Int
    }

    public struct Connection: Codable, Sendable, Equatable {
        public var provider: String
        public var label: String?
        public var status: String
        public var connectedAt: String
        public var lastSyncedAt: String?
        public var credential: String?
        /// A phone whose key from Apple is kept, to wake the app for its calendars (#309).
        public var phoneKey: Bool?
        public var calendars: [Calendar]
    }

    public struct Primary: Codable, Sendable, Equatable {
        public var calendar: String?
        public var autoAdd: Bool
        public var lang: String
    }

    public struct Span: Codable, Sendable, Equatable {
        public var start: String
        public var end: String
    }

    public struct Busy: Codable, Sendable, Equatable {
        public var count: Int
        public var first: String?
        public var last: String?
        public var next: [Span]
    }

    public struct GroupEntry: Codable, Sendable, Equatable {
        public var name: String
        public var description: String?
        public var members: Int
        public var createdByYou: Bool
        public var joinedAt: String
        public var primeDates: Bool?
    }

    public struct Links: Codable, Sendable, Equatable {
        public var made: Int
        public var active: Int
    }

    public struct Invitations: Codable, Sendable, Equatable {
        public var pending: Int
        public var declined: Int
        public var sent: Int
    }

    public struct Events: Codable, Sendable, Equatable {
        public var invitedTo: Int
        public var suggested: Int
        public var answers: Int
        public var declined: Int
        /// Weeks of weekly events (#94) you were found unable to make.
        public var weeksCant: Int?
    }

    public struct CalendarEntries: Codable, Sendable, Equatable {
        public var added: Int
        public var deletedByYou: Int
    }

    public struct Count: Codable, Sendable, Equatable {
        public var count: Int
    }

    public struct Shortcuts: Codable, Sendable, Equatable {
        public var count: Int
        public var pictures: Int?
    }

    public struct CalendarShares: Codable, Sendable, Equatable {
        public var sharing: Int
        public var asked: Int
        public var asking: Int
    }
    public struct Safety: Codable, Sendable, Equatable {
        public var blocked: Int
        public var reportsSent: Int
    }

    public struct Consent: Codable, Sendable, Equatable {
        public var givenAt: String
        public var current: Bool
    }

    public struct AI: Codable, Sendable, Equatable {
        public var calls: Int
        public var consent: Consent?
    }

    public var account: Account
    public var calendars: [Connection]
    public var primary: Primary?
    public var busy: Busy
    public var groups: [GroupEntry]
    public var inviteLinks: Links
    public var friendLinks: Links?
    public var invitations: Invitations
    public var emailLookups: Int
    public var events: Events
    public var calendarEntries: CalendarEntries
    public var toldCasy: Count
    public var groupPictures: Count?
    public var shortcuts: Shortcuts
    /// Personal rules (#66); missing from an older function.
    public var personalRules: Count?
    /// Available windows (#66); missing from an older function.
    public var availableWindows: Count?
    /// Periods rules ask about (#293); missing from an older function.
    public var ruleStates: Count?
    /// Times this phone found in your calendar for your rules (#301).
    public var ruleTimes: Count?
    /// Answers to your rules' own questions (#296); missing from an older function.
    public var ruleAnswers: Count?
    /// Groups a rule of yours told you it has been a while since (#299); missing from an older function.
    public var ruleNudges: Count?
    /// Blind dates (#311) you are asked about now; missing from an older function.
    public var blindDates: Count?
    /// Events you are asked to (#342), and those held up against your calendar (#343).
    public var eventAsks: Count?
    public var eventClashes: Count?
    /// The town you picked for the weather in your rules (#297), by name.
    public var weatherTown: String?
    /// The week you picked for the winter holiday in your rules (#298).
    public var winterWeek: Int?
    /// How you get around (#305): "car", "transit" or "bike".
    public var travelBy: String?
    /// Why you couldn't make a date (#66); missing from an older function.
    public var declineReasons: Count?
    public var safety: Safety
    public var friends: Count?
    /// Friends you share calendars with (#306), and the questions about it still open.
    public var calendarShares: CalendarShares?
    /// Searches for someone by name today (#334), and groups you left; missing from an older function.
    public var peopleSearches: Int?
    public var groupsLeft: Count?
    public var ai: AI
}

/// The week the winter holiday is in where you live (#298), 7 or 8 nearly everywhere; nil until picked.
public struct WinterWeek: Decodable, Sendable, Equatable {
    public var week: Int?

    public init(week: Int?) { self.week = week }
}

/// The town your rules go by, for the weather (#297) and for how long it takes to get
/// there (#305), of the ones that can be picked, and how you get around.
public struct WeatherTown: Decodable, Sendable, Equatable {
    public struct Town: Decodable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
    }

    public var town: String?
    /// "car", "transit" or "bike"; nil until picked.
    public var by: String?
    public let towns: [Town]

    public var name: String? { towns.first { $0.id == town }?.name }
}

/// A report of what someone wrote (#142): what, why and the text as it was,
/// never who sent it.
public struct AdminReport: Codable, Sendable, Equatable, Identifiable {
    public struct Content: Codable, Sendable, Equatable {
        public var groupName: String?
        public var groupDescription: String?
        public var title: String?
        public var place: String?
        public var note: String?
        public var memberName: String?
        public var memberId: String?
    }

    public var id: String
    /// "group", "event" or "member".
    public var kind: String
    public var reason: String
    public var note: String?
    public var content: Content
    /// The reported picture as it was (#187), linked; nil for none.
    public var pictureUrl: String?
    /// Nil once the group is gone.
    public var groupId: String?
    public var createdAt: String
}

public struct AdminReports: Codable, Sendable, Equatable {
    public var reports: [AdminReport]
}

/// A test notification (#139): how many phones got it, and Apple's reasons for the rest.
public struct PushTestAnswer: Codable, Sendable, Equatable {
    public var sent: Int
    public var failed: [String]
}

/// Every event you were asked about (`eventsCall` in src/api/events.ts).
public struct EventsAnswer: Codable, Sendable, Equatable {
    public var events: [SuggestedEvent]
}

/// "Er du med?" (#342): an event whose date is set that somebody on it asks you to. Until you
/// say yes it is no event of yours, so it comes on its own (`EventAsk` in src/api/events.ts).
public struct EventAsk: Codable, Sendable, Equatable, Identifiable {
    public struct Person: Codable, Sendable, Equatable {
        public var profileId: String
        public var name: String
        public var avatarUrl: String?
    }

    public var id: String
    public var group: EventGroupRef
    public var title: String
    public var place: String?
    public var note: String?
    public var settings: EventSettings
    public var start: String
    public var end: String
    public var askedBy: String
    public var people: [Person]

    /// The event as its screen shows it (`askedEvent` in src/lib/eventAsks.ts): those going,
    /// with nothing said of who suggested it.
    public var event: SuggestedEvent {
        SuggestedEvent(
            id: id, group: group, title: title, place: place, note: note, settings: settings,
            status: .scheduled, mode: .vote,
            createdBy: EventCreator(id: nil, name: askedBy, isYou: false), createdAt: start, updatedAt: start,
            currentDate: EventDate(id: id, start: start, end: end),
            invitees: people.map {
                EventInvitee(profileId: $0.profileId, name: $0.name, isYou: false, avatarUrl: $0.avatarUrl, response: .accepted)
            })
    }
}

public struct EventAsksAnswer: Codable, Sendable, Equatable {
    public var asks: [EventAsk]
}

/// Members of the group who can still be asked to an event (`canBeAsked`): not on it, and
/// not asked already.
public func canBeAsked(_ event: SuggestedEvent, _ members: [GroupMember]) -> [GroupMember] {
    let known = Set(event.invitees.map(\.profileId) + (event.asked ?? []).map(\.profileId))
    return members.filter { !known.contains($0.profileId) }
}

/// Those asked since the date was set, as faces beside the others (`askedPeople`).
public func askedPeople(_ event: SuggestedEvent, _ members: [GroupMember]) -> [EventInvitee] {
    (event.asked ?? []).compactMap { asked in
        members.first { $0.profileId == asked.profileId }.map {
            EventInvitee(
                profileId: $0.profileId, name: $0.name, isYou: false, avatarUrl: $0.avatarUrl,
                response: asked.no ? .declined : nil)
        }
    }
}

/// The events after an answer, and what it did: "answered", "scheduled",
/// "moved", "undecided" or "no_date".
public struct AnswerOutcome: Codable, Sendable, Equatable {
    public var events: [SuggestedEvent]
    public var outcome: String
}

/// One calendar of a linked account (`CalendarSourceStatus` in src/api/calendars.ts).
public struct CalendarSource: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var display_name: String?
    public var custom_name: String?
    public var purpose: String?
    public var purpose_source: String?
    public var priority: String
    public var writable: Bool
    public var external_id: String?
    /// A category its owner named, for purpose "custom".
    public var category_name: String?

    /// Its name as the owner sees it (`calendarSourceName`).
    public var name: String { custom_name ?? display_name ?? id }
}

/// A linked account (`CalendarConnectionStatus`).
public struct CalendarConnection: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var provider: String
    /// "pending", "connected" or "error".
    public var status: String
    public var account_label: String?
    public var error_message: String?
    public var created_at: String
    public var last_synced_at: String?
    public var last_sync_attempt_at: String?
    public var sync_error: String?
    public var needs_reconnect: Bool
    public var calendar_sources: [CalendarSource]
    public var busyCount: Int
}

public struct CalendarConnections: Codable, Sendable, Equatable {
    public var connections: [CalendarConnection]?
}

/// Your primary calendar: where agreed events go.
public struct PrimaryCalendar: Codable, Sendable, Equatable {
    public var calendarId: String
    public var autoAdd: Bool
}

public struct PrimaryAnswer: Codable, Sendable, Equatable {
    public var primary: PrimaryCalendar?
}

/// A scheduled event as a calendar file.
public struct EventFile: Codable, Sendable, Equatable {
    public var filename: String
    public var ics: String
}

/// Something you told Casy that is in no calendar (#116), drawn in Casy's own calendar.
public struct StoredEntry: Codable, Sendable, Equatable {
    public var id: String
    public var kind: String
    public var label: String
    public var start: String
    public var end: String
    public var allDay: Bool
    public var purpose: String?
    public var priority: String?

    /// The entry itself, as it is shown.
    public var entry: CasyEntry {
        CasyEntry(kind: kind, label: label, start: start, end: end, allDay: allDay, purpose: purpose, priority: priority)
    }
}

/// What the AI made of a description (`EntriesProposal`).
public struct EntriesProposal: Codable, Sendable, Equatable {
    /// The whole list as it should be now.
    public var entries: [CasyEntry]
    /// What they asked us to remember (#348); nil from a server before it.
    public var remember: [TellHabit]?
    /// A question or remark, in the person's language.
    public var message: String?
    /// AI answers left today.
    public var left: Int
}

public struct EntriesAnswer: Codable, Sendable, Equatable {
    public var entries: [StoredEntry]
}

/// Your own calendar over a range (`OverviewData`): every calendar, its busy
/// blocks, and what you told Casy.
public struct OverviewData: Codable, Sendable, Equatable {
    public var calendars: [OverviewCalendar]
    public var blocks: [OverviewBlock]
    public var truncated: Bool
    public var entries: [StoredEntry]?
}

/// How many were reminded, and the events after it.
public struct RemindAnswer: Codable, Sendable, Equatable {
    public var reminded: Int
    /// Who it couldn't reach (#339): no app, or that kind switched off. None from an older server.
    public var unreached: [String]?
    public var events: [SuggestedEvent]
}

/// An answer whose contents nothing reads (a set, a removal).
public struct Ignored: Codable, Sendable, Equatable {}

/// What a calendar link added (calendar-add-ics).
public struct LinkAdded: Codable, Sendable, Equatable {
    public var connectionId: String?
    public var label: String
    public var busyBlocks: Int
}

/// What connecting an Apple account found (`AppleConnectResult`).
public struct AppleConnected: Codable, Sendable, Equatable {
    public var connectionId: String
    /// The Apple Account email, which the account is listed as.
    public var label: String
    public var calendars: Int
    public var busyBlocks: Int
    /// Events Apple sent that couldn't be read, and were left out.
    public var skippedEvents: Int
}

/// One account's sync.
public struct SyncResult: Codable, Sendable, Equatable {
    public var ok: Bool
}

public struct SyncAnswer: Codable, Sendable, Equatable {
    public var results: [SyncResult]
}

/// The oldest app release Casy still works with, and where to get a newer one (#143).
public struct AppVersionInfo: Codable, Sendable, Equatable {
    public var minVersion: String?
    public var storeUrl: String?
}

/// A personal rule (#66): something said once about your own time, turned into
/// busy time by the server in every group search (`_shared/personalRules.ts`,
/// which checks it). One flat shape for every kind; only the kind's fields are sent.
public struct PersonalRule: Codable, Sendable, Equatable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case notBefore, notAfter, dayFree, quiet, buffer, earlyStart, perWeek, restAfterLate
    }

    public enum Strength: String, Codable, Sendable {
        case never, rather
    }

    public var id: String
    public var kind: Kind
    public var strength: Strength
    /// "10:00": notBefore and notAfter.
    public var time: String?
    /// ISO weekdays, 1 Monday to 7 Sunday: notBefore, notAfter, dayFree.
    public var days: [Int]?
    /// "2026-12-01", both included: quiet.
    public var from: String?
    public var to: String?
    /// quiet: only the evenings (17:00 into the night) instead of whole days.
    public var evenings: Bool?
    /// buffer: minutes before and after.
    public var minutes: Int?
    public var evening: String?
    public var morning: String?
    /// perWeek: the most plans in a week.
    public var max: Int?

    public init(
        id: String = UUID().uuidString.lowercased(), kind: Kind, strength: Strength = .never,
        time: String? = nil, days: [Int]? = nil, from: String? = nil, to: String? = nil,
        evenings: Bool? = nil, minutes: Int? = nil, max: Int? = nil
    ) {
        self.id = id
        self.kind = kind
        self.strength = strength
        self.time = time
        self.days = days
        self.from = from
        self.to = to
        self.evenings = evenings
        self.minutes = minutes
        self.max = max
    }

    /// Only the fields its kind has, as the server checks them.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(strength, forKey: .strength)
        switch kind {
        case .notBefore, .notAfter:
            try c.encode(time ?? "10:00", forKey: .time)
            try c.encode(days ?? [6, 7], forKey: .days)
        case .dayFree:
            try c.encode(days ?? [7], forKey: .days)
        case .quiet:
            try c.encodeIfPresent(from, forKey: .from)
            try c.encodeIfPresent(to, forKey: .to)
            try c.encode(evenings ?? false, forKey: .evenings)
        case .buffer:
            try c.encode(minutes ?? 30, forKey: .minutes)
        case .perWeek:
            try c.encode(max ?? 2, forKey: .max)
        case .earlyStart, .restAfterLate:
            try c.encodeIfPresent(evening, forKey: .evening)
            try c.encodeIfPresent(morning, forKey: .morning)
        }
    }
}

/// The account function's answer about rules: the list as kept. A rule of a
/// kind this app doesn't know (a newer one) is kept as it came in `unknown`
/// and sent back unchanged with the rest, so saving here never loses it.
public struct PersonalRules: Codable, Sendable {
    public var rules: [PersonalRule]
    public var unknown: [JSONValue]

    public init(rules: [PersonalRule], unknown: [JSONValue] = []) {
        self.rules = rules
        self.unknown = unknown
    }

    private enum CodingKeys: String, CodingKey { case rules }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.container(keyedBy: CodingKeys.self).decode([JSONValue].self, forKey: .rules)
        var rules: [PersonalRule] = []
        var unknown: [JSONValue] = []
        for item in raw {
            if let data = try? JSONEncoder().encode(item),
               let rule = try? JSONDecoder().decode(PersonalRule.self, from: data) {
                rules.append(rule)
            } else {
                unknown.append(item)
            }
        }
        self.init(rules: rules, unknown: unknown)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        var list = c.nestedUnkeyedContainer(forKey: .rules)
        for rule in rules { try list.encode(rule) }
        for item in unknown { try list.encode(item) }
    }
}

/// One question a built rule asks ("it is a Friday"), kept whole as it came:
/// a kind this app doesn't know is shown in the server's words and sent back
/// unchanged. `fact` says which; its other fields are the server's
/// (`Test` in `_shared/builtRules.ts`, which checks them).
public struct RuleTest: Codable, Sendable, Equatable, Hashable {
    public var fields: [String: JSONValue]

    public init(_ fields: [String: JSONValue]) { self.fields = fields }

    public init(from decoder: Decoder) throws {
        fields = try decoder.singleValueContainer().decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(fields)
    }

    public var fact: String { self["fact"] ?? "" }

    /// It asks for the opposite: "not a Friday".
    public var not: Bool {
        get { fields["not"] == .bool(true) }
        set { fields["not"] = newValue ? .bool(true) : nil }
    }

    public subscript(key: String) -> String? {
        get { if case .string(let v)? = fields[key] { v } else { nil } }
        set { fields[key] = newValue.map(JSONValue.string) }
    }

    public subscript(number key: String) -> Int? {
        get { if case .number(let v)? = fields[key] { Int(v) } else { nil } }
        set { fields[key] = newValue.map { .number(Double($0)) } }
    }

    public subscript(flag key: String) -> Bool {
        get { fields[key] == .bool(true) }
        set { fields[key] = .bool(newValue) }
    }

    public subscript(numbers key: String) -> [Int] {
        get {
            guard case .array(let list)? = fields[key] else { return [] }
            return list.compactMap { if case .number(let v) = $0 { Int(v) } else { nil } }
        }
        set { fields[key] = .array(newValue.map { .number(Double($0)) }) }
    }

    public subscript(strings key: String) -> [String] {
        get {
            guard case .array(let list)? = fields[key] else { return [] }
            return list.compactMap { if case .string(let v) = $0 { v } else { nil } }
        }
        set { fields[key] = .array(newValue.map(JSONValue.string)) }
    }
}

/// A rule built from tests (#292): what it does, when one of the lists in
/// `any` is all true, unless one in `except` is. Anything else a newer rule
/// holds is kept as it came.
public struct BuiltRule: Codable, Sendable, Equatable, Hashable, Identifiable {
    private var fields: [String: JSONValue]
    public var id: String
    /// "never", "rather" or "prefer"; a newer app's may be another.
    public var effect: String
    public var any: [[RuleTest]]
    public var except: [[RuleTest]]

    public init(
        id: String = UUID().uuidString.lowercased(), effect: String, any: [[RuleTest]], except: [[RuleTest]] = []
    ) {
        fields = [:]
        self.id = id
        self.effect = effect
        self.any = any
        self.except = except
    }

    private enum CodingKeys: String, CodingKey { case id, effect, any, except }

    /// It fills in a plan, or finds a day for one (#299): about no time, so it has no days and no type to change.
    public var isAboutPlans: Bool { effect == "set" || effect == "nudge" }

    /// Whether it says something about days: a yes that is ready (#299) is about whose dates they are.
    public var hasDays: Bool { !isAboutPlans && effect != "yes" }

    /// What a rule fills in when such a plan is begun (#299), or finds a day for, a part each; none on any other.
    public var set: [RuleTest] {
        get {
            guard case .array(let list)? = fields["set"] else { return [] }
            return list.compactMap { if case .object(let part) = $0 { RuleTest(part) } else { nil } }
        }
        set { fields["set"] = .array(newValue.map { .object($0.fields) }) }
    }

    public init(from decoder: Decoder) throws {
        fields = try decoder.singleValueContainer().decode([String: JSONValue].self)
        for key in ["id", "effect", "any", "except"] { fields[key] = nil }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        effect = try c.decode(String.self, forKey: .effect)
        any = try c.decode([[RuleTest]].self, forKey: .any)
        except = try c.decode([[RuleTest]].self, forKey: .except)
    }

    public func encode(to encoder: Encoder) throws {
        try fields.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(effect, forKey: .effect)
        try c.encode(any, forKey: .any)
        try c.encode(except, forKey: .except)
    }

    /// The test a piece of the rule's words is about. Setting nil leaves it out,
    /// and a list with none left; the only list of `any` is then always.
    public subscript(_ place: SaidRule.Test) -> RuleTest? {
        get {
            let lists = place.in == "except" ? except : place.in == "set" ? [set] : any
            guard lists.indices.contains(place.all), lists[place.all].indices.contains(place.test) else { return nil }
            return lists[place.all][place.test]
        }
        set {
            guard self[place] != nil else { return }
            func put(_ lists: inout [[RuleTest]]) {
                if let newValue {
                    lists[place.all][place.test] = newValue
                } else {
                    lists[place.all].remove(at: place.test)
                    if lists[place.all].isEmpty { lists.remove(at: place.all) }
                }
            }
            if place.in == "set" {
                var lists = [set]
                put(&lists)
                set = lists.first ?? []
            } else if place.in == "except" {
                put(&except)
            } else {
                put(&any)
            }
        }
    }

    /// The same rule, whatever its id.
    public func says(_ other: BuiltRule) -> Bool {
        var same = other
        same.id = id
        return same == self
    }
}

/// A built rule in words and dates (`_shared/saidRule.ts`), written by the
/// server from the rule itself, in the app's language.
public struct SaidRule: Codable, Sendable, Equatable, Hashable, Identifiable {
    public struct Test: Codable, Sendable, Equatable, Hashable {
        public var text: String
        /// Where it is in the rule: "any", "except" or "set" (what it fills in, #299), which of its lists, which of that list.
        public var `in`: String
        public var all: Int
        public var test: Int
    }

    /// Days in a row from `from`, a figure for each: 0 for none of it, 1 for
    /// some of the day, 2 for all of it.
    public struct Marks: Codable, Sendable, Equatable, Hashable {
        public var from: String
        public var days: String
    }

    public var rule: BuiltRule
    /// The whole rule as one sentence.
    public var say: String
    /// Each of its tests in words.
    public var tests: [Test]
    /// The next days it is about ("2027-04-09"), three at most; for `only`
    /// (a rule that takes everything but some days) the days it leaves.
    public var next: [String]
    public var only: Bool
    /// Every day it is felt on (#304); nil from an older function.
    public var marks: Marks?
    /// It takes next to everything.
    public var leavesNothing: Bool
    /// What it waits for (#293): "people" (who comes; `next` are then days it may
    /// be about) or "days" (a period we don't know the days of). "winterWeek" (#298) is a
    /// winter holiday whose week isn't picked; `next` are the days it is sure of. "town" and
    /// "travelBy" (#305) are what you haven't picked yet. Nil for none.
    public var depends: String?

    public var id: String { rule.id }
}

/// A period told once (#293), "The children are here": its name and its days,
/// as the tests of a rule. No days yet is an empty `when`.
public struct RuleState: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var when: [[RuleTest]]

    public init(id: String, name: String, when: [[RuleTest]]) {
        self.id = id
        self.name = name
        self.when = when
    }

    /// The test a piece of its words is about; setting nil leaves it out.
    public subscript(_ place: SaidRule.Test) -> RuleTest? {
        get { BuiltRule(id: id, effect: "", any: when)[place] }
        set {
            var rule = BuiltRule(id: id, effect: "", any: when)
            rule[place] = newValue
            when = rule.any
        }
    }
}

/// A period in words and dates, written by the server from the period itself.
public struct SaidState: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var state: RuleState
    /// Its days in words ("i lige uger"); empty while it has none.
    public var say: String
    public var tests: [SaidRule.Test]
    /// The next days it is, three at most.
    public var next: [String]
    /// Whether a rule asks about it.
    public var used: Bool

    public var id: String { state.id }
}

/// The account function's answer about periods.
public struct SaidStates: Codable, Sendable {
    public var states: [SaidState]
}

/// Everything Dine regler shows, in one answer: the parts are each as their own calls gave them.
public struct AllRules: Decodable, Sendable {
    public let rules: PersonalRules
    public let windows: [AvailableWindow]
    public let built: [SaidRule]
    public let states: [SaidState]
    public let town: WeatherTown
    public let winterWeek: WinterWeek

    public init(from decoder: Decoder) throws {
        rules = try PersonalRules(from: decoder)
        windows = try AvailableWindows(from: decoder).available
        built = try SaidRules(from: decoder).built
        states = try SaidStates(from: decoder).states
        town = try WeatherTown(from: decoder)
        winterWeek = try WinterWeek(from: decoder)
    }
}

/// The account function's answer about built rules.
public struct SaidRules: Codable, Sendable {
    public var built: [SaidRule]
}

/// What the AI made of what someone said about their time (`rules-ai`): rules
/// and windows to check, kept only when the person saves them.
public struct RulesProposal: Codable, Sendable, Equatable {
    /// One way to read what was said, when there are more.
    public struct Reading: Codable, Sendable, Equatable {
        public var rules: [PersonalRule]
        public var windows: [AvailableWindow]
        public var built: [SaidRule]
        /// The periods told with them (#293); nil from an older function.
        public var states: [SaidState]?
        public var message: String?
    }

    /// A time two readings don't treat the same, and the group when it is only with one.
    public struct Doubt: Codable, Sendable, Equatable {
        public var at: String
        public var group: String?
    }

    /// The whole proposal as it should be now.
    public var rules: [PersonalRule]
    public var windows: [AvailableWindow]
    /// Rules built from tests (#292); nil from a function that doesn't know them.
    public var built: [SaidRule]?
    /// The periods told with them (#293); nil from an older function.
    public var states: [SaidState]?
    /// Every way it could be read when there is more than one, the likeliest first.
    public var alternatives: [Reading]?
    public var doubt: Doubt?
    /// A question or remark, in the person's language.
    public var message: String?
    /// AI answers left today.
    public var left: Int
}

/// Why someone can't, before it is sent: what kind of reason, and its one line.
public struct DeclineReason: Codable, Sendable, Equatable {
    public var kind: String
    public var line: String?
}

/// What the AI made of why someone can't (`reason-ai`): the line for whoever
/// suggested the event, sent only when the person does, and rules for their
/// own time, kept only on their yes.
public struct ReasonProposal: Codable, Sendable, Equatable {
    public var reason: DeclineReason
    public var rules: [PersonalRule]
    /// AI answers left today.
    public var left: Int
}

/// An available window (#66): times you can do despite your calendar
/// ("Fridays in November from 17:00"). The server cuts them out of your
/// calendar time in every group search (`_shared/availableWindows.ts`, which
/// checks them); your own rules still apply.
public struct AvailableWindow: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    /// "2026-11-01", both included.
    public var from: String
    public var to: String
    /// ISO weekdays, 1 Monday to 7 Sunday.
    public var days: [Int]
    /// "17:00" to "23:00"; both nil for the whole day.
    public var start: String?
    public var end: String?
    /// Also frees calendars set to never be skipped.
    public var includeNever: Bool

    public init(
        id: String = UUID().uuidString.lowercased(), from: String, to: String, days: [Int],
        start: String? = nil, end: String? = nil, includeNever: Bool = false
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.days = days
        self.start = start
        self.end = end
        self.includeNever = includeNever
    }

    public var wholeDay: Bool { start == nil || end == nil }
}

/// The account function's answer about available windows: the list as kept.
public struct AvailableWindows: Codable, Sendable {
    public var available: [AvailableWindow]
}

/// How waking the phones with old calendars went (admin `wakePhones`, #309).
public struct AdminWoken: Codable, Sendable, Equatable {
    /// Taken by Apple; whether each answers shows in the overview.
    public var woken: Int
    /// Turned down by Apple, or it couldn't be reached. Nil from a server too old to say.
    public var refused: Int?
    /// Phones with an app from before they could be woken.
    public var cannot: Int

    public init(woken: Int, refused: Int?, cannot: Int) {
        self.woken = woken
        self.refused = refused
        self.cannot = cannot
    }
}
