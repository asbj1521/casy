import CasyAPI
import CasyCore
import CasyUI
import SwiftUI

/// Somebody whose calendar can lie on yours: a friend (#334).
struct TogetherPerson: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL?
    /// Their sheet's colour, "r, g, b".
    var color: String
    /// What they go by here: their first name, their last where two share it.
    var called: TogetherName

    var first: String { called.said }
}

/// A stretch of a day that is free, the same one while it only grows or shrinks, so it is
/// seen to change as calendars come and go rather than blink.
struct TogetherStretch: Identifiable, Equatable {
    let id: Int
    var free: TogetherFree
}

/// A time on a day.
struct TogetherPick: Equatable {
    let day: Int64
    let free: TogetherFree
}

/// A sheet in the air: on its way onto the pile, or off it.
struct TogetherFlight: Identifiable, Equatable {
    let id: Int
    let person: TogetherPerson
    let k: Int
    var land = PileLand(at: 0, duration: PileTiming.firstLand)
    var away = false
    /// One of the first ones: it stays lying until the last has landed, over your own
    /// calendar, which gives way under them.
    var held = false
    /// Dealt out in one go, for someone who has seen it before.
    var quick = false
}

/// Your friends' calendars on top of yours (#288): the paper pile from Planlæg, kept on the
/// month and always up to date. Whose calendars are on it, when each of them is busy (read
/// as Planlæg reads it, so only ever when, never what), and from that when everyone is free,
/// worked out again the moment a sheet lands or is lifted off. Only friends (#334), who said yes
/// to seeing when each other is busy; looking never makes a group of them. Their times are
/// kept in memory only.
@MainActor @Observable
final class TogetherModel {
    static let shared = TogetherModel()

    /// The page is open: the faces in the corner, the calendars on their way.
    private(set) var isOpen = false
    /// The pile is on the month: your own calendar gave way under the last sheet to land.
    private(set) var laid = false
    /// The faces dropped down along the right, each to tap.
    private(set) var dropped = false
    /// Your groups with somebody else in them.
    private(set) var groups: [CasyAPI.Group] = []
    /// Your friends, by name, whether or not you have a group together.
    private(set) var friends: [TogetherPerson] = []
    /// The same, as the server has them.
    @ObservationIgnored private var sharing: [GroupMember] = []
    /// Your groups are known, so who is missing from the list is really gone.
    @ObservationIgnored private var grouped = false
    /// You, for your own column.
    private(set) var me: TogetherPerson?
    /// Who is in it, in the order they came: the faces in the corner. Those with no calendar
    /// too, whose sheet never comes.
    private(set) var row: [String] = [] {
        didSet { if row != oldValue { markAgreed() } }
    }
    /// Whose calendars lie on yours, the lowest first.
    private(set) var pile: [String] = []
    /// The same, in the order of their faces, however they were laid.
    var shown: [String] { row.filter(pile.contains) }
    /// Just landed: still in their own colour, before it soaks into the grey.
    private(set) var wet: Set<String> = []
    private(set) var flights: [TogetherFlight] = []
    /// How many of the first sheets have landed: each knocks the ones under it.
    private(set) var knocks = 0

    /// When each person is busy, a day at a time; nobody here has not been read.
    private(set) var busy: [String: [Int64: [TogetherBlock]]] = [:]
    /// Members with no calendar linked: nothing is known, so they are never on the pile.
    private(set) var unknown: Set<String> = []
    /// Whose calendar is days old, and since when.
    private(set) var outdated: [String: String] = [:]
    /// When everyone on the pile is free, for the days that have it.
    private(set) var days: [Int64: [TogetherStretch]] = [:]
    /// The events you have agreed on with them (#337), by day.
    private(set) var agreed: [Int64: [TogetherEvent]] = [:]
    /// The day spread out side by side.
    private(set) var day: Int64?
    /// The one a swipe is gliding to, before it is there: the title is on it already.
    private(set) var passing: Int64?

    /// When a time is green (#308): how many may be missing, and who may not. Yours alone, and
    /// remembered on this phone for each group.
    private(set) var rule = TogetherRule()
    /// The first time with each number missing, from nobody: what the slider says.
    private(set) var firsts: [TogetherPick?] = []
    /// Counts each change of the rule by hand: the month shows what it gave.
    private(set) var turns = 0
    @ObservationIgnored private var rules: [String: TogetherRule]?
    private static let keptRules = "together-rules"

    private(set) var failure: String?
    /// Something about the one just tapped (no calendar, an old one), said at the top for a moment.
    private(set) var about: String?

    @ObservationIgnored private var you: String?
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var ids = 0
    @ObservationIgnored private var watching: Task<Void, Never>?
    @ObservationIgnored private var throwing: Task<Void, Never>?
    @ObservationIgnored private var told: Task<Void, Never>?
    @ObservationIgnored private var workedAt: Date = .distantPast
    @ObservationIgnored private var readAt: Date = .distantPast

    /// The row as it was left, kept on this phone for the one signed in.
    private static let kept = "together"
    /// How often the pile has been thrown on this phone: in full the first times, to show what
    /// happens; then all at once, since by then it is only in the way.
    private static let thrown = "casy.together.thrown"
    private static let inFull = 3
    private var quick: Bool { UserDefaults.standard.integer(forKey: Self.thrown) >= Self.inFull }

    /// Your own sheet under the pile, and your column.
    static let yours = "88, 86, 214"
    /// A sheet's colour each. Never green: green is when everyone is free.
    private static let colors = [
        "0, 122, 255", "175, 82, 222", "255, 149, 0", "255, 45, 85", "48, 176, 199", "162, 132, 94", "120, 120, 140",
    ]
    static func color(_ n: Int) -> String { colors[n % colors.count] }
    /// How often the pile is read again while it is on the screen.
    private static let again: Duration = .seconds(45)
    /// A calendar synced within this many seconds is fresh enough to open on.
    private static let freshFor = 120
    private static let lateAfter: [Duration] = [.seconds(5), .seconds(10)]

    private var lang: Lang { CasyStrings.language == "en" ? .en : .da }

    // MARK: Who

    /// Shown on the home page: somebody to look at.
    var offered: Bool { !friends.isEmpty }

    func person(_ id: String) -> TogetherPerson? { friends.first { $0.id == id } }

    /// The faces of the small capsule: everyone in it.
    var faces: [TogetherPerson] { row.compactMap(person) }

    /// As last known on this phone, before anything is drawn: the faces are there from the
    /// first moment, as the rest of the toolbar is.
    func remembered() {
        guard !grouped, let kept = PhoneKept.read("groups", as: [CasyAPI.Group].self) else { return }
        if sharing.isEmpty { sharing = Self.sharing(PhoneKept.read("friends", as: [Friend].self) ?? []) }
        know(kept)
        take()
    }

    /// Everyone's times read before they are asked for, so the first sheet flies at once.
    func warm() async {
        await loadPeople()
        if offered, !isOpen, Date().timeIntervalSince(readAt) > 600 { await read() }
    }

    /// Your groups and your friends, from the server; as last read meanwhile.
    func loadPeople() async {
        remembered()
        guard let api = await Native.api() else { return }
        let reader = PhoneKept.userId
        async let groupsRead = try? api.groups()
        async let friendsRead = try? api.friends()
        let (read, friends) = await (groupsRead, friendsRead)
        // Signed out meanwhile: not the next person's (#312).
        guard PhoneKept.userId == reader else { return }
        if let read {
            PhoneKept.write("groups", read)
            know(read)
        }
        // Everyone who shows a friend is told, this list too.
        if let friends { FriendSharing.told(friends) } else { take() }
    }

    /// Your friends as the server has them now: a yes puts them in the list, and one who is
    /// no longer a friend is out of it, with their calendar.
    func friendsNow(_ now: [Friend]) {
        sharing = Self.sharing(now)
        take()
    }

    private static func sharing(_ friends: [Friend]) -> [GroupMember] {
        friends.filter { $0.share == .on }.map {
            GroupMember(profileId: $0.profileId, name: $0.name, isYou: false, avatarUrl: $0.avatarUrl)
        }
    }

    private func know(_ read: [CasyAPI.Group]) {
        groups = read.filter { g in !g.isHidden && g.members.contains { !$0.isYou } }
        grouped = true
        if let mine = groups.lazy.flatMap(\.members).first(where: \.isYou) {
            iAm(mine.profileId, name: mine.name, avatarUrl: mine.avatarUrl)
        }
    }

    private func iAm(_ id: String, name: String, avatarUrl: String?) {
        you = id
        me = TogetherPerson(
            id: id, name: CasyStrings.groupsYou, url: avatarUrl.flatMap(URL.init(string:)), color: Self.yours,
            called: TogetherName(
                circle: CasyStrings.groupsYou, said: CasyStrings.groupsYou, letter: name.prefix(1).uppercased()))
    }

    private func take() {
        guard grouped else { return }
        var seen = Set<String>()
        let others = sharing.filter { seen.insert($0.profileId).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let had = Dictionary(friends.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        let called = togetherNames(others.map(\.name))
        friends = others.enumerated().map { n, m in
            TogetherPerson(
                id: m.profileId, name: m.name, url: m.avatarUrl.flatMap(URL.init(string:)),
                color: had[m.profileId] ?? Self.color(n), called: called[n])
        }
        // Somebody who is no longer a friend is off the pile with their calendar.
        let here = Set(friends.map(\.id))
        for id in busy.keys where id != you && !here.contains(id) { busy[id] = nil }
        if pile.contains(where: { !here.contains($0) }) {
            pile.removeAll { !here.contains($0) }
            work()
        }
        row.removeAll { !here.contains($0) }
        // Everyone may be tapped off while it is open: then it is only you.
        if row.isEmpty, !isOpen { row = firstRow(here) }
        spreadColors()
        markAgreed()
    }

    /// Who the page opens with: whoever was on it last, else the group last planned for, and
    /// without a group of your own the first of your friends.
    private func firstRow(_ here: Set<String>) -> [String] {
        let last = (PhoneKept.read(Self.kept, as: [String].self) ?? []).filter(here.contains)
        if !last.isEmpty { return last }
        let planned = UserDefaults.standard.string(forKey: "casy-last-group")
        guard let group = groups.first(where: { $0.id == planned }) ?? groups.first else {
            return friends.prefix(1).map(\.id)
        }
        // A group with no friends of yours in it: the first friend you have.
        let near = others(group)
        return near.isEmpty ? friends.prefix(1).map(\.id) : near
    }

    /// Only the friend who just said yes (their notification, #306), for the page to open with.
    /// False when they aren't one after all.
    func meet(_ id: String) async -> Bool {
        await loadPeople()
        guard person(id) != nil else { return false }
        close()
        row = [id]
        spreadColors()
        remember()
        takeRule()
        return true
    }

    /// A group's members who are your friends: only their calendars can be seen (#334).
    private func others(_ group: CasyAPI.Group?) -> [String] {
        let friends = Set(sharing.map(\.profileId))
        return (group?.members ?? []).map(\.profileId).filter(friends.contains)
    }

    /// The groups to pick from: those with a friend of yours in them.
    var pickable: [CasyAPI.Group] { groups.filter { !others($0).isEmpty } }

    /// Two faces on the pile never share a colour while there are colours left.
    private func spreadColors() {
        var used = Set<String>()
        for id in row {
            guard let n = friends.firstIndex(where: { $0.id == id }) else { continue }
            if used.contains(friends[n].color), let free = Self.colors.first(where: { !used.contains($0) }) {
                friends[n].color = free
            }
            used.insert(friends[n].color)
        }
    }

    private func remember() { PhoneKept.write(Self.kept, row) }

    /// Friends who aren't in it, by name: the rest of the list.
    var others: [TogetherPerson] { friends.filter { !row.contains($0.id) } }

    /// Waiting for their calendars before anything can fly.
    var waitingToOpen: Bool { isOpen && !laid && flights.isEmpty }

    /// The group whose members, those who are your friends, are exactly those who are in it.
    var group: CasyAPI.Group? {
        let wanted = Set(row)
        return wanted.isEmpty ? nil : groups.first { Set(others($0)) == wanted }
    }

    /// Who is on the pile, as the line beside the month says it: "Brætspil", "Brætspil uden
    /// Ida", "Dig, Jonas og Sara"; a missing calendar for a moment when it is asked about.
    var title: String {
        if let about { return about }
        if let failure { return failure }
        let names = shown.compactMap(person).map(\.first)
        if names.isEmpty { return CasyStrings.togetherJustYou }
        // Nor is it the group's when some in it aren't your friends.
        guard let group, others(group).count == group.members.count(where: { !$0.isYou }) else {
            // More names than the line has room for: how many, their faces are over it.
            return names.count > 3 ? CasyStrings.togetherAndOthers(names.count) : Self.list([CasyStrings.groupsYou] + names, lang)
        }
        // Never the whole group's while somebody's time isn't known.
        let missing = row.filter(unknown.contains).compactMap(person).map(\.first)
        return missing.isEmpty ? group.name : CasyStrings.togetherWithout(group.name, Self.list(missing, lang))
    }

    /// Every name, as it is said: "Dig, Jonas og Sara".
    private static func list(_ names: [String], _ lang: Lang) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return "\(names.dropLast().joined(separator: ", ")) \(lang == .da ? "og" : "and") \(last)"
    }

    // MARK: Opening

    /// Your own calendar stays as it is while everyone in the row is thrown on it, one after
    /// the other; it gives way to all your hours together under the last one to land, so the
    /// change itself is never seen.
    func open() {
        guard !isOpen, offered else { return }
        isOpen = true
        takeRule()
        failure = nil
        knocks = 0
        waiting = row
        watching?.cancel()
        watching = Task {
            if !ready { await read() }
            guard !Task.isCancelled else { return }
            throwAll()
            // What was read a while ago is read again, and calendars not synced lately are.
            if Date().timeIntervalSince(readAt) > 5 { await read() }
            let fresh = await refresh()
            if fresh.synced { await read() }
            // Phones just woken answer in seconds (#309), sooner than the next look.
            for wait in fresh.complete ? [] : Self.lateAfter {
                try? await Task.sleep(for: wait)
                if !Task.isCancelled { await read() }
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.again)
                if !Task.isCancelled, UIApplication.shared.applicationState == .active { await read() }
            }
        }
        if ready { throwAll() }
    }

    /// Everyone's times are here already.
    private var ready: Bool {
        guard let you else { return false }
        return ([you] + row).allSatisfy { busy[$0] != nil || unknown.contains($0) }
    }

    private func throwAll() {
        guard isOpen, !laid, flights.isEmpty else { return }
        let people = waiting.filter { busy[$0] != nil }.compactMap(person)
        waiting = []
        guard !people.isEmpty, !UIAccessibility.isReduceMotionEnabled else {
            withAnimation(Self.settle) {
                pile = people.map(\.id)
                laid = true
                work()
            }
            return
        }
        let quick = quick
        let lands = times(people.count, start: 0.16, quick: quick)
        for (n, person) in people.enumerated() {
            ids += 1
            let flight = TogetherFlight(id: ids, person: person, k: n, land: lands[n], held: true, quick: quick)
            flights.append(flight)
            Task {
                try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration))
                guard flights.contains(where: { $0.id == flight.id }) else { return }
                let last = n == people.count - 1
                if last || !quick { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                knocks += 1
                guard last else { return }
                if !quick { try? await Task.sleep(for: .milliseconds(90)) }
                give(way: people, quick: quick)
            }
        }
    }

    /// When each sheet lands: one after the other, or (`quick`) dealt in under half a second,
    /// however many they are.
    private func times(_ count: Int, start: Double, quick: Bool) -> [PileLand] {
        guard quick else { return pileTimeline(count, start: start).lands }
        let step = min(0.05, 0.2 / Double(max(1, count)))
        return (0..<count).map { PileLand(at: 0.02 + Double($0) * step, duration: 0.22) }
    }

    /// Under the last sheet: everyone's hours in your calendar's place, each in their own
    /// colour still, and then the sheets fade away from them.
    private func give(way people: [TogetherPerson], quick: Bool) {
        let mine = Set(flights.filter(\.held).map(\.id))
        guard isOpen, !laid, !mine.isEmpty else { return }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.thrown) + 1, forKey: Self.thrown)
        withAnimation(.easeOut(duration: quick ? 0.2 : 0.3)) {
            pile = people.map(\.id).filter { row.contains($0) }
            wet = Set(pile)
            laid = true
            work()
        }
        for n in flights.indices { flights[n].held = false }
        Task {
            try? await Task.sleep(for: .milliseconds(quick ? 160 : 460))
            withAnimation(.easeInOut(duration: quick ? 0.4 : 0.8)) { wet.subtract(people.map(\.id)) }
            try? await Task.sleep(for: .milliseconds(300))
            flights.removeAll { mine.contains($0.id) }
        }
    }

    /// The faces dropped down, or back in the corner.
    func drop(_ down: Bool) {
        guard isOpen, dropped != down else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        dropped = down
    }

    func close() {
        guard isOpen else { return }
        watching?.cancel()
        throwing?.cancel()
        told?.cancel()
        isOpen = false
        laid = false
        dropped = false
        firsts = []
        about = nil
        waiting = []
        flights = []
        wet = []
        pile = []
        days = [:]
        day = nil
        // Closed with nobody in it: the faces to open it with are the usual ones again.
        if row.isEmpty { row = firstRow(Set(friends.map(\.id))) }
        spreadColors()
    }

    func reset() {
        close()
        groups = []
        friends = []
        sharing = []
        grouped = false
        row = []
        rule = TogetherRule()
        rules = nil
        busy = [:]
        unknown = []
        outdated = [:]
        failure = nil
        readAt = .distantPast
        you = nil
        me = nil
    }

    /// Something others changed (the pulse), or the app is back on the screen.
    func changed() {
        guard isOpen else { return }
        Task {
            await loadPeople()
            await read()
        }
    }

    // MARK: Reading the calendars

    /// Whose times are asked for in one go.
    private enum Source {
        case group(CasyAPI.Group)
        case friends([GroupMember])
    }
    /// The most friends one question may be about.
    private static let mostFriends = 19

    /// The fewest groups that hold everyone in the row, as a person's times are the same in
    /// each, and then those you only share calendars with. Always something: your own time comes
    /// with it.
    private func sources(_ ids: [String]) -> [Source] {
        var left = Set(ids)
        var out: [Source] = []
        while !left.isEmpty {
            guard let best = groups.max(by: { left.intersection(others($0)).count < left.intersection(others($1)).count }),
                !left.isDisjoint(with: others(best))
            else { break }
            out.append(.group(best))
            left.subtract(others(best))
        }
        let alone = sharing.filter { left.contains($0.profileId) }
        for start in stride(from: 0, to: alone.count, by: Self.mostFriends) {
            out.append(.friends(Array(alone[start..<min(start + Self.mostFriends, alone.count)])))
        }
        if !out.isEmpty { return out }
        return groups.first.map { [.group($0)] } ?? (sharing.isEmpty ? [] : [.friends(Array(sharing.prefix(1)))])
    }

    /// The busy times behind one of them, and everyone they are of.
    private func times(
        _ source: Source, _ api: EdgeFunctions, from: String, to: String
    ) async throws -> (GroupBusy, [GroupMember]) {
        switch source {
        case .group(let group):
            let answer = try await api.groupBusy(
                group.id, from: from, to: to, errorMessage: CasyStrings.loadGroupCalendarsFailed)
            return (answer, group.members)
        case .friends(let friends):
            let ids = friends.map(\.profileId)
            let answer = try await api.friendsBusy(
                ids, from: from, to: to, errorMessage: CasyStrings.loadGroupCalendarsFailed)
            // In no group of your own, who you are is learnt here: the one nobody asked for.
            if you == nil, let id = answer.connected.keys.first(where: { !ids.contains($0) }) {
                let who = ProfileModel.shared.whoAmI
                iAm(id, name: who?.name ?? CasyStrings.groupsYou, avatarUrl: who?.avatarUrl)
            }
            let mine = you.map { [GroupMember(profileId: $0, name: CasyStrings.groupsYou, isYou: true)] } ?? []
            return (answer, mine + friends)
        }
    }

    /// Everyone's busy times read again, and what is free worked out from them. What was
    /// read before stays when it can't be.
    func read() async {
        guard let api = await Native.api() else { return }
        let now = Native.now
        let window = searchWindow(now: now, appTimeZone)
        let from = startOfMonth(now, appTimeZone)
        let to = parseInstant(window.end) ?? addDays(from, 365, appTimeZone)
        let count = Int((Double(to - from) / 86_400_000).rounded())
        var failed: String?
        for source in sources(row) {
            do {
                let (answer, members) = try await times(source, api, from: window.start, to: window.end)
                let people = participantsFrom(members, answer, now: now, appTimeZone)
                let cut = await Task.detached(priority: .userInitiated) {
                    Dictionary(
                        people.participants.map { p in
                            let spans = p.busy.map { (start: instantOrZero($0.start), end: instantOrZero($0.end)) }
                            return (p.profileId, togetherBlocks(spans, from: from, days: count, appTimeZone))
                        }, uniquingKeysWith: { a, _ in a })
                }.value
                guard !Task.isCancelled else { return }
                // Those who aren't friends too: a time without a name is nobody's sheet (#334).
                let missing = Set(members.map(\.profileId).filter { answer.connected[$0] != true })
                for m in members {
                    if missing.contains(m.profileId) {
                        unknown.insert(m.profileId)
                        busy[m.profileId] = nil
                    } else {
                        unknown.remove(m.profileId)
                    }
                    outdated[m.profileId] = nil
                }
                for one in people.outdated { outdated[one.member.profileId] = one.since }
                let known = cut.filter { !missing.contains($0.key) && !isUnnamed($0.key) }
                // Drawn again when something moved, or when time has: what is left of today.
                if known.contains(where: { busy[$0.key] != $0.value }) || Date().timeIntervalSince(workedAt) > 600 {
                    withAnimation(Self.settle) {
                        for (id, blocks) in known { busy[id] = blocks }
                        pile.removeAll(where: unknown.contains)
                        work()
                    }
                }
            } catch {
                failed = error.localizedDescription
            }
        }
        // Said only while there is nothing to show instead.
        failure = busy.isEmpty ? failed : nil
        if failed == nil { readAt = Date() }
        if you.map({ unknown.contains($0) }) == true, failure == nil { failure = CasyStrings.togetherYouNoCalendar }
    }

    /// Asks the server to sync calendars that haven't been lately and wake the phones that have
    /// some: whether any were, and whether all of them are in.
    private func refresh() async -> (synced: Bool, complete: Bool) {
        guard let api = await Native.api() else { return (false, true) }
        var synced = false
        var complete = true
        for source in sources(row) {
            let answer =
                switch source {
                case .group(let group): try? await api.refreshGroup(group.id, freshForSeconds: Self.freshFor)
                case .friends(let friends):
                    try? await api.refreshFriends(friends.map(\.profileId), freshForSeconds: Self.freshFor)
                }
            if answer?.synced == true { synced = true }
            if answer?.complete == false { complete = false }
        }
        return Task.isCancelled ? (false, true) : (synced, complete)
    }

    // MARK: The days

    /// The days there are to look at: the months the home page has.
    func dates() -> [Int64] {
        let first = startOfMonth(Native.now, appTimeZone)
        if let kept, kept.first == first { return kept }
        let end = startOfMonth(first, appTimeZone, HomeModel.monthCount)
        var out = [first]
        while let last = out.last, case let next = addDays(last, 1, appTimeZone), next < end { out.append(next) }
        kept = out
        return out
    }
    @ObservationIgnored private var kept: [Int64]?

    func reaches(_ day: Int64) -> Bool {
        let dates = dates()
        return day >= dates[0] && day <= dates[dates.count - 1]
    }

    /// An open day's columns: you, then everyone on the pile in the order of their faces.
    var columns: [TogetherPerson] { (me.map { [$0] } ?? []) + shown.compactMap(person) }

    // MARK: What is free

    static let settle = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.42)

    /// Your own busy hours that day: always under the pile.
    func mine(_ day: Int64) -> [TogetherBlock] { you.flatMap { busy[$0]?[day] } ?? [] }

    func blocks(_ id: String, _ day: Int64) -> [TogetherBlock] { busy[id]?[day] ?? [] }

    /// The agreed events of the group shown, and those everyone shown is going to: worked out
    /// again when the people or the events change, and what is free with them.
    func markAgreed() {
        let wanted = Set(row)
        let now = togetherEvents(
            EventsModel.shared.events ?? [], groups: Set(groups.filter { Set(others($0)) == wanted }.map(\.id)),
            people: wanted, now: Native.now, appTimeZone, titleOf: { CasyStrings.eventTitle($0.title) })
        guard now != agreed else { return }
        withAnimation(Self.settle) {
            agreed = now
            work()
        }
    }

    /// An agreed event opened, in Aftaler; beside the open list, a tap only closes that.
    func open(_ event: TogetherEvent) {
        if dropped { drop(false) } else { HomeModel.shared.openEvent?(event.event) }
    }

    /// When everyone on the pile is free, day by day, each stretch kept as itself where it
    /// can be; then the first time with each number missing.
    private func work(firsts again: Bool = true) {
        guard laid, let you, busy[you] != nil || unknown.contains(you) else {
            days = [:]
            firsts = []
            return
        }
        workedAt = Date()
        let first = startOfDay(Native.now, appTimeZone)
        let last = startOfMonth(first, appTimeZone, HomeModel.monthCount)
        var out: [Int64: [TogetherStretch]] = [:]
        var d = first
        while d < last {
            let free = free(d, without: without)
            if !free.isEmpty {
                var before = days[d] ?? []
                out[d] = free.map { f in
                    if let k = before.firstIndex(where: { $0.free.from < f.to && $0.free.to > f.from }) {
                        return TogetherStretch(id: before.remove(at: k).id, free: f)
                    }
                    ids += 1
                    return TogetherStretch(id: ids, free: f)
                }
            }
            d = addDays(d, 1, appTimeZone)
        }
        days = out
        // The same however many may be missing now.
        if again { firsts = (0...most).map { soonest(without: $0) } }
    }

    /// A day as the rule has it, with this many missing at the most.
    private func free(_ day: Int64, without: Int, near: Bool = true) -> [TogetherFree] {
        // An agreed event takes its hours, also from someone who hasn't put it in their calendar.
        let agreedOn = (agreed[day] ?? []).map(\.block)
        // Without a calendar of your own it is the others' time that is shown, and said so.
        let own = you.flatMap { busy[$0] != nil ? [(id: $0, blocks: mine(day) + agreedOn)] : nil } ?? []
        return togetherDay(
            own + pile.map { (id: $0, blocks: blocks($0, day)) }, you: you,
            rule: TogetherRule(without: without, must: rule.must),
            earliest: togetherEarliest(day, now: Native.now, appTimeZone), near: near)
    }

    /// The first time with this many missing at the most: one with room for an ordinary
    /// get-together, else the first at all.
    private func soonest(without: Int) -> TogetherPick? {
        let first = startOfDay(Native.now, appTimeZone)
        let last = startOfMonth(first, appTimeZone, HomeModel.monthCount)
        let days = sequence(first: first) { addDays($0, 1, appTimeZone) }.prefix { $0 < last }
        return togetherNext(days) { free($0, without: without, near: false) }.map { TogetherPick(day: $0.day, free: $0.free) }
    }

    /// The first time as the rule is now: the darkest green.
    var first: TogetherPick? { firsts.indices.contains(without) ? firsts[without] : nil }

    /// A day opened side by side, or (nil) back on the month.
    func show(_ day: Int64?) {
        self.day = day
        passing = nil
        // Nothing flies over an open day: whoever was in the air is on the pile.
        if day != nil, !flights.isEmpty {
            pile += flights.filter { !$0.away && !pile.contains($0.person.id) && row.contains($0.person.id) }.map(\.person.id)
            flights = []
            work()
        }
    }

    /// A swipe came past the middle, on its way to `day` or back again.
    func pass(_ day: Int64) {
        guard self.day != nil, day != (passing ?? self.day) else { return }
        withAnimation(Self.settle) { passing = day == self.day ? nil : day }
    }

    // MARK: When it is green (#308)

    /// Those whose time is known, you among them: who the rule counts.
    var counted: Int { pile.count + (you.map { busy[$0] != nil } == true ? 1 : 0) }
    /// The most who may be missing: none while you are too few to choose.
    var most: Int { togetherMostWithout(counted) }
    /// How many may be now: the rule, for as many as you are.
    var without: Int { min(rule.without, most) }

    /// Whether who must be there can be chosen: while somebody may be missing. An open day has
    /// its hours to show, and the list its people.
    var asksWho: Bool { without > 0 && day == nil && !dropped }

    /// "alle kan", "6 af 7 kan": what makes a time green.
    var ruleWords: String {
        without == 0 ? CasyStrings.togetherGreenAll : CasyStrings.togetherGreenSome(counted - without, counted)
    }

    /// The names of those a time is without: "Emil", "Emil og Sara".
    func names(_ free: TogetherFree) -> String { Self.list(free.missing.compactMap(person).map(\.first), lang) }

    /// This many may be missing: the month follows at once.
    func allow(_ missing: Int) {
        guard missing != without else { return }
        rule.without = missing
        ruled(firsts: false)
    }

    /// Somebody who must be able to, or no longer.
    func toggleMust(_ id: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        if rule.must.contains(id) { rule.must.removeAll { $0 == id } } else { rule.must.append(id) }
        ruled()
    }

    private func ruled(firsts: Bool = true) {
        withAnimation(Self.settle) {
            work(firsts: firsts)
            turns += 1
        }
        guard let group else { return }
        rules = (rules ?? [:]).merging([group.id: rule]) { _, new in new }
        PhoneKept.write(Self.keptRules, rules ?? [:])
    }

    /// The rule a group was left with; everyone for any other mix of people.
    private func takeRule() {
        if rules == nil { rules = PhoneKept.read(Self.keptRules, as: [String: TogetherRule].self) ?? [:] }
        rule = group.flatMap { rules?[$0.id] } ?? TogetherRule()
    }

    // MARK: Laying on, lifting off

    /// A face tapped: out of it with their calendar, back among the others; or in, and on the pile.
    func toggle(_ id: String) {
        guard laid, let one = person(id) else { return }
        if row.contains(id) {
            row.removeAll { $0 == id }
            // Nobody left: whoever comes next is a new mix.
            if row.isEmpty { rule = TogetherRule() }
            remember()
            lift([id])
            return
        }
        row.append(id)
        spreadColors()
        remember()
        if unknown.contains(id) {
            say(CasyStrings.togetherNoCalendar(one.first))
            // Nothing lands, but whose time isn't known is said.
            return
        }
        if let since = outdated[id] { say("\(one.first): \(Self.since(since, lang))") }
        lay([id])
    }

    /// Since when somebody's calendar is as it is: "Kalenderen er fra 17. nov."
    static func since(_ iso: String, _ lang: Lang) -> String { CasyStrings.togetherSince(formatDayMonth(iso, lang)) }

    /// A whole group: its calendars and nobody else's. Pressed again while it is the one
    /// shown, everyone is off, to pick somebody from a clean list.
    func press(_ group: CasyAPI.Group) {
        guard laid else { return }
        let wanted = self.group?.id == group.id ? [] : others(group)
        lift(row.filter { !wanted.contains($0) })
        row = row.filter(wanted.contains) + wanted.filter { !row.contains($0) }
        spreadColors()
        remember()
        takeRule()
        withAnimation(Self.settle) { work() }
        lay(wanted.filter { !pile.contains($0) })
    }

    private func say(_ words: String) {
        told?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { about = words }
        told = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { about = nil }
        }
    }

    /// Thrown on once they are read; those already read fly at once.
    private func lay(_ ids: [String]) {
        waiting += ids.filter { !waiting.contains($0) && !pile.contains($0) }
        if ids.contains(where: { busy[$0] == nil && !unknown.contains($0) }) {
            Task {
                await read()
                land()
            }
        }
        land()
    }

    /// Whoever is waiting and read, thrown on: from the left, then the right, faster each time.
    private func land() {
        guard laid else { return }
        let ready = waiting.filter { busy[$0] != nil }
        waiting.removeAll { ready.contains($0) || unknown.contains($0) }
        let people = ready.compactMap(person)
        guard !people.isEmpty else { return }
        if UIAccessibility.isReduceMotionEnabled || day != nil {
            withAnimation(Self.settle) {
                pile += people.map(\.id)
                work()
            }
            return
        }
        let under = pile.count + flights.filter { !$0.away }.count
        let quick = quick
        let lands = times(people.count, start: 0.08, quick: quick)
        if people.count > 1 {
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: Self.thrown) + 1, forKey: Self.thrown)
        }
        for (n, person) in people.enumerated() {
            ids += 1
            let flight = TogetherFlight(id: ids, person: person, k: under + n, land: lands[n], quick: quick)
            flights.append(flight)
            Task {
                try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration))
                hit(flight, felt: !quick || n == people.count - 1)
                try? await Task.sleep(for: .seconds(PileTiming.impact + 0.45))
                flights.removeAll { $0.id == flight.id }
            }
        }
    }

    /// A sheet hits the pile: its hours are on the month in its own colour, which then
    /// soaks into the grey of everyone's, and the green gives way under it.
    private func hit(_ flight: TogetherFlight, felt: Bool) {
        let id = flight.person.id
        guard isOpen, flights.contains(where: { $0.id == flight.id }), !pile.contains(id), row.contains(id) else { return }
        if felt { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        wet.insert(id)
        withAnimation(Self.settle) {
            pile.append(id)
            work()
        }
        Task {
            try? await Task.sleep(for: .milliseconds(flight.quick ? 200 : 420))
            withAnimation(.easeInOut(duration: flight.quick ? 0.45 : 0.8)) { _ = wet.remove(id) }
        }
    }

    /// Lifted off: the sheet flies the way it came, and what it hid is free again at once.
    private func lift(_ ids: [String]) {
        waiting.removeAll(where: ids.contains)
        let gone = pile.filter(ids.contains)
        flights.removeAll { ids.contains($0.person.id) && !$0.away }
        guard !gone.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !UIAccessibility.isReduceMotionEnabled, day == nil {
            for (n, person) in gone.compactMap(person).enumerated() {
                self.ids += 1
                let flight = TogetherFlight(
                    id: self.ids, person: person, k: pile.firstIndex(of: person.id) ?? n,
                    land: PileLand(at: Double(n) * (quick ? 0.03 : 0.08), duration: quick ? 0.3 : 0.42), away: true)
                flights.append(flight)
                Task {
                    try? await Task.sleep(for: .seconds(flight.land.at + flight.land.duration + 0.05))
                    flights.removeAll { $0.id == flight.id }
                }
            }
        }
        withAnimation(Self.settle) {
            pile.removeAll(where: gone.contains)
            work()
        }
    }
}
